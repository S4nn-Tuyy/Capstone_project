import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wesbar/guest_repository.dart';
import 'package:wesbar/m0_repository.dart';

import 'support/supabase_test_harness.dart';

const _resident = ResidentProfile(
  id: 'resident-1',
  name: 'Warga Uji',
  role: 'warga',
  verificationStatus: 'terverifikasi',
  unitId: 'unit-1',
);

const _security = ResidentProfile(
  id: 'security-1',
  name: 'Security Uji',
  role: 'security',
  verificationStatus: 'terverifikasi',
);

const _token = '10000000-0000-4000-8000-000000000001';
const _localUuid = '20000000-0000-4000-8000-000000000002';

Map<String, dynamic> _invitationJson({
  String id = 'invitation-1',
  String guestName = 'Tamu Uji',
  String token = _token,
  String? cancelledAt,
}) => {
      'id': id,
      'nama_tamu': guestName,
      'token_qr': token,
      'berlaku_mulai_at': '2026-06-01T09:00:00Z',
      'berlaku_sampai_at': '2026-06-01T12:00:00Z',
      'dibatalkan_at': cancelledAt,
      'created_at': '2026-06-01T08:00:00Z',
    };

Object _requestFor(SupabaseTestHarness harness, String endpoint) =>
    harness.requests.singleWhere(
      (request) => request.url.path.endsWith('/rest/v1/$endpoint'),
    );

Map<String, dynamic> _requestBody(SupabaseTestHarness harness, String endpoint) {
  final request = harness.requests.singleWhere(
    (request) => request.url.path.endsWith('/rest/v1/$endpoint'),
  );
  return Map<String, dynamic>.from(jsonDecode(request.body) as Map);
}

