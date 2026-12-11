-- Emergency access on request: a trusted person can ask for their package now.
-- The owner has the policy's emergency_wait to deny; if they do not answer,
-- dms_emergency_evaluate() releases that person's package when the wait ends.
-- Nothing about the encryption changes: the package was sealed ahead of time
-- for the recipient, and "released" is the only thing that lets them fetch it.
--
-- Schedule (pg_cron), next to dms_evaluate:
--   select cron.schedule('dms-emergency', '*/15 * * * *', $$select public.dms_emergency_evaluate()$$);

alter table public.dms_policies
  add column if not exists emergency_wait interval;
alter table public.dms_policies drop constraint if exists dms_emergency_wait_range;
alter table public.dms_policies add constraint dms_emergency_wait_range
  check (emergency_wait is null or (emergency_wait >= interval '1 day' and emergency_wait <= interval '30 days'));

-- Owners may set it (column grants, like the other policy settings).
grant insert (emergency_wait) on public.dms_policies to authenticated;
grant update (emergency_wait) on public.dms_policies to authenticated;

-- The owner's reminder queue also carries "someone asked for access".
alter table public.dms_reminder_outbox drop constraint if exists dms_reminder_outbox_kind_check;
alter table public.dms_reminder_outbox add constraint dms_reminder_outbox_kind_check
  check (kind in ('before_due', 'during_grace', 'final_warning', 'emergency_request'));

create table if not exists public.dms_emergency_requests (
  id            uuid primary key default gen_random_uuid(),
  escrow_id     uuid        not null references public.dms_escrow (id) on delete cascade,
  owner_id      uuid        not null references auth.users (id) on delete cascade,
  requester_id  uuid        not null references auth.users (id) on delete cascade,
  requested_at  timestamptz not null default now(),
  wait          interval    not null,
  status        text        not null default 'pending' check (status in ('pending', 'approved', 'denied', 'granted')),
  decided_at    timestamptz
);
create index if not exists dms_emergency_by_owner on public.dms_emergency_requests (owner_id);
create index if not exists dms_emergency_by_requester on public.dms_emergency_requests (requester_id);

-- No direct table access: everything goes through the functions below.
alter table public.dms_emergency_requests enable row level security;
revoke all on public.dms_emergency_requests from anon, authenticated;

-- Owners that named me, allow requests, and have not released yet.
create or replace function public.dms_emergency_offers()
returns table (escrow_id uuid, owner_name text, owner_email text, wait_hours integer)
language sql security definer set search_path = public stable
as $$
  select e.id,
         coalesce(nullif(o.display_name, ''), o.email),
         o.email,
         (extract(epoch from p.emergency_wait) / 3600)::integer
    from public.dms_escrow e
    join public.dms_policies p on p.owner_id = e.owner_id
    join public.profiles o on o.id = e.owner_id
   where not e.released
     and p.emergency_wait is not null
     and (e.recipient_user_id = auth.uid()
          or lower(e.recipient_email) = lower(coalesce(auth.jwt() ->> 'email', '')));
$$;

create or replace function public.dms_emergency_request(p_escrow uuid)
returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  e   record;
  w   interval;
  rid uuid;
begin
  select * into e from public.dms_escrow
   where id = p_escrow and not released
     and (recipient_user_id = auth.uid()
          or lower(recipient_email) = lower(coalesce(auth.jwt() ->> 'email', '')));
  if not found then raise exception 'not allowed'; end if;
  select emergency_wait into w from public.dms_policies where owner_id = e.owner_id;
  if w is null then raise exception 'requests are off'; end if;
  if exists (select 1 from public.dms_emergency_requests
              where escrow_id = p_escrow and requester_id = auth.uid() and status = 'pending') then
    raise exception 'already requested';
  end if;
  if exists (select 1 from public.dms_emergency_requests
              where escrow_id = p_escrow and requester_id = auth.uid() and status = 'denied'
                and decided_at > now() - interval '30 days') then
    raise exception 'denied recently';
  end if;
  insert into public.dms_emergency_requests (escrow_id, owner_id, requester_id, wait)
  values (p_escrow, e.owner_id, auth.uid(), w) returning id into rid;
  insert into public.dms_reminder_outbox (owner_id, reminder_key, kind, due_at, release_at)
  values (e.owner_id, 'emergency/' || rid, 'emergency_request', now(), now() + w)
  on conflict (owner_id, reminder_key) do nothing;
  return rid;
