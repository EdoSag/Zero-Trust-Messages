-- Finding people by number: only the edge function (service role) touches
-- numbers and allowances; an account only asks whether it is listed and
-- takes itself off. r = Rina and s = Sami have private chat, x has none.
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
create or replace function pg_temp.h(t text) returns bytea language sql as $$
  select sha256(convert_to(t, 'UTF8'));
$$;
grant execute on all functions in schema pg_temp to authenticated, service_role;

insert into auth.users values
  ('00000000-0000-0000-0000-0000000000d1', 'r@numbers.test'),
  ('00000000-0000-0000-0000-0000000000e1', 's@numbers.test'),
  ('00000000-0000-0000-0000-0000000000f1', 'x@numbers.test');
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1');
insert into public.zt_chat_accounts (dh, sign) values (rpad('rdh', 43, 'A'), rpad('rsign', 43, 'A'));
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
insert into public.zt_chat_accounts (dh, sign) values (rpad('sdh', 43, 'A'), rpad('ssign', 43, 'A'));
reset role;

-- 1. Accounts can't touch the tables or the function's helpers ----------------
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1');
select pg_temp.expect_error($$select * from public.zt_chat_numbers$$,
  'reading the numbers', null);
select pg_temp.expect_error($$select * from public.zt_chat_number_spend$$,
  'reading the allowances', null);
select pg_temp.expect_error(
  $$select public.zt_chat_number_claim('00000000-0000-0000-0000-0000000000d1', pg_temp.h('n1'))$$,
  'claiming a number without the code', null);
select pg_temp.expect_error(
  $$select * from public.zt_chat_number_match('00000000-0000-0000-0000-0000000000d1', array[pg_temp.h('n1')])$$,
  'matching without the function', null);
select pg_temp.expect_error(
  $$select public.zt_chat_number_spend('00000000-0000-0000-0000-0000000000d1', 'codes', 1, 3)$$,
  'spending without the function', null);
do $$ begin
  if public.zt_chat_number_listed() then raise exception 'listed before claiming'; end if;
end $$;
reset role;

-- 2. The function claims, matches and counts ----------------------------------
set role service_role;
do $$
declare
  r constant uuid := '00000000-0000-0000-0000-0000000000d1';
  s constant uuid := '00000000-0000-0000-0000-0000000000e1';
  x constant uuid := '00000000-0000-0000-0000-0000000000f1';
  n int;
begin
  if not public.zt_chat_number_claim(r, pg_temp.h('n1')) then raise exception 'rina claims n1'; end if;
  if not public.zt_chat_number_claim(s, pg_temp.h('n2')) then raise exception 'sami claims n2'; end if;
  if public.zt_chat_number_claim(x, pg_temp.h('n3')) then raise exception 'no private chat, no number'; end if;
  -- Rina proves a new number: the old one goes.
  perform public.zt_chat_number_claim(r, pg_temp.h('n4'));
  select count(*) into n from public.zt_chat_numbers where user_id = r;
  if n <> 1 then raise exception 'one number per account, got %', n; end if;
  -- Sami finds Rina by her new number only, and never himself.
  select count(*) into n from public.zt_chat_number_match(s, array[pg_temp.h('n1'), pg_temp.h('n4'), pg_temp.h('n2')]);
  if n <> 1 then raise exception 'sami matches %', n; end if;
  if (select user_id from public.zt_chat_number_match(s, array[pg_temp.h('n4')])) <> r then
    raise exception 'n4 is rina';
  end if;
  -- Sami's number passes to Rina (she proved it): it is hers now.
  perform public.zt_chat_number_claim(r, pg_temp.h('n2'));
  if exists (select 1 from public.zt_chat_numbers where user_id = s) then
    raise exception 'n2 left sami';
  end if;
  perform public.zt_chat_number_claim(s, pg_temp.h('n5'));

  -- Allowances: 3 codes a day, lookups counted per number.
  for i in 1..3 loop
    if not public.zt_chat_number_spend(x, 'codes', 1, 3) then raise exception 'code %', i; end if;
  end loop;
  if public.zt_chat_number_spend(x, 'codes', 1, 3) then raise exception 'a fourth code'; end if;
  if not public.zt_chat_number_spend(x, 'lookups', 150, 200) then raise exception '150 lookups'; end if;
  if public.zt_chat_number_spend(x, 'lookups', 51, 200) then raise exception 'over 200 lookups'; end if;
  if not public.zt_chat_number_spend(x, 'lookups', 50, 200) then raise exception 'up to 200'; end if;
  -- Yesterday's row is kept, older ones go.
  insert into public.zt_chat_number_spend (user_id, day, codes)
    values (x, (now() at time zone 'utc')::date - 1, 3), (x, (now() at time zone 'utc')::date - 5, 3);
  perform public.zt_chat_number_spend(s, 'codes', 1, 3);
  select count(*) into n from public.zt_chat_number_spend where user_id = x;
  if n <> 2 then raise exception 'old allowances cleared, got % rows', n; end if;
end $$;
select pg_temp.expect_error(
  $$select public.zt_chat_number_spend('00000000-0000-0000-0000-0000000000f1', 'texts', 1, 3)$$,
  'an unknown allowance', 'zt_chat_bad_spend');
reset role;

-- 3. An account sees and ends its own listing only -----------------------------
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1');
do $$ begin
  if not public.zt_chat_number_listed() then raise exception 'rina is listed'; end if;
end $$;
select public.zt_chat_number_remove();
do $$ begin
  if public.zt_chat_number_listed() then raise exception 'rina took herself off'; end if;
end $$;
reset role;
do $$ begin
  if not exists (select 1 from public.zt_chat_numbers where user_id = '00000000-0000-0000-0000-0000000000e1') then
    raise exception 'sami is still listed';
  end if;
end $$;

-- 4. Turning private chat off takes the number off ----------------------------
delete from public.zt_chat_accounts where user_id = '00000000-0000-0000-0000-0000000000e1';
do $$ begin
  if exists (select 1 from public.zt_chat_numbers) then raise exception 'numbers outlived private chat'; end if;
end $$;
