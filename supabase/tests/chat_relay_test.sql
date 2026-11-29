-- Runs after the core's 00_supabase_stub.sql, every core migration, this
-- repository's migrations and chat_keys_test.sql. The relay: only a
-- listed phone sends, a message reaches every phone of the recipient or
-- none, only the recipient reads and takes it, and nobody floods anyone.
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
-- One sealed message for a phone, as the app sends it.
create or replace function pg_temp.msg(dev int, body text, reg int default null) returns jsonb
language sql as $$
  select jsonb_build_object('device_id', dev, 'registration_id', coalesce(reg, 100 + dev), 'body', body);
$$;
grant execute on all functions in schema pg_temp to authenticated;

-- r = Rina (phones 3 and 4), s = Sami (phone 9), x = a stranger without
-- private chat.
insert into auth.users values
  ('00000000-0000-0000-0000-0000000000a1', 'r@relay.test'),
  ('00000000-0000-0000-0000-0000000000b1', 's@relay.test'),
  ('00000000-0000-0000-0000-0000000000c1', 'x@relay.test');
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
insert into public.zt_chat_accounts (dh, sign) values (rpad('rdh', 43, 'A'), rpad('rsign', 43, 'A'));
select pg_temp.add_device(3, 'r3');
select pg_temp.add_device(4, 'r4');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1');
insert into public.zt_chat_accounts (dh, sign) values (rpad('sdh', 43, 'A'), rpad('ssign', 43, 'A'));
select pg_temp.add_device(9, 's9');

-- 1. Who can send -------------------------------------------------------------
-- Sami's phone 9 is listed; number 8 is not his.
select pg_temp.expect_error(
  $$select public.zt_chat_send('00000000-0000-0000-0000-0000000000a1', 8, jsonb_build_array(pg_temp.msg(3, 'm')))$$,
  'sending from a phone that is not on the list', 'zt_chat_no_device');
-- Rina's phone number doesn't make it his either.
select pg_temp.expect_error(
  $$select public.zt_chat_send('00000000-0000-0000-0000-0000000000a1', 3, jsonb_build_array(pg_temp.msg(3, 'm')))$$,
  'sending from someone else''s phone', 'zt_chat_no_device');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1');
select pg_temp.expect_error(
  $$select public.zt_chat_send('00000000-0000-0000-0000-0000000000a1', 1, jsonb_build_array(pg_temp.msg(3, 'm')))$$,
  'sending without private chat', 'zt_chat_no_device');
set role anon;
select pg_temp.expect_error(
  $$select public.zt_chat_send('00000000-0000-0000-0000-0000000000a1', 9, '[]'::jsonb)$$,
  'signed out: sending', null);
select pg_temp.expect_error($$select count(*) from public.zt_chat_queue$$, 'signed out: the queue', null);
select pg_temp.expect_error($$select count(*) from public.zt_chat_bells$$, 'signed out: the bells', null);
set role authenticated;

-- 2. What a message must look like --------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1');
select pg_temp.expect_error(
  $$select public.zt_chat_send('00000000-0000-0000-0000-0000000000a1', 9, '{"device_id": 3}'::jsonb)$$,
  'not a list', 'zt_chat_bad_message');
select pg_temp.expect_error(
  $$select public.zt_chat_send('00000000-0000-0000-0000-0000000000a1', 9, null)$$,
  'nothing at all', 'zt_chat_bad_message');
select pg_temp.expect_error(
  $$select public.zt_chat_send('00000000-0000-0000-0000-0000000000a1', 9, '[{"device_id": 3, "registration_id": 103}, {"device_id": 4, "registration_id": 104, "body": "m"}]'::jsonb)$$,
  'a message without a body', 'zt_chat_bad_message');
select pg_temp.expect_error(
  $$select public.zt_chat_send('00000000-0000-0000-0000-0000000000a1', 9, '[{"device_id": "three", "registration_id": 103, "body": "m"}]'::jsonb)$$,
  'a phone number that is no number', 'zt_chat_bad_message');
select pg_temp.expect_error(
  $$select public.zt_chat_send('00000000-0000-0000-0000-0000000000a1', 9, jsonb_build_array(pg_temp.msg(3, 'plain text!'), pg_temp.msg(4, 'm')))$$,
  'a body that is not base64url', 'zt_chat_bad_message');
select pg_temp.expect_error(
  $$select public.zt_chat_send('00000000-0000-0000-0000-0000000000a1', 9, jsonb_build_array(pg_temp.msg(3, repeat('A', 87401)), pg_temp.msg(4, 'm')))$$,
  'a body over 64 KB', 'zt_chat_bad_message');
