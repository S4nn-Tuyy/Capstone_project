create extension if not exists pgtap with schema extensions;

begin;

select extensions.plan(34);

set local request.jwt.claim.role = 'service_role';

insert into auth.users (
  id,
  aud,
  role,
  email,
  encrypted_password,
  email_confirmed_at,
  raw_app_meta_data,
  raw_user_meta_data,
  created_at,
  updated_at
) values
  (
    '50000000-0000-4000-8000-000000000001',
    'authenticated',
    'authenticated',
    'pb08-security@example.invalid',
    '',
    now(),
    '{}'::jsonb,
    '{}'::jsonb,
    now(),
    now()
  ),
  (
    '50000000-0000-4000-8000-000000000002',
    'authenticated',
    'authenticated',
    'pb08-resident@example.invalid',
    '',
    now(),
    '{}'::jsonb,
    '{}'::jsonb,
    now(),
    now()
  ),
  (
    '50000000-0000-4000-8000-000000000003',
    'authenticated',
    'authenticated',
    'pb08-rt@example.invalid',
    '',
    now(),
    '{}'::jsonb,
    '{}'::jsonb,
    now(),
    now()
  ),
  (
    '50000000-0000-4000-8000-000000000004',
    'authenticated',
    'authenticated',
    'pb08-rw@example.invalid',
    '',
    now(),
    '{}'::jsonb,
    '{}'::jsonb,
    now(),
    now()
  );

insert into public.profiles (
  id,
  full_name,
  role,
  rt_id,
  unit_id,
  verification_status,
  consented_at
) values
  (
    '50000000-0000-4000-8000-000000000001',
    'PB08 Security',
    'security',
    '10000000-0000-4000-8000-000000000001',
    '40000000-0000-4000-8000-000000000001',
    'terverifikasi',
    now()
  ),
  (
    '50000000-0000-4000-8000-000000000002',
    'PB08 Warga',
    'warga',
    '10000000-0000-4000-8000-000000000001',
    '40000000-0000-4000-8000-000000000001',
    'terverifikasi',
    now()
  ),
  (
    '50000000-0000-4000-8000-000000000003',
    'PB08 Pengurus RT',
    'pengurus_rt',
    '10000000-0000-4000-8000-000000000001',
    null,
    'terverifikasi',
    now()
  ),
  (
    '50000000-0000-4000-8000-000000000004',
    'PB08 Pengurus RW',
    'pengurus_rw',
    '10000000-0000-4000-8000-000000000001',
    null,
    'terverifikasi',
    now()
  );

set local role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '50000000-0000-4000-8000-000000000001';

select extensions.ok(
  exists (
    select 1
    from public.list_gate_destinations() d
    where d.unit_id = '40000000-0000-4000-8000-000000000001'
      and d.address <> ''
  ),
  'verified security can list gate destinations'
);

select pg_catalog.set_config(
  'test.pb08_allowed_log_id',
  public.record_manual_gate_entry(
    '60000000-0000-4000-8000-000000000001',
    '40000000-0000-4000-8000-000000000001',
    '  Tamu PB08 Diizinkan  ',
    '081234567890',
    'wxb 1234',
    'diizinkan'::public.keputusan_akses
  )::text,
  true
);

select extensions.ok(
  pg_catalog.current_setting('test.pb08_allowed_log_id', true) <> '',
  'verified security can record a manual guest entry'
);
select extensions.is(
  (
    select l.nama_tamu
    from public.list_manual_gate_logs() l
    where l.log_id = pg_catalog.current_setting('test.pb08_allowed_log_id')::uuid
  ),
  'Tamu PB08 Diizinkan'::text,
  'security can read the manual guest name'
);
select extensions.is(
  (
    select l.nomor_telepon
    from public.list_manual_gate_logs() l
    where l.log_id = pg_catalog.current_setting('test.pb08_allowed_log_id')::uuid
  ),
  '081234567890'::text,
  'security can read the guest phone number'
);
select extensions.is(
  (
    select l.plat_kendaraan
    from public.list_manual_gate_logs() l
    where l.log_id = pg_catalog.current_setting('test.pb08_allowed_log_id')::uuid
  ),
  'WXB 1234'::text,
  'security can read the normalized vehicle plate'
);
select extensions.is(
  (
    select l.keputusan::text
    from public.list_manual_gate_logs() l
    where l.log_id = pg_catalog.current_setting('test.pb08_allowed_log_id')::uuid
  ),
  'diizinkan'::text,
  'security can read the access decision'
);

