-- Manual gate entries capture only the fields required by PB-08. Contact and
-- plate details are isolated from the broadly readable gate-log rows.
alter table public.log_gerbang
  add column metode_pencatatan text not null default 'qr';

alter table public.log_gerbang
  add constraint log_gerbang_metode_check
    check (metode_pencatatan in ('qr', 'manual')),
  add constraint log_gerbang_manual_check
    check (
      metode_pencatatan <> 'manual' or (
        undangan_id is null and
        unit_id is not null and
        nullif(pg_catalog.btrim(nama_tamu), '') is not null
      )
    );

create table public.log_gerbang_data_tamu (
  log_gerbang_id uuid primary key
    references public.log_gerbang(id) on delete cascade,
  nomor_telepon text not null
    check (length(pg_catalog.btrim(nomor_telepon)) between 1 and 32),
  plat_kendaraan text not null
    check (length(pg_catalog.btrim(plat_kendaraan)) between 1 and 24)
);

alter table public.log_gerbang_data_tamu enable row level security;
revoke all on public.log_gerbang_data_tamu from public, anon, authenticated;
grant select on public.log_gerbang_data_tamu to authenticated;
create policy log_gerbang_data_tamu_security_read
  on public.log_gerbang_data_tamu for select to authenticated
  using (public.current_role() in ('security', 'admin'));

-- Do not expose manual visitors' names, addresses, or decisions to resident,
-- RT, or RW clients; their aggregate reporting belongs in a separate view/RPC.
drop policy if exists gerbang_read on public.log_gerbang;
create policy gerbang_read on public.log_gerbang for select to authenticated using (
  public.current_role() = 'security' or
  (
    metode_pencatatan = 'qr' and (
      public.current_role() = 'pengurus_rw' or
      unit_id = public.current_unit() or
      (public.current_role() = 'pengurus_rt' and exists (
        select 1 from public.unit_rumah u
        where u.id = unit_id and u.rt_id = public.current_rt()
      ))
    )
  )
);

-- All gate-log writes go through trusted functions so a manual log and its
-- restricted contact/plate record are committed atomically.
revoke insert, update, delete on public.log_gerbang from authenticated;
drop policy if exists gerbang_security_insert on public.log_gerbang;
drop policy if exists gerbang_security_update on public.log_gerbang;

create or replace function public.list_gate_destinations()
returns table(unit_id uuid, address text)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null or public.current_role() is distinct from 'security' then
    raise exception 'Hanya security terverifikasi yang dapat melihat tujuan gerbang';
  end if;

  return query
  select
    u.id,
    pg_catalog.concat_ws(
      ' · ',
      pg_catalog.concat(j.nama, ' No. ', u.nomor),
      pg_catalog.concat('RT ', rt.kode),
      pg_catalog.concat('RW ', rw.kode)
    )
  from public.unit_rumah u
  join public.jalan j on j.id = u.jalan_id
  join public.rt rt on rt.id = u.rt_id
  join public.rw rw on rw.id = rt.rw_id
  order by j.nama, u.nomor;
end;
$$;

