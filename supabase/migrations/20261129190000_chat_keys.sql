-- ZT Messages, private chat (S6a): the public chat keys of every account.
--
-- Private chat uses the Signal protocol. To write to someone for the first
-- time, a phone needs that person's PUBLIC keys; this is where they are
-- kept. Private keys never leave the phone that made them, and nothing
-- here can read a message.
--
--   zt_chat_accounts  one row per account: its public identity (the same
--                     X25519 + Ed25519 keys the account uses for sharing).
--   zt_chat_devices   one row per phone: the phone's own chat identity key,
--                     signed by the account's key, plus the two keys every
--                     first message is built on (signed and post-quantum).
--   zt_chat_prekeys   the phone's one-time keys. Each is handed out once
--                     and deleted.
--   zt_chat_fetches   who asked for whose keys, kept for one day, only to
--                     stop one account from using up another's one-time
--                     keys.
--
-- Everyone writes only their own rows and reads only their own rows. The
-- keys of someone else come out of two functions:
--   zt_chat_identity(user)    the account's and its phones' identity keys,
--                             to compare with what was seen before;
--   zt_chat_fetch_keys(user)  the same plus what a first message needs,
--                             taking one one-time key of each kind per
--                             phone. Limited per caller.
-- What the server signs for nothing: a phone checks the account's
-- signature on every device key itself, so a made-up device is refused.
--
-- Errors (P0001): zt_not_signed_in, zt_chat_too_many_devices,
-- zt_chat_too_many_keys, zt_chat_fixed_field, zt_chat_too_many_fetches.
--
-- Safe to run again.

-- 1. Tables -------------------------------------------------------------------

-- Keys are base64url without padding: 32 bytes are 43 characters, a Signal
-- public key (33 bytes) 44, a signature (64 bytes) 86, a post-quantum
-- public key (1569 bytes) 2092.
create table if not exists public.zt_chat_accounts (
  user_id    uuid        primary key default auth.uid()
                         references auth.users (id) on delete cascade,
  dh         text        not null check (dh ~ '^[A-Za-z0-9_-]{43}$'),
  sign       text        not null check (sign ~ '^[A-Za-z0-9_-]{43}$'),
  created_at timestamptz not null default now()
);

create table if not exists public.zt_chat_devices (
  user_id           uuid        not null default auth.uid()
                                references public.zt_chat_accounts (user_id) on delete cascade,
  device_id         smallint    not null check (device_id between 1 and 127),
  registration_id   integer     not null check (registration_id between 1 and 16380),
  identity_key      text        not null check (identity_key ~ '^[A-Za-z0-9_-]{44}$'),
  -- The account's Ed25519 signature over
  -- 'zt/chat-device/v1|<user_id>|<device_id>|<registration_id>|<identity_key>'.
  identity_sig      text        not null check (identity_sig ~ '^[A-Za-z0-9_-]{86}$'),
  signed_prekey_id  integer     not null check (signed_prekey_id between 1 and 16777215),
  signed_prekey     text        not null check (signed_prekey ~ '^[A-Za-z0-9_-]{44}$'),
  signed_prekey_sig text        not null check (signed_prekey_sig ~ '^[A-Za-z0-9_-]{86}$'),
  -- The post-quantum key used when no one-time one is left.
  kyber_prekey_id   integer     not null check (kyber_prekey_id between 1 and 16777215),
  kyber_prekey      text        not null check (kyber_prekey ~ '^[A-Za-z0-9_-]+$'
                                and length(kyber_prekey) between 2000 and 2200),
  kyber_prekey_sig  text        not null check (kyber_prekey_sig ~ '^[A-Za-z0-9_-]{86}$'),
  -- When the two keys above last changed, and when the phone last checked in.
  keys_at           timestamptz not null default now(),
  seen_at           timestamptz not null default now(),
  created_at        timestamptz not null default now(),
  primary key (user_id, device_id),
  unique (user_id, identity_key)
);

