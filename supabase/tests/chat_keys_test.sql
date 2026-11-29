-- Runs after the core's 00_supabase_stub.sql, every core migration and this
-- repository's migrations. Chat keys: everyone writes and reads only their
-- own, other people's keys come out of the two functions, a one-time key
-- is handed out once, and nobody can use up someone else's.
create or replace function pg_temp.expect_error(stmt text, msg text, want text) returns void
language plpgsql as $$
begin
  execute stmt;
  raise exception 'expected failure: %', msg;
exception when others then
  if sqlerrm like 'expected failure:%' then raise; end if;
  if want is not null and sqlerrm <> want then
    raise exception '%: got "%", wanted "%"', msg, sqlerrm, want;
  end if;
end $$;
create or replace function pg_temp.as_user(u text) returns void language sql as $$
  select set_config('request.jwt.claim.sub', u, false);
$$;
-- Stand-ins with the right shapes: a 32-byte key, a Signal public key, a
-- signature and a post-quantum key, told apart by their first letters.
create or replace function pg_temp.k43(s text) returns text language sql as $$ select rpad(s, 43, 'A') $$;
create or replace function pg_temp.k44(s text) returns text language sql as $$ select rpad(s, 44, 'A') $$;
create or replace function pg_temp.sig(s text) returns text language sql as $$ select rpad(s, 86, 'A') $$;
create or replace function pg_temp.pq(s text) returns text language sql as $$ select rpad(s, 2092, 'A') $$;
create or replace function pg_temp.add_device(dev int, tag text) returns void language sql as $$
  insert into public.zt_chat_devices
    (device_id, registration_id, identity_key, identity_sig,
     signed_prekey_id, signed_prekey, signed_prekey_sig,
     kyber_prekey_id, kyber_prekey, kyber_prekey_sig)
  values (dev, 100 + dev, pg_temp.k44(tag || 'id'), pg_temp.sig(tag || 'cert'),
          1, pg_temp.k44(tag || 'spk'), pg_temp.sig(tag || 'spksig'),
          1, pg_temp.pq(tag || 'pq'), pg_temp.sig(tag || 'pqsig'));
$$;
grant execute on all functions in schema pg_temp to authenticated;

-- a = Alice, b = Bob, x = a stranger with no private chat.
insert into auth.users values
  ('00000000-0000-0000-0000-00000000c0a1', 'a@chat.test'),
  ('00000000-0000-0000-0000-00000000c0b1', 'b@chat.test'),
  ('00000000-0000-0000-0000-00000000c0c1', 'x@chat.test');

set role authenticated;

-- 1. Publishing your own keys -------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-00000000c0a1');
insert into public.zt_chat_accounts (dh, sign) values (pg_temp.k43('adh'), pg_temp.k43('asign'));
select pg_temp.add_device(7, 'a7');
insert into public.zt_chat_prekeys (device_id, kind, key_id, public_key)
  select 7, 'ec', n, pg_temp.k44('a7ec' || n) from generate_series(1, 3) n;
insert into public.zt_chat_prekeys (device_id, kind, key_id, public_key, signature)
  select 7, 'kyber', n, pg_temp.pq('a7pq' || n), pg_temp.sig('a7pqsig' || n)
    from generate_series(2, 3) n;
do $$ begin
  assert (select user_id from public.zt_chat_accounts) = '00000000-0000-0000-0000-00000000c0a1',
    'the account row is the signed-in account';
  assert (select count(*) from public.zt_chat_prekeys) = 5, 'five one-time keys';
end $$;

-- Keys must look like keys.
select pg_temp.expect_error(
  $$insert into public.zt_chat_prekeys (device_id, kind, key_id, public_key) values (7, 'ec', 50, 'short')$$,
  'a key of the wrong length', null);
select pg_temp.expect_error(
  $$insert into public.zt_chat_prekeys (device_id, kind, key_id, public_key) values (7, 'kyber', 50, pg_temp.pq('nosig'))$$,
  'a post-quantum key without a signature', null);
select pg_temp.expect_error(
  $$insert into public.zt_chat_prekeys (device_id, kind, key_id, public_key, signature) values (7, 'ec', 50, pg_temp.k44('e'), pg_temp.sig('s'))$$,
  'a plain key with a signature', null);
