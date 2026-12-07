import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:wesbar/m0_repository.dart';
import 'package:wesbar/manual_gate_log_repository.dart';

import 'support/supabase_test_harness.dart';

const _security = ResidentProfile(
  id: 'security-1',
  name: 'Security Uji',
  role: 'security',
  verificationStatus: 'terverifikasi',
);

Map<String, dynamic> _entryJson() => {
      'log_id': 'log-1',
      'nama_tamu': 'Tamu Uji',
      'nomor_telepon': '08123456789',
      'plat_kendaraan': 'D 1234 AB',
      'tujuan': 'Jalan Contoh No. 02 · RT DEMO-01 · RW 05',
      'keputusan': 'diizinkan',
      'masuk_at': '2026-12-05T09:00:00Z',
      'keluar_at': null,
      'created_at': '2026-12-05T09:00:00Z',
    };

http.Request _rpcRequest(SupabaseTestHarness harness, String name) =>
    harness.requests.singleWhere(
      (request) => request.url.path.endsWith('/rest/v1/rpc/$name'),
    );

Map<String, dynamic> _rpcBody(SupabaseTestHarness harness, String name) =>
    Map<String, dynamic>.from(
        jsonDecode(_rpcRequest(harness, name).body) as Map);

void main() {
  group('SupabaseManualGateGateway', () {
    test('gate operations require the matching verified security session',
        () async {
      final harness = SupabaseTestHarness();
      addTearDown(harness.close);
      final gateway = SupabaseManualGateGateway(harness.client);

      await expectLater(
          gateway.destinations(_security), throwsA(isA<StateError>()));
      await harness.signInAs('another-security');
      harness.requests.clear();
      await expectLater(gateway.entries(_security), throwsA(isA<StateError>()));
      await expectLater(
        gateway.recordExit(profile: _security, entryId: 'log-1'),
        throwsA(isA<StateError>()),
      );
      expect(harness.requests, isEmpty);

      await harness.signInAs(_security.id);
      harness.requests.clear();
      const unverified = ResidentProfile(
        id: 'security-1',
        name: 'Security Uji',
        role: 'security',
        verificationStatus: 'menunggu',
      );
      await expectLater(
          gateway.destinations(unverified), throwsA(isA<StateError>()));
      expect(harness.requests, isEmpty);
    });

    test('destinations and manual entries map RPC responses', () async {
      final harness = SupabaseTestHarness(
        responder: (request) {
          if (request.url.path.endsWith('/rpc/list_gate_destinations')) {
            return SupabaseTestHarness.jsonResponse([
              {
                'unit_id': 'unit-1',
                'address': 'Jalan Contoh No. 02 · RT DEMO-01 · RW 05',
              },
            ]);
          }
          return SupabaseTestHarness.jsonResponse([_entryJson()]);
        },
      );
      addTearDown(harness.close);
      await harness.signInAs(_security.id);
      harness.requests.clear();
      final gateway = SupabaseManualGateGateway(harness.client);

      final destinations = await gateway.destinations(_security);
      final entries = await gateway.entries(_security);

      expect(destinations.single.id, 'unit-1');
      expect(destinations.single.address, contains('Jalan Contoh'));
      expect(entries.single.guestName, 'Tamu Uji');
      expect(entries.single.phone, '08123456789');
      expect(entries.single.plate, 'D 1234 AB');
      expect(entries.single.canRecordExit, isTrue);
      expect(harness.requests, hasLength(2));
      expect(harness.requests[0].url.path,
          endsWith('/rpc/list_gate_destinations'));
      expect(
          harness.requests[1].url.path, endsWith('/rpc/list_manual_gate_logs'));
    });

    test('manual entry trims fields and sends a generated idempotency UUID',
        () async {
      final harness = SupabaseTestHarness(
        responder: (_) => SupabaseTestHarness.jsonResponse(
            '30000000-0000-4000-8000-000000000003'),
      );
      addTearDown(harness.close);
      await harness.signInAs(_security.id);
      harness.requests.clear();
      final gateway = SupabaseManualGateGateway(harness.client);

      await gateway.recordEntry(
        profile: _security,
        destinationId: 'unit-1',
        guestName: '  Tamu Uji  ',
        phone: ' 08123456789 ',
        plate: ' d 1234 ab ',
        decision: 'diizinkan',
      );

      final body = _rpcBody(harness, 'record_manual_gate_entry');
      expect(body['p_unit_id'], 'unit-1');
      expect(body['p_guest_name'], 'Tamu Uji');
      expect(body['p_phone'], '08123456789');
      expect(body['p_plate'], 'D 1234 AB');
      expect(body['p_decision'], 'diizinkan');
      expect(
        body['p_local_uuid'],
        matches(RegExp(
            r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')),
      );
    });

    test('invalid manual entry fields are rejected before a request', () async {
      final harness = SupabaseTestHarness();
      addTearDown(harness.close);
      await harness.signInAs(_security.id);
      harness.requests.clear();
      final gateway = SupabaseManualGateGateway(harness.client);

      Future<void> record({
        String destinationId = 'unit-1',
        String guestName = 'Tamu',
        String phone = '08123456789',
        String plate = 'D 1234 AB',
        String decision = 'diizinkan',
      }) =>
          gateway.recordEntry(
            profile: _security,
            destinationId: destinationId,
            guestName: guestName,
            phone: phone,
            plate: plate,
            decision: decision,
          );

      await expectLater(record(destinationId: ' '), throwsArgumentError);
      await expectLater(record(guestName: ' '), throwsArgumentError);
      await expectLater(record(phone: ' '), throwsArgumentError);
      await expectLater(record(plate: ' '), throwsArgumentError);
      await expectLater(record(decision: 'menunggu'), throwsArgumentError);
      expect(harness.requests, isEmpty);
    });

    test('recordExit calls the protected exit RPC with the log id', () async {
      final harness = SupabaseTestHarness(
        responder: (_) =>
            SupabaseTestHarness.jsonResponse('2026-12-05T10:00:00Z'),
      );
      addTearDown(harness.close);
      await harness.signInAs(_security.id);
      harness.requests.clear();

      await SupabaseManualGateGateway(harness.client).recordExit(
        profile: _security,
        entryId: 'log-1',
      );

      expect(_rpcBody(harness, 'record_manual_gate_exit'), {
        'p_log_id': 'log-1',
      });
    });
  });
}
