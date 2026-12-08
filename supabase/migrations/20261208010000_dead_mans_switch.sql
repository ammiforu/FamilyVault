-- Dead man's switch: server side.
--
-- The owner's app reports check-ins and escrows one encrypted package per
-- trusted person. A scheduled job (dms_evaluate, every 15 minutes via pg_cron)
-- queues reminders and, once the check-in is missed and the grace period is
-- over, marks the packages released so the recipients can read them.
-- The server only ever holds ciphertext and wrapped keys.
--
-- Timing rules match lib/dead_mans_switch/switch_engine.dart:
--   due        = last_check_in + check_in_interval
--   release_at = due + grace_period
--   reminders: each lead time before due, every grace_reminder_every during
--   grace, and a final warning 24h before release_at.

create table if not exists public.dms_policies (
  owner_id              uuid primary key references auth.users (id) on delete cascade,
  enabled               boolean      not null default false,
  check_in_interval     interval     not null default interval '30 days',
  grace_period          interval     not null default interval '7 days',
  reminder_leads        interval[]   not null default array[interval '3 days', interval '1 day'],
  grace_reminder_every  interval     not null default interval '1 day',
  last_check_in         timestamptz,
  triggered_at          timestamptz,
  released_at           timestamptz,
  updated_at            timestamptz  not null default now(),
  constraint dms_interval_min check (check_in_interval >= interval '1 day'),
  constraint dms_grace_min    check (grace_period >= interval '1 day'),
  constraint dms_grace_every_min check (grace_reminder_every >= interval '1 hour')
);

-- One row per trusted person: their sealed package.
create table if not exists public.dms_escrow (
  id                 uuid primary key default gen_random_uuid(),
  owner_id           uuid        not null references auth.users (id) on delete cascade,
  contact_id         text        not null,
  recipient_email    text        not null,
  recipient_user_id  uuid        references auth.users (id) on delete set null,
  -- base64, same formats as shared_records / record_keys in the sharing
  -- migration: SharingCrypto.encryptRecord and SharingCrypto.sealKeyFor.
  ciphertext         text        not null,
  wrapped_key        text        not null,
  released           boolean     not null default false,
  released_at        timestamptz,
  created_at         timestamptz not null default now(),
  unique (owner_id, contact_id)
);
create index if not exists dms_escrow_recipient_email on public.dms_escrow (lower(recipient_email)) where released;
create index if not exists dms_escrow_recipient_user on public.dms_escrow (recipient_user_id) where released;

-- Reminders to the owner, drained by an email/push worker.
create table if not exists public.dms_reminder_outbox (
  id             bigserial primary key,
  owner_id       uuid        not null references auth.users (id) on delete cascade,
  reminder_key   text        not null,
  kind           text        not null check (kind in ('before_due', 'during_grace', 'final_warning')),
  due_at         timestamptz not null,
  release_at     timestamptz not null,
  created_at     timestamptz not null default now(),
  sent_at        timestamptz,
  unique (owner_id, reminder_key)
);

-- "Something was left for you" notices to recipients, drained by the same worker.
create table if not exists public.dms_release_notices (
  id               bigserial primary key,
  escrow_id        uuid        not null references public.dms_escrow (id) on delete cascade,
  recipient_email  text        not null,
  created_at       timestamptz not null default now(),
  sent_at          timestamptz,
  unique (escrow_id)
);

-- ---------------------------------------------------------------- RLS

alter table public.dms_policies        enable row level security;
alter table public.dms_escrow          enable row level security;
alter table public.dms_reminder_outbox enable row level security;
alter table public.dms_release_notices enable row level security;

-- Owners read their policy and change only the settings columns; check-ins
-- go through dms_check_in(), and trigger/release columns only change server-side.
drop policy if exists dms_policies_owner_select on public.dms_policies;
create policy dms_policies_owner_select on public.dms_policies
  for select to authenticated using (owner_id = auth.uid());
drop policy if exists dms_policies_owner_insert on public.dms_policies;
create policy dms_policies_owner_insert on public.dms_policies
  for insert to authenticated
  with check (owner_id = auth.uid() and triggered_at is null and released_at is null);
drop policy if exists dms_policies_owner_update on public.dms_policies;
create policy dms_policies_owner_update on public.dms_policies
  for update to authenticated using (owner_id = auth.uid()) with check (owner_id = auth.uid());

revoke all on public.dms_policies from anon, authenticated;
grant select on public.dms_policies to authenticated;
grant insert (owner_id, enabled, check_in_interval, grace_period, reminder_leads, grace_reminder_every)
  on public.dms_policies to authenticated;
grant update (enabled, check_in_interval, grace_period, reminder_leads, grace_reminder_every, updated_at)
  on public.dms_policies to authenticated;

-- Escrow: the owner manages unreleased packages. A recipient sees a package
-- only after release, matched by account or by verified sign-in email.
drop policy if exists dms_escrow_owner_select on public.dms_escrow;
create policy dms_escrow_owner_select on public.dms_escrow
  for select to authenticated using (owner_id = auth.uid());