select pg_temp.expect_error(
  $$select public.zt_chat_send('00000000-0000-0000-0000-0000000000a1', 9, jsonb_build_array(pg_temp.msg(3, 'm'), pg_temp.msg(3, 'n'), pg_temp.msg(4, 'm')))$$,
  'the same phone twice', 'zt_chat_bad_message');
select pg_temp.expect_error(
  $$select public.zt_chat_send('00000000-0000-0000-0000-0000000000a1', 9, (select jsonb_agg(pg_temp.msg(n, 'm')) from generate_series(1, 128) n))$$,
  'more phones than an account can have', 'zt_chat_bad_message');

-- 3. Every phone of the recipient, or nothing -----------------------------------
do $$
declare
  v jsonb;
begin
  -- Sami knows only one of Rina's two phones.
  v := public.zt_chat_send('00000000-0000-0000-0000-0000000000a1', 9, jsonb_build_array(pg_temp.msg(3, 'm')));
  assert v = '{"ok": false, "missing": [4], "extra": [], "stale": [], "gone": false}'::jsonb,
    'a phone left out: ' || v;
  -- He writes to a phone she no longer has.
  v := public.zt_chat_send('00000000-0000-0000-0000-0000000000a1', 9,
    jsonb_build_array(pg_temp.msg(3, 'm'), pg_temp.msg(4, 'm'), pg_temp.msg(5, 'm')));
  assert v = '{"ok": false, "missing": [], "extra": [5], "stale": [], "gone": false}'::jsonb,
    'a phone that is gone: ' || v;
  -- Phone 4 was set up again: same number, other keys.
  v := public.zt_chat_send('00000000-0000-0000-0000-0000000000a1', 9,
    jsonb_build_array(pg_temp.msg(3, 'm'), pg_temp.msg(4, 'm', 999)));
  assert v = '{"ok": false, "missing": [], "extra": [], "stale": [4], "gone": false}'::jsonb,
    'a phone set up again: ' || v;
  -- The stranger has no private chat.
  v := public.zt_chat_send('00000000-0000-0000-0000-0000000000c1', 9, jsonb_build_array(pg_temp.msg(1, 'm')));
  assert v = '{"ok": false, "missing": [], "extra": [1], "stale": [], "gone": true}'::jsonb,
    'no private chat: ' || v;
  -- And an account that doesn't exist looks the same.
  v := public.zt_chat_send('00000000-0000-0000-0000-00000000dead', 9, jsonb_build_array(pg_temp.msg(1, 'm')));
  assert (v ->> 'gone')::boolean and not (v ->> 'ok')::boolean, 'no such account: ' || v;
end $$;
reset role;
do $$ begin
  assert (select count(*) from public.zt_chat_queue) = 0, 'nothing was stored on a mismatch';
  assert (select count(*) from public.zt_chat_bells) = 0, 'and no bell rang';
  assert (select count(*) from public.zt_chat_sends) = 0, 'and nothing was counted';
end $$;
set role authenticated;

-- 4. Sending, and who sees what -------------------------------------------------
do $$
declare
  v jsonb;
begin
  v := public.zt_chat_send('00000000-0000-0000-0000-0000000000a1', 9,
    jsonb_build_array(pg_temp.msg(4, 'for-four'), pg_temp.msg(3, 'for-three')));
  assert (v ->> 'ok')::boolean and (v ->> 'sent')::int = 2 and v ->> 'at' is not null, 'sent: ' || v;
  -- The sender sees nothing of what he sent, and no bell.
  assert (select count(*) from public.zt_chat_queue) = 0, 'Sami sees no queue rows';
  assert (select count(*) from public.zt_chat_bells) = 0, 'Sami sees no bell';
end $$;
-- Nobody writes the queue or the bell directly, the recipient included.
select pg_temp.expect_error(
  $$insert into public.zt_chat_queue (to_user, to_device, from_user, from_device, body) values ('00000000-0000-0000-0000-0000000000a1', 3, '00000000-0000-0000-0000-0000000000b1', 9, 'm')$$,
  'writing the queue directly', null);
select pg_temp.expect_error(
  $$insert into public.zt_chat_bells (user_id) values ('00000000-0000-0000-0000-0000000000b1')$$,
  'ringing a bell directly', null);
select pg_temp.expect_error($$select count(*) from public.zt_chat_sends$$, 'reading the counts', null);
-- Taking what is someone else's takes nothing.
delete from public.zt_chat_queue;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1');
delete from public.zt_chat_queue;
do $$ begin
  assert (select count(*) from public.zt_chat_queue) = 0, 'the stranger sees no queue rows';
end $$;

select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$
declare
  r record;
