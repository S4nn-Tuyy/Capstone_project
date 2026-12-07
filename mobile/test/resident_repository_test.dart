import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wesbar/resident_repository.dart';

import 'support/supabase_test_harness.dart';

Map<String, dynamic> _residentJson({
  String id = 'resident-1',
  Map<String, dynamic>? unit,
}) => {
      'id': id,
      'full_name': 'Ani Warga',
      'role': 'warga',
      'rt_id': 'rt-01',
      'unit_id': 'unit-7',
      'verification_status': 'terverifikasi',
      'unit': unit ??
          {
            'nomor': '07',
            'jalan': {'nama': 'Jalan Mawar'},
            'rt': {
              'kode': '05',
              'rw': {'kode': '02'},
            },
          },
    };

Map<String, dynamic> _houseJson({String id = 'unit-7'}) => {
      'id': id,
      'nomor': '07',
      'rt_id': 'rt-01',
      'jalan': {'nama': 'Jalan Mawar'},
      'rt': {
        'kode': '05',
        'rw': {'kode': '02'},
      },
    };

_requestFor(SupabaseTestHarness harness, String endpoint) =>
    harness.requests.singleWhere(
      (request) => request.url.path.endsWith('/rest/v1/$endpoint'),
    );

Map<String, dynamic> _requestBody(SupabaseTestHarness harness) =>
    Map<String, dynamic>.from(jsonDecode(_requestFor(harness, 'profiles').body) as Map);

