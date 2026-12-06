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

-- A "quiet" envelope is a note, not a message: a receipt, "typing", a
-- change to a message, or a copy for the sender's own other phones. It
-- waits on the relay like any other, but doesn't wake a closed app (no
-- push, and zt_chat_waiting() doesn't count it). The sender marks it;
-- the server learns only that flag (it could mostly tell from the size).
alter table public.zt_chat_queue
  add column if not exists quiet boolean not null default false;

-- zt_chat_send() as before, keeping each message's optional "quiet".
create or replace function public.zt_chat_send(
  p_to uuid, p_from_device integer, p_messages jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_me      uuid := (select auth.uid());
  v_now     timestamptz := now();
  v_ids     integer[];
  v_regs    integer[];
  v_bodies  text[];
  v_quiet   boolean[];
  v_given   integer;
  v_missing jsonb;
  v_extra   jsonb;
  v_stale   jsonb;
  v_count   integer;
begin
  if v_me is null then
    raise exception 'zt_not_signed_in' using errcode = 'P0001';
  end if;
  if p_to is null or p_from_device is null
     or p_messages is null or jsonb_typeof(p_messages) <> 'array'
     or jsonb_array_length(p_messages) > 127 then
    raise exception 'zt_chat_bad_message' using errcode = 'P0001';
  end if;
  -- Only a phone that is on the list sends: the recipient looks up its
  -- key there.
  if not exists (select 1 from public.zt_chat_devices d
                  where d.user_id = v_me and d.device_id = p_from_device) then
    raise exception 'zt_chat_no_device' using errcode = 'P0001';
  end if;

  begin
    select coalesce(array_agg((m ->> 'device_id')::integer), '{}'),
           coalesce(array_agg((m ->> 'registration_id')::integer), '{}'),
           coalesce(array_agg(m ->> 'body'), '{}'),
           coalesce(array_agg(coalesce((m ->> 'quiet')::boolean, false)), '{}')
      into v_ids, v_regs, v_bodies, v_quiet
      from jsonb_array_elements(p_messages) m;
  exception when others then
    raise exception 'zt_chat_bad_message' using errcode = 'P0001';
  end;
  v_given := cardinality(v_ids);
  if exists (select 1 from unnest(v_ids, v_regs, v_bodies) g (device_id, registration_id, body)
              where g.device_id is null or g.registration_id is null or g.body is null
                 or g.body !~ '^[A-Za-z0-9_-]+$' or length(g.body) > 87400)
     or (select count(distinct g) from unnest(v_ids) g) <> v_given then
    raise exception 'zt_chat_bad_message' using errcode = 'P0001';
  end if;

  -- The recipient's phones, as zt_chat_fetch_keys() hands them out: the
  -- ones seen in the last 45 days. Writing to oneself reaches one's own
  -- other phones. Their rows stay locked until this request is saved: a
  -- phone set up again meanwhile (taken off the list and listed anew
  -- under the same number) waits, so a message sealed for its old keys
  -- can't be accepted for the new ones. A check-in doesn't wait.
  with wanted as materialized (
    select d.device_id, d.registration_id
      from public.zt_chat_devices d
     where d.user_id = p_to and d.seen_at > v_now - interval '45 days'
       and not (p_to = v_me and d.device_id = p_from_device)
       for key share
  ), given as (
    select * from unnest(v_ids, v_regs) g (device_id, registration_id)
  )
  select
    coalesce((select jsonb_agg(w.device_id order by w.device_id) from wanted w
               where not exists (select 1 from given g where g.device_id = w.device_id)),
             '[]'::jsonb),
    coalesce((select jsonb_agg(g.device_id order by g.device_id) from given g
               where not exists (select 1 from wanted w where w.device_id = g.device_id)),
             '[]'::jsonb),
    coalesce((select jsonb_agg(g.device_id order by g.device_id)
                from given g join wanted w on w.device_id = g.device_id
               where w.registration_id <> g.registration_id), '[]'::jsonb)
    into v_missing, v_extra, v_stale;
  if v_missing <> '[]'::jsonb or v_extra <> '[]'::jsonb or v_stale <> '[]'::jsonb then
    return jsonb_build_object(
      'ok', false, 'missing', v_missing, 'extra', v_extra, 'stale', v_stale,
      'gone', not exists (select 1 from public.zt_chat_accounts a where a.user_id = p_to));
  end if;
  if v_given = 0 then
    return jsonb_build_object('ok', true, 'sent', 0, 'at', v_now);
  end if;

  -- The hourly count. Its row is locked until this request is saved, so
  -- requests sent at the same moment are counted one after the other.
  delete from public.zt_chat_sends s where s.hour < v_now - interval '2 days';
  insert into public.zt_chat_sends as s (user_id, hour, n)
    values (v_me, date_trunc('hour', v_now), v_given)
    on conflict (user_id, hour) do update set n = s.n + excluded.n
    returning s.n into v_count;
  if v_count > 2000 then
    raise exception 'zt_chat_too_many_sends' using errcode = 'P0001';
  end if;

  -- What nobody took in 30 days goes (any recipient's: the phone that
  -- would take it is gone or never comes back).
  delete from public.zt_chat_queue q where q.created_at < v_now - interval '30 days';
  if exists (
    select 1 from unnest(v_ids) g (device_id)
     where (select count(*) from public.zt_chat_queue q
             where q.from_user = v_me and q.to_user = p_to
               and q.to_device = g.device_id) >= 1000) then
    raise exception 'zt_chat_queue_full' using errcode = 'P0001';
  end if;

  insert into public.zt_chat_queue (to_user, to_device, from_user, from_device, body, quiet, created_at)
    select p_to, g.device_id, v_me, p_from_device, g.body, g.quiet, v_now
      from unnest(v_ids, v_bodies, v_quiet) g (device_id, body, quiet)
     order by g.device_id;
  -- Ring the recipient's bell: phones with the app open fetch now.
  insert into public.zt_chat_bells as b (user_id, at) values (p_to, v_now)
    on conflict (user_id) do update set at = excluded.at;
  return jsonb_build_object('ok', true, 'sent', v_given, 'at', v_now);
end $$;
revoke execute on function public.zt_chat_send(uuid, integer, jsonb) from public, anon;
grant execute on function public.zt_chat_send(uuid, integer, jsonb) to authenticated;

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

-- Yes or no: does a message (not a quiet note) wait for the phone whose
-- secret this is?
create or replace function public.zt_chat_waiting(p_check text)
returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(length(p_check) between 32 and 128, false)
     and exists (
       select 1
         from public.zt_chat_wake w
         join public.zt_chat_queue q
           on q.to_user = w.user_id and q.to_device = w.device_id
          and not q.quiet
        where w.check_hash = encode(sha256(convert_to(p_check, 'UTF8')), 'hex'));
$$;
revoke execute on function public.zt_chat_waiting(text) from public;
grant execute on function public.zt_chat_waiting(text) to anon, authenticated;

-- The phone's distributor gave it a new push address (or took it away)
-- while the app was closed: the phone hands it over with its secret, no
-- account session needed. The secret can only change where this
-- phone's empty pushes go. True when the row was found.
create or replace function public.zt_chat_set_push(p_check text, p_push_url text)
returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  if p_check is null or length(p_check) not between 32 and 128 then
    return false;
  end if;
  update public.zt_chat_wake w
     set push_url = nullif(p_push_url, ''),
         pushed_at = null
   where w.check_hash = encode(sha256(convert_to(p_check, 'UTF8')), 'hex');
  return found;
end $$;
revoke execute on function public.zt_chat_set_push(text, text) from public;
grant execute on function public.zt_chat_set_push(text, text) to anon, authenticated;

-- An empty push to the phone's UnifiedPush address when a message (not a
-- quiet note) is put on the relay for it. Skipped quietly where pg_net isn't installed.
create or replace function public.zt_chat_push()
returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_url text;
begin
  if new.quiet then
    return null;
  end if;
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