create or replace function public.list_manual_gate_logs()
returns table(
  log_id uuid,
  nama_tamu text,
  nomor_telepon text,
  plat_kendaraan text,
  tujuan text,
  keputusan public.keputusan_akses,
  masuk_at timestamptz,
  keluar_at timestamptz,
  created_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null or public.current_role() is distinct from 'security' then
    raise exception 'Hanya security terverifikasi yang dapat melihat log tamu manual';
  end if;

  return query
  select
    l.id,
    l.nama_tamu,
    d.nomor_telepon,
    d.plat_kendaraan,
    pg_catalog.concat_ws(
      ' · ',
      pg_catalog.concat(j.nama, ' No. ', u.nomor),
      pg_catalog.concat('RT ', rt.kode),
      pg_catalog.concat('RW ', rw.kode)
    ),
    l.keputusan,
    l.masuk_at,
    l.keluar_at,
    l.created_at
  from public.log_gerbang l
  join public.log_gerbang_data_tamu d on d.log_gerbang_id = l.id
  join public.unit_rumah u on u.id = l.unit_id
  join public.jalan j on j.id = u.jalan_id
  join public.rt rt on rt.id = u.rt_id
  join public.rw rw on rw.id = rt.rw_id
  where l.metode_pencatatan = 'manual'
  order by l.created_at desc
  limit 100;
end;
$$;

create or replace function public.record_manual_gate_entry(
  p_local_uuid uuid,
  p_unit_id uuid,
  p_guest_name text,
  p_phone text,
  p_plate text,
  p_decision public.keputusan_akses
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_log_id uuid;
  v_now timestamptz := pg_catalog.clock_timestamp();
  v_name text := pg_catalog.btrim(p_guest_name);
  v_phone text := pg_catalog.btrim(p_phone);
  v_plate text := pg_catalog.upper(pg_catalog.btrim(p_plate));
begin
  if auth.uid() is null or public.current_role() is distinct from 'security' then
    raise exception 'Hanya security terverifikasi yang dapat mencatat tamu';
  end if;
  if p_local_uuid is null then
    raise exception 'ID pencatatan wajib diisi';
  end if;
  if v_name is null or v_name = '' or pg_catalog.length(v_name) > 120 then
    raise exception 'Nama tamu wajib diisi dan maksimal 120 karakter';
  end if;
  if v_phone is null or v_phone = '' or pg_catalog.length(v_phone) > 32 then
    raise exception 'Nomor HP wajib diisi dan maksimal 32 karakter';
  end if;
  if v_plate is null or v_plate = '' or pg_catalog.length(v_plate) > 24 then
    raise exception 'Plat kendaraan wajib diisi dan maksimal 24 karakter';
  end if;
  if p_decision is null or p_decision not in ('diizinkan', 'ditolak') then
    raise exception 'Keputusan akses harus diizinkan atau ditolak';
  end if;
  if not exists (
    select 1 from public.unit_rumah u where u.id = p_unit_id
  ) then
    raise exception 'Tujuan rumah tidak ditemukan';
  end if;

  insert into public.log_gerbang(
    local_uuid,
    unit_id,
    security_id,
    nama_tamu,
    keputusan,
    masuk_at,
    metode_pencatatan
  ) values (
    p_local_uuid,
    p_unit_id,
    auth.uid(),
    v_name,
    p_decision,
    case when p_decision = 'diizinkan' then v_now else null end,
    'manual'
  ) returning id into v_log_id;

  insert into public.log_gerbang_data_tamu(
    log_gerbang_id, nomor_telepon, plat_kendaraan
  ) values (v_log_id, v_phone, v_plate);

  return v_log_id;
end;
$$;

create or replace function public.record_manual_gate_exit(p_log_id uuid)
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_exited_at timestamptz;
begin
  if auth.uid() is null or public.current_role() is distinct from 'security' then
    raise exception 'Hanya security terverifikasi yang dapat mencatat waktu keluar';
  end if;
  if p_log_id is null then
    raise exception 'ID log gerbang wajib diisi';
  end if;

  update public.log_gerbang l
  set keluar_at = pg_catalog.clock_timestamp()
  where l.id = p_log_id
    and l.metode_pencatatan = 'manual'
    and l.keputusan = 'diizinkan'
    and l.keluar_at is null
  returning l.keluar_at into v_exited_at;

  if v_exited_at is null then
    raise exception 'Log tamu tidak ditemukan, tidak diizinkan, atau sudah ditutup';
  end if;
  return v_exited_at;
end;
$$;

revoke all on function public.list_gate_destinations() from public, anon, authenticated;
revoke all on function public.list_manual_gate_logs() from public, anon, authenticated;
revoke all on function public.record_manual_gate_entry(uuid, uuid, text, text, text, public.keputusan_akses)
  from public, anon, authenticated;
revoke all on function public.record_manual_gate_exit(uuid) from public, anon, authenticated;
grant execute on function public.list_gate_destinations() to authenticated;
grant execute on function public.list_manual_gate_logs() to authenticated;
grant execute on function public.record_manual_gate_entry(uuid, uuid, text, text, text, public.keputusan_akses)
  to authenticated;
grant execute on function public.record_manual_gate_exit(uuid) to authenticated;
