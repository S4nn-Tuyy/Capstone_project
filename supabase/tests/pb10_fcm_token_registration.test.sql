create extension if not exists pgtap with schema extensions;

begin;

select extensions.plan(9);

insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  (
    '51000000-0000-4000-8000-000000000001',
    'authenticated', 'authenticated', 'pb10-first@example.invalid', '', now(),
    '{}'::jsonb, '{}'::jsonb, now(), now()
  ),
  (
    '51000000-0000-4000-8000-000000000002',
    'authenticated', 'authenticated', 'pb10-second@example.invalid', '', now(),
    '{}'::jsonb, '{}'::jsonb, now(), now()
  ),
  (
    '51000000-0000-4000-8000-000000000003',
    'authenticated', 'authenticated', 'pb10-pending@example.invalid', '', now(),
    '{}'::jsonb, '{}'::jsonb, now(), now()
  );

insert into public.profiles (
  id, full_name, role, verification_status, consented_at
) values
  (
    '51000000-0000-4000-8000-000000000001',
    'PB10 First', 'admin', 'terverifikasi', now()
  ),
  (
    '51000000-0000-4000-8000-000000000002',
    'PB10 Second', 'admin', 'terverifikasi', now()
  ),
  (
    '51000000-0000-4000-8000-000000000003',
    'PB10 Pending', 'admin', 'menunggu', now()
  );

set local role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '51000000-0000-4000-8000-000000000001';

select public.register_fcm_token('pb10-shared-fid', 'web');
select extensions.is(
  (select profile_id from public.fcm_token where token = 'pb10-shared-fid'),
  '51000000-0000-4000-8000-000000000001'::uuid,
  'verified caller can register its FID'
);

set local request.jwt.claim.sub = '51000000-0000-4000-8000-000000000002';
select public.register_fcm_token('pb10-shared-fid', 'web');
select extensions.is(
  (select profile_id from public.fcm_token where token = 'pb10-shared-fid'),
  '51000000-0000-4000-8000-000000000002'::uuid,
  'registration transfers the FID to the currently authenticated profile'
);

set local request.jwt.claim.sub = '51000000-0000-4000-8000-000000000001';
select extensions.is(
  (select count(*) from public.fcm_token where token = 'pb10-shared-fid'),
  0::bigint,
  'the former profile can no longer read the transferred FID'
);

set local request.jwt.claim.sub = '51000000-0000-4000-8000-000000000002';
select extensions.is(
  (select count(*) from public.fcm_token where token = 'pb10-shared-fid'),
  1::bigint,
  'the new profile can read its registered FID'
);
select extensions.throws_ok(
  $$select public.register_fcm_token('  ', 'web')$$,
  '22023',
  'FCM token must contain 1 to 512 characters',
  'empty FIDs are rejected'
);
select extensions.throws_ok(
  $$select public.register_fcm_token('pb10-invalid-platform', 'desktop')$$,
  '22023',
  'Unsupported push platform',
  'unsupported platforms are rejected'
);

set local request.jwt.claim.sub = '51000000-0000-4000-8000-000000000003';
select extensions.throws_ok(
  $$select public.register_fcm_token('pb10-pending-fid', 'web')$$,
  '42501',
  'A verified profile is required to register push notifications',
  'unverified profiles cannot register push notifications'
);

set local request.jwt.claim.sub = '51000000-0000-4000-8000-000000000002';
select extensions.throws_ok(
  $$insert into public.fcm_token(profile_id, token, platform)
    values (auth.uid(), 'pb10-direct-insert', 'web')$$,
  '42501',
  'permission denied for table fcm_token',
  'authenticated clients cannot insert FCM rows directly'
);
select extensions.throws_ok(
  $$update public.fcm_token
    set token = 'pb10-direct-update'
    where token = 'pb10-shared-fid'$$,
  '42501',
  'permission denied for table fcm_token',
  'authenticated clients cannot update FCM rows directly'
);

reset role;
select * from extensions.finish();
rollback;
