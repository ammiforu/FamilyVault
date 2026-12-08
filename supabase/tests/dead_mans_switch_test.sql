-- Plain-Postgres test for the dead man's switch migration.
-- Run against a scratch database (stubs Supabase's auth schema):
--   psql -v ON_ERROR_STOP=1 -f supabase/tests/auth_stub.sql \
--        -f supabase/migrations/20261208010000_dead_mans_switch.sql \
--        -f supabase/tests/dead_mans_switch_test.sql
\set QUIET on
\pset tuples_only on
set client_min_messages = warning;

insert into auth.users (id, email) values
  ('dddddddd-0000-0000-0000-00000000000a', 'dms-owner@example.com'),
  ('dddddddd-0000-0000-0000-00000000000b', 'dms-asha@example.com'),
  ('dddddddd-0000-0000-0000-00000000000c', 'dms-stranger@example.com');

create or replace function pg_temp.act_as(uid uuid, email text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', uid, 'email', email)::text, false);
$$;
create or replace function pg_temp.check(ok boolean, what text) returns void language plpgsql as $$
begin
  if not ok then raise exception 'FAIL: %', what; end if;
  raise notice 'ok - %', what;
end $$;
set client_min_messages = notice;

-- Owner sets up the switch and escrows a package for Asha.
select pg_temp.act_as('dddddddd-0000-0000-0000-00000000000a', 'dms-owner@example.com');
set role authenticated;
insert into public.dms_policies (owner_id, enabled) values ('dddddddd-0000-0000-0000-00000000000a', true);
select public.dms_check_in();
insert into public.dms_escrow (owner_id, contact_id, recipient_email, ciphertext, wrapped_key)
values ('dddddddd-0000-0000-0000-00000000000a', 'c1', 'DMS-Asha@Example.com', 'AQID', 'BAUG');

-- Owner can't fake a release or skip check-in rules.
do $$ begin
  update public.dms_policies set released_at = now();
  raise exception 'FAIL: owner set released_at';
exception when insufficient_privilege then raise notice 'ok - owner cannot set released_at'; end $$;
do $$ begin
  update public.dms_escrow set released = true;
  raise exception 'FAIL: owner released escrow';
exception when insufficient_privilege then raise notice 'ok - owner cannot release escrow'; end $$;
do $$ begin
  update public.dms_policies set check_in_interval = interval '1 hour';
  raise exception 'FAIL: interval too short accepted';
exception when check_violation then raise notice 'ok - interval below 1 day rejected'; end $$;

-- Recipient sees nothing before release.
select pg_temp.act_as('dddddddd-0000-0000-0000-00000000000b', 'dms-asha@example.com');
select pg_temp.check((select count(*) from public.dms_escrow) = 0, 'recipient sees nothing before release');
reset role;

-- Pin the check-in to a known time and walk the clock forward.
update public.dms_policies set last_check_in = '2026-01-01 09:00Z';

select pg_temp.check(public.dms_evaluate('2026-01-20 09:00Z') = 0, 'day 19: nothing released');
select pg_temp.check((select count(*) from public.dms_reminder_outbox) = 0, 'day 19: no reminders');

select public.dms_evaluate('2026-01-28 10:00Z');  -- 3-day lead passed
select public.dms_evaluate('2026-01-28 10:15Z');  -- repeat run: no duplicate
select pg_temp.check((select count(*) from public.dms_reminder_outbox) = 1, '3 days before: one reminder, not duplicated');
select pg_temp.check((select reminder_key from public.dms_reminder_outbox) like '%/before/72h', 'reminder key is the 72h lead');

select public.dms_evaluate('2026-01-30 10:00Z');  -- 1-day lead
select public.dms_evaluate('2026-02-01 12:00Z');  -- grace day 1 (index 1)
select pg_temp.check((select count(*) from public.dms_reminder_outbox where kind = 'during_grace') = 1, 'grace reminder queued');
select pg_temp.check((select reminder_key from public.dms_reminder_outbox where kind = 'during_grace') like '%/grace/1', 'grace index counts days since due');

select public.dms_evaluate('2026-02-06 10:00Z');  -- final warning window
select pg_temp.check(exists(select 1 from public.dms_reminder_outbox where kind = 'final_warning'), 'final warning 24h before release');
select pg_temp.check((select released_at from public.dms_policies) is null, 'still not released in grace');

select pg_temp.check(public.dms_evaluate('2026-02-07 09:00Z') = 1, 'released when grace ends');
select pg_temp.check((select released from public.dms_escrow), 'escrow marked released');
select pg_temp.check((select count(*) from public.dms_release_notices) = 1, 'recipient notice queued');
select pg_temp.check(public.dms_evaluate('2026-02-08 09:00Z') = 0, 'release happens once');

-- After release: Asha (email match, case-insensitive) can read; a stranger can't.
set role authenticated;
select pg_temp.act_as('dddddddd-0000-0000-0000-00000000000b', 'dms-asha@example.com');
select pg_temp.check((select count(*) from public.dms_escrow) = 1, 'recipient can read after release');
select pg_temp.act_as('dddddddd-0000-0000-0000-00000000000c', 'dms-stranger@example.com');
select pg_temp.check((select count(*) from public.dms_escrow) = 0, 'stranger sees nothing');

-- Owner can't check in to undo a release, or delete released packages.
select pg_temp.act_as('dddddddd-0000-0000-0000-00000000000a', 'dms-owner@example.com');
do $$ begin
  perform public.dms_check_in();
  raise exception 'FAIL: check-in after release';
exception when raise_exception then
  if sqlerrm like 'FAIL%' then raise; end if;
  raise notice 'ok - no check-in after release';
end $$;
delete from public.dms_escrow;
reset role;
select pg_temp.check((select count(*) from public.dms_escrow) = 1, 'released package not deletable by owner');

-- A check-in during grace resets the cycle.
insert into auth.users (id, email) values ('dddddddd-0000-0000-0000-00000000000d', 'dms-o2@example.com');
insert into public.dms_policies (owner_id, enabled, last_check_in) values ('dddddddd-0000-0000-0000-00000000000d', true, now() - interval '33 days');
set role authenticated;
select pg_temp.act_as('dddddddd-0000-0000-0000-00000000000d', 'dms-o2@example.com');
select public.dms_check_in();
reset role;
select pg_temp.check(public.dms_evaluate() = 0, 'check-in during grace prevents release');
select pg_temp.check((select last_check_in > now() - interval '1 minute' from public.dms_policies where owner_id = 'dddddddd-0000-0000-0000-00000000000d'), 'check-in moved the timer');

\o
\echo ALL DEAD MANS SWITCH SQL TESTS PASSED
