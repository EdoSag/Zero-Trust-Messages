-- Waking a closed app: only the phone's own account sets its row, the
-- check answers yes or no for the holder of the secret only, and a push
-- address is noted (pg_net isn't in the test database, so no push goes).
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
create or replace function pg_temp.add_device(dev int, tag text) returns void language sql as $$
  insert into public.zt_chat_devices
    (device_id, registration_id, identity_key, identity_sig,
     signed_prekey_id, signed_prekey, signed_prekey_sig,
     kyber_prekey_id, kyber_prekey, kyber_prekey_sig)
  values (dev, 100 + dev, rpad(tag || 'id', 44, 'A'), rpad(tag || 'cert', 86, 'A'),
          1, rpad(tag || 'spk', 44, 'A'), rpad(tag || 'spksig', 86, 'A'),
          1, rpad(tag || 'pq', 2092, 'A'), rpad(tag || 'pqsig', 86, 'A'));
$$;
create or replace function pg_temp.check(t text) returns void language plpgsql as $$
begin
  if not coalesce((select ok from pg_temp.result), false) then
    raise exception 'failed: %', t;
  end if;
end $$;
create or replace function pg_temp.hash(s text) returns text language sql as $$
  select encode(sha256(convert_to(s, 'UTF8')), 'hex');
$$;
grant execute on all functions in schema pg_temp to anon, authenticated;

-- w = Wafa (phone 5), v = Vered (phone 6).
insert into auth.users values
  ('00000000-0000-0000-0000-0000000077a1', 'w@wake.test'),
  ('00000000-0000-0000-0000-0000000077b1', 'v@wake.test');
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000077a1');
insert into public.zt_chat_accounts (dh, sign) values (rpad('wdh', 43, 'A'), rpad('wsign', 43, 'A'));
select pg_temp.add_device(5, 'w5');
select pg_temp.as_user('00000000-0000-0000-0000-0000000077b1');
insert into public.zt_chat_accounts (dh, sign) values (rpad('vdh', 43, 'A'), rpad('vsign', 43, 'A'));
select pg_temp.add_device(6, 'v6');

-- 1. Only one's own phone ------------------------------------------------------
select pg_temp.expect_error(
  $$select public.zt_chat_set_wake(5, pg_temp.hash('wafa-secret-0123456789abcdef0123456789'), null)$$,
  'someone else''s phone', 'zt_chat_no_device');
select pg_temp.as_user('00000000-0000-0000-0000-0000000077a1');
select pg_temp.expect_error(
  $$select public.zt_chat_set_wake(5, 'not a hash', null)$$, 'a bad hash', null);
select pg_temp.expect_error(
  $$select public.zt_chat_set_wake(5, pg_temp.hash('x'), 'http://push.example/abc')$$,
  'a push address that isn''t https', null);
select public.zt_chat_set_wake(
  5, pg_temp.hash('wafa-secret-0123456789abcdef0123456789'), 'https://push.example/up/abc');
select pg_temp.expect_error($$select count(*) from public.zt_chat_wake$$, 'reading the table', null);

-- 2. The check, signed out ------------------------------------------------------
set role anon;
create temp table if not exists result (ok boolean);
grant all on pg_temp.result to anon, authenticated;
reset role;
delete from pg_temp.result;
set role anon;
insert into pg_temp.result
  select public.zt_chat_waiting('wafa-secret-0123456789abcdef0123456789') = false;
select pg_temp.check('nothing waits yet');
select pg_temp.expect_error($$select public.zt_chat_set_wake(5, 'a', null)$$, 'signed out: setting', null);
set role authenticated;

-- A quiet note (a receipt, say) from Vered doesn't count, and no push goes.
select pg_temp.as_user('00000000-0000-0000-0000-0000000077b1');
select public.zt_chat_send('00000000-0000-0000-0000-0000000077a1', 6,
  jsonb_build_array(jsonb_build_object('device_id', 5, 'registration_id', 105,
                                       'body', 'n1', 'quiet', true)));
set role anon;
delete from pg_temp.result;
insert into pg_temp.result
  select public.zt_chat_waiting('wafa-secret-0123456789abcdef0123456789') = false;
select pg_temp.check('a quiet note doesn''t count');
reset role;
delete from pg_temp.result;
insert into pg_temp.result
  select pushed_at is null from public.zt_chat_wake where device_id = 5;
select pg_temp.check('no push for a quiet note');
delete from pg_temp.result;
insert into pg_temp.result
  select count(*) = 1 from public.zt_chat_queue where to_device = 5 and quiet;
select pg_temp.check('the quiet note still waits on the relay');
set role authenticated;

-- Vered writes to Wafa: now something waits, for that secret only.
select pg_temp.as_user('00000000-0000-0000-0000-0000000077b1');
select public.zt_chat_send('00000000-0000-0000-0000-0000000077a1', 6,
  jsonb_build_array(jsonb_build_object('device_id', 5, 'registration_id', 105, 'body', 'm1')));
set role anon;
delete from pg_temp.result;
insert into pg_temp.result
  select public.zt_chat_waiting('wafa-secret-0123456789abcdef0123456789');
select pg_temp.check('a message waits');
delete from pg_temp.result;
insert into pg_temp.result
  select public.zt_chat_waiting('someone-else-0123456789abcdef0123456789') = false
     and public.zt_chat_waiting('short') = false
     and coalesce(public.zt_chat_waiting(null), false) = false;
select pg_temp.check('another secret, a short one or none says no');
reset role;

-- 3. The push was noted, at most once in 10 seconds -------------------------------
delete from pg_temp.result;
insert into pg_temp.result
  select pushed_at is not null from public.zt_chat_wake where device_id = 5;
select pg_temp.check('the push was noted');

-- A new push address handed over with the secret alone (the app is closed).
set role anon;
delete from pg_temp.result;
insert into pg_temp.result
  select public.zt_chat_set_push('wafa-secret-0123456789abcdef0123456789',
                                 'https://push.example/up/new')
     and not public.zt_chat_set_push('someone-else-0123456789abcdef0123456789',
                                     'https://push.example/up/evil')
     and not coalesce(public.zt_chat_set_push('short', 'https://push.example/up/x'), false);
select pg_temp.check('only the secret''s holder moves its push address');
select pg_temp.expect_error(
  $$select public.zt_chat_set_push('wafa-secret-0123456789abcdef0123456789', 'http://plain.example/')$$,
  'a push address that isn''t https, signed out', null);
reset role;
delete from pg_temp.result;
insert into pg_temp.result
  select push_url = 'https://push.example/up/new' and pushed_at is null
    from public.zt_chat_wake where device_id = 5;
select pg_temp.check('the new push address was kept');
set role anon;
delete from pg_temp.result;
insert into pg_temp.result
  select public.zt_chat_set_push('wafa-secret-0123456789abcdef0123456789', null);
select pg_temp.check('the push address can be taken away');
reset role;
delete from pg_temp.result;
insert into pg_temp.result
  select push_url is null from public.zt_chat_wake where device_id = 5;
select pg_temp.check('no push address now');

-- 4. Stopping, and the row going with the phone -----------------------------------
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000077a1');
select public.zt_chat_clear_wake(5);
reset role;
delete from pg_temp.result;
insert into pg_temp.result select count(*) = 0 from public.zt_chat_wake;
select pg_temp.check('cleared');
