-- FamilyVault: accounts, families, invites and end-to-end encrypted sharing.
--
-- The server never sees record contents or private keys. It stores:
--   * each user's X25519 public key, plus their private key encrypted with a
--     passphrase-derived key (Argon2id) so they can restore on a new device;
--   * shared records as AES-256-GCM ciphertext (type and title are inside it);
--   * one wrapped content key per (record, recipient).
-- Row level security limits every row to the people it is meant for.

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------- profiles
create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  email text not null,
  display_name text not null default '',
  public_key text not null,            -- base64 X25519 public key (32 bytes)
  key_backup text not null,            -- base64 encrypted private key blob
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ---------------------------------------------------------------- families
create table public.families (
  id uuid primary key default gen_random_uuid(),
  name text not null default 'My family',
  owner_id uuid not null references auth.users (id) on delete cascade,
  created_at timestamptz not null default now()
);

create table public.family_members (
  family_id uuid not null references public.families (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  role text not null default 'member' check (role in ('owner', 'member')),
  joined_at timestamptz not null default now(),
  primary key (family_id, user_id)
);

create table public.family_invites (
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families (id) on delete cascade,
  email text not null,
  invited_by uuid not null references auth.users (id) on delete cascade,
  status text not null default 'pending' check (status in ('pending', 'accepted', 'revoked')),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '14 days'
);
create unique index family_invites_one_pending
  on public.family_invites (family_id, lower(email)) where status = 'pending';

-- ---------------------------------------------------------------- records
create table public.shared_records (
  id uuid primary key,
  owner_id uuid not null references auth.users (id) on delete cascade,
  family_id uuid not null references public.families (id) on delete cascade,
  ciphertext text not null,            -- base64 nonce || ciphertext || mac
  updated_at timestamptz not null default now()
);

create table public.record_keys (
  record_id uuid not null references public.shared_records (id) on delete cascade,
  recipient_id uuid not null references auth.users (id) on delete cascade,
  wrapped_key text not null,           -- base64 sealed content key
  primary key (record_id, recipient_id)
);

-- ---------------------------------------------------------------- helpers
-- security definer so policies can ask about membership without recursing
-- into family_members' own policies.
create or replace function public.is_family_member(fid uuid, uid uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from family_members where family_id = fid and user_id = uid);
$$;

create or replace function public.is_family_owner(fid uuid, uid uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from families where id = fid and owner_id = uid);
$$;

create or replace function public.shares_a_family(a uuid, b uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from family_members m1
    join family_members m2 on m1.family_id = m2.family_id
    where m1.user_id = a and m2.user_id = b);
$$;

create or replace function public.is_record_owner(rid uuid, uid uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from shared_records where id = rid and owner_id = uid);
$$;

create or replace function public.has_record_key(rid uuid, uid uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from record_keys where record_id = rid and recipient_id = uid);
$$;

-- Owner row is added automatically when a family is created.
create or replace function public.add_family_owner()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into family_members (family_id, user_id, role) values (new.id, new.owner_id, 'owner');
  return new;
end $$;
create trigger families_add_owner after insert on public.families
  for each row execute function public.add_family_owner();

-- Someone who leaves or is removed loses every key for that family's records.
create or replace function public.drop_keys_on_leave()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  delete from record_keys k using shared_records r
   where k.record_id = r.id and r.family_id = old.family_id and k.recipient_id = old.user_id
     and r.owner_id <> old.user_id;
  return old;
end $$;
create trigger family_members_drop_keys after delete on public.family_members
  for each row execute function public.drop_keys_on_leave();

-- Accepting an invite: the signed-in user's verified email must match.
create or replace function public.accept_invite(invite_id uuid)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  inv family_invites;
  my_email text := lower(coalesce(auth.jwt() ->> 'email', ''));
begin
  select * into inv from family_invites where id = invite_id for update;
  if inv.id is null or inv.status <> 'pending' or inv.expires_at < now() then
    raise exception 'invite not found or no longer valid';
  end if;
  if lower(inv.email) <> my_email or my_email = '' then
    raise exception 'invite was sent to a different email';
  end if;
  if not exists (select 1 from profiles where id = auth.uid()) then
    raise exception 'set up your sharing key before joining';
  end if;
  insert into family_members (family_id, user_id, role)
    values (inv.family_id, auth.uid(), 'member') on conflict do nothing;
  update family_invites set status = 'accepted' where id = invite_id;
  return inv.family_id;
end $$;

-- Write a record and replace its wrapped keys in one transaction. Runs as the
-- caller (security invoker), so every row still passes the RLS policies below.
-- keys is a JSON object of {recipient_user_id: wrapped_key}.
create or replace function public.share_record(rid uuid, fid uuid, ct text, keys jsonb)
returns void language plpgsql security invoker set search_path = public as $$
begin
  insert into shared_records (id, owner_id, family_id, ciphertext, updated_at)
    values (rid, auth.uid(), fid, ct, now())
    on conflict (id) do update
      set ciphertext = excluded.ciphertext, family_id = excluded.family_id, updated_at = now();
  delete from record_keys where record_id = rid;
  insert into record_keys (record_id, recipient_id, wrapped_key)
    select rid, k.key::uuid, k.value from jsonb_each_text(keys) as k;
end $$;

-- ---------------------------------------------------------------- RLS
alter table public.profiles enable row level security;
alter table public.families enable row level security;
alter table public.family_members enable row level security;
alter table public.family_invites enable row level security;
alter table public.shared_records enable row level security;
alter table public.record_keys enable row level security;

-- profiles: see yourself and people you share a family with; edit only yourself.
create policy profiles_select on public.profiles for select
  using (id = auth.uid() or public.shares_a_family(auth.uid(), id));
create policy profiles_insert on public.profiles for insert
  with check (id = auth.uid());
create policy profiles_update on public.profiles for update
  using (id = auth.uid()) with check (id = auth.uid());

-- families: members can see; anyone signed in can create one they own.
create policy families_select on public.families for select
  using (public.is_family_member(id, auth.uid()) or owner_id = auth.uid());
create policy families_insert on public.families for insert
  with check (owner_id = auth.uid());
create policy families_update on public.families for update
  using (owner_id = auth.uid()) with check (owner_id = auth.uid());
create policy families_delete on public.families for delete
  using (owner_id = auth.uid());

-- members: members see each other; owner removes people; anyone may leave.
-- Joining only happens through accept_invite() or the owner trigger.
create policy members_select on public.family_members for select
  using (public.is_family_member(family_id, auth.uid()));
create policy members_delete on public.family_members for delete
  using (public.is_family_owner(family_id, auth.uid()) or user_id = auth.uid());

-- invites: the family owner manages them; the invitee can see their own.
create policy invites_select on public.family_invites for select
  using (public.is_family_owner(family_id, auth.uid())
         or lower(email) = lower(coalesce(auth.jwt() ->> 'email', '')));
create policy invites_insert on public.family_invites for insert
  with check (invited_by = auth.uid() and public.is_family_owner(family_id, auth.uid())
              and status = 'pending');
create policy invites_update on public.family_invites for update
  using (public.is_family_owner(family_id, auth.uid()))
  with check (public.is_family_owner(family_id, auth.uid()));

-- records: the owner (who must be in the family) writes; recipients read.
create policy records_select on public.shared_records for select
  using (owner_id = auth.uid() or public.has_record_key(id, auth.uid()));
create policy records_insert on public.shared_records for insert
  with check (owner_id = auth.uid() and public.is_family_member(family_id, auth.uid()));
create policy records_update on public.shared_records for update
  using (owner_id = auth.uid())
  with check (owner_id = auth.uid() and public.is_family_member(family_id, auth.uid()));
create policy records_delete on public.shared_records for delete
  using (owner_id = auth.uid());

-- record keys: the record owner wraps keys for people in that record's family;
-- each recipient sees only their own key.
create policy keys_select on public.record_keys for select
  using (recipient_id = auth.uid() or public.is_record_owner(record_id, auth.uid()));
create policy keys_insert on public.record_keys for insert
  with check (public.is_record_owner(record_id, auth.uid())
              and exists (select 1 from public.shared_records r
                          where r.id = record_id
                            and public.is_family_member(r.family_id, recipient_id)));
create policy keys_update on public.record_keys for update
  using (public.is_record_owner(record_id, auth.uid()))
  with check (public.is_record_owner(record_id, auth.uid()));
create policy keys_delete on public.record_keys for delete
  using (public.is_record_owner(record_id, auth.uid()));

grant usage on schema public to authenticated;
grant select, insert, update, delete on all tables in schema public to authenticated;
grant execute on function public.accept_invite(uuid) to authenticated;
grant execute on function public.share_record(uuid, uuid, text, jsonb) to authenticated;