end;
$$;

create or replace function public.dms_emergency_mine()
returns table (id uuid, escrow_id uuid, contact_id text, contact_name text, requested_at timestamptz, wait_hours integer, status text, decided_at timestamptz)
language sql security definer set search_path = public stable
as $$
  select r.id, r.escrow_id, e.contact_id, '', r.requested_at, (extract(epoch from r.wait) / 3600)::integer, r.status, r.decided_at
    from public.dms_emergency_requests r join public.dms_escrow e on e.id = r.escrow_id
   where r.requester_id = auth.uid()
   order by r.requested_at desc;
$$;

create or replace function public.dms_emergency_incoming()
returns table (id uuid, escrow_id uuid, contact_id text, contact_name text, requested_at timestamptz, wait_hours integer, status text, decided_at timestamptz)
language sql security definer set search_path = public stable
as $$
  select r.id, r.escrow_id, e.contact_id, coalesce(nullif(q.display_name, ''), q.email), r.requested_at,
         (extract(epoch from r.wait) / 3600)::integer, r.status, r.decided_at
    from public.dms_emergency_requests r
    join public.dms_escrow e on e.id = r.escrow_id
    join public.profiles q on q.id = r.requester_id
   where r.owner_id = auth.uid()
   order by r.requested_at desc;
$$;

-- Owner answers. Approving releases that one person's package at once.
create or replace function public.dms_emergency_respond(p_request uuid, p_approve boolean)
returns void
language plpgsql security definer set search_path = public
as $$
declare r record;
begin
  select * into r from public.dms_emergency_requests
   where id = p_request and owner_id = auth.uid() and status = 'pending'
     and requested_at + wait > now()
   for update;
  if not found then raise exception 'request is not open'; end if;
  update public.dms_emergency_requests
     set status = case when p_approve then 'approved' else 'denied' end, decided_at = now()
   where id = p_request;
  if p_approve then
    update public.dms_escrow set released = true, released_at = now() where id = r.escrow_id and not released;
    insert into public.dms_release_notices (escrow_id, recipient_email)
      select id, recipient_email from public.dms_escrow where id = r.escrow_id
      on conflict (escrow_id) do nothing;
  end if;
end;
$$;

-- Runs on a schedule: a request nobody answered is granted when its wait ends.
create or replace function public.dms_emergency_evaluate(p_now timestamptz default now())
returns integer
language plpgsql security definer set search_path = public
as $$
declare r record; n integer := 0;
begin
  for r in
    select * from public.dms_emergency_requests
     where status = 'pending' and requested_at + wait <= p_now
     for update skip locked
  loop
    update public.dms_emergency_requests set status = 'granted', decided_at = p_now where id = r.id;
    update public.dms_escrow set released = true, released_at = p_now where id = r.escrow_id and not released;
    insert into public.dms_release_notices (escrow_id, recipient_email)
      select id, recipient_email from public.dms_escrow where id = r.escrow_id
      on conflict (escrow_id) do nothing;
    n := n + 1;
  end loop;
  return n;
end;
$$;

revoke all on function public.dms_emergency_offers(), public.dms_emergency_request(uuid),
  public.dms_emergency_mine(), public.dms_emergency_incoming(), public.dms_emergency_respond(uuid, boolean),
  public.dms_emergency_evaluate(timestamptz) from public, anon;
grant execute on function public.dms_emergency_offers(), public.dms_emergency_request(uuid),
  public.dms_emergency_mine(), public.dms_emergency_incoming(), public.dms_emergency_respond(uuid, boolean)
  to authenticated;
revoke execute on function public.dms_emergency_evaluate(timestamptz) from authenticated;