void main() {
  group('SupabaseGuestGateway', () {
    test('invitations maps rows and scopes them to the resident', () async {
      final harness = SupabaseTestHarness(
        responder: (_) => SupabaseTestHarness.jsonResponse([
          _invitationJson(cancelledAt: '2026-06-01T08:30:00Z'),
        ]),
      );
      addTearDown(harness.close);
      await harness.signInAs(_resident.id);
      harness.requests.clear();

      final invitations = await SupabaseGuestGateway(harness.client)
          .invitations(_resident);

      expect(invitations, hasLength(1));
      expect(invitations.single.id, 'invitation-1');
      expect(invitations.single.guestName, 'Tamu Uji');
      expect(invitations.single.qrToken, _token);
      expect(invitations.single.cancelledAt, DateTime.utc(2026, 6, 1, 8, 30));
      final request = _requestFor(harness, 'undangan_tamu') as dynamic;
      expect(request.method, 'GET');
      expect(request.url.queryParameters['tuan_rumah_id'], 'eq.resident-1');
      expect(request.url.queryParameters['order'], 'created_at.desc.nullslast');
    });

    test('invitations returns an empty result and propagates request errors',
        () async {
      final emptyHarness = SupabaseTestHarness(
        responder: (_) => SupabaseTestHarness.jsonResponse([]),
      );
      addTearDown(emptyHarness.close);
      await emptyHarness.signInAs(_resident.id);
      final gateway = SupabaseGuestGateway(emptyHarness.client);

      expect(await gateway.invitations(_resident), isEmpty);

      final errorHarness = SupabaseTestHarness(
        responder: (_) => SupabaseTestHarness.jsonResponse({
          'code': 'XX000',
          'details': null,
          'hint': null,
          'message': 'database unavailable',
        }, 500),
      );
      addTearDown(errorHarness.close);
      await errorHarness.signInAs(_resident.id);

      await expectLater(
        SupabaseGuestGateway(errorHarness.client).invitations(_resident),
        throwsA(isA<PostgrestException>()),
      );
    });

    test('resident operations reject missing or mismatched sessions', () async {
      final harness = SupabaseTestHarness();
      addTearDown(harness.close);
      final gateway = SupabaseGuestGateway(harness.client);

      await expectLater(
        gateway.invitations(_resident),
        throwsA(isA<StateError>()),
      );
      await harness.signInAs('another-resident');
      harness.requests.clear();
      await expectLater(
        gateway.invitations(_resident),
        throwsA(isA<StateError>()),
      );
      expect(harness.requests, isEmpty);
    });

    test('resident operations reject wrong role, unverified profile, or no unit',
        () async {
      final harness = SupabaseTestHarness();
      addTearDown(harness.close);
      await harness.signInAs(_resident.id);
      harness.requests.clear();
      final gateway = SupabaseGuestGateway(harness.client);
      const invalidProfiles = [
        ResidentProfile(
          id: 'resident-1',
          name: 'Warga Uji',
          role: 'pengurus_rt',
          verificationStatus: 'terverifikasi',
          unitId: 'unit-1',
        ),
        ResidentProfile(
          id: 'resident-1',
          name: 'Warga Uji',
          role: 'warga',
          verificationStatus: 'menunggu',
          unitId: 'unit-1',
        ),
        ResidentProfile(
          id: 'resident-1',
          name: 'Warga Uji',
          role: 'warga',
          verificationStatus: 'terverifikasi',
        ),
      ];

      for (final profile in invalidProfiles) {
        await expectLater(
          gateway.invitations(profile),
          throwsA(isA<StateError>()),
        );
      }
      expect(harness.requests, isEmpty);
    });

    test('createInvitation trims name and sends UTC validity dates', () async {
      final harness = SupabaseTestHarness(
        responder: (request) async =>
            SupabaseTestHarness.jsonResponse(_invitationJson(guestName: 'Ani')),
      );
      addTearDown(harness.close);
      await harness.signInAs(_resident.id);
      harness.requests.clear();
      final validFrom = DateTime(2026, 6, 1, 9);
      final validUntil = DateTime(2026, 6, 1, 12);

      final invitation = await SupabaseGuestGateway(harness.client)
          .createInvitation(
        profile: _resident,
        guestName: '  Ani  ',
        validFrom: validFrom,
        validUntil: validUntil,
      );

      expect(invitation.guestName, 'Ani');
      final body = _requestBody(harness, 'undangan_tamu');
      expect(body['tuan_rumah_id'], _resident.id);
      expect(body['unit_id'], _resident.unitId);
      expect(body['nama_tamu'], 'Ani');
      expect(body['berlaku_mulai_at'], validFrom.toUtc().toIso8601String());
      expect(body['berlaku_sampai_at'], validUntil.toUtc().toIso8601String());
      final request = _requestFor(harness, 'undangan_tamu') as dynamic;
      expect(request.method, 'POST');
    });

    test('createInvitation rejects blank, long, and invalid date inputs',
        () async {
      final harness = SupabaseTestHarness();
      addTearDown(harness.close);
      await harness.signInAs(_resident.id);
      harness.requests.clear();
      final gateway = SupabaseGuestGateway(harness.client);
      final start = DateTime.utc(2026, 6, 1, 9);

      for (final name in ['', '   ', List.filled(121, 'x').join()]) {
        await expectLater(
          gateway.createInvitation(
            profile: _resident,
            guestName: name,
            validFrom: start,
            validUntil: start.add(const Duration(hours: 1)),
          ),
          throwsArgumentError,
        );
      }
      for (final end in [start, start.subtract(const Duration(seconds: 1))]) {
        await expectLater(
          gateway.createInvitation(
            profile: _resident,
            guestName: 'Tamu',
            validFrom: start,
            validUntil: end,
          ),
          throwsArgumentError,
        );
      }
      expect(harness.requests, isEmpty);
    });

    test('createInvitation propagates server errors', () async {
      final harness = SupabaseTestHarness(
        responder: (_) => SupabaseTestHarness.jsonResponse({
          'code': 'XX000',
          'details': null,
          'hint': null,
          'message': 'insert failed',
        }, 500),
      );
      addTearDown(harness.close);
      await harness.signInAs(_resident.id);
      harness.requests.clear();

      await expectLater(
        SupabaseGuestGateway(harness.client).createInvitation(
          profile: _resident,
          guestName: 'Tamu',
          validFrom: DateTime.utc(2026, 6, 1, 9),
          validUntil: DateTime.utc(2026, 6, 1, 10),
        ),
        throwsA(isA<PostgrestException>()),
      );
    });

    test('cancelInvitation updates only an active invitation for its host',
        () async {
      final harness = SupabaseTestHarness(
        responder: (_) => SupabaseTestHarness.jsonResponse([
          {'id': 'invitation-1'},
        ]),
      );
      addTearDown(harness.close);
      await harness.signInAs(_resident.id);
      harness.requests.clear();

      await SupabaseGuestGateway(harness.client).cancelInvitation(
        profile: _resident,
        invitationId: 'invitation-1',
      );

      final request = _requestFor(harness, 'undangan_tamu') as dynamic;
      expect(request.method, 'PATCH');
      expect(request.url.queryParameters['id'], 'eq.invitation-1');
      expect(request.url.queryParameters['tuan_rumah_id'], 'eq.resident-1');
      expect(request.url.queryParameters['dibatalkan_at'], 'is.null');
      expect(_requestBody(harness, 'undangan_tamu')['dibatalkan_at'], isA<String>());
    });

    test('cancelInvitation rejects an empty update and propagates request errors',
        () async {
      final emptyHarness = SupabaseTestHarness(
        responder: (_) => SupabaseTestHarness.jsonResponse([]),
      );
      addTearDown(emptyHarness.close);
      await emptyHarness.signInAs(_resident.id);
      await expectLater(
        SupabaseGuestGateway(emptyHarness.client).cancelInvitation(
          profile: _resident,
          invitationId: 'missing',
        ),
        throwsA(isA<StateError>()),
      );

      final errorHarness = SupabaseTestHarness(
        responder: (_) => SupabaseTestHarness.jsonResponse({
          'code': 'XX000',
          'details': null,
          'hint': null,
          'message': 'update failed',
        }, 500),
      );
      addTearDown(errorHarness.close);
      await errorHarness.signInAs(_resident.id);
      await expectLater(
        SupabaseGuestGateway(errorHarness.client).cancelInvitation(
          profile: _resident,
          invitationId: 'invitation-1',
        ),
        throwsA(isA<PostgrestException>()),
      );
    });

    test('scanQr rejects missing or mismatched security sessions', () async {
      final harness = SupabaseTestHarness();
      addTearDown(harness.close);
      final gateway = SupabaseGuestGateway(harness.client);

      await expectLater(
        gateway.scanQr(
          profile: _security,
          qrToken: _token,
          localUuid: _localUuid,
        ),
        throwsA(isA<StateError>()),
      );
      await harness.signInAs('another-security');
      harness.requests.clear();
      await expectLater(
        gateway.scanQr(
          profile: _security,
          qrToken: _token,
          localUuid: _localUuid,
        ),
        throwsA(isA<StateError>()),
      );
      expect(harness.requests, isEmpty);
    });

    test('scanQr rejects wrong-role and unverified security profiles', () async {
      final harness = SupabaseTestHarness();
      addTearDown(harness.close);
      await harness.signInAs(_security.id);
      harness.requests.clear();
      final gateway = SupabaseGuestGateway(harness.client);
      const invalidProfiles = [
        ResidentProfile(
          id: 'security-1',
          name: 'Security Uji',
          role: 'warga',
          verificationStatus: 'terverifikasi',
        ),
        ResidentProfile(
          id: 'security-1',
          name: 'Security Uji',
          role: 'security',
          verificationStatus: 'menunggu',
        ),
      ];

      for (final profile in invalidProfiles) {
        await expectLater(
          gateway.scanQr(
            profile: profile,
            qrToken: _token,
            localUuid: _localUuid,
          ),
          throwsA(isA<StateError>()),
        );
      }
      expect(harness.requests, isEmpty);
    });

    test('scanQr returns invalid-format result before validating scan UUID',
        () async {
      final harness = SupabaseTestHarness();
      addTearDown(harness.close);
      await harness.signInAs(_security.id);
      harness.requests.clear();

      final result = await SupabaseGuestGateway(harness.client).scanQr(
        profile: _security,
        qrToken: 'not-a-uuid',
        localUuid: 'also-invalid',
      );

      expect(result.valid, isFalse);
      expect(result.status, 'invalid_format');
      expect(harness.requests, isEmpty);
    });

    test('scanQr rejects malformed local UUIDs without an RPC request',
        () async {
      final harness = SupabaseTestHarness();
      addTearDown(harness.close);
      await harness.signInAs(_security.id);
      harness.requests.clear();

      await expectLater(
        SupabaseGuestGateway(harness.client).scanQr(
          profile: _security,
          qrToken: _token,
          localUuid: 'not-a-uuid',
        ),
        throwsArgumentError,
      );
      expect(harness.requests, isEmpty);
    });

    test('scanQr maps RPC results and sends both UUID parameters', () async {
      final harness = SupabaseTestHarness(
        responder: (_) => SupabaseTestHarness.jsonResponse({
          'valid': true,
          'status': 'allowed',
          'message': 'QR valid.',
          'guest_name': 'Tamu Uji',
          'host_name': 'Warga Uji',
          'unit_address': 'Jalan Uji No. 1',
          'entry_at': '2026-06-01T09:30:00Z',
        }),
      );
      addTearDown(harness.close);
      await harness.signInAs(_security.id);
      harness.requests.clear();

      final result = await SupabaseGuestGateway(harness.client).scanQr(
        profile: _security,
        qrToken: _token,
        localUuid: _localUuid,
      );

      expect(result.valid, isTrue);
      expect(result.status, 'allowed');
      expect(result.guestName, 'Tamu Uji');
      expect(result.hostName, 'Warga Uji');
      expect(result.unitAddress, 'Jalan Uji No. 1');
      expect(result.entryAt, DateTime.utc(2026, 6, 1, 9, 30));
      final request = harness.requests.single;
      expect(request.method, 'POST');
      expect(request.url.path, endsWith('/rest/v1/rpc/scan_guest_qr'));
      expect(jsonDecode(request.body), {
        'p_token_qr': _token,
        'p_local_uuid': _localUuid,
      });
    });

    test('scanQr rejects non-map RPC results and propagates RPC errors',
        () async {
      final formatHarness = SupabaseTestHarness(
        responder: (_) => SupabaseTestHarness.jsonResponse('not a map'),
      );
      addTearDown(formatHarness.close);
      await formatHarness.signInAs(_security.id);
      await expectLater(
        SupabaseGuestGateway(formatHarness.client).scanQr(
          profile: _security,
          qrToken: _token,
          localUuid: _localUuid,
        ),
        throwsA(isA<FormatException>()),
      );

      final errorHarness = SupabaseTestHarness(
        responder: (_) => SupabaseTestHarness.jsonResponse({
          'code': 'XX000',
          'details': null,
          'hint': null,
          'message': 'RPC failed',
        }, 500),
      );
      addTearDown(errorHarness.close);
      await errorHarness.signInAs(_security.id);
      await expectLater(
        SupabaseGuestGateway(errorHarness.client).scanQr(
          profile: _security,
          qrToken: _token,
          localUuid: _localUuid,
        ),
        throwsA(isA<PostgrestException>()),
      );
    });
  });
}
