import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wesbar/m0_repository.dart';
import 'package:wesbar/ticket_management_repository.dart';

import 'support/supabase_test_harness.dart';

const _rtManager = ResidentProfile(
  id: 'manager-1',
  name: 'Pengurus RT',
  role: 'pengurus_rt',
  verificationStatus: 'terverifikasi',
  rtId: 'rt-01',
);

Map<String, dynamic> _ticketRow() => {
      'id': 'ticket-1',
      'pelapor_id': 'resident-1',
      'rt_id': 'rt-01',
      'unit_id': 'unit-1',
      'kategori': 'fasilitas',
      'prioritas': 'sedang',
      'level': 'rt',
      'status': 'baru',
      'deskripsi': 'Lampu jalan mati',
      'foto_path': null,
      'tenggat_respons_at': '2026-11-27T11:00:00Z',
      'tenggat_selesai_at': '2026-11-28T10:00:00Z',
      'created_at': '2026-11-27T10:00:00Z',
      'direspons_at': null,
      'pelapor': {'full_name': 'Warga Uji'},
      'unit': {
        'nomor': '08',
        'jalan': {'nama': 'Jalan Mawar'},
      },
      'rt': {
        'kode': '05',
        'rw': {'kode': '03'},
      },
    };

int _restRequestCount(SupabaseTestHarness harness) => harness.requests
    .where((request) => request.url.path.startsWith('/rest/v1/'))
    .length;

