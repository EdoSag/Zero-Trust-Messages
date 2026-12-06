-- Private chat: waking a closed app without Google's push service.
--
-- Each phone with private chat may keep a row here:
--   check_hash  SHA-256 (hex) of a secret only the phone holds. Whoever
--               has the secret can ask zt_chat_waiting() "does anything
--               wait for this phone?" and get yes or no: nothing else,
--               no account session needed. The phone asks every 15
--               minutes or so while the app is closed.
--   push_url    optional: the phone's UnifiedPush address (from the
--               user's own distributor app, such as ntfy). When something
--               is put on the relay for the phone, the server sends an
--               empty push there through pg_net (at most one every 10
--               seconds per phone). Nothing of the message goes with it.
--
-- The row goes with the phone's chat keys, and with the account.

-- pg_net sends the pushes (Supabase has it; a database without it keeps
-- the checks and skips the pushes).
do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_net') then
    create extension if not exists pg_net;
  end if;
end $$;

create table if not exists public.zt_chat_wake (
  user_id    uuid        not null,
  device_id  smallint    not null,
  check_hash text        not null unique check (check_hash ~ '^[0-9a-f]{64}$'),
  push_url   text        check (push_url is null
                                or (push_url ~ '^https://[^[:space:]]+$' and length(push_url) <= 1000)),
  pushed_at  timestamptz,
  primary key (user_id, device_id),
  foreign key (user_id, device_id)
    references public.zt_chat_devices (user_id, device_id) on delete cascade
);
alter table public.zt_chat_wake enable row level security;
-- No policies: only the functions below read or write it.
revoke all on public.zt_chat_wake from public, anon, authenticated;

-- The phone sets (or replaces) its secret's hash and its push address.
create or replace function public.zt_chat_set_wake(
  p_device integer, p_check_hash text, p_push_url text default null
) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid := auth.uid();
begin
  if v_me is null then
    raise exception 'zt_chat_not_signed_in' using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.zt_chat_devices d
                  where d.user_id = v_me and d.device_id = p_device) then
    raise exception 'zt_chat_no_device' using errcode = 'P0001';
  end if;
  insert into public.zt_chat_wake (user_id, device_id, check_hash, push_url)
    values (v_me, p_device, lower(p_check_hash), nullif(p_push_url, ''))
    on conflict (user_id, device_id) do update
      set check_hash = excluded.check_hash,
          push_url   = excluded.push_url,
          pushed_at  = null;
end $$;
revoke execute on function public.zt_chat_set_wake(integer, text, text) from public, anon;
grant execute on function public.zt_chat_set_wake(integer, text, text) to authenticated;

-- The phone stops waking (private chat off, or the user turned it off).
create or replace function public.zt_chat_clear_wake(p_device integer)
returns void
language sql security definer set search_path = '' as $$
  delete from public.zt_chat_wake w
   where w.user_id = auth.uid() and w.device_id = p_device;
$$;
revoke execute on function public.zt_chat_clear_wake(integer) from public, anon;
grant execute on function public.zt_chat_clear_wake(integer) to authenticated;

-- Yes or no: does anything wait for the phone whose secret this is?
create or replace function public.zt_chat_waiting(p_check text)
returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(length(p_check) between 32 and 128, false)
     and exists (
       select 1
         from public.zt_chat_wake w
         join public.zt_chat_queue q
           on q.to_user = w.user_id and q.to_device = w.device_id
        where w.check_hash = encode(sha256(convert_to(p_check, 'UTF8')), 'hex'));
$$;
revoke execute on function public.zt_chat_waiting(text) from public;
grant execute on function public.zt_chat_waiting(text) to anon, authenticated;

-- An empty push to the phone's UnifiedPush address when something is put
-- on the relay for it. Skipped quietly where pg_net isn't installed.
create or replace function public.zt_chat_push()
returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_url text;
begin
  update public.zt_chat_wake w
     set pushed_at = now()
   where w.user_id = new.to_user and w.device_id = new.to_device
     and w.push_url is not null
     and (w.pushed_at is null or w.pushed_at < now() - interval '10 seconds')
  returning w.push_url into v_url;
  if v_url is not null
     and exists (select 1 from pg_catalog.pg_extension where extname = 'pg_net') then
    perform net.http_post(
      url := v_url,
      body := '{}'::jsonb,
      headers := '{"Content-Type": "application/json", "TTL": "86400"}'::jsonb
    );
  end if;
  return null;
end $$;
revoke execute on function public.zt_chat_push() from public, anon, authenticated;

drop trigger if exists zt_chat_push on public.zt_chat_queue;
create trigger zt_chat_push
  after insert on public.zt_chat_queue
  for each row execute function public.zt_chat_push();