drop policy if exists dms_escrow_owner_insert on public.dms_escrow;
create policy dms_escrow_owner_insert on public.dms_escrow
  for insert to authenticated
  with check (owner_id = auth.uid() and not released and released_at is null);
drop policy if exists dms_escrow_owner_delete on public.dms_escrow;
create policy dms_escrow_owner_delete on public.dms_escrow
  for delete to authenticated using (owner_id = auth.uid() and not released);
drop policy if exists dms_escrow_recipient_select on public.dms_escrow;
create policy dms_escrow_recipient_select on public.dms_escrow
  for select to authenticated using (
    released and (
      recipient_user_id = auth.uid()
      or lower(recipient_email) = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

revoke all on public.dms_escrow from anon, authenticated;
grant select, delete on public.dms_escrow to authenticated;
grant insert (owner_id, contact_id, recipient_email, recipient_user_id, ciphertext, wrapped_key)
  on public.dms_escrow to authenticated;

-- Outboxes are for the server worker only (service role bypasses RLS).
revoke all on public.dms_reminder_outbox from anon, authenticated;
revoke all on public.dms_release_notices from anon, authenticated;
drop policy if exists dms_outbox_owner_select on public.dms_reminder_outbox;
create policy dms_outbox_owner_select on public.dms_reminder_outbox
  for select to authenticated using (owner_id = auth.uid());
grant select on public.dms_reminder_outbox to authenticated;

-- ---------------------------------------------------------------- functions

-- "I'm OK." Starts a new cycle unless the release already happened.
create or replace function public.dms_check_in()
returns public.dms_policies
language plpgsql security definer set search_path = public
as $$
declare
  row public.dms_policies;
begin
  if auth.uid() is null then
    raise exception 'not signed in';
  end if;
  update public.dms_policies
     set last_check_in = now(), triggered_at = null, updated_at = now()
   where owner_id = auth.uid() and released_at is null
  returning * into row;
  if row.owner_id is null then
    raise exception 'no active switch for this user';
  end if;
  return row;
end;
$$;
revoke all on function public.dms_check_in() from public, anon;
grant execute on function public.dms_check_in() to authenticated;

-- Runs the switch for every owner. Call from pg_cron with the service role.
-- Returns the number of owners whose records were released in this run.
create or replace function public.dms_evaluate(p_now timestamptz default now())
returns integer
language plpgsql security definer set search_path = public
as $$
declare
  p           record;
  due         timestamptz;
  release_at  timestamptz;
  cycle       text;
  lead        interval;
  best_lead   interval;
  grace_idx   bigint;
  final_at    timestamptz;
  released_n  integer := 0;
begin
  for p in
    select * from public.dms_policies
     where enabled and released_at is null and last_check_in is not null
     for update skip locked
  loop
    due := p.last_check_in + p.check_in_interval;
    release_at := due + p.grace_period;
    cycle := to_char(p.last_check_in at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');

    if p_now >= release_at then
      update public.dms_policies
         set triggered_at = coalesce(triggered_at, p_now), released_at = p_now, updated_at = p_now
       where owner_id = p.owner_id;
      update public.dms_escrow
         set released = true, released_at = p_now
       where owner_id = p.owner_id and not released;
      insert into public.dms_release_notices (escrow_id, recipient_email)
        select id, recipient_email from public.dms_escrow where owner_id = p.owner_id
        on conflict (escrow_id) do nothing;
      released_n := released_n + 1;
      continue;
    end if;

    if p_now < due then
      -- Latest lead-time reminder that has passed (smallest lead <= time left).
      best_lead := null;
      foreach lead in array p.reminder_leads loop
        if lead > interval '0' and lead < p.check_in_interval and p_now >= due - lead
           and (best_lead is null or lead < best_lead) then
          best_lead := lead;
        end if;
      end loop;
      if best_lead is not null then
        insert into public.dms_reminder_outbox (owner_id, reminder_key, kind, due_at, release_at)
        values (p.owner_id,
                cycle || '/before/' || (extract(epoch from best_lead) / 3600)::bigint || 'h',
                'before_due', due, release_at)
        on conflict (owner_id, reminder_key) do nothing;
      end if;
    else
      grace_idx := floor(extract(epoch from (p_now - due)) / extract(epoch from p.grace_reminder_every));
      insert into public.dms_reminder_outbox (owner_id, reminder_key, kind, due_at, release_at)
      values (p.owner_id, cycle || '/grace/' || grace_idx, 'during_grace', due, release_at)
      on conflict (owner_id, reminder_key) do nothing;
    end if;

    final_at := greatest(release_at - interval '24 hours', due);
    if p_now >= final_at then
      insert into public.dms_reminder_outbox (owner_id, reminder_key, kind, due_at, release_at)
      values (p.owner_id, cycle || '/final', 'final_warning', due, release_at)
      on conflict (owner_id, reminder_key) do nothing;
    end if;
  end loop;
  return released_n;
end;
$$;
revoke all on function public.dms_evaluate(timestamptz) from public, anon, authenticated;

-- Schedule (needs the pg_cron extension, enabled in the Supabase dashboard):
--   select cron.schedule('dms-evaluate', '*/15 * * * *', $$select public.dms_evaluate()$$);
