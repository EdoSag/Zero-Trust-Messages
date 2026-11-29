-- ZT Messages, private chat (S6b): the relay that carries sealed messages
-- from one phone to another.
--
-- A message is encrypted on the sender's phone for one phone of the
-- recipient (the Signal protocol) and waits here until that phone takes
-- it. Then it is deleted. Nothing here can read a message.
--
--   zt_chat_queue  one row per sealed message and receiving phone.
--   zt_chat_bells  one row per account: when something was last put on
--                  the queue for it. A phone with the app open listens to
--                  its own row and then fetches; the messages themselves
--                  are not announced to anyone.
--   zt_chat_sends  how many messages an account sent in an hour, kept for
--                  two days, only to stop flooding.
--
-- What the server does see, and has to: which account and phone a message
-- is from, which account and phone it is for, when it was sent and how
-- long the sealed text is.
--
-- Sending goes through one function:
--   zt_chat_send(to, from_device, messages)
-- `messages` is one sealed message for EVERY phone the recipient has on
-- the list: [{"device_id": 7, "registration_id": 1234, "body": "..."}].
-- When the sender's picture of those phones is out of date nothing is
-- stored, and the answer says what to fix:
--   {"ok": false, "missing": [..], "extra": [..], "stale": [..], "gone": false}
-- (a phone the sender left out, one that is gone, one that was set up
-- again under the same number; "gone" when the recipient has no private
-- chat any more). Otherwise {"ok": true, "sent": n, "at": ..}.
-- A copy for the sender's own other phones is sent the same way, to
-- oneself: the sending phone is then left out.
--
-- Receiving needs no function: a phone reads the rows addressed to its
-- account and deletes each one once it has the message safely.
--
-- Needs the chat keys (20261129190000_chat_keys.sql).
--
-- Errors (P0001): zt_not_signed_in, zt_chat_no_device, zt_chat_bad_message,
-- zt_chat_too_many_sends, zt_chat_queue_full.
--
-- Safe to run again.

-- 1. Tables -------------------------------------------------------------------

create table if not exists public.zt_chat_queue (
  id          bigint      generated always as identity primary key,
  to_user     uuid        not null,
  to_device   smallint    not null,
  -- The sender is told to the recipient by the server, which knows who
  -- is signed in; the sealed message proves it again with the sender's key.
  from_user   uuid        not null references auth.users (id) on delete cascade,
  from_device smallint    not null check (from_device between 1 and 127),
  -- The sealed message, base64url without padding. At most 64 KB: text,
  -- receipts and the like. Pictures and files will travel apart, sealed.
  body        text        not null check (body ~ '^[A-Za-z0-9_-]+$' and length(body) <= 87400),
  created_at  timestamptz not null default now(),
  -- A phone that leaves the list takes its waiting messages with it:
  -- nobody else could open them.
  foreign key (to_user, to_device)
    references public.zt_chat_devices (user_id, device_id) on delete cascade
);
create index if not exists zt_chat_queue_to
  on public.zt_chat_queue (to_user, to_device, id);
create index if not exists zt_chat_queue_from
  on public.zt_chat_queue (from_user, to_user, to_device);
create index if not exists zt_chat_queue_at on public.zt_chat_queue (created_at);

-- Its key is a number of its own, not the account: what Realtime tells
-- everyone about a deleted row is its key, and that must say nothing.
create table if not exists public.zt_chat_bells (
  id      uuid        primary key default gen_random_uuid(),
  user_id uuid        not null unique
                      references public.zt_chat_accounts (user_id) on delete cascade,
  at      timestamptz not null default now()
);

create table if not exists public.zt_chat_sends (
  user_id uuid        not null references auth.users (id) on delete cascade,
  hour    timestamptz not null,
  n       integer     not null,
  primary key (user_id, hour)
);
create index if not exists zt_chat_sends_hour on public.zt_chat_sends (hour);

-- 2. Who can read and write what ---------------------------------------------

alter table public.zt_chat_queue enable row level security;
alter table public.zt_chat_bells enable row level security;
-- No policy at all: only zt_chat_send() reads and writes it.
alter table public.zt_chat_sends enable row level security;

-- A phone sees what is addressed to its account, and takes it off the
-- queue. Nobody sees what they sent, or anything addressed to others.
drop policy if exists zt_chat_queue_own_read on public.zt_chat_queue;
create policy zt_chat_queue_own_read on public.zt_chat_queue
  for select to authenticated using (to_user = (select auth.uid()));
drop policy if exists zt_chat_queue_own_delete on public.zt_chat_queue;
create policy zt_chat_queue_own_delete on public.zt_chat_queue
  for delete to authenticated using (to_user = (select auth.uid()));

-- The bell is read by its account and rung by zt_chat_send() only.
drop policy if exists zt_chat_bells_own_read on public.zt_chat_bells;
create policy zt_chat_bells_own_read on public.zt_chat_bells
  for select to authenticated using (user_id = (select auth.uid()));

revoke all on public.zt_chat_queue, public.zt_chat_bells, public.zt_chat_sends from anon;
revoke all on public.zt_chat_queue, public.zt_chat_bells, public.zt_chat_sends from authenticated;
-- Writing to the queue goes through zt_chat_send() only.
grant select, delete on public.zt_chat_queue to authenticated;
grant select on public.zt_chat_bells to authenticated;

-- 3. Sending ------------------------------------------------------------------

-- 2000 sealed messages an hour per account (one message to a person with
-- two phones counts as two), and at most 1000 waiting from one account
-- for one phone. A message nobody took in 30 days is deleted.
create or replace function public.zt_chat_send(
  p_to uuid, p_from_device integer, p_messages jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_me      uuid := (select auth.uid());
  v_now     timestamptz := now();
  v_ids     integer[];
  v_regs    integer[];
  v_bodies  text[];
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
           coalesce(array_agg(m ->> 'body'), '{}')
      into v_ids, v_regs, v_bodies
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

  insert into public.zt_chat_queue (to_user, to_device, from_user, from_device, body, created_at)
    select p_to, g.device_id, v_me, p_from_device, g.body, v_now
      from unnest(v_ids, v_bodies) g (device_id, body)
     order by g.device_id;
  -- Ring the recipient's bell: phones with the app open fetch now.
  insert into public.zt_chat_bells as b (user_id, at) values (p_to, v_now)
    on conflict (user_id) do update set at = excluded.at;
  return jsonb_build_object('ok', true, 'sent', v_given, 'at', v_now);
end $$;
revoke execute on function public.zt_chat_send(uuid, integer, jsonb) from public, anon;
grant execute on function public.zt_chat_send(uuid, integer, jsonb) to authenticated;

-- 4. Live arrival ---------------------------------------------------------------

-- A phone with the app open listens to its account's bell (Supabase
-- Realtime, which follows the reading rule above: only the account
-- itself hears it) and fetches when it rings. The queue is not announced.
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (select 1 from pg_publication_tables
                      where pubname = 'supabase_realtime' and schemaname = 'public'
                        and tablename = 'zt_chat_bells') then
    alter publication supabase_realtime add table public.zt_chat_bells;
  end if;
end $$;
