-- Pictures and voice notes: a sender writes only into its own folder,
-- names who may download, and nobody else can read or list the file.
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
create or replace function pg_temp.check(ok boolean, t text) returns void language plpgsql as $$
begin
  if not coalesce(ok, false) then raise exception 'failed: %', t; end if;
end $$;
grant execute on all functions in schema pg_temp to authenticated;

-- c = Carmel and d = Dov have private chat; e = Eli doesn't.
insert into auth.users values
  ('00000000-0000-0000-0000-0000000077c1', 'c@media.test'),
  ('00000000-0000-0000-0000-0000000077d1', 'd@media.test'),
  ('00000000-0000-0000-0000-0000000077e1', 'e@media.test');
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000077c1');
insert into public.zt_chat_accounts (dh, sign) values (rpad('cdh', 43, 'A'), rpad('csign', 43, 'A'));
select pg_temp.as_user('00000000-0000-0000-0000-0000000077d1');
insert into public.zt_chat_accounts (dh, sign) values (rpad('ddh', 43, 'A'), rpad('dsign', 43, 'A'));

-- 1. Writing ----------------------------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-0000000077c1');
insert into storage.objects (bucket_id, name, metadata) values
  ('zt-chat-media', '00000000-0000-0000-0000-0000000077c1/0123456789abcdef0123456789abcdef',
   '{"size": 1000}');
select pg_temp.expect_error(
  $$insert into storage.objects (bucket_id, name, metadata) values
    ('zt-chat-media', '00000000-0000-0000-0000-0000000077d1/0123456789abcdef0123456789abcdee', '{"size": 1}')$$,
  'into someone else''s folder', null);
select pg_temp.expect_error(
  $$insert into storage.objects (bucket_id, name, metadata) values
    ('zt-chat-media', '00000000-0000-0000-0000-0000000077c1/picture.jpg', '{"size": 1}')$$,
  'a name that isn''t 32 hex', null);
select pg_temp.expect_error(
  $$insert into storage.objects (bucket_id, name, metadata) values
    ('zt-chat-media', '00000000-0000-0000-0000-0000000077c1/0123456789abcdef0123456789abcde1', '{"size": 314572800}')$$,
  'over 300 MB', null);
select pg_temp.as_user('00000000-0000-0000-0000-0000000077e1');
select pg_temp.expect_error(
  $$insert into storage.objects (bucket_id, name, metadata) values
    ('zt-chat-media', '00000000-0000-0000-0000-0000000077e1/0123456789abcdef0123456789abcdef', '{"size": 1}')$$,
  'without private chat', null);

-- 2. Reading: the sender, and only those it named ------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-0000000077d1');
select pg_temp.check(
  (select count(*) from storage.objects where bucket_id = 'zt-chat-media') = 0,
  'Dov sees nothing before he is named');
select pg_temp.expect_error(
  $$select public.zt_chat_media_grant('00000000-0000-0000-0000-0000000077c1/0123456789abcdef0123456789abcdef',
      array['00000000-0000-0000-0000-0000000077d1']::uuid[])$$,
  'naming people for someone else''s file', 'zt_chat_bad_media');
select pg_temp.as_user('00000000-0000-0000-0000-0000000077c1');
select pg_temp.check(
  (select count(*) from storage.objects where bucket_id = 'zt-chat-media') = 1,
  'the sender sees its file');
select public.zt_chat_media_grant(
  '00000000-0000-0000-0000-0000000077c1/0123456789abcdef0123456789abcdef',
  array['00000000-0000-0000-0000-0000000077d1', '00000000-0000-0000-0000-0000000077c1',
        '00000000-0000-0000-0000-0000000077e1']::uuid[]);
-- Twice is harmless.
select public.zt_chat_media_grant(
  '00000000-0000-0000-0000-0000000077c1/0123456789abcdef0123456789abcdef',
  array['00000000-0000-0000-0000-0000000077d1']::uuid[]);
select pg_temp.as_user('00000000-0000-0000-0000-0000000077d1');
select pg_temp.check(
  (select count(*) from storage.objects where bucket_id = 'zt-chat-media') = 1,
  'Dov, named, sees it');
select pg_temp.as_user('00000000-0000-0000-0000-0000000077e1');
select pg_temp.check(
  (select count(*) from storage.objects where bucket_id = 'zt-chat-media') = 0,
  'Eli (no private chat) wasn''t named, so sees nothing');

-- 3. Deleting: only the sender ---------------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-0000000077d1');
delete from storage.objects where bucket_id = 'zt-chat-media';
select pg_temp.as_user('00000000-0000-0000-0000-0000000077c1');
select pg_temp.check(
  (select count(*) from storage.objects where bucket_id = 'zt-chat-media') = 1,
  'Dov couldn''t delete it');
delete from storage.objects where bucket_id = 'zt-chat-media';
select pg_temp.check(
  (select count(*) from storage.objects where bucket_id = 'zt-chat-media') = 0,
  'the sender deleted it');
reset role;
select pg_temp.expect_error($$set role anon; select count(*) from public.zt_chat_media_access$$,
  'the grants table can''t be read', null);
reset role;