begin
  assert (select count(*) from public.zt_chat_queue) = 2, 'Rina sees both, still there';
  select * into r from public.zt_chat_queue where to_device = 3;
  assert r.body = 'for-three' and r.from_user = '00000000-0000-0000-0000-0000000000b1'
    and r.from_device = 9 and r.created_at is not null, 'phone 3 gets its own sealed message and the sender';
  assert (select body from public.zt_chat_queue where to_device = 4) = 'for-four', 'phone 4 gets its own';
  assert (select count(*) from public.zt_chat_bells) = 1
    and (select at from public.zt_chat_bells) is not null, 'Rina''s bell rang';
end $$;
select pg_temp.expect_error(
  $$update public.zt_chat_queue set body = 'changed'$$, 'changing a waiting message', null);
select pg_temp.expect_error(
  $$update public.zt_chat_bells set at = now()$$, 'ringing one''s own bell', null);
-- Phone 3 has the message safely: it takes it off the queue.
delete from public.zt_chat_queue where to_device = 3;
do $$ begin
  assert (select array_agg(to_device::int) from public.zt_chat_queue) = array[4], 'delivered means deleted';
end $$;

-- A copy for one's own other phones: the sending phone is left out.
do $$
declare
  v jsonb;
begin
  v := public.zt_chat_send('00000000-0000-0000-0000-0000000000a1', 3,
    jsonb_build_array(pg_temp.msg(3, 'm'), pg_temp.msg(4, 'copy')));
  assert v -> 'extra' = '[3]'::jsonb and not (v ->> 'ok')::boolean, 'not to the sending phone itself: ' || v;
  v := public.zt_chat_send('00000000-0000-0000-0000-0000000000a1', 3, jsonb_build_array(pg_temp.msg(4, 'copy')));
  assert (v ->> 'ok')::boolean and (v ->> 'sent')::int = 1, 'a copy to the other phone: ' || v;
  assert (select count(*) from public.zt_chat_queue
           where to_device = 4 and from_user = '00000000-0000-0000-0000-0000000000a1' and from_device = 3) = 1,
    'it waits for phone 4';
end $$;
-- Someone with one phone has nobody to copy to.
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1');
do $$
declare
  v jsonb := public.zt_chat_send('00000000-0000-0000-0000-0000000000b1', 9, '[]'::jsonb);
begin
  assert v ->> 'ok' = 'true' and (v ->> 'sent')::int = 0, 'nothing to copy: ' || v;
end $$;

-- 5. Nobody floods anyone -------------------------------------------------------
reset role;
do $$ begin
  assert (select n from public.zt_chat_sends where user_id = '00000000-0000-0000-0000-0000000000b1') = 2,
    'two sealed messages were counted for Sami';
end $$;
update public.zt_chat_sends set n = 1998 where user_id = '00000000-0000-0000-0000-0000000000b1';
set role authenticated;
select public.zt_chat_send('00000000-0000-0000-0000-0000000000a1', 9,
  jsonb_build_array(pg_temp.msg(3, 'm'), pg_temp.msg(4, 'm')));
select pg_temp.expect_error(
  $$select public.zt_chat_send('00000000-0000-0000-0000-0000000000a1', 9, jsonb_build_array(pg_temp.msg(3, 'm'), pg_temp.msg(4, 'm')))$$,
  'more than 2000 sealed messages in an hour', 'zt_chat_too_many_sends');
reset role;
do $$ begin
  assert (select n from public.zt_chat_sends where user_id = '00000000-0000-0000-0000-0000000000b1') = 2000,
    'a refused send is not counted';
  assert (select count(*) from public.zt_chat_queue where from_device = 9) = 3, 'and not stored';
end $$;
-- The next hour starts a new count; counts older than two days go.
update public.zt_chat_sends set hour = hour - interval '3 days';
-- 1000 already wait from Sami for Rina's phone 3.
insert into public.zt_chat_queue (to_user, to_device, from_user, from_device, body)
  select '00000000-0000-0000-0000-0000000000a1', 3, '00000000-0000-0000-0000-0000000000b1', 9, 'm'
    from generate_series(1, 999);
set role authenticated;
select pg_temp.expect_error(
  $$select public.zt_chat_send('00000000-0000-0000-0000-0000000000a1', 9, jsonb_build_array(pg_temp.msg(3, 'm'), pg_temp.msg(4, 'm')))$$,
  'more than 1000 waiting for one phone', 'zt_chat_queue_full');
