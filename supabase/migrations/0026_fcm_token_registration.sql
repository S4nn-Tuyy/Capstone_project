-- A web FID belongs to a browser installation, which can switch signed-in
-- profiles. Reassign the installation atomically through the caller's identity.
create or replace function public.register_fcm_token(
  p_token text,
  p_platform text
) returns void
language plpgsql
security definer
set search_path = '' as $$
declare
  v_profile_id uuid := (select auth.uid());
  v_token text := pg_catalog.btrim(coalesce(p_token, ''));
begin
  if v_profile_id is null then
    raise exception using
      errcode = '42501',
      message = 'Authentication required';
  end if;

  if public.current_role() is null then
    raise exception using
      errcode = '42501',
      message = 'A verified profile is required to register push notifications';
  end if;

  if pg_catalog.char_length(v_token) not between 1 and 512 then
    raise exception using
      errcode = '22023',
      message = 'FCM token must contain 1 to 512 characters';
  end if;

  if p_platform is null or p_platform not in ('web', 'android', 'ios') then
    raise exception using
      errcode = '22023',
      message = 'Unsupported push platform';
  end if;

  insert into public.fcm_token(profile_id, token, platform, updated_at)
  values (v_profile_id, v_token, p_platform, pg_catalog.now())
  on conflict (token) do update set
    profile_id = excluded.profile_id,
    platform = excluded.platform,
    updated_at = excluded.updated_at;
end;
$$;

comment on function public.register_fcm_token(text, text) is
  'Registers the caller-owned FCM installation and transfers a unique FID when the browser changes accounts.';

revoke all on function public.register_fcm_token(text, text)
  from public, anon, authenticated;
grant execute on function public.register_fcm_token(text, text)
  to authenticated;

revoke insert, update on public.fcm_token from authenticated;
grant select, delete on public.fcm_token to authenticated;