select pg_catalog.set_config(
  'test.pb08_exit_at',
  public.record_manual_gate_exit(
    pg_catalog.current_setting('test.pb08_allowed_log_id')::uuid
  )::text,
  true
);
select extensions.ok(
  pg_catalog.current_setting('test.pb08_exit_at', true) <> '',
  'verified security can record guest exit'
);
select extensions.ok(
  (
    select l.keluar_at >= l.masuk_at
    from public.list_manual_gate_logs() l
    where l.log_id = pg_catalog.current_setting('test.pb08_allowed_log_id')::uuid
  ),
  'the recorded exit follows the allowed entry'
);

select pg_catalog.set_config(
  'test.pb08_denied_log_id',
  public.record_manual_gate_entry(
    '60000000-0000-4000-8000-000000000002',
    '40000000-0000-4000-8000-000000000001',
    'Tamu PB08 Ditolak',
    '081234567891',
    'B 4321 XYZ',
    'ditolak'::public.keputusan_akses
  )::text,
  true
);
select extensions.ok(
  pg_catalog.current_setting('test.pb08_denied_log_id', true) <> '',
  'verified security can record a denied guest entry'
);
select extensions.is(
  (
    select l.keputusan::text
    from public.list_manual_gate_logs() l
    where l.log_id = pg_catalog.current_setting('test.pb08_denied_log_id')::uuid
  ),
  'ditolak'::text,
  'the denied guest decision is retained'
);
select extensions.ok(
  (
    select l.masuk_at is null
    from public.list_manual_gate_logs() l
    where l.log_id = pg_catalog.current_setting('test.pb08_denied_log_id')::uuid
  ),
  'a denied guest has no entry timestamp'
);
select extensions.throws_ok(
  $$select public.record_manual_gate_exit(
      pg_catalog.current_setting('test.pb08_denied_log_id')::uuid
    )$$,
  'P0001',
  'Log tamu tidak ditemukan, tidak diizinkan, atau sudah ditutup',
  'a denied guest cannot be recorded as exiting'
);
select extensions.ok(
  (
    select l.keluar_at is null
    from public.list_manual_gate_logs() l
    where l.log_id = pg_catalog.current_setting('test.pb08_denied_log_id')::uuid
  ),
  'a denied guest remains without an exit timestamp'
);

select extensions.throws_ok(
  $$insert into public.log_gerbang (
      local_uuid, unit_id, security_id, nama_tamu, keputusan, masuk_at,
      metode_pencatatan
    ) values (
      '60000000-0000-4000-8000-000000000003',
      '40000000-0000-4000-8000-000000000001',
      auth.uid(),
      'Direct insert attempt',
      'diizinkan',
      now(),
      'manual'
    )$$,
  '42501',
  'permission denied for table log_gerbang',
  'authenticated cannot insert directly into gate logs'
);
select extensions.throws_ok(
  $$update public.log_gerbang
    set keputusan = 'ditolak'
    where id = pg_catalog.current_setting('test.pb08_allowed_log_id')::uuid$$,
  '42501',
  'permission denied for table log_gerbang',
  'authenticated cannot update gate logs directly'
);
select extensions.throws_ok(
  $$delete from public.log_gerbang
    where id = pg_catalog.current_setting('test.pb08_allowed_log_id')::uuid$$,
  '42501',
  'permission denied for table log_gerbang',
  'authenticated cannot delete gate logs directly'
);

set local request.jwt.claim.sub = '50000000-0000-4000-8000-000000000002';

select extensions.is(
  (select count(*) from public.log_gerbang l
   where l.id = pg_catalog.current_setting('test.pb08_allowed_log_id')::uuid),
  0::bigint,
  'resident cannot read a manual gate log'
);
select extensions.is(
  (select count(*) from public.log_gerbang_data_tamu d
   where d.log_gerbang_id = pg_catalog.current_setting('test.pb08_allowed_log_id')::uuid),
  0::bigint,
  'resident cannot read guest contact or plate details'
);
select extensions.throws_ok(
  $$select * from public.list_gate_destinations()$$,
  'P0001',
  'Hanya security terverifikasi yang dapat melihat tujuan gerbang',
  'resident cannot call the destination RPC'
);
select extensions.throws_ok(
  $$select * from public.list_manual_gate_logs()$$,
  'P0001',
  'Hanya security terverifikasi yang dapat melihat log tamu manual',
  'resident cannot call the manual-log RPC'
);
select extensions.throws_ok(
  $$select public.record_manual_gate_entry(
      '70000000-0000-4000-8000-000000000001',
      '40000000-0000-4000-8000-000000000001',
      'Unauthorized resident entry',
      '081234567892',
      'B 9999 ABC',
      'diizinkan'::public.keputusan_akses
    )$$,
  'P0001',
  'Hanya security terverifikasi yang dapat mencatat tamu',
  'resident cannot call the manual-entry RPC'
);
select extensions.throws_ok(
  $$select public.record_manual_gate_exit(
      pg_catalog.current_setting('test.pb08_allowed_log_id')::uuid
    )$$,
  'P0001',
  'Hanya security terverifikasi yang dapat mencatat waktu keluar',
  'resident cannot call the manual-exit RPC'
);

