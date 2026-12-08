-- Run with: supabase/tests/run_rls_tests.sh (needs local Postgres).
\set ON_ERROR_STOP 1
insert into auth.users values
  ('00000000-0000-0000-0000-00000000000a', 'owner@x.com'),
  ('00000000-0000-0000-0000-00000000000b', 'spouse@x.com'),
  ('00000000-0000-0000-0000-00000000000c', 'outsider@x.com');

create or replace function pg_temp.as_user(uid text, email text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'email', email)::text, false);
end $$;

create or replace function pg_temp.expect_fail(q text) returns void language plpgsql as $$
begin
  begin
    execute q;
  exception when others then
    return;
  end;
  raise exception 'expected failure but it worked: %', q;
end $$;

create or replace function pg_temp.check(ok boolean, what text) returns void language plpgsql as $$
begin
  if not ok then raise exception 'FAILED: %', what; end if;
  raise notice 'ok: %', what;
end $$;

set role authenticated;

-- owner sets up a profile and a family
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'owner@x.com');
insert into profiles (id, email, public_key, key_backup) values (auth.uid(), 'owner@x.com', 'PUB_A', 'BK_A');
insert into families (id, name, owner_id) values ('10000000-0000-0000-0000-000000000001', 'Fam', auth.uid());
select pg_temp.check((select count(*) from family_members) = 1, 'owner auto-added to family');
insert into family_invites (family_id, email, invited_by)
  values ('10000000-0000-0000-0000-000000000001', 'spouse@x.com', auth.uid());

-- outsider cannot see the family, the invite, or create one for someone else
select pg_temp.as_user('00000000-0000-0000-0000-00000000000c', 'outsider@x.com');
insert into profiles (id, email, public_key, key_backup) values (auth.uid(), 'outsider@x.com', 'PUB_C', 'BK_C');
select pg_temp.check((select count(*) from families) = 0, 'outsider sees no family');
select pg_temp.check((select count(*) from family_invites) = 0, 'outsider sees no invites');
select pg_temp.check((select count(*) from profiles) = 1, 'outsider sees only own profile');
select pg_temp.expect_fail($q$insert into family_members values ('10000000-0000-0000-0000-000000000001', auth.uid(), 'member')$q$);
select pg_temp.expect_fail($q$select accept_invite((select id from family_invites limit 1))$q$);
select pg_temp.expect_fail($q$insert into profiles (id, email, public_key, key_backup)
  values ('00000000-0000-0000-0000-00000000000b', 'spouse@x.com', 'EVIL', 'EVIL')$q$);
reset role;
select pg_temp.check((select count(*) from profiles where id = '00000000-0000-0000-0000-00000000000b') = 0,
  'outsider could not plant a key for spouse');
set role authenticated;

-- spouse sees and accepts the invite
select pg_temp.as_user('00000000-0000-0000-0000-00000000000b', 'spouse@x.com');
select pg_temp.check((select count(*) from family_invites) = 1, 'spouse sees own invite');
select pg_temp.expect_fail($q$select accept_invite((select id from family_invites limit 1))$q$); -- no key yet
insert into profiles (id, email, public_key, key_backup) values (auth.uid(), 'spouse@x.com', 'PUB_B', 'BK_B');
select accept_invite((select id from family_invites limit 1));
select pg_temp.check((select count(*) from family_members) = 2, 'spouse is now a member');
select pg_temp.check((select count(*) from profiles) = 2, 'spouse sees owner profile');

-- owner shares one record with spouse, keeps one private
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'owner@x.com');
select share_record('20000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000001', 'CT1',
  '{"00000000-0000-0000-0000-00000000000a":"KA","00000000-0000-0000-0000-00000000000b":"KB"}');
select share_record('20000000-0000-0000-0000-000000000002', '10000000-0000-0000-0000-000000000001', 'CT2',
  '{"00000000-0000-0000-0000-00000000000a":"KA2"}');
select pg_temp.expect_fail($q$select share_record('20000000-0000-0000-0000-000000000003',
  '10000000-0000-0000-0000-000000000001', 'CT3', '{"00000000-0000-0000-0000-00000000000c":"KC"}')$q$);
select pg_temp.check((select count(*) from shared_records) = 2, 'owner sees both own records');

select pg_temp.as_user('00000000-0000-0000-0000-00000000000b', 'spouse@x.com');
select pg_temp.check((select count(*) from shared_records) = 1, 'spouse sees only the shared record');
select pg_temp.check((select string_agg(wrapped_key, ',') from record_keys) = 'KB', 'spouse sees only own key');
select pg_temp.expect_fail($q$select share_record('20000000-0000-0000-0000-000000000001',
  '10000000-0000-0000-0000-000000000001', 'HIJACK', '{}')$q$);
update shared_records set ciphertext = 'HIJACK';
delete from shared_records;
select pg_temp.expect_fail($q$insert into record_keys values ('20000000-0000-0000-0000-000000000002', auth.uid(), 'STEAL')$q$);

select pg_temp.as_user('00000000-0000-0000-0000-00000000000c', 'outsider@x.com');
select pg_temp.check((select count(*) from shared_records) = 0, 'outsider sees no records');
select pg_temp.check((select count(*) from record_keys) = 0, 'outsider sees no keys');

reset role;
select pg_temp.check((select count(*) from shared_records where ciphertext = 'HIJACK') = 0, 'spouse could not edit owner record');
select pg_temp.check((select count(*) from shared_records) = 2, 'spouse could not delete owner records');
select pg_temp.check((select count(*) from record_keys where wrapped_key = 'STEAL') = 0, 'spouse could not add themselves a key');
set role authenticated;

-- owner re-shares without spouse: spouse loses access
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'owner@x.com');
select share_record('20000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000001', 'CT1b',
  '{"00000000-0000-0000-0000-00000000000a":"KA"}');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000b', 'spouse@x.com');
select pg_temp.check((select count(*) from shared_records) = 0, 'spouse lost access after re-share');

-- owner shares again with spouse, then removes spouse from the family
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'owner@x.com');
select share_record('20000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000001', 'CT1c',
  '{"00000000-0000-0000-0000-00000000000a":"KA","00000000-0000-0000-0000-00000000000b":"KB"}');
delete from family_members where user_id = '00000000-0000-0000-0000-00000000000b';
select pg_temp.check((select count(*) from family_members) = 1, 'owner removed spouse');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000b', 'spouse@x.com');
select pg_temp.check((select count(*) from profiles) = 1, 'removed spouse no longer sees owner profile');
select pg_temp.check((select count(*) from shared_records) = 0, 'removed spouse lost access to shared records');
\echo ALL RLS TESTS PASSED
