-- Private chat, fifth step: "Let people find me by my phone number"
-- (opt-in), and looking people up by number. See README "Finding
-- people by number".
--
-- A number is never stored. The edge function chat-find (supabase/
-- functions/chat-find) checks with a one-time code that the account holds
-- the number (Twilio Verify), then keeps only
--   HMAC-SHA256(CHAT_NUMBER_PEPPER, SHA-256(number in E.164))
-- with the account. The pepper is an edge-function secret; without it a
-- copy of this table can't be matched to numbers by hashing guesses.
-- Phones send SHA-256(number) to look people up; the function adds the
-- pepper. Phone numbers are few, so this guards against casual reading,
-- not against someone holding the pepper (the opt-in screen says so).
--
-- Only the edge function (service role) reads or writes the numbers and
-- the daily allowance; an account can only ask whether it is listed and
-- take itself off. Turning private chat off (the account's last phone
-- leaving the key list) takes the number off with it.

create table if not exists public.zt_chat_numbers (
  user_id     uuid        primary key
                          references public.zt_chat_accounts (user_id) on delete cascade,
  number_hash bytea       not null unique check (octet_length(number_hash) = 32),
  verified_at timestamptz not null default now()
);

-- How many codes and lookups each account used today (UTC). Rows older
-- than yesterday are cleared as new ones are written.
create table if not exists public.zt_chat_number_spend (
  user_id uuid    not null references auth.users (id) on delete cascade,
  day     date    not null default ((now() at time zone 'utc')::date),
  codes   integer not null default 0 check (codes >= 0),
  lookups integer not null default 0 check (lookups >= 0),
  primary key (user_id, day)
);

alter table public.zt_chat_numbers enable row level security;
alter table public.zt_chat_number_spend enable row level security;
revoke all on public.zt_chat_numbers, public.zt_chat_number_spend from public, anon, authenticated;
grant all on public.zt_chat_numbers, public.zt_chat_number_spend to service_role;

-- Whether this account can be found by its number.
create or replace function public.zt_chat_number_listed()
returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from public.zt_chat_numbers where user_id = auth.uid());
$$;
revoke execute on function public.zt_chat_number_listed() from public, anon;
grant execute on function public.zt_chat_number_listed() to authenticated;

-- Stop being findable by number.
create or replace function public.zt_chat_number_remove()
returns void
language sql security definer set search_path = ''
as $$
  delete from public.zt_chat_numbers where user_id = auth.uid();
$$;
revoke execute on function public.zt_chat_number_remove() from public, anon;
grant execute on function public.zt_chat_number_remove() to authenticated;

-- Uses p_count of today's allowance of p_kind ('codes' or 'lookups'), at
-- most p_limit a day. False (and nothing used) when it would go over.
create or replace function public.zt_chat_number_spend(
  p_user uuid, p_kind text, p_count integer, p_limit integer)
returns boolean
language plpgsql security definer set search_path = ''
as $$
declare
  today date := (now() at time zone 'utc')::date;
  used integer;
begin
  if p_kind not in ('codes', 'lookups') or p_count is null or p_count < 1 then
    raise exception 'zt_chat_bad_spend';
  end if;
  delete from public.zt_chat_number_spend where day < today - 1;
  insert into public.zt_chat_number_spend (user_id, day) values (p_user, today)
    on conflict (user_id, day) do nothing;
  if p_kind = 'codes' then
    update public.zt_chat_number_spend set codes = codes + p_count
      where user_id = p_user and day = today and codes + p_count <= p_limit
      returning codes into used;
  else
    update public.zt_chat_number_spend set lookups = lookups + p_count
      where user_id = p_user and day = today and lookups + p_count <= p_limit
      returning lookups into used;
  end if;
  return used is not null;
end $$;
revoke execute on function public.zt_chat_number_spend(uuid, text, integer, integer) from public, anon, authenticated;
grant execute on function public.zt_chat_number_spend(uuid, text, integer, integer) to service_role;

-- The account proved it holds the number behind p_hash: it can be found
-- by it from now on. A number moves to whoever proved it last (a number
-- passed on to someone new). False when the account has no private chat.
create or replace function public.zt_chat_number_claim(p_user uuid, p_hash bytea)
returns boolean
language plpgsql security definer set search_path = ''
as $$
begin
  if not exists (select 1 from public.zt_chat_accounts where user_id = p_user) then
    return false;
  end if;
  delete from public.zt_chat_numbers where number_hash = p_hash and user_id <> p_user;
  insert into public.zt_chat_numbers (user_id, number_hash) values (p_user, p_hash)
    on conflict (user_id) do update
      set number_hash = excluded.number_hash, verified_at = now();
  return true;
end $$;
revoke execute on function public.zt_chat_number_claim(uuid, bytea) from public, anon, authenticated;
grant execute on function public.zt_chat_number_claim(uuid, bytea) to service_role;

-- Which of p_hashes belong to someone (never p_user themselves).
create or replace function public.zt_chat_number_match(p_user uuid, p_hashes bytea[])
returns table (number_hash bytea, user_id uuid)
language sql stable security definer set search_path = ''
as $$
  select n.number_hash, n.user_id
    from public.zt_chat_numbers n
   where n.number_hash = any (p_hashes) and n.user_id <> p_user;
$$;
revoke execute on function public.zt_chat_number_match(uuid, bytea[]) from public, anon, authenticated;
grant execute on function public.zt_chat_number_match(uuid, bytea[]) to service_role;