select pg_temp.expect_error(
  $$insert into public.zt_chat_prekeys (device_id, kind, key_id, public_key) values (9, 'ec', 1, pg_temp.k44('e'))$$,
  'a key for a phone that does not exist', null);
select pg_temp.expect_error(
  $$select pg_temp.add_device(200, 'big')$$, 'a device number above 127', null);

-- What says which phone it is can't be changed; its keys can.
select pg_temp.expect_error(
  $$update public.zt_chat_devices set identity_key = pg_temp.k44('other')$$,
  'changing a phone''s identity key', 'zt_chat_fixed_field');
select pg_temp.expect_error(
  $$update public.zt_chat_devices set registration_id = 5$$,
  'changing a phone''s registration', 'zt_chat_fixed_field');
select pg_temp.expect_error(
  $$update public.zt_chat_devices set identity_sig = pg_temp.sig('other')$$,
  'changing the account''s signature', 'zt_chat_fixed_field');
-- (Set back in time with the guard off: it keeps the times the server's.)
reset role;
alter table public.zt_chat_devices disable trigger zt_chat_devices_guard;
update public.zt_chat_devices
   set keys_at = now() - interval '20 days', seen_at = now() - interval '20 days';
alter table public.zt_chat_devices enable trigger zt_chat_devices_guard;
set role authenticated;
update public.zt_chat_devices set seen_at = '2001-01-01', created_at = '2001-01-01' where device_id = 7;
do $$ begin
  assert (select seen_at from public.zt_chat_devices) > now() - interval '1 minute',
    'checking in sets the time on the server';
  assert (select created_at from public.zt_chat_devices) > now() - interval '1 minute',
    'created_at is the server''s';
  assert (select keys_at from public.zt_chat_devices) < now() - interval '19 days',
    'keys_at stays while the keys do';
end $$;
update public.zt_chat_devices
   set signed_prekey_id = 2, signed_prekey = pg_temp.k44('a7spk2'),
       signed_prekey_sig = pg_temp.sig('a7spksig2')
 where device_id = 7;
do $$ begin
  assert (select keys_at from public.zt_chat_devices) > now() - interval '1 minute',
    'new keys set keys_at';
end $$;

-- The account's identity and a one-time key can't be edited.
select pg_temp.expect_error(
  $$update public.zt_chat_accounts set sign = pg_temp.k43('evil')$$,
  'editing the account identity', null);
select pg_temp.expect_error(
  $$update public.zt_chat_prekeys set public_key = pg_temp.k44('evil')$$,
  'editing a one-time key', null);

-- 2. Nobody reads or writes someone else's rows --------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-00000000c0b1');
do $$ begin
  assert (select count(*) from public.zt_chat_accounts) = 0, 'Bob sees no account rows';
  assert (select count(*) from public.zt_chat_devices) = 0, 'Bob sees no device rows';
  assert (select count(*) from public.zt_chat_prekeys) = 0, 'Bob sees no one-time keys';
end $$;
select pg_temp.expect_error(
  $$insert into public.zt_chat_accounts (user_id, dh, sign) values ('00000000-0000-0000-0000-00000000c0c1', pg_temp.k43('d'), pg_temp.k43('s'))$$,
  'an account row for someone else', null);
-- A phone needs its account row first.
select pg_temp.expect_error(
  $$select pg_temp.add_device(1, 'b1')$$, 'a device before the account', null);
insert into public.zt_chat_accounts (dh, sign) values (pg_temp.k43('bdh'), pg_temp.k43('bsign'));
select pg_temp.expect_error(
  $$insert into public.zt_chat_devices (user_id, device_id, registration_id, identity_key, identity_sig, signed_prekey_id, signed_prekey, signed_prekey_sig, kyber_prekey_id, kyber_prekey, kyber_prekey_sig)
    values ('00000000-0000-0000-0000-00000000c0a1', 8, 1, pg_temp.k44('e'), pg_temp.sig('e'), 1, pg_temp.k44('e'), pg_temp.sig('e'), 1, pg_temp.pq('e'), pg_temp.sig('e'))$$,
  'a device on Alice''s account', null);
