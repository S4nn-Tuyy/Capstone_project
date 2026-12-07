import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wesbar/emergency_contact_repository.dart';
import 'package:wesbar/m0_repository.dart';

import 'support/supabase_test_harness.dart';

const _rtManager = ResidentProfile(
  id: 'manager-1',
  name: 'Pengurus RT',
  role: 'pengurus_rt',
  verificationStatus: 'terverifikasi',
  rtId: 'rt-01',
);

int _restRequestCount(SupabaseTestHarness harness) => harness.requests
    .where((request) => request.url.path.startsWith('/rest/v1/'))
    .length;

void main() {
  test('management methods reject missing, mismatched and unauthorized sessions',
      () async {
    final harness = SupabaseTestHarness();
    addTearDown(harness.close);
    final gateway = SupabaseEmergencyContactManagementGateway(harness.client);

    await expectLater(gateway.contacts(_rtManager), throwsA(isA<StateError>()));
    await expectLater(
      gateway.save(profile: _rtManager, name: 'Pos RT', phone: '0800'),
      throwsA(isA<StateError>()),
    );
    await expectLater(
      gateway.setActive(
        profile: _rtManager,
        contactId: 'contact-1',
        active: false,
      ),
      throwsA(isA<StateError>()),
    );
    expect(_restRequestCount(harness), 0);

    await harness.signInAs('manager-1');
    const wrongSession = ResidentProfile(
      id: 'another-user',
      name: 'Pengurus RT',
      role: 'pengurus_rt',
      verificationStatus: 'terverifikasi',
      rtId: 'rt-01',
    );
    const wrongRole = ResidentProfile(
      id: 'manager-1',
      name: 'Warga',
      role: 'warga',
      verificationStatus: 'terverifikasi',
      rtId: 'rt-01',
    );
    const noRt = ResidentProfile(
      id: 'manager-1',
      name: 'Pengurus RT',
      role: 'pengurus_rt',
      verificationStatus: 'terverifikasi',
    );

    await expectLater(gateway.contacts(wrongSession), throwsA(isA<StateError>()));
    await expectLater(gateway.contacts(wrongRole), throwsA(isA<StateError>()));
    await expectLater(gateway.contacts(noRt), throwsA(isA<StateError>()));
    expect(_restRequestCount(harness), 0);
  });

  test('contacts query the manager RT and map returned rows', () async {
    final harness = SupabaseTestHarness(
      responder: (_) async => SupabaseTestHarness.jsonResponse([
        {
          'id': 'contact-1',
          'nama': 'Pos RT',
          'nomor_telepon': '0800000000',
          'jenis': 'keamanan',
          'aktif': true,
        },
      ]),
    );
    addTearDown(harness.close);
    await harness.signInAs(_rtManager.id);
    final gateway = SupabaseEmergencyContactManagementGateway(harness.client);

    final contacts = await gateway.contacts(_rtManager);

    expect(contacts, hasLength(1));
    expect(contacts.single.name, 'Pos RT');
    expect(contacts.single.phone, '0800000000');
    expect(contacts.single.type, 'keamanan');
    expect(contacts.single.active, isTrue);
    final request = harness.requests.singleWhere(
      (request) => request.url.path == '/rest/v1/kontak_darurat',
    );
    expect(request.method, 'GET');
    expect(request.url.queryParameters['rt_id'], 'eq.rt-01');
    expect(request.url.queryParameters['order'], 'nama.desc.nullslast');
  });

  test('save inserts normalized contact values and RT ownership', () async {
    final harness = SupabaseTestHarness(
      responder: (_) async => SupabaseTestHarness.emptyResponse(),
    );
    addTearDown(harness.close);
    await harness.signInAs(_rtManager.id);
    final gateway = SupabaseEmergencyContactManagementGateway(harness.client);

    await gateway.save(
      profile: _rtManager,
      name: '  Pos RT  ',
      phone: ' 0800000000 ',
    );

    final request = harness.requests.singleWhere(
      (request) => request.url.path == '/rest/v1/kontak_darurat',
    );
    expect(request.method, 'POST');
    expect(jsonDecode(request.body), {
      'nama': 'Pos RT',
      'nomor_telepon': '0800000000',
      'jenis': null,
      'rt_id': 'rt-01',
    });
  });

  test('save updates a contact only within the manager RT', () async {
    final harness = SupabaseTestHarness(
      responder: (_) async =>
          SupabaseTestHarness.jsonResponse({'id': 'contact-1'}),
    );
    addTearDown(harness.close);
    await harness.signInAs(_rtManager.id);
    final gateway = SupabaseEmergencyContactManagementGateway(harness.client);

    await gateway.save(
      profile: _rtManager,
      contactId: 'contact-1',
      name: ' Pos Keamanan ',
      phone: ' 0812345678 ',
      type: 'keamanan',
    );

    final request = harness.requests.singleWhere(
      (request) => request.url.path == '/rest/v1/kontak_darurat',
    );
    expect(request.method, 'PATCH');
    expect(request.url.queryParameters['id'], 'eq.contact-1');
    expect(request.url.queryParameters['rt_id'], 'eq.rt-01');
    expect(jsonDecode(request.body), {
      'nama': 'Pos Keamanan',
      'nomor_telepon': '0812345678',
      'jenis': 'keamanan',
    });
  });

  test('save rejects empty fields and unsupported contact types before requests',
      () async {
    final harness = SupabaseTestHarness();
    addTearDown(harness.close);
    await harness.signInAs(_rtManager.id);
    final gateway = SupabaseEmergencyContactManagementGateway(harness.client);

    await expectLater(
      gateway.save(profile: _rtManager, name: '  ', phone: '0800'),
      throwsArgumentError,
    );
    await expectLater(
      gateway.save(profile: _rtManager, name: 'Pos RT', phone: '  '),
      throwsArgumentError,
    );
    await expectLater(
      gateway.save(
        profile: _rtManager,
        name: 'Pos RT',
        phone: '0800',
        type: 'unknown',
      ),
      throwsArgumentError,
    );

    expect(_restRequestCount(harness), 0);
  });

  test('setActive writes both active states for the matching RT contact',
      () async {
    final harness = SupabaseTestHarness(
      responder: (_) async =>
          SupabaseTestHarness.jsonResponse({'id': 'contact-1'}),
    );
    addTearDown(harness.close);
    await harness.signInAs(_rtManager.id);
    final gateway = SupabaseEmergencyContactManagementGateway(harness.client);

    for (final active in [false, true]) {
      await gateway.setActive(
        profile: _rtManager,
        contactId: 'contact-1',
        active: active,
      );
    }

    final requests = harness.requests
        .where((request) => request.url.path == '/rest/v1/kontak_darurat')
        .toList();
    expect(requests, hasLength(2));
    for (var index = 0; index < requests.length; index++) {
      expect(requests[index].method, 'PATCH');
      expect(requests[index].url.queryParameters['id'], 'eq.contact-1');
      expect(requests[index].url.queryParameters['rt_id'], 'eq.rt-01');
      expect(jsonDecode(requests[index].body), {'aktif': index == 1});
    }
  });

  test('save and setActive report contacts that update zero rows', () async {
    final harness = SupabaseTestHarness(
      responder: (_) async => SupabaseTestHarness.jsonResponse(null),
    );
    addTearDown(harness.close);
    await harness.signInAs(_rtManager.id);
    final gateway = SupabaseEmergencyContactManagementGateway(harness.client);

    await expectLater(
      gateway.save(
        profile: _rtManager,
        contactId: 'missing-contact',
        name: 'Pos RT',
        phone: '0800',
      ),
      throwsA(isA<StateError>()),
    );
    await expectLater(
      gateway.setActive(
        profile: _rtManager,
        contactId: 'missing-contact',
        active: false,
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('contact queries propagate Supabase HTTP errors', () async {
    final harness = SupabaseTestHarness(
      responder: (_) async => SupabaseTestHarness.jsonResponse(
        {'message': 'database unavailable', 'code': 'XX000'},
        500,
      ),
    );
    addTearDown(harness.close);
    await harness.signInAs(_rtManager.id);
    final gateway = SupabaseEmergencyContactManagementGateway(harness.client);

    await expectLater(
      gateway.contacts(_rtManager),
      throwsA(isA<PostgrestException>()),
    );
  });
}