-- That is Sami's limit, not Rina's: her own copy still goes through.
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
select public.zt_chat_send('00000000-0000-0000-0000-0000000000a1', 4, jsonb_build_array(pg_temp.msg(3, 'copy')));
reset role;
do $$ begin
  assert (select count(*) from public.zt_chat_sends where user_id = '00000000-0000-0000-0000-0000000000b1') = 0,
    'old counts are deleted';
end $$;

-- 6. What nobody took is deleted after 30 days ----------------------------------
update public.zt_chat_queue set created_at = now() - interval '31 days' where from_device = 9;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1');
select public.zt_chat_send('00000000-0000-0000-0000-0000000000a1', 9,
  jsonb_build_array(pg_temp.msg(3, 'fresh'), pg_temp.msg(4, 'fresh')));
reset role;
do $$ begin
  assert (select count(*) from public.zt_chat_queue where from_device = 9) = 2,
    'messages older than 30 days are deleted at the next send';
  assert (select count(*) from public.zt_chat_queue) = 4, 'Rina''s own copies are younger and stay';
end $$;

-- 7. Phones that come and go ------------------------------------------------------
-- A phone silent for 45 days is not written to (its keys aren't handed
-- out any more either).
alter table public.zt_chat_devices disable trigger zt_chat_devices_guard;
update public.zt_chat_devices set seen_at = now() - interval '50 days'
 where user_id = '00000000-0000-0000-0000-0000000000a1' and device_id = 4;
alter table public.zt_chat_devices enable trigger zt_chat_devices_guard;
set role authenticated;
do $$
declare
  v jsonb;
begin
  v := public.zt_chat_send('00000000-0000-0000-0000-0000000000a1', 9,
    jsonb_build_array(pg_temp.msg(3, 'm'), pg_temp.msg(4, 'm')));
  assert v -> 'extra' = '[4]'::jsonb, 'a silent phone is not written to: ' || v;
  v := public.zt_chat_send('00000000-0000-0000-0000-0000000000a1', 9, jsonb_build_array(pg_temp.msg(3, 'm')));
  assert (v ->> 'ok')::boolean, 'the other one is: ' || v;
end $$;
-- A phone that leaves the list takes its waiting messages with it.
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
delete from public.zt_chat_devices where device_id = 4;
reset role;
do $$ begin
  assert (select count(*) from public.zt_chat_queue where to_device = 4) = 0,
    'nothing waits for a phone that is gone';
  assert (select count(*) from public.zt_chat_queue where to_device = 3) = 3, 'the other phone''s wait on';
end $$;
-- Deleting the account deletes what it sent and was not taken yet.
delete from auth.users where id = '00000000-0000-0000-0000-0000000000b1';
do $$ begin
  assert (select count(*) from public.zt_chat_queue where from_user = '00000000-0000-0000-0000-0000000000b1') = 0,
    'a deleted account''s waiting messages are gone';
  assert (select count(*) from public.zt_chat_queue) = 1, 'Rina''s copy is still there';
end $$;
delete from auth.users where id = '00000000-0000-0000-0000-0000000000a1';
do $$ begin
  assert (select count(*) from public.zt_chat_queue) = 0, 'and goes with her account';
  assert (select count(*) from public.zt_chat_bells) = 0, 'with her bell';
  assert (select count(*) from public.zt_chat_sends) = 0, 'and her counts';
end $$;

-- 8. Every table is guarded -------------------------------------------------------
do $$
declare
  t text;
begin
  foreach t in array array['zt_chat_queue', 'zt_chat_bells', 'zt_chat_sends'] loop
    assert (select relrowsecurity from pg_class where oid = to_regclass('public.' || t)),
      t || ' has row level security';
    assert not has_table_privilege('anon', 'public.' || t, 'select'), t || ' is closed to signed-out callers';
    assert not has_table_privilege('authenticated', 'public.' || t, 'insert')
      and not has_table_privilege('authenticated', 'public.' || t, 'update'),
      t || ' is written by the send function only';
  end loop;
  assert not has_table_privilege('authenticated', 'public.zt_chat_sends', 'select'),
    'the counts are closed to everyone';
  assert not has_function_privilege('anon', 'public.zt_chat_send(uuid, integer, jsonb)', 'execute'),
    'signed-out callers can''t send';
  assert has_function_privilege('authenticated', 'public.zt_chat_send(uuid, integer, jsonb)', 'execute'),
    'signed-in callers can';
  -- Realtime announces the bell only, never the queue.
  assert exists (select 1 from pg_publication_tables
                  where pubname = 'supabase_realtime' and tablename = 'zt_chat_bells'), 'the bell is announced';
  assert not exists (select 1 from pg_publication_tables
                      where pubname = 'supabase_realtime' and tablename = 'zt_chat_queue'),
    'the queue is not';
end $$;