select pg_temp.expect_error(
  $$insert into public.zt_chat_prekeys (user_id, device_id, kind, key_id, public_key) values ('00000000-0000-0000-0000-00000000c0a1', 7, 'ec', 60, pg_temp.k44('e'))$$,
  'a one-time key on Alice''s phone', null);
update public.zt_chat_devices set signed_prekey = pg_temp.k44('evil');
delete from public.zt_chat_prekeys;
delete from public.zt_chat_devices;
delete from public.zt_chat_accounts where user_id <> '00000000-0000-0000-0000-00000000c0b1';
select pg_temp.expect_error(
  $$select count(*) from public.zt_chat_fetches$$, 'reading who asked for keys', null);
reset role;
do $$ begin
  assert (select count(*) from public.zt_chat_accounts) = 2, 'both accounts are still there';
  assert (select signed_prekey from public.zt_chat_devices) = pg_temp.k44('a7spk2'),
    'Alice''s phone was not touched';
  assert (select count(*) from public.zt_chat_prekeys) = 5, 'Alice''s one-time keys were not touched';
end $$;
set role anon;
select pg_temp.expect_error($$select count(*) from public.zt_chat_accounts$$, 'signed out: accounts', null);
select pg_temp.expect_error($$select count(*) from public.zt_chat_devices$$, 'signed out: devices', null);
select pg_temp.expect_error($$select count(*) from public.zt_chat_prekeys$$, 'signed out: one-time keys', null);
select pg_temp.expect_error(
  $$select public.zt_chat_fetch_keys('00000000-0000-0000-0000-00000000c0a1')$$, 'signed out: fetching keys', null);
select pg_temp.expect_error(
  $$select public.zt_chat_identity('00000000-0000-0000-0000-00000000c0a1')$$, 'signed out: identity', null);
set role authenticated;

-- 3. Fetching someone's keys --------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-00000000c0b1');
do $$
declare
  v jsonb;
  d jsonb;
begin
  assert public.zt_chat_fetch_keys('00000000-0000-0000-0000-00000000c0c1') is null,
    'no private chat: null';
  assert public.zt_chat_identity('00000000-0000-0000-0000-00000000c0c1') is null,
    'no private chat: null identity';

  v := public.zt_chat_identity('00000000-0000-0000-0000-00000000c0a1');
  assert v -> 'identity' ->> 'sign' = pg_temp.k43('asign'), 'identity: the account''s signing key';
  assert v -> 'identity' ->> 'dh' = pg_temp.k43('adh'), 'identity: the account''s other key';
  assert jsonb_array_length(v -> 'devices') = 1, 'identity: one phone';
  assert v -> 'devices' -> 0 ->> 'identity_sig' = pg_temp.sig('a7cert'), 'identity: the signature';
  assert v -> 'devices' -> 0 -> 'signed_prekey' is null, 'identity gives no message keys';

  -- First fetch: the lowest one-time key of each kind.
  v := public.zt_chat_fetch_keys('00000000-0000-0000-0000-00000000c0a1');
  d := v -> 'devices' -> 0;
  assert v ->> 'user_id' = '00000000-0000-0000-0000-00000000c0a1', 'fetch: whose keys';
  assert v -> 'identity' ->> 'sign' = pg_temp.k43('asign'), 'fetch: the account identity';
  assert (d ->> 'device_id')::int = 7 and (d ->> 'registration_id')::int = 107, 'fetch: the phone';
  assert d ->> 'identity_key' = pg_temp.k44('a7id'), 'fetch: the phone''s identity key';
  assert (d -> 'signed_prekey' ->> 'id')::int = 2
    and d -> 'signed_prekey' ->> 'key' = pg_temp.k44('a7spk2'), 'fetch: the signed key';
  assert (d -> 'prekey' ->> 'id')::int = 1 and d -> 'prekey' ->> 'key' = pg_temp.k44('a7ec1'),
    'fetch: one-time key 1';
  assert (d -> 'kyber_prekey' ->> 'id')::int = 2
    and (d -> 'kyber_prekey' ->> 'last_resort')::boolean = false
    and d -> 'kyber_prekey' ->> 'sig' = pg_temp.sig('a7pqsig2'), 'fetch: post-quantum key 2';

  -- Never the same key twice.
  d := public.zt_chat_fetch_keys('00000000-0000-0000-0000-00000000c0a1') -> 'devices' -> 0;
  assert (d -> 'prekey' ->> 'id')::int = 2, 'second fetch: one-time key 2';
  assert (d -> 'kyber_prekey' ->> 'id')::int = 3, 'second fetch: post-quantum key 3';

  -- The post-quantum ones are used up: the lasting one takes over.
  d := public.zt_chat_fetch_keys('00000000-0000-0000-0000-00000000c0a1') -> 'devices' -> 0;
  assert (d -> 'prekey' ->> 'id')::int = 3, 'third fetch: one-time key 3';
  assert (d -> 'kyber_prekey' ->> 'last_resort')::boolean
    and d -> 'kyber_prekey' ->> 'key' = pg_temp.pq('a7pq'), 'third fetch: the lasting post-quantum key';

  -- All used up: still an answer, without a one-time key.
  d := public.zt_chat_fetch_keys('00000000-0000-0000-0000-00000000c0a1') -> 'devices' -> 0;
  assert d -> 'prekey' = 'null'::jsonb, 'fourth fetch: no one-time key left';
  assert (d -> 'signed_prekey' ->> 'id')::int = 2, 'fourth fetch: the signed key is still given';
