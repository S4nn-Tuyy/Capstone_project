-- A reusable invitation can create one gate log per entry attempt.
alter table public.log_gerbang
  drop constraint if exists log_gerbang_undangan_id_key;

create index if not exists log_gerbang_undangan_waktu_idx
  on public.log_gerbang(undangan_id, created_at desc);

-- Security validates through the function below, not by listing active QR tokens.
drop policy if exists undangan_read on public.undangan_tamu;
create policy undangan_read on public.undangan_tamu
for select to authenticated using (
  tuan_rumah_id = (select auth.uid()) or
  public.current_role() = 'pengurus_rw' or
  (public.current_role() = 'pengurus_rt' and exists (
    select 1 from public.unit_rumah u
    where u.id = unit_id and u.rt_id = public.current_rt()
  ))
);

-- Validate the opaque QR token and write the gate decision atomically. The
-- function returns only the minimum details security needs at the gate.
create or replace function public.scan_guest_qr(
  p_token_qr uuid,
  p_local_uuid uuid
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_now timestamptz := pg_catalog.clock_timestamp();
  v_inv public.undangan_tamu%rowtype;
  v_log public.log_gerbang%rowtype;
  v_status text;
  v_message text;
  v_host_name text;
  v_unit_address text;
begin
  if auth.uid() is null or public.current_role() is distinct from 'security' then
    raise exception 'Hanya security terverifikasi yang dapat memindai QR';
  end if;
  if p_local_uuid is null then
    raise exception 'ID pemindaian wajib diisi';
  end if;

  -- A retry with the same local ID returns the original result instead of
  -- writing a second entry. The ID cannot be reused by another security user.
  select * into v_log
  from public.log_gerbang
  where local_uuid = p_local_uuid;
  if found then
    if v_log.security_id <> auth.uid() then
      raise exception 'ID pemindaian sudah digunakan';
    end if;
    if v_log.keputusan = 'diizinkan' and v_log.undangan_id is not null then
      select * into v_inv
      from public.undangan_tamu
      where id = v_log.undangan_id and token_qr = p_token_qr;
      if not found then
        raise exception 'ID pemindaian sudah digunakan untuk QR lain';
      end if;

      select p.full_name
      into v_host_name
      from public.profiles p
      where p.id = v_inv.tuan_rumah_id;

      select pg_catalog.concat_ws(
        ' · ',
        pg_catalog.concat(j.nama, ' No. ', u.nomor),
        pg_catalog.concat('RT ', rt.kode),
        pg_catalog.concat('RW ', rw.kode)
      )
      into v_unit_address
      from public.unit_rumah u
      join public.jalan j on j.id = u.jalan_id
      join public.rt rt on rt.id = u.rt_id
      join public.rw rw on rw.id = rt.rw_id
      where u.id = v_inv.unit_id;

      return pg_catalog.jsonb_build_object(
        'valid', true,
        'status', 'already_recorded',
        'message', 'Akses ini sudah tercatat sebelumnya.',
        'guest_name', v_inv.nama_tamu,
        'host_name', v_host_name,
        'unit_address', v_unit_address,
        'entry_at', v_log.masuk_at
      );
    end if;

    return pg_catalog.jsonb_build_object(
      'valid', false,
      'status', 'already_processed',
      'message', 'Pemindaian ini sudah diproses sebelumnya.'
    );
  end if;

  select * into v_inv
  from public.undangan_tamu
  where token_qr = p_token_qr;

  if not found then
    v_status := 'not_found';
    v_message := 'QR tidak dikenal.';
  elsif v_inv.dibatalkan_at is not null then
    v_status := 'cancelled';
    v_message := 'Undangan telah dibatalkan.';
  elsif v_now < v_inv.berlaku_mulai_at then
    v_status := 'not_started';
    v_message := 'Undangan belum berlaku.';
  elsif v_now > v_inv.berlaku_sampai_at then
    v_status := 'expired';
    v_message := 'Undangan sudah kedaluwarsa.';
  else
    v_status := 'valid';
  end if;

  if v_status <> 'valid' then
    insert into public.log_gerbang(local_uuid, security_id, keputusan)
    values (p_local_uuid, auth.uid(), 'ditolak')
    on conflict (local_uuid) do nothing;

    select * into v_log
    from public.log_gerbang
    where local_uuid = p_local_uuid;
    if v_log.security_id <> auth.uid() then
      raise exception 'ID pemindaian sudah digunakan';
    end if;

    return pg_catalog.jsonb_build_object(
      'valid', false,
      'status', v_status,
      'message', v_message
    );
  end if;

  select p.full_name
  into v_host_name
  from public.profiles p
  where p.id = v_inv.tuan_rumah_id;

  select pg_catalog.concat_ws(
    ' · ',
    pg_catalog.concat(j.nama, ' No. ', u.nomor),
    pg_catalog.concat('RT ', rt.kode),
    pg_catalog.concat('RW ', rw.kode)
  )
  into v_unit_address
  from public.unit_rumah u
  join public.jalan j on j.id = u.jalan_id
  join public.rt rt on rt.id = u.rt_id
  join public.rw rw on rw.id = rt.rw_id
  where u.id = v_inv.unit_id;

  insert into public.log_gerbang(
    local_uuid, undangan_id, unit_id, security_id, nama_tamu, keputusan
  ) values (
    p_local_uuid, v_inv.id, v_inv.unit_id, auth.uid(), v_inv.nama_tamu,
    'diizinkan'
  )
  on conflict (local_uuid) do nothing;

  select * into v_log
  from public.log_gerbang
  where local_uuid = p_local_uuid;
  if v_log.security_id <> auth.uid()
     or v_log.undangan_id is distinct from v_inv.id
     or v_log.keputusan <> 'diizinkan' then
    raise exception 'ID pemindaian sudah digunakan';
  end if;

  return pg_catalog.jsonb_build_object(
    'valid', true,
    'status', 'allowed',
    'message', 'QR valid. Akses masuk diizinkan.',
    'guest_name', v_inv.nama_tamu,
    'host_name', v_host_name,
    'unit_address', v_unit_address,
    'entry_at', v_log.masuk_at
  );
end;
$$;

revoke all on function public.scan_guest_qr(uuid, uuid)
  from public, anon, authenticated;
grant execute on function public.scan_guest_qr(uuid, uuid) to authenticated;
