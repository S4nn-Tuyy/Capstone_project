create extension if not exists pgtap with schema extensions;

begin;

select extensions.plan(11);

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
) values (
  '90000000-0000-4000-8000-000000000001',
  'authenticated',
  'authenticated',
  'pb09-security@example.invalid',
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
) values (
  '90000000-0000-4000-8000-000000000001',
  'PB09 Security',
  'security',
  '10000000-0000-4000-8000-000000000001',
  '40000000-0000-4000-8000-000000000001',
  'terverifikasi',
  now()
);

insert into public.log_gerbang (
  id,
  local_uuid,
  unit_id,
  security_id,
  nama_tamu,
  keputusan,
  masuk_at,
  created_at,
  metode_pencatatan
) values
  (
    '91000000-0000-4000-8000-000000000001',
    '92000000-0000-4000-8000-000000000001',
    '40000000-0000-4000-8000-000000000001',
    '90000000-0000-4000-8000-000000000001',
    'Tamu lama PB09',
    'diizinkan',
    now() - interval '91 days',
    now() - interval '91 days',
    'manual'
  ),
  (
    '91000000-0000-4000-8000-000000000002',
    '92000000-0000-4000-8000-000000000002',
    '40000000-0000-4000-8000-000000000001',
    '90000000-0000-4000-8000-000000000001',
    'Tamu baru PB09',
    'diizinkan',
    now() - interval '89 days',
    now() - interval '89 days',
    'manual'
  ),
  (
    '91000000-0000-4000-8000-000000000003',
    '92000000-0000-4000-8000-000000000003',
    '40000000-0000-4000-8000-000000000001',
    '90000000-0000-4000-8000-000000000001',
    'Tamu QR lama PB09',
    'diizinkan',
    now() - interval '91 days',
    now() - interval '91 days',
    'qr'
  ),
  (
    '91000000-0000-4000-8000-000000000004',
    '92000000-0000-4000-8000-000000000004',
    '40000000-0000-4000-8000-000000000001',
    '90000000-0000-4000-8000-000000000001',
    'Tamu ditolak lama PB09',
    'ditolak',
    null,
    now() - interval '91 days',
    'manual'
  );

insert into public.log_gerbang_data_tamu (
  log_gerbang_id,
  nomor_telepon,
  plat_kendaraan
) values
  (
    '91000000-0000-4000-8000-000000000001',
    '081200000001',
    'B 1001 PB'
  ),
  (
    '91000000-0000-4000-8000-000000000002',
    '081200000002',
    'B 1002 PB'
  ),
  (
    '91000000-0000-4000-8000-000000000004',
    '081200000004',
    'B 1004 PB'
  );

select extensions.is(
  (
    select count(*)
    from cron.job
    where jobname = 'wesbar-manual-guest-retention'
  ),
  1::bigint,
  'exactly one manual guest retention job is scheduled'
);
select extensions.is(
  (
    select schedule
    from cron.job
    where jobname = 'wesbar-manual-guest-retention'
  ),
  '0 2 * * *'::text,
  'manual guest retention runs daily at 02:00 database time'
);

set local role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '90000000-0000-4000-8000-000000000001';

select extensions.throws_ok(
  $$select public.purge_expired_manual_gate_logs()$$,
  '42501',
  'permission denied for function purge_expired_manual_gate_logs',
  'authenticated users cannot invoke the destructive retention function'
);

reset role;

select extensions.is(
  public.purge_expired_manual_gate_logs(),
  2::bigint,
  'retention removes every expired manual record, regardless of decision'
);
select extensions.is(
  (
    select count(*)
    from public.log_gerbang
    where id = '91000000-0000-4000-8000-000000000001'
  ),
  0::bigint,
  'the expired allowed manual gate log is deleted'
);
select extensions.is(
  (
    select count(*)
    from public.log_gerbang
    where id = '91000000-0000-4000-8000-000000000004'
  ),
  0::bigint,
  'the expired denied manual gate log is deleted too'
);
select extensions.is(
  (
    select count(*)
    from public.log_gerbang_data_tamu
    where log_gerbang_id in (
      '91000000-0000-4000-8000-000000000001',
      '91000000-0000-4000-8000-000000000004'
    )
  ),
  0::bigint,
  'expired phone and plate details are cascade-deleted'
);
select extensions.is(
  (
    select count(*)
    from public.log_gerbang
    where id = '91000000-0000-4000-8000-000000000002'
  ),
  1::bigint,
  'manual guest records younger than 90 days are retained'
);
select extensions.is(
  (
    select count(*)
    from public.log_gerbang_data_tamu
    where log_gerbang_id = '91000000-0000-4000-8000-000000000002'
  ),
  1::bigint,
  'details for a retained manual record are preserved'
);
select extensions.is(
  (
    select count(*)
    from public.log_gerbang
    where id = '91000000-0000-4000-8000-000000000003'
  ),
  1::bigint,
  'expired QR gate records are not affected by manual retention'
);
select extensions.is(
  public.purge_expired_manual_gate_logs(),
  0::bigint,
  'the retention job is idempotent when no expired manual records remain'
);

select * from extensions.finish();
rollback;