end $$;
reset role;
do $$ begin
  assert (select count(*) from public.zt_chat_prekeys) = 0, 'handed-out keys are deleted';
  assert (select count(*) from public.zt_chat_fetches) = 4, 'each fetch of an account with chat is counted';
end $$;
set role authenticated;

-- 4. Nobody uses up someone else's keys ----------------------------------------
do $$ begin
  for i in 5..10 loop
    perform public.zt_chat_fetch_keys('00000000-0000-0000-0000-00000000c0a1');
  end loop;
end $$;
select pg_temp.expect_error(
  $$select public.zt_chat_fetch_keys('00000000-0000-0000-0000-00000000c0a1')$$,
  'an eleventh fetch of the same account in a day', 'zt_chat_too_many_fetches');
-- A caller's requests go one at a time (the count would be wrong
-- otherwise): a request holds a lock of its own until it is saved.
select pg_temp.as_user('00000000-0000-0000-0000-00000000c0c1');
begin;
do $$ begin
  assert (select count(*) from pg_locks
           where locktype = 'advisory' and pid = pg_backend_pid()) = 0, 'no lock before';
  perform public.zt_chat_fetch_keys('00000000-0000-0000-0000-00000000c0b1');
  assert (select count(*) from pg_locks
           where locktype = 'advisory' and pid = pg_backend_pid() and granted) = 1,
    'a fetch holds its caller''s lock until the transaction ends';
end $$;
commit;
do $$ begin
  assert (select count(*) from pg_locks
           where locktype = 'advisory' and pid = pg_backend_pid()) = 0, 'and lets go of it then';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-00000000c0b1');
-- Asking for the identity is not limited, and another account still can fetch.
select public.zt_chat_identity('00000000-0000-0000-0000-00000000c0a1');
select pg_temp.as_user('00000000-0000-0000-0000-00000000c0c1');
select public.zt_chat_fetch_keys('00000000-0000-0000-0000-00000000c0a1');
-- A day later the count starts again, and the old rows are gone.
reset role;
update public.zt_chat_fetches set at = now() - interval '25 hours';
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000c0b1');
select public.zt_chat_fetch_keys('00000000-0000-0000-0000-00000000c0a1');
reset role;
do $$ begin
  assert (select count(*) from public.zt_chat_fetches) = 1, 'fetches older than a day are deleted';
end $$;
-- 200 a day in all.
insert into public.zt_chat_fetches (caller, target)
  select '00000000-0000-0000-0000-00000000c0b1', gen_random_uuid() from generate_series(1, 199);
set role authenticated;
select pg_temp.expect_error(
  $$select public.zt_chat_fetch_keys('00000000-0000-0000-0000-00000000c0b1')$$,
  'more than 200 fetches in a day', 'zt_chat_too_many_fetches');