void main() {
  group('SupabaseResidentManagementGateway', () {
    test('residents maps results and orders all residents by name', () async {
      final harness = SupabaseTestHarness(
        responder: (_) => SupabaseTestHarness.jsonResponse([
          _residentJson(),
          _residentJson(id: 'resident-2', unit: {}),
        ]),
      );
      addTearDown(harness.close);

      final residents = await SupabaseResidentManagementGateway(harness.client)
          .residents();

      expect(residents, hasLength(2));
      expect(residents.first.name, 'Ani Warga');
      expect(residents.first.address, 'Jalan Mawar · No. 07 · RT 05 · RW 02');
      expect(residents.last.address, 'Alamat belum tersedia');
      final request = _requestFor(harness, 'profiles');
      expect(request.method, 'GET');
      expect(request.url.queryParameters['role'], 'eq.warga');
      expect(request.url.queryParameters['order'],
          'full_name.desc.nullslast');
      expect(request.url.queryParameters, isNot(contains('rt_id')));
    });

    test('residents adds the RT filter when one is provided', () async {
      final harness = SupabaseTestHarness(
        responder: (_) => SupabaseTestHarness.jsonResponse([_residentJson()]),
      );
      addTearDown(harness.close);

      final residents = await SupabaseResidentManagementGateway(harness.client)
          .residents(rtId: 'rt-01');

      expect(residents.single.id, 'resident-1');
      final request = _requestFor(harness, 'profiles');
      expect(request.url.queryParameters['role'], 'eq.warga');
      expect(request.url.queryParameters['rt_id'], 'eq.rt-01');
      expect(request.url.queryParameters['order'],
          'full_name.desc.nullslast');
    });

    test('houses maps relations and orders all houses by RT then number',
        () async {
      final harness = SupabaseTestHarness(
        responder: (_) => SupabaseTestHarness.jsonResponse([_houseJson()]),
      );
      addTearDown(harness.close);

      final houses =
          await SupabaseResidentManagementGateway(harness.client).houses();

      expect(houses.single.label, 'Jalan Mawar No. 07 · RT 05 · RW 02');
      final request = _requestFor(harness, 'unit_rumah');
      expect(request.method, 'GET');
      expect(request.url.queryParameters['order'],
          'rt_id.desc.nullslast,nomor.desc.nullslast');
      expect(request.url.queryParameters, isNot(contains('rt_id')));
    });

    test('houses adds the RT filter and falls back for missing relations',
        () async {
      final harness = SupabaseTestHarness(
        responder: (_) => SupabaseTestHarness.jsonResponse([
          {
            'id': 'unit-8',
            'nomor': '08',
            'rt_id': 'rt-01',
          },
        ]),
      );
      addTearDown(harness.close);

      final houses = await SupabaseResidentManagementGateway(harness.client)
          .houses(rtId: 'rt-01');

      expect(houses.single.streetName, 'Jalan tidak diketahui');
      expect(houses.single.rtCode, '—');
      expect(houses.single.rwCode, '—');
      final request = _requestFor(harness, 'unit_rumah');
      expect(request.url.queryParameters['rt_id'], 'eq.rt-01');
      expect(request.url.queryParameters['order'], 'nomor.desc.nullslast');
    });

    test('resident and house reads return empty lists', () async {
      final harness = SupabaseTestHarness(
        responder: (_) => SupabaseTestHarness.jsonResponse([]),
      );
      addTearDown(harness.close);
      final gateway = SupabaseResidentManagementGateway(harness.client);

      expect(await gateway.residents(), isEmpty);
      expect(await gateway.residents(rtId: 'rt-01'), isEmpty);
      expect(await gateway.houses(), isEmpty);
      expect(await gateway.houses(rtId: 'rt-01'), isEmpty);
    });

    test('resident and house reads propagate server errors', () async {
      final harness = SupabaseTestHarness(
        responder: (_) => SupabaseTestHarness.jsonResponse({
          'code': 'XX000',
          'details': null,
          'hint': null,
          'message': 'read failed',
        }, 500),
      );
      addTearDown(harness.close);
      final gateway = SupabaseResidentManagementGateway(harness.client);

      await expectLater(
        gateway.residents(rtId: 'rt-01'),
        throwsA(isA<PostgrestException>()),
      );
      await expectLater(
        gateway.houses(rtId: 'rt-01'),
        throwsA(isA<PostgrestException>()),
      );
    });

    test('updateResident trims the name and scopes the update', () async {
      final harness = SupabaseTestHarness(
        responder: (_) => SupabaseTestHarness.jsonResponse([
          {'id': 'resident-1'},
        ]),
      );
      addTearDown(harness.close);
      const resident = ManagedResident(
        id: 'resident-1',
        name: 'Ani Warga',
        rtId: 'rt-old',
        unitId: 'unit-old',
        verificationStatus: 'terverifikasi',
        address: 'Alamat lama',
      );
      const house = ResidentHouse(
        id: 'unit-new',
        rtId: 'rt-new',
        rwCode: '02',
        rtCode: '06',
        streetName: 'Jalan Baru',
        number: '09',
      );

      await SupabaseResidentManagementGateway(harness.client).updateResident(
        resident: resident,
        name: '  Ani Baru  ',
        house: house,
      );

      final request = _requestFor(harness, 'profiles');
      expect(request.method, 'PATCH');
      expect(_requestBody(harness), {
        'full_name': 'Ani Baru',
        'unit_id': 'unit-new',
        'rt_id': 'rt-new',
      });
      expect(request.url.queryParameters['id'], 'eq.resident-1');
      expect(request.url.queryParameters['rt_id'], 'eq.rt-old');
      expect(request.url.queryParameters['role'], 'eq.warga');
    });

    test('updateResident throws when no row was changed', () async {
      final harness = SupabaseTestHarness(
        responder: (_) => SupabaseTestHarness.jsonResponse([]),
      );
      addTearDown(harness.close);

      await expectLater(
        SupabaseResidentManagementGateway(harness.client).updateResident(
          resident: const ManagedResident(
            id: 'resident-1',
            name: 'Ani Warga',
            rtId: 'rt-01',
            unitId: 'unit-7',
            verificationStatus: 'terverifikasi',
            address: 'Alamat',
          ),
          name: 'Ani Baru',
          house: const ResidentHouse(
            id: 'unit-8',
            rtId: 'rt-01',
            rwCode: '02',
            rtCode: '05',
            streetName: 'Jalan Mawar',
            number: '08',
          ),
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('updateResident propagates server errors', () async {
      final harness = SupabaseTestHarness(
        responder: (_) => SupabaseTestHarness.jsonResponse({
          'code': 'XX000',
          'details': null,
          'hint': null,
          'message': 'update failed',
        }, 500),
      );
      addTearDown(harness.close);

      await expectLater(
        SupabaseResidentManagementGateway(harness.client).updateResident(
          resident: const ManagedResident(
            id: 'resident-1',
            name: 'Ani Warga',
            rtId: 'rt-01',
            unitId: 'unit-7',
            verificationStatus: 'terverifikasi',
            address: 'Alamat',
          ),
          name: 'Ani Baru',
          house: const ResidentHouse(
            id: 'unit-8',
            rtId: 'rt-01',
            rwCode: '02',
            rtCode: '05',
            streetName: 'Jalan Mawar',
            number: '08',
          ),
        ),
        throwsA(isA<PostgrestException>()),
      );
    });
  });
}