create table if not exists public.zt_chat_prekeys (
  user_id    uuid        not null default auth.uid(),
  device_id  smallint    not null,
  kind       text        not null check (kind in ('ec', 'kyber')),
  key_id     integer     not null check (key_id between 1 and 16777215),
  public_key text        not null,
  -- Post-quantum keys are signed by the phone's identity key; the others
  -- need no signature.
  signature  text,
  created_at timestamptz not null default now(),
  primary key (user_id, device_id, kind, key_id),
  foreign key (user_id, device_id)
    references public.zt_chat_devices (user_id, device_id) on delete cascade,
  check (
    (kind = 'ec' and public_key ~ '^[A-Za-z0-9_-]{44}$' and signature is null)
    or (kind = 'kyber' and public_key ~ '^[A-Za-z0-9_-]+$'
        and length(public_key) between 2000 and 2200
        and signature is not null and signature ~ '^[A-Za-z0-9_-]{86}$')
  )
);

create table if not exists public.zt_chat_fetches (
  id     bigint      generated always as identity primary key,
  caller uuid        not null references auth.users (id) on delete cascade,
  target uuid        not null,
  at     timestamptz not null default now()
);
create index if not exists zt_chat_fetches_caller on public.zt_chat_fetches (caller, at);
create index if not exists zt_chat_fetches_at on public.zt_chat_fetches (at);

-- 2. Who may do what ----------------------------------------------------------

alter table public.zt_chat_accounts enable row level security;
alter table public.zt_chat_devices  enable row level security;
alter table public.zt_chat_prekeys  enable row level security;
-- No policy at all: only zt_chat_fetch_keys() reads and writes it.
alter table public.zt_chat_fetches  enable row level security;

drop policy if exists zt_chat_accounts_own_read on public.zt_chat_accounts;
create policy zt_chat_accounts_own_read on public.zt_chat_accounts
  for select to authenticated using ((select auth.uid()) = user_id);
drop policy if exists zt_chat_accounts_own_insert on public.zt_chat_accounts;
create policy zt_chat_accounts_own_insert on public.zt_chat_accounts
  for insert to authenticated with check ((select auth.uid()) = user_id);
drop policy if exists zt_chat_accounts_own_delete on public.zt_chat_accounts;
create policy zt_chat_accounts_own_delete on public.zt_chat_accounts
  for delete to authenticated using ((select auth.uid()) = user_id);

drop policy if exists zt_chat_devices_own_read on public.zt_chat_devices;
create policy zt_chat_devices_own_read on public.zt_chat_devices
  for select to authenticated using ((select auth.uid()) = user_id);
drop policy if exists zt_chat_devices_own_insert on public.zt_chat_devices;
create policy zt_chat_devices_own_insert on public.zt_chat_devices
  for insert to authenticated with check ((select auth.uid()) = user_id);
drop policy if exists zt_chat_devices_own_update on public.zt_chat_devices;
create policy zt_chat_devices_own_update on public.zt_chat_devices
  for update to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
drop policy if exists zt_chat_devices_own_delete on public.zt_chat_devices;
create policy zt_chat_devices_own_delete on public.zt_chat_devices
  for delete to authenticated using ((select auth.uid()) = user_id);

drop policy if exists zt_chat_prekeys_own_read on public.zt_chat_prekeys;
create policy zt_chat_prekeys_own_read on public.zt_chat_prekeys
  for select to authenticated using ((select auth.uid()) = user_id);
drop policy if exists zt_chat_prekeys_own_insert on public.zt_chat_prekeys;
create policy zt_chat_prekeys_own_insert on public.zt_chat_prekeys
  for insert to authenticated with check ((select auth.uid()) = user_id);
drop policy if exists zt_chat_prekeys_own_delete on public.zt_chat_prekeys;
create policy zt_chat_prekeys_own_delete on public.zt_chat_prekeys
  for delete to authenticated using ((select auth.uid()) = user_id);

revoke all on public.zt_chat_accounts, public.zt_chat_devices,
  public.zt_chat_prekeys, public.zt_chat_fetches from anon;
revoke all on public.zt_chat_fetches from authenticated;
-- Named one by one: since the core's 20261203100000_default_privileges
-- migration a new table in public is handed to nobody, so on a fresh
-- database these would be closed to the accounts that own the rows.
grant select, insert, delete on public.zt_chat_accounts to authenticated;
grant select, insert, update, delete on public.zt_chat_devices to authenticated;
grant select, insert, delete on public.zt_chat_prekeys to authenticated;
-- An account's identity never changes (it comes from the account key), and
-- a one-time key is made once: neither can be edited, only removed.
revoke update, truncate, references, trigger on public.zt_chat_accounts from authenticated;
revoke update, truncate, references, trigger on public.zt_chat_prekeys from authenticated;
revoke truncate, references, trigger on public.zt_chat_devices from authenticated;