-- 5. Limits on what an account keeps -------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-00000000c0a1');
insert into public.zt_chat_prekeys (device_id, kind, key_id, public_key)
  select 7, 'ec', n, pg_temp.k44('a7ec' || n) from generate_series(101, 200) n;
select pg_temp.expect_error(
  $$insert into public.zt_chat_prekeys (device_id, kind, key_id, public_key) values (7, 'ec', 201, pg_temp.k44('e'))$$,
  'a 101st one-time key', 'zt_chat_too_many_keys');
-- The other kind has its own count.
insert into public.zt_chat_prekeys (device_id, kind, key_id, public_key, signature)
  values (7, 'kyber', 10, pg_temp.pq('p'), pg_temp.sig('s'));

select pg_temp.add_device(1, 'a1');
select pg_temp.add_device(2, 'a2');
select pg_temp.add_device(3, 'a3');
select pg_temp.add_device(4, 'a4');
select pg_temp.expect_error(
  $$select pg_temp.add_device(5, 'a5')$$, 'a sixth phone', 'zt_chat_too_many_devices');
select pg_temp.expect_error(
  $$select pg_temp.add_device(1, 'again')$$, 'a device number that is taken', null);
-- A phone silent for 45 days is no longer handed out; after 90 it makes room.
reset role;
alter table public.zt_chat_devices disable trigger zt_chat_devices_guard;
update public.zt_chat_devices set seen_at = now() - interval '50 days' where device_id = 1;
update public.zt_chat_devices set seen_at = now() - interval '100 days' where device_id = 2;
alter table public.zt_chat_devices enable trigger zt_chat_devices_guard;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000c0c1');
do $$
declare
  v jsonb := public.zt_chat_fetch_keys('00000000-0000-0000-0000-00000000c0a1');
begin
  assert (select array_agg((d ->> 'device_id')::int order by (d ->> 'device_id')::int)
            from jsonb_array_elements(v -> 'devices') d) = array[3, 4, 7],
    'phones silent for 45 days are left out';
  assert jsonb_array_length(public.zt_chat_identity('00000000-0000-0000-0000-00000000c0a1') -> 'devices') = 3,
    'and out of the identity answer';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-00000000c0a1');
select pg_temp.add_device(5, 'a5');
do $$ begin
  assert (select array_agg(device_id::int order by device_id) from public.zt_chat_devices)
    = array[1, 3, 4, 5, 7], 'the phone silent for 90 days made room';
end $$;

-- 6. Turning private chat off, and deleting the account -------------------------
delete from public.zt_chat_devices where device_id = 7;
do $$ begin
  assert (select count(*) from public.zt_chat_prekeys) = 0, 'a phone''s one-time keys go with it';
end $$;
delete from public.zt_chat_accounts;
do $$ begin
  assert (select count(*) from public.zt_chat_devices) = 0, 'the phones go with the account''s chat';
end $$;
reset role;
delete from auth.users where id = '00000000-0000-0000-0000-00000000c0b1';
do $$ begin
  assert (select count(*) from public.zt_chat_accounts) = 0, 'chat keys go with the account';
  assert (select count(*) from public.zt_chat_fetches
           where caller = '00000000-0000-0000-0000-00000000c0b1') = 0,
    'and so does what it asked for';
end $$;

-- 7. Every table is guarded -----------------------------------------------------
do $$
declare
  t text;
begin
  foreach t in array array['zt_chat_accounts', 'zt_chat_devices', 'zt_chat_prekeys', 'zt_chat_fetches'] loop
    assert (select relrowsecurity from pg_class where oid = to_regclass('public.' || t)),
      t || ' has row level security';
    assert not has_table_privilege('anon', 'public.' || t, 'select'), t || ' is closed to signed-out callers';
  end loop;
  assert not has_table_privilege('authenticated', 'public.zt_chat_fetches', 'select'),
    'the fetch log is closed to everyone';
  assert not has_function_privilege('anon', 'public.zt_chat_fetch_keys(uuid)', 'execute'),
    'signed-out callers can''t fetch keys';
  assert has_function_privilege('authenticated', 'public.zt_chat_fetch_keys(uuid)', 'execute')
    and has_function_privilege('authenticated', 'public.zt_chat_identity(uuid)', 'execute'),
    'signed-in callers can';
end $$;