void main() {
  test('management methods reject missing and mismatched sessions', () async {
    final harness = SupabaseTestHarness();
    addTearDown(harness.close);
    final gateway = SupabaseTicketManagementGateway(harness.client);

    await expectLater(gateway.tickets(_rtManager), throwsA(isA<StateError>()));
    await expectLater(
      gateway.history(_rtManager, 'ticket-1'),
      throwsA(isA<StateError>()),
    );
    await expectLater(
      gateway.updateStatus(
        profile: _rtManager,
        ticketId: 'ticket-1',
        status: 'diproses',
      ),
      throwsA(isA<StateError>()),
    );
    await expectLater(
      gateway.escalate(
        profile: _rtManager,
        ticketId: 'ticket-1',
        reason: 'Perlu penanganan RW',
      ),
      throwsA(isA<StateError>()),
    );
    expect(_restRequestCount(harness), 0);

    await harness.signInAs(_rtManager.id);
    const mismatched = ResidentProfile(
      id: 'another-user',
      name: 'Pengurus RT',
      role: 'pengurus_rt',
      verificationStatus: 'terverifikasi',
      rtId: 'rt-01',
    );
    const resident = ResidentProfile(
      id: 'manager-1',
      name: 'Warga',
      role: 'warga',
      verificationStatus: 'terverifikasi',
    );
    const rtWithoutRegion = ResidentProfile(
      id: 'manager-1',
      name: 'Pengurus RT',
      role: 'pengurus_rt',
      verificationStatus: 'terverifikasi',
    );

    await expectLater(gateway.tickets(mismatched), throwsA(isA<StateError>()));
    await expectLater(gateway.tickets(resident), throwsA(isA<StateError>()));
    await expectLater(
      gateway.tickets(rtWithoutRegion),
      throwsA(isA<StateError>()),
    );
    expect(_restRequestCount(harness), 0);
  });

  test('ticket lists scope RT managers and leave admin lists unfiltered',
      () async {
    final harness = SupabaseTestHarness(
      responder: (_) async =>
          SupabaseTestHarness.jsonResponse([_ticketRow()]),
    );
    addTearDown(harness.close);
    await harness.signInAs(_rtManager.id);
    final gateway = SupabaseTicketManagementGateway(harness.client);
    const admin = ResidentProfile(
      id: 'manager-1',
      name: 'Admin',
      role: 'admin',
      verificationStatus: 'terverifikasi',
    );

    final rtTickets = await gateway.tickets(_rtManager);
    final adminTickets = await gateway.tickets(admin);

    expect(rtTickets.single.reporterName, 'Warga Uji');
    expect(rtTickets.single.address, 'Jalan Mawar · No. 08 · RT 05 · RW 03');
    expect(rtTickets.single.responseDueAt, DateTime.utc(2026, 11, 27, 11));
    expect(adminTickets, hasLength(1));
    final requests = harness.requests
        .where((request) => request.url.path == '/rest/v1/tiket')
        .toList();
    expect(requests, hasLength(2));
    expect(requests[0].method, 'GET');
    expect(requests[0].url.queryParameters['rt_id'], 'eq.rt-01');
    expect(
      requests[0].url.queryParameters['order'],
      'created_at.desc.nullslast',
    );
    expect(requests[1].url.queryParameters.containsKey('rt_id'), isFalse);
    expect(
      requests[1].url.queryParameters['order'],
      'created_at.desc.nullslast',
    );
  });

  test('history filters by ticket and maps event and actor fields', () async {
    final harness = SupabaseTestHarness(
      responder: (_) async => SupabaseTestHarness.jsonResponse([
        {
          'aksi': 'status_diubah',
          'status_sebelum': 'baru',
          'status_sesudah': 'diproses',
          'level_sebelum': 'rt',
          'level_sesudah': 'rt',
          'catatan': 'Mulai ditangani',
          'created_at': '2026-11-27T11:00:00Z',
          'actor': {'full_name': 'Pengurus RT'},
        },
      ]),
    );
    addTearDown(harness.close);
    await harness.signInAs(_rtManager.id);
    final gateway = SupabaseTicketManagementGateway(harness.client);

    final history = await gateway.history(_rtManager, 'ticket-1');

    expect(history, hasLength(1));
    expect(history.single.action, 'status_diubah');
    expect(history.single.statusAfter, 'diproses');
    expect(history.single.actorName, 'Pengurus RT');
    expect(history.single.note, 'Mulai ditangani');
    final request = harness.requests.singleWhere(
      (request) => request.url.path == '/rest/v1/tiket_riwayat',
    );
    expect(request.method, 'GET');
    expect(request.url.queryParameters['tiket_id'], 'eq.ticket-1');
    expect(
      request.url.queryParameters['order'],
      'created_at.desc.nullslast',
    );
  });

  test('status updates accept supported statuses and send the selected status',
      () async {
    final harness = SupabaseTestHarness(
      responder: (_) async =>
          SupabaseTestHarness.jsonResponse({'id': 'ticket-1'}),
    );
    addTearDown(harness.close);
    await harness.signInAs(_rtManager.id);
    final gateway = SupabaseTicketManagementGateway(harness.client);
    const statuses = ['baru', 'ditugaskan', 'diproses', 'selesai', 'ditutup'];

    for (final status in statuses) {
      await gateway.updateStatus(
        profile: _rtManager,
        ticketId: 'ticket-1',
        status: status,
      );
    }

    final requests = harness.requests
        .where((request) => request.url.path == '/rest/v1/tiket')
        .toList();
    expect(requests, hasLength(statuses.length));
    for (var index = 0; index < statuses.length; index++) {
      expect(requests[index].method, 'PATCH');
      expect(requests[index].url.queryParameters['id'], 'eq.ticket-1');
      expect(jsonDecode(requests[index].body), {'status': statuses[index]});
    }
    final pushRequests = harness.requests
        .where((request) => request.url.path == '/functions/v1/ticket-notify')
        .toList();
    expect(pushRequests, hasLength(statuses.length));
    for (final request in pushRequests) {
      expect(jsonDecode(request.body), {'history_id': 'ticket-1'});
    }
  });

  test('status updates reject invalid values and report zero matching tickets',
      () async {
    var returnZeroRows = false;
    final harness = SupabaseTestHarness(
      responder: (_) async => returnZeroRows
          ? SupabaseTestHarness.jsonResponse(null)
          : SupabaseTestHarness.jsonResponse({'id': 'ticket-1'}),
    );
    addTearDown(harness.close);
    await harness.signInAs(_rtManager.id);
    final gateway = SupabaseTicketManagementGateway(harness.client);

    await expectLater(
      gateway.updateStatus(
        profile: _rtManager,
        ticketId: 'ticket-1',
        status: 'invalid',
      ),
      throwsArgumentError,
    );
    expect(_restRequestCount(harness), 0);

    returnZeroRows = true;
    await expectLater(
      gateway.updateStatus(
        profile: _rtManager,
        ticketId: 'missing-ticket',
        status: 'diproses',
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('RT escalation normalizes its reason and filters to RT-level tickets',
      () async {
    final harness = SupabaseTestHarness(
      responder: (_) async =>
          SupabaseTestHarness.jsonResponse({'id': 'ticket-1'}),
    );
    addTearDown(harness.close);
    await harness.signInAs(_rtManager.id);
    final gateway = SupabaseTicketManagementGateway(harness.client);

    await gateway.escalate(
      profile: _rtManager,
      ticketId: 'ticket-1',
      reason: '  Perlu dukungan RW  ',
    );

    final request = harness.requests.singleWhere(
      (request) => request.url.path == '/rest/v1/tiket',
    );
    expect(request.method, 'PATCH');
    expect(request.url.queryParameters['id'], 'eq.ticket-1');
    expect(request.url.queryParameters['level'], 'eq.rt');
    expect(jsonDecode(request.body), {
      'level': 'rw',
      'alasan_eskalasi': 'Perlu dukungan RW',
    });
    final pushRequest = harness.requests.singleWhere(
      (request) => request.url.path == '/functions/v1/ticket-notify',
    );
    expect(jsonDecode(pushRequest.body), {'history_id': 'ticket-1'});
  });

  test('admin can escalate an RT-level ticket', () async {
    final harness = SupabaseTestHarness(
      responder: (_) async =>
          SupabaseTestHarness.jsonResponse({'id': 'ticket-1'}),
    );
    addTearDown(harness.close);
    await harness.signInAs(_rtManager.id);
    final gateway = SupabaseTicketManagementGateway(harness.client);
    const admin = ResidentProfile(
      id: 'manager-1',
      name: 'Admin',
      role: 'admin',
      verificationStatus: 'terverifikasi',
    );

    await gateway.escalate(
      profile: admin,
      ticketId: 'ticket-1',
      reason: 'Penanganan lintas RT',
    );

    final request = harness.requests.singleWhere(
      (request) => request.url.path == '/rest/v1/tiket',
    );
    expect(request.method, 'PATCH');
    expect(request.url.queryParameters['level'], 'eq.rt');
    expect(jsonDecode(request.body), {
      'level': 'rw',
      'alasan_eskalasi': 'Penanganan lintas RT',
    });
  });

  test('escalation rejects RW managers and invalid reasons without requests',
      () async {
    final harness = SupabaseTestHarness();
    addTearDown(harness.close);
    await harness.signInAs(_rtManager.id);
    final gateway = SupabaseTicketManagementGateway(harness.client);
    const rwManager = ResidentProfile(
      id: 'manager-1',
      name: 'Pengurus RW',
      role: 'pengurus_rw',
      verificationStatus: 'terverifikasi',
    );
    const admin = ResidentProfile(
      id: 'manager-1',
      name: 'Admin',
      role: 'admin',
      verificationStatus: 'terverifikasi',
    );

    await expectLater(
      gateway.escalate(
        profile: rwManager,
        ticketId: 'ticket-1',
        reason: 'Perlu dukungan RW',
      ),
      throwsA(isA<StateError>()),
    );
    await expectLater(
      gateway.escalate(profile: admin, ticketId: 'ticket-1', reason: '  '),
      throwsArgumentError,
    );
    await expectLater(
      gateway.escalate(
        profile: admin,
        ticketId: 'ticket-1',
        reason: List.filled(1001, 'x').join(),
      ),
      throwsArgumentError,
    );
    expect(_restRequestCount(harness), 0);
  });

  test('escalation reports tickets that are already escalated or inaccessible',
      () async {
    final harness = SupabaseTestHarness(
      responder: (_) async => SupabaseTestHarness.jsonResponse(null),
    );
    addTearDown(harness.close);
    await harness.signInAs(_rtManager.id);
    final gateway = SupabaseTicketManagementGateway(harness.client);

    await expectLater(
      gateway.escalate(
        profile: _rtManager,
        ticketId: 'ticket-1',
        reason: 'Perlu dukungan RW',
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('ticket queries propagate Supabase HTTP errors', () async {
    final harness = SupabaseTestHarness(
      responder: (_) async => SupabaseTestHarness.jsonResponse(
        {'message': 'database unavailable', 'code': 'XX000'},
        500,
      ),
    );
    addTearDown(harness.close);
    await harness.signInAs(_rtManager.id);
    final gateway = SupabaseTicketManagementGateway(harness.client);

    await expectLater(
      gateway.tickets(_rtManager),
      throwsA(isA<PostgrestException>()),
    );
  });

  test('signed photo URLs use the ticket photo bucket and expiry', () async {
    final harness = SupabaseTestHarness(
      responder: (_) async => SupabaseTestHarness.jsonResponse({
        'signedURL': '/object/sign/ticket-photos/manager-1/ticket-1/photo.jpg?token=test',
      }),
    );
    addTearDown(harness.close);
    final gateway = SupabaseTicketManagementGateway(harness.client);

    final url = await gateway.signedPhotoUrl('manager-1/ticket-1/photo.jpg');

    expect(url, contains('ticket-photos/manager-1/ticket-1/photo.jpg'));
    final request = harness.requests.singleWhere(
      (request) => request.url.path.startsWith('/storage/v1/object/sign/'),
    );
    expect(request.method, 'POST');
    expect(request.url.path, contains('/ticket-photos/manager-1/ticket-1/photo.jpg'));
    expect(jsonDecode(request.body), {'expiresIn': 600});
  });
}