-- 3. Server-side rules on every write ----------------------------------------

-- At most 5 phones an account. A phone that hasn't checked in for 90 days
-- makes room first, so an old or reset phone doesn't block a new one.
-- What says which phone a row is (its number, registration and identity
-- key) is fixed once written; the times are the server's.
create or replace function public.zt_chat_devices_guard()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_count bigint;
begin
  if tg_op = 'INSERT' then
    delete from public.zt_chat_devices d
     where d.user_id = new.user_id and d.seen_at < now() - interval '90 days';
    select count(*) into v_count from public.zt_chat_devices d
     where d.user_id = new.user_id;
    if v_count >= 5 then
      raise exception 'zt_chat_too_many_devices' using errcode = 'P0001';
    end if;
    new.created_at := now();
    new.keys_at := now();
    new.seen_at := now();
    return new;
  end if;
  if new.user_id is distinct from old.user_id
     or new.device_id is distinct from old.device_id
     or new.registration_id is distinct from old.registration_id
     or new.identity_key is distinct from old.identity_key
     or new.identity_sig is distinct from old.identity_sig then
    raise exception 'zt_chat_fixed_field' using errcode = 'P0001';
  end if;
  new.created_at := old.created_at;
  new.keys_at := case
    when new.signed_prekey_id is distinct from old.signed_prekey_id
      or new.signed_prekey is distinct from old.signed_prekey
      or new.kyber_prekey_id is distinct from old.kyber_prekey_id
      or new.kyber_prekey is distinct from old.kyber_prekey
    then now() else old.keys_at end;
  new.seen_at := now();
  return new;
end;
$$;
revoke execute on function public.zt_chat_devices_guard() from public, anon, authenticated;

drop trigger if exists zt_chat_devices_guard on public.zt_chat_devices;
create trigger zt_chat_devices_guard
  before insert or update on public.zt_chat_devices
  for each row execute function public.zt_chat_devices_guard();

-- At most 100 one-time keys of each kind a phone, so nobody fills the
-- database with keys.
create or replace function public.zt_chat_prekeys_guard()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_count bigint;
begin
  select count(*) into v_count from public.zt_chat_prekeys k
   where k.user_id = new.user_id and k.device_id = new.device_id and k.kind = new.kind;
  if v_count >= 100 then
    raise exception 'zt_chat_too_many_keys' using errcode = 'P0001';
  end if;
  new.created_at := now();
  return new;
end;
$$;
revoke execute on function public.zt_chat_prekeys_guard() from public, anon, authenticated;

drop trigger if exists zt_chat_prekeys_guard on public.zt_chat_prekeys;
create trigger zt_chat_prekeys_guard
  before insert on public.zt_chat_prekeys
  for each row execute function public.zt_chat_prekeys_guard();

-- 4. Functions the app calls --------------------------------------------------

