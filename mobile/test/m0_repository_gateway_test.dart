import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wesbar/m0_repository.dart';

import 'support/supabase_test_harness.dart';

Map<String, dynamic> _residentRow({
  String id = 'resident-1',
  String name = 'Warga Demo',
  String status = 'menunggu',
}) => {
      'id': id,
      'full_name': name,
      'role': 'warga',
      'rt_id': 'rt-04',
      'unit_id': 'unit-12',
      'verification_status': status,
      'unit': {
        'nomor': '12',
        'jalan': {'nama': 'Jalan Melati'},
        'rt': {
          'kode': '04',
          'rw': {'kode': '02'},
        },
      },
    };

void main() {
  test('profile lookup maps resident fields and nested address', () async {
    final harness = SupabaseTestHarness(
      responder: (_) async => SupabaseTestHarness.jsonResponse(_residentRow(
        status: 'terverifikasi',
      )),
    );
    addTearDown(harness.close);
    await harness.signInAs('resident-1');

    final profile = await M0Repository(harness.client).getMyProfile();

    expect(profile, isNotNull);
    expect(profile!.id, 'resident-1');
    expect(profile.name, 'Warga Demo');
    expect(profile.role, 'warga');
    expect(profile.verificationStatus, 'terverifikasi');
    expect(profile.isVerified, isTrue);
    expect(profile.rtId, 'rt-04');
    expect(profile.unitId, 'unit-12');
    expect(profile.address, 'Jalan Melati No. 12 · RT 04 · RW 02');
    expect(
      harness.requests.last.url.path,
      '/rest/v1/profiles',
    );
    expect(harness.requests.last.url.queryParameters['id'], 'eq.resident-1');
  });

  test('profile lookup returns null without a session or without a row', () async {
    final harness = SupabaseTestHarness(
      responder: (_) async => SupabaseTestHarness.jsonResponse([]),
    );
    addTearDown(harness.close);
    final repository = M0Repository(harness.client);

    expect(await repository.getMyProfile(), isNull);
    expect(harness.requests, isEmpty);

    await harness.signInAs('resident-1');
    expect(await repository.getMyProfile(), isNull);
  });

  test('resident registration requires authentication', () async {
    final harness = SupabaseTestHarness();
    addTearDown(harness.close);

    await expectLater(
      M0Repository(harness.client).registerResident(
        name: 'Warga Demo',
        phone: '08123456789',
        rtCode: '04',
        jalanName: 'Jalan Melati',
        houseNumber: '12',
        consent: true,
      ),
      throwsA(isA<StateError>()),
    );
    expect(harness.requests, isEmpty);
  });

  test('resident registration requires explicit data consent', () async {
    final harness = SupabaseTestHarness();
    addTearDown(harness.close);
    await harness.signInAs('resident-1');

    await expectLater(
      M0Repository(harness.client).registerResident(
        name: 'Warga Demo',
        phone: '08123456789',
        rtCode: '04',
        jalanName: 'Jalan Melati',
        houseNumber: '12',
        consent: false,
      ),
      throwsA(isA<StateError>()),
    );
    expect(
      harness.requests.where((request) => request.url.path.startsWith('/rest/v1')),
      isEmpty,
    );
  });

  test('resident registration resolves and inserts trimmed address data', () async {
    final harness = SupabaseTestHarness(
      responder: (request) async {
        if (request.url.path == '/rest/v1/rpc/resolve_registration_unit') {
          return SupabaseTestHarness.jsonResponse([
            {'rt_id': 'rt-04', 'unit_id': 'unit-12'},
          ]);
        }
        return SupabaseTestHarness.emptyResponse(201);
      },
    );
    addTearDown(harness.close);
    await harness.signInAs('resident-1');

    await M0Repository(harness.client).registerResident(
      name: '  Warga Demo  ',
      phone: '  08123456789  ',
      rtCode: ' 04 ',
      jalanName: ' Jalan Melati ',
      houseNumber: ' 12 ',
      consent: true,
    );

    final rpcRequest = harness.requests.singleWhere(
      (request) => request.url.path == '/rest/v1/rpc/resolve_registration_unit',
    );
    expect(jsonDecode(rpcRequest.body), {
      'p_rt_code': '04',
      'p_jalan_name': 'Jalan Melati',
      'p_nomor': '12',
    });
    final insertRequest = harness.requests.singleWhere(
      (request) => request.url.path == '/rest/v1/profiles',
    );
    expect(insertRequest.method, 'POST');
    final inserted = jsonDecode(insertRequest.body) as Map<String, dynamic>;
    expect(inserted['id'], 'resident-1');
    expect(inserted['full_name'], 'Warga Demo');
    expect(inserted['phone'], '08123456789');
    expect(inserted['rt_id'], 'rt-04');
    expect(inserted['unit_id'], 'unit-12');
    expect(DateTime.parse(inserted['consented_at'] as String).isUtc, isTrue);
    expect(inserted.containsKey('role'), isFalse);
    expect(inserted.containsKey('verification_status'), isFalse);

    final noPhoneHarness = SupabaseTestHarness(
      responder: (request) async {
        if (request.url.path == '/rest/v1/rpc/resolve_registration_unit') {
          return SupabaseTestHarness.jsonResponse([
            {'rt_id': 'rt-04', 'unit_id': 'unit-13'},
          ]);
        }
        return SupabaseTestHarness.emptyResponse(201);
      },
    );
    addTearDown(noPhoneHarness.close);
    await noPhoneHarness.signInAs('resident-2');
    await M0Repository(noPhoneHarness.client).registerResident(
      name: 'Warga tanpa telepon',
      phone: '  ',
      rtCode: '04',
      jalanName: 'Jalan Melati',
      houseNumber: '13',
      consent: true,
    );
    final noPhoneInsert = noPhoneHarness.requests.singleWhere(
      (request) => request.url.path == '/rest/v1/profiles',
    );
    expect(
      (jsonDecode(noPhoneInsert.body) as Map<String, dynamic>)
          .containsKey('phone'),
      isFalse,
    );
  });

  test('resident registration rejects empty and malformed address results',
      () async {
    for (final result in [[], 'malformed response']) {
      final harness = SupabaseTestHarness(
        responder: (_) async => SupabaseTestHarness.jsonResponse(result),
      );
      addTearDown(harness.close);
      await harness.signInAs('resident-1');

      await expectLater(
        M0Repository(harness.client).registerResident(
          name: 'Warga Demo',
          phone: '',
          rtCode: '04',
          jalanName: 'Jalan Melati',
          houseNumber: '12',
          consent: true,
        ),
        throwsA(isA<StateError>()),
      );
      expect(
        harness.requests.where((request) => request.url.path == '/rest/v1/profiles'),
        isEmpty,
      );
    }
  });

  test('pending residents map nested addresses', () async {
    final harness = SupabaseTestHarness(
      responder: (_) async => SupabaseTestHarness.jsonResponse([
        _residentRow(id: 'resident-2', name: 'Ayu Demo'),
      ]),
    );
    addTearDown(harness.close);
    await harness.signInAs('rt-manager-1');

    final residents = await M0Repository(harness.client).pendingResidents('rt-04');

    expect(residents, hasLength(1));
    expect(residents.single.id, 'resident-2');
    expect(residents.single.name, 'Ayu Demo');
    expect(residents.single.address, 'Jalan Melati No. 12 · RT 04 · RW 02');
    expect(residents.single.isVerified, isFalse);
    final request = harness.requests.last;
    expect(request.url.path, '/rest/v1/profiles');
    expect(request.url.queryParameters['rt_id'], 'eq.rt-04');
    expect(request.url.queryParameters['role'], 'eq.warga');
    expect(request.url.queryParameters['verification_status'], 'eq.menunggu');
    expect(request.url.queryParameters['order'], 'full_name.desc.nullslast');
  });

  test('pending residents returns an empty list when no accounts are pending', () async {
    final harness = SupabaseTestHarness(
      responder: (_) async => SupabaseTestHarness.jsonResponse([]),
    );
    addTearDown(harness.close);
    await harness.signInAs('rt-manager-1');

    expect(await M0Repository(harness.client).pendingResidents('rt-04'), isEmpty);
  });

  test('resident verification updates status and rejects an empty update result',
      () async {
    final harness = SupabaseTestHarness(
      responder: (_) async => SupabaseTestHarness.jsonResponse([
        {'id': 'resident-2'},
      ]),
    );
    addTearDown(harness.close);
    final repository = M0Repository(harness.client);

    await repository.verifyResident(
      profileId: 'resident-2',
      rtId: 'rt-04',
      approve: true,
    );

    final request = harness.requests.single;
    expect(request.method, 'PATCH');
    expect(jsonDecode(request.body), {'verification_status': 'terverifikasi'});
    expect(request.url.queryParameters['id'], 'eq.resident-2');
    expect(request.url.queryParameters['rt_id'], 'eq.rt-04');
    expect(request.url.queryParameters['role'], 'eq.warga');
    expect(request.url.queryParameters['verification_status'], 'eq.menunggu');

    final rejectHarness = SupabaseTestHarness(
      responder: (_) async => SupabaseTestHarness.jsonResponse([
        {'id': 'resident-2'},
      ]),
    );
    addTearDown(rejectHarness.close);
    await M0Repository(rejectHarness.client).verifyResident(
      profileId: 'resident-2',
      rtId: 'rt-04',
      approve: false,
    );
    expect(
      jsonDecode(rejectHarness.requests.single.body),
      {'verification_status': 'ditolak'},
    );

    final emptyHarness = SupabaseTestHarness(
      responder: (_) async => SupabaseTestHarness.jsonResponse([]),
    );
    addTearDown(emptyHarness.close);
    await expectLater(
      M0Repository(emptyHarness.client).verifyResident(
        profileId: 'resident-2',
        rtId: 'rt-04',
        approve: false,
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('profile request errors propagate as PostgREST errors', () async {
    final harness = SupabaseTestHarness(
      responder: (_) async => SupabaseTestHarness.jsonResponse(
        {'message': 'database unavailable', 'code': 'XX000'},
        503,
      ),
    );
    addTearDown(harness.close);
    await harness.signInAs('resident-1');

    await expectLater(
      M0Repository(harness.client).getMyProfile(),
      throwsA(isA<PostgrestException>()),
    );
  });
}