set local request.jwt.claim.sub = '50000000-0000-4000-8000-000000000003';

select extensions.is(
  (select count(*) from public.log_gerbang l
   where l.id = pg_catalog.current_setting('test.pb08_allowed_log_id')::uuid),
  0::bigint,
  'RT staff cannot read a manual gate log'
);
select extensions.is(
  (select count(*) from public.log_gerbang_data_tamu d
   where d.log_gerbang_id = pg_catalog.current_setting('test.pb08_allowed_log_id')::uuid),
  0::bigint,
  'RT staff cannot read guest contact or plate details'
);
select extensions.throws_ok(
  $$select * from public.list_gate_destinations()$$,
  'P0001',
  'Hanya security terverifikasi yang dapat melihat tujuan gerbang',
  'RT staff cannot call the destination RPC'
);
select extensions.throws_ok(
  $$select * from public.list_manual_gate_logs()$$,
  'P0001',
  'Hanya security terverifikasi yang dapat melihat log tamu manual',
  'RT staff cannot call the manual-log RPC'
);
select extensions.throws_ok(
  $$select public.record_manual_gate_entry(
      '70000000-0000-4000-8000-000000000002',
      '40000000-0000-4000-8000-000000000001',
      'Unauthorized RT entry',
      '081234567893',
      'B 9998 ABC',
      'diizinkan'::public.keputusan_akses
    )$$,
  'P0001',
  'Hanya security terverifikasi yang dapat mencatat tamu',
  'RT staff cannot call the manual-entry RPC'
);
select extensions.throws_ok(
  $$select public.record_manual_gate_exit(
      pg_catalog.current_setting('test.pb08_allowed_log_id')::uuid
    )$$,
  'P0001',
  'Hanya security terverifikasi yang dapat mencatat waktu keluar',
  'RT staff cannot call the manual-exit RPC'
);

set local request.jwt.claim.sub = '50000000-0000-4000-8000-000000000004';

select extensions.is(
  (select count(*) from public.log_gerbang l
   where l.id = pg_catalog.current_setting('test.pb08_allowed_log_id')::uuid),
  0::bigint,
  'RW staff cannot read a manual gate log'
);
select extensions.is(
  (select count(*) from public.log_gerbang_data_tamu d
   where d.log_gerbang_id = pg_catalog.current_setting('test.pb08_allowed_log_id')::uuid),
  0::bigint,
  'RW staff cannot read guest contact or plate details'
);
select extensions.throws_ok(
  $$select * from public.list_gate_destinations()$$,
  'P0001',
  'Hanya security terverifikasi yang dapat melihat tujuan gerbang',
  'RW staff cannot call the destination RPC'
);
select extensions.throws_ok(
  $$select * from public.list_manual_gate_logs()$$,
  'P0001',
  'Hanya security terverifikasi yang dapat melihat log tamu manual',
  'RW staff cannot call the manual-log RPC'
);
select extensions.throws_ok(
  $$select public.record_manual_gate_entry(
      '70000000-0000-4000-8000-000000000003',
      '40000000-0000-4000-8000-000000000001',
      'Unauthorized RW entry',
      '081234567894',
      'B 9997 ABC',
      'diizinkan'::public.keputusan_akses
    )$$,
  'P0001',
  'Hanya security terverifikasi yang dapat mencatat tamu',
  'RW staff cannot call the manual-entry RPC'
);
select extensions.throws_ok(
  $$select public.record_manual_gate_exit(
      pg_catalog.current_setting('test.pb08_allowed_log_id')::uuid
    )$$,
  'P0001',
  'Hanya security terverifikasi yang dapat mencatat waktu keluar',
  'RW staff cannot call the manual-exit RPC'
);

reset role;
select * from extensions.finish();
rollback;