-- The identity keys of an account and of its phones, or null when the
-- account has no private chat. Takes nothing away, so it can be asked as
-- often as a conversation is opened. A phone that hasn't checked in for 45
-- days is left out: nothing sent to it would be read.
create or replace function public.zt_chat_identity(p_user uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_account public.zt_chat_accounts;
begin
  if (select auth.uid()) is null then
    raise exception 'zt_not_signed_in' using errcode = 'P0001';
  end if;
  select * into v_account from public.zt_chat_accounts a where a.user_id = p_user;
  if not found then
    return null;
  end if;
  return jsonb_build_object(
    'user_id', v_account.user_id,
    'identity', jsonb_build_object('dh', v_account.dh, 'sign', v_account.sign),
    'devices', coalesce((
      select jsonb_agg(jsonb_build_object(
               'device_id', d.device_id,
               'registration_id', d.registration_id,
               'identity_key', d.identity_key,
               'identity_sig', d.identity_sig) order by d.device_id)
        from public.zt_chat_devices d
       where d.user_id = p_user and d.seen_at > now() - interval '45 days'
    ), '[]'::jsonb)
  );
end;
$$;
revoke execute on function public.zt_chat_identity(uuid) from public, anon;
grant execute on function public.zt_chat_identity(uuid) to authenticated;

-- Everything needed to write to an account for the first time: what
-- zt_chat_identity gives, and for each phone its signed key, a
-- post-quantum key and a one-time key. One-time keys are deleted as they
-- are handed out; when a phone has none left, the answer has no "prekey"
-- and its lasting post-quantum key instead ("last_resort": true).
--
-- A caller may ask 10 times a day for the same account and 200 times a day
-- in all, so that nobody uses up someone else's one-time keys. The count
-- holds for requests sent at the same moment too.
create or replace function public.zt_chat_fetch_keys(p_user uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_me      uuid := (select auth.uid());
  v_account public.zt_chat_accounts;
  v_device  public.zt_chat_devices;
  v_ec      public.zt_chat_prekeys;
  v_kyber   public.zt_chat_prekeys;
  v_devices jsonb := '[]'::jsonb;
  v_total   bigint;
  v_same    bigint;
begin
  if v_me is null then
    raise exception 'zt_not_signed_in' using errcode = 'P0001';
  end if;
  select * into v_account from public.zt_chat_accounts a where a.user_id = p_user;
  if not found then
    return null;
  end if;

  -- One request of a caller at a time, held until this one is saved:
  -- otherwise requests sent at the same moment would each count the ones
  -- before them, miss each other, and all pass the limit.
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('zt_chat_fetch:' || v_me::text, 0));

  delete from public.zt_chat_fetches f where f.at < now() - interval '1 day';
  select count(*), count(*) filter (where f.target = p_user)
    into v_total, v_same
    from public.zt_chat_fetches f
   where f.caller = v_me and f.at > now() - interval '1 day';
  if v_same >= 10 or v_total >= 200 then
    raise exception 'zt_chat_too_many_fetches' using errcode = 'P0001';
  end if;
  insert into public.zt_chat_fetches (caller, target) values (v_me, p_user);

  for v_device in
    select * from public.zt_chat_devices d
     where d.user_id = p_user and d.seen_at > now() - interval '45 days'
     order by d.device_id
  loop
    v_ec := null;
    v_kyber := null;
    delete from public.zt_chat_prekeys k
     where k.user_id = v_device.user_id and k.device_id = v_device.device_id
       and k.kind = 'ec'
       and k.key_id = (
         select k2.key_id from public.zt_chat_prekeys k2
          where k2.user_id = v_device.user_id and k2.device_id = v_device.device_id
            and k2.kind = 'ec'
          order by k2.key_id limit 1 for update skip locked)
    returning * into v_ec;
    delete from public.zt_chat_prekeys k
     where k.user_id = v_device.user_id and k.device_id = v_device.device_id
       and k.kind = 'kyber'
       and k.key_id = (
         select k2.key_id from public.zt_chat_prekeys k2
          where k2.user_id = v_device.user_id and k2.device_id = v_device.device_id
            and k2.kind = 'kyber'
          order by k2.key_id limit 1 for update skip locked)
    returning * into v_kyber;

    v_devices := v_devices || jsonb_build_object(
      'device_id', v_device.device_id,
      'registration_id', v_device.registration_id,
      'identity_key', v_device.identity_key,
      'identity_sig', v_device.identity_sig,
      'signed_prekey', jsonb_build_object(
        'id', v_device.signed_prekey_id,
        'key', v_device.signed_prekey,
        'sig', v_device.signed_prekey_sig),
      'kyber_prekey', case when v_kyber.key_id is null then
        jsonb_build_object(
          'id', v_device.kyber_prekey_id,
          'key', v_device.kyber_prekey,
          'sig', v_device.kyber_prekey_sig,
          'last_resort', true)
      else
        jsonb_build_object(
          'id', v_kyber.key_id,
          'key', v_kyber.public_key,
          'sig', v_kyber.signature,
          'last_resort', false)
      end,
      'prekey', case when v_ec.key_id is null then null else
        jsonb_build_object('id', v_ec.key_id, 'key', v_ec.public_key) end
    );
  end loop;

  return jsonb_build_object(
    'user_id', v_account.user_id,
    'identity', jsonb_build_object('dh', v_account.dh, 'sign', v_account.sign),
    'devices', v_devices
  );
end;
$$;
revoke execute on function public.zt_chat_fetch_keys(uuid) from public, anon;
grant execute on function public.zt_chat_fetch_keys(uuid) to authenticated;
