-- Private chat: pictures and voice notes.
--
-- A picture or voice note is encrypted on the sender's phone with its own
-- random key (Core's AttachmentCipher), and the ciphertext is put in the
-- private bucket zt-chat-media at {sender}/{32 hex}. The key travels only
-- inside the sealed message, so the server stores bytes it can't read.
--
-- Who may download a file: its sender, and the accounts the sender named
-- for it (zt_chat_media_grant: the people in the conversation, and the
-- sender's own account for its other phones). Nobody can list anyone
-- else's files. A sender keeps at most 300 MB here; the app deletes its
-- files after 30 days (the relay keeps messages that long too), and the
-- grants go after 35.

insert into storage.buckets (id, name, public, file_size_limit)
values ('zt-chat-media', 'zt-chat-media', false, 10485760)
on conflict (id) do nothing;

create table if not exists public.zt_chat_media_access (
  name       text        not null,
  user_id    uuid        not null references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (name, user_id)
);
alter table public.zt_chat_media_access enable row level security;
-- No policies: only the functions below and the storage rules read it.
revoke all on public.zt_chat_media_access from public, anon, authenticated;

-- Whether the signed-in account may download [p_name]. Used by the
-- storage rule below (security definer, so the rule can read the table).
create or replace function public.zt_chat_media_readable(p_name text)
returns boolean
language sql stable security definer set search_path = '' as $$
  select (select auth.uid()) is not null
     and (split_part(p_name, '/', 1) = (select auth.uid())::text
          or exists (select 1 from public.zt_chat_media_access a
                      where a.name = p_name and a.user_id = (select auth.uid())));
$$;
revoke execute on function public.zt_chat_media_readable(text) from public, anon;
grant execute on function public.zt_chat_media_readable(text) to authenticated;

-- What the signed-in account keeps here, without [p_name] (a file being
-- replaced counts once).
create or replace function public.zt_chat_media_fit(p_name text, p_size bigint)
returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(sum((o.metadata ->> 'size')::bigint), 0) + coalesce(p_size, 0) <= 314572800
    from storage.objects o
   where o.bucket_id = 'zt-chat-media'
     and (storage.foldername(o.name))[1] = (select auth.uid())::text
     and o.name <> p_name;
$$;
revoke execute on function public.zt_chat_media_fit(text, bigint) from public, anon;
grant execute on function public.zt_chat_media_fit(text, bigint) to authenticated;

-- Writing: only into one's own folder, only with private chat on, a
-- 32-hex file name, and within the 300 MB.
drop policy if exists zt_chat_media_insert on storage.objects;
create policy zt_chat_media_insert on storage.objects
  for insert to authenticated
  with check (bucket_id = 'zt-chat-media'
              and (storage.foldername(name))[1] = (select auth.uid())::text
              and name ~ '^[0-9a-f-]{36}/[0-9a-f]{32}$'
              and exists (select 1 from public.zt_chat_accounts a
                           where a.user_id = (select auth.uid()))
              and public.zt_chat_media_fit(name, (metadata ->> 'size')::bigint));

drop policy if exists zt_chat_media_update on storage.objects;
create policy zt_chat_media_update on storage.objects
  for update to authenticated
  using (bucket_id = 'zt-chat-media'
         and (storage.foldername(name))[1] = (select auth.uid())::text)
  with check (bucket_id = 'zt-chat-media'
              and (storage.foldername(name))[1] = (select auth.uid())::text
              and name ~ '^[0-9a-f-]{36}/[0-9a-f]{32}$'
              and public.zt_chat_media_fit(name, (metadata ->> 'size')::bigint));

drop policy if exists zt_chat_media_select on storage.objects;
create policy zt_chat_media_select on storage.objects
  for select to authenticated
  using (bucket_id = 'zt-chat-media' and public.zt_chat_media_readable(name));

drop policy if exists zt_chat_media_delete on storage.objects;
create policy zt_chat_media_delete on storage.objects
  for delete to authenticated
  using (bucket_id = 'zt-chat-media'
         and (storage.foldername(name))[1] = (select auth.uid())::text);

-- The sender names who may download its file [p_name]: accounts with
-- private chat, at most 128. Naming them again is harmless.
create or replace function public.zt_chat_media_grant(p_name text, p_users uuid[])
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid := (select auth.uid());
begin
  if v_me is null then
    raise exception 'zt_not_signed_in' using errcode = 'P0001';
  end if;
  if p_name is null or p_name !~ '^[0-9a-f-]{36}/[0-9a-f]{32}$'
     or split_part(p_name, '/', 1) <> v_me::text
     or p_users is null or cardinality(p_users) > 128 then
    raise exception 'zt_chat_bad_media' using errcode = 'P0001';
  end if;
  delete from public.zt_chat_media_access a
   where a.created_at < now() - interval '35 days';
  insert into public.zt_chat_media_access (name, user_id)
    select p_name, u
      from unnest(p_users) u
     where exists (select 1 from public.zt_chat_accounts a where a.user_id = u)
    on conflict do nothing;
end $$;
revoke execute on function public.zt_chat_media_grant(text, uuid[]) from public, anon;
grant execute on function public.zt_chat_media_grant(text, uuid[]) to authenticated;
