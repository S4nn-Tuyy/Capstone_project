import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wesbar/m0_repository.dart';
import 'package:wesbar/ticket_repository.dart';

import 'support/supabase_test_harness.dart';

const _resident = ResidentProfile(
  id: 'resident-1',
  name: 'Warga Uji',
  role: 'warga',
  verificationStatus: 'terverifikasi',
  rtId: 'rt-01',
  unitId: 'unit-08',
);

bool _isGatewayRequest(request) =>
    request.url.path.startsWith('/rest/v1/') ||
    request.url.path.startsWith('/storage/v1/');

Map<String, dynamic> _ticketRow() => {
      'id': 'ticket-1',
      'kategori': 'fasilitas',
      'deskripsi': 'Lampu jalan mati',
      'status': 'baru',
      'created_at': '2026-11-27T10:00:00Z',
      'foto_path': 'resident-1/ticket-1/foto.png',
      'tenggat_respons_at': '2026-11-27T11:00:00Z',
      'tenggat_selesai_at': '2026-11-28T10:00:00Z',
      'direspons_at': null,
      'selesai_at': null,
      'unit': {
        'nomor': '08',
        'jalan': {'nama': 'Jalan Mawar'},
        'rt': {
          'kode': '05',
          'rw': {'kode': '03'},
        },
      },
    };

void main() {
  test('ticket creation rejects missing or mismatched sessions and invalid scopes',
      () async {
    final harness = SupabaseTestHarness();
    addTearDown(harness.close);
    final gateway = SupabaseTicketGateway(harness.client);

    await expectLater(
      gateway.createTicket(
        profile: _resident,
        category: 'fasilitas',
        description: 'Lampu mati',
      ),
      throwsA(isA<StateError>()),
    );
    expect(harness.requests.where(_isGatewayRequest), isEmpty);

    await harness.signInAs(_resident.id);
    const differentUser = ResidentProfile(
      id: 'another-user',
      name: 'Warga Uji',
      role: 'warga',
      verificationStatus: 'terverifikasi',
      rtId: 'rt-01',
      unitId: 'unit-08',
    );
    const manager = ResidentProfile(
      id: 'resident-1',
      name: 'Pengurus RT',
      role: 'pengurus_rt',
      verificationStatus: 'terverifikasi',
      rtId: 'rt-01',
      unitId: 'unit-08',
    );
    const noRt = ResidentProfile(
      id: 'resident-1',
      name: 'Warga Uji',
      role: 'warga',
      verificationStatus: 'terverifikasi',
      unitId: 'unit-08',
    );
    const noUnit = ResidentProfile(
      id: 'resident-1',
      name: 'Warga Uji',
      role: 'warga',
      verificationStatus: 'terverifikasi',
      rtId: 'rt-01',
    );

    for (final profile in [differentUser, manager, noRt, noUnit]) {
      await expectLater(
        gateway.createTicket(
          profile: profile,
          category: 'fasilitas',
          description: 'Lampu mati',
        ),
        throwsA(isA<StateError>()),
      );
    }
    expect(harness.requests.where(_isGatewayRequest), isEmpty);
  });

  test('ticket creation rejects unknown categories and blank descriptions',
      () async {
    final harness = SupabaseTestHarness();
    addTearDown(harness.close);
    await harness.signInAs(_resident.id);
    final gateway = SupabaseTicketGateway(harness.client);

    await expectLater(
      gateway.createTicket(
        profile: _resident,
        category: 'lainnya',
        description: 'Lampu mati',
      ),
      throwsArgumentError,
    );
    await expectLater(
      gateway.createTicket(
        profile: _resident,
        category: 'fasilitas',
        description: '  \n ',
      ),
      throwsArgumentError,
    );
    expect(harness.requests.where(_isGatewayRequest), isEmpty);
  });

  test('ticket creation requests a push for its history event', () async {
    final harness = SupabaseTestHarness(
      responder: (request) async {
        if (request.url.path == '/rest/v1/tiket') {
          return SupabaseTestHarness.emptyResponse(201);
        }
        if (request.url.path == '/rest/v1/tiket_riwayat') {
          return SupabaseTestHarness.jsonResponse({'id': 'history-1'});
        }
        if (request.url.path == '/functions/v1/ticket-notify') {
          return SupabaseTestHarness.jsonResponse(
            {'notification': 'queued'},
            202,
          );
        }
        return SupabaseTestHarness.jsonResponse([]);
      },
    );
    addTearDown(harness.close);
    await harness.signInAs(_resident.id);
    final gateway = SupabaseTicketGateway(harness.client);

    await gateway.createTicket(
      profile: _resident,
      category: 'fasilitas',
      description: 'Lampu jalan mati',
    );

    final ticketRequest = harness.requests.singleWhere(
      (request) => request.url.path == '/rest/v1/tiket',
    );
    final ticketBody = jsonDecode(ticketRequest.body) as Map<String, dynamic>;
    final ticketId = ticketBody['id'];
    final historyRequest = harness.requests.singleWhere(
      (request) => request.url.path == '/rest/v1/tiket_riwayat',
    );
    expect(historyRequest.url.queryParameters['tiket_id'], 'eq.$ticketId');
    expect(historyRequest.url.queryParameters['actor_id'], 'eq.${_resident.id}');
    expect(historyRequest.url.queryParameters['aksi'], 'eq.dibuat');

    final pushRequest = harness.requests.singleWhere(
      (request) => request.url.path == '/functions/v1/ticket-notify',
    );
    expect(jsonDecode(pushRequest.body), {'history_id': 'history-1'});
  });

  test('ticket creation inserts trimmed details without photo fields', () async {
    final harness = SupabaseTestHarness(
      responder: (_) async => SupabaseTestHarness.emptyResponse(201),
    );
    addTearDown(harness.close);
    await harness.signInAs(_resident.id);
    final gateway = SupabaseTicketGateway(harness.client);

    await gateway.createTicket(
      profile: _resident,
      category: 'fasilitas',
      description: '  Lampu jalan mati  ',
    );

    final request = harness.requests.singleWhere(
      (request) => request.url.path == '/rest/v1/tiket',
    );
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    expect(request.method, 'POST');
    expect(body['id'], isA<String>());
    expect(body['pelapor_id'], _resident.id);
    expect(body['rt_id'], _resident.rtId);
    expect(body['unit_id'], _resident.unitId);
    expect(body['kategori'], 'fasilitas');
    expect(body['deskripsi'], 'Lampu jalan mati');
    expect(body.containsKey('foto_path'), isFalse);
    expect(
      harness.requests.where(
        (request) => request.url.path.startsWith('/storage/v1/'),
      ),
      isEmpty,
    );
  });

  test('photo uploads map supported MIME types and filename extensions',
      () async {
    final mappings = <({
      String fileName,
      String? mimeType,
      String extension,
      String contentType,
    })>[
      (
        fileName: 'photo.jpeg',
        mimeType: 'image/jpeg',
        extension: 'jpg',
        contentType: 'image/jpeg',
      ),
      (
        fileName: 'photo.bin',
        mimeType: 'image/jpg',
        extension: 'jpg',
        contentType: 'image/jpeg',
      ),
      (
        fileName: 'photo.png',
        mimeType: 'image/png',
        extension: 'png',
        contentType: 'image/png',
      ),
      (
        fileName: 'photo.webp',
        mimeType: 'image/webp',
        extension: 'webp',
        contentType: 'image/webp',
      ),
      (
        fileName: 'fallback.JPEG',
        mimeType: null,
        extension: 'jpg',
        contentType: 'image/jpeg',
      ),
      (
        fileName: 'fallback.PNG',
        mimeType: 'application/octet-stream',
        extension: 'png',
        contentType: 'image/png',
      ),
      (
        fileName: 'fallback.webp',
        mimeType: null,
        extension: 'webp',
        contentType: 'image/webp',
      ),
      (
        fileName: 'mime-wins.gif',
        mimeType: 'image/png',
        extension: 'png',
        contentType: 'image/png',
      ),
    ];

    for (final mapping in mappings) {
      final harness = SupabaseTestHarness(
        responder: (request) async {
          if (request.url.path.startsWith('/storage/v1/object/ticket-photos/')) {
            final key = request.url.path.substring('/storage/v1/object/'.length);
            return SupabaseTestHarness.jsonResponse({'Key': key});
          }
          return SupabaseTestHarness.emptyResponse(201);
        },
      );
      addTearDown(harness.close);
      await harness.signInAs(_resident.id);
      final gateway = SupabaseTicketGateway(harness.client);
      late final XFile photo;
      final mimeType = mapping.mimeType?.toLowerCase();
      const supportedMimeTypes = {
        'image/jpeg',
        'image/jpg',
        'image/png',
        'image/webp',
      };
      if (mimeType == null || !supportedMimeTypes.contains(mimeType)) {
        final tempDirectory =
            await Directory.systemTemp.createTemp('ticket-photo-test-');
        addTearDown(() async {
          if (await tempDirectory.exists()) {
            await tempDirectory.delete(recursive: true);
          }
        });
        final file = File(
          '${tempDirectory.path}${Platform.pathSeparator}${mapping.fileName}',
        );
        await file.writeAsBytes([1, 2, 3]);
        photo = XFile(file.path, mimeType: mapping.mimeType);
      } else {
        photo = XFile.fromData(
          Uint8List.fromList([1, 2, 3]),
          name: mapping.fileName,
          mimeType: mapping.mimeType,
        );
      }

      await gateway.createTicket(
        profile: _resident,
        category: 'fasilitas',
        description: 'Lampu mati',
        photo: photo,
      );

      final upload = harness.requests.singleWhere(
        (request) =>
            request.url.path.startsWith('/storage/v1/object/ticket-photos/'),
      );
      final insert = harness.requests.singleWhere(
        (request) => request.url.path == '/rest/v1/tiket',
      );
      final inserted = jsonDecode(insert.body) as Map<String, dynamic>;
      final photoPath = inserted['foto_path'] as String;
      expect(insert.method, 'POST');
      expect(upload.method, 'POST');
      expect(photoPath, matches(RegExp(r'^resident-1/[^/]+/foto\.')));
      expect(photoPath, endsWith('.${mapping.extension}'));
      expect(upload.url.path, endsWith('/$photoPath'));
      expect(
        upload.headers['content-type'],
        startsWith('multipart/form-data; boundary='),
      );
      expect(
        latin1.decode(upload.bodyBytes),
        contains('content-type: ${mapping.contentType}'),
      );

    }
  });

  test('ticket creation rejects empty, oversized and unsupported photos',
      () async {
    final harness = SupabaseTestHarness();
    addTearDown(harness.close);
    await harness.signInAs(_resident.id);
    final gateway = SupabaseTicketGateway(harness.client);
    final photos = [
      XFile.fromData(Uint8List(0), name: 'empty.png', mimeType: 'image/png'),
      XFile.fromData(
        Uint8List(SupabaseTicketGateway.maxPhotoBytes + 1),
        name: 'oversized.png',
        mimeType: 'image/png',
      ),
    ];

    for (final photo in photos) {
      await expectLater(
        gateway.createTicket(
          profile: _resident,
          category: 'fasilitas',
          description: 'Lampu mati',
          photo: photo,
        ),
        throwsA(isA<StateError>()),
      );
    }
    final unsupportedDirectory =
        await Directory.systemTemp.createTemp('unsupported-ticket-photo-');
    addTearDown(() async {
      if (await unsupportedDirectory.exists()) {
        await unsupportedDirectory.delete(recursive: true);
      }
    });
    final unsupportedFile = File(
      '${unsupportedDirectory.path}${Platform.pathSeparator}photo.gif',
    );
    await unsupportedFile.writeAsBytes([1]);
    await expectLater(
      gateway.createTicket(
        profile: _resident,
        category: 'fasilitas',
        description: 'Lampu mati',
        photo: XFile(unsupportedFile.path, mimeType: 'image/gif'),
      ),
      throwsA(isA<StateError>()),
    );

    expect(harness.requests.where(_isGatewayRequest), isEmpty);
  });

  test('upload failure preserves the error after successful or failed cleanup',
      () async {
    for (final cleanupFails in [false, true]) {
      final harness = SupabaseTestHarness(
        responder: (request) async {
          if (request.method == 'POST' &&
              request.url.path.startsWith('/storage/v1/object/ticket-photos/')) {
            return SupabaseTestHarness.jsonResponse(
              {
                'statusCode': '500',
                'error': 'Internal Server Error',
                'message': 'photo upload failed',
              },
              500,
            );
          }
          if (request.method == 'DELETE' &&
              request.url.path == '/storage/v1/object/ticket-photos') {
            if (cleanupFails) {
              return SupabaseTestHarness.jsonResponse(
                {
                  'statusCode': '500',
                  'error': 'Internal Server Error',
                  'message': 'cleanup failed',
                },
                500,
              );
            }
            return SupabaseTestHarness.jsonResponse([]);
          }
          return SupabaseTestHarness.emptyResponse(201);
        },
      );
      addTearDown(harness.close);
      await harness.signInAs(_resident.id);
      final gateway = SupabaseTicketGateway(harness.client);

      await expectLater(
        gateway.createTicket(
          profile: _resident,
          category: 'fasilitas',
          description: 'Lampu mati',
          photo: XFile.fromData(
            Uint8List.fromList([1, 2, 3]),
            name: 'photo.jpg',
            mimeType: 'image/jpeg',
          ),
        ),
        throwsA(isA<StorageException>()),
      );

      final storageRequests = harness.requests
          .where((request) => request.url.path.startsWith('/storage/v1/object'))
          .toList();
      expect(storageRequests.map((request) => request.method), ['POST', 'DELETE']);
      final removedPrefixes =
          (jsonDecode(storageRequests.last.body) as Map<String, dynamic>)['prefixes']
              as List<dynamic>;
      expect(
        removedPrefixes.single,
        matches(RegExp(r'^resident-1/[^/]+/foto\.jpg$')),
      );
      expect(
        harness.requests.where((request) => request.url.path == '/rest/v1/tiket'),
        isEmpty,
      );
    }
  });

  test('insert failures clean uploaded photos and cleanup failures do not replace them',
      () async {
    for (final cleanupFails in [false, true]) {
      final harness = SupabaseTestHarness(
        responder: (request) async {
          if (request.method == 'POST' &&
              request.url.path.startsWith('/storage/v1/object/ticket-photos/')) {
            final key = request.url.path.substring('/storage/v1/object/'.length);
            return SupabaseTestHarness.jsonResponse({'Key': key});
          }
          if (request.method == 'POST' && request.url.path == '/rest/v1/tiket') {
            return SupabaseTestHarness.jsonResponse(
              {'message': 'ticket insert failed', 'code': 'XX000'},
              500,
            );
          }
          if (request.method == 'DELETE' &&
              request.url.path == '/storage/v1/object/ticket-photos') {
            if (cleanupFails) {
              return SupabaseTestHarness.jsonResponse(
                {
                  'statusCode': '500',
                  'error': 'Internal Server Error',
                  'message': 'cleanup failed',
                },
                500,
              );
            }
            return SupabaseTestHarness.jsonResponse([]);
          }
          return SupabaseTestHarness.emptyResponse(201);
        },
      );
      addTearDown(harness.close);
      await harness.signInAs(_resident.id);
      final gateway = SupabaseTicketGateway(harness.client);

      await expectLater(
        gateway.createTicket(
          profile: _resident,
          category: 'fasilitas',
          description: 'Lampu mati',
          photo: XFile.fromData(
            Uint8List.fromList([1, 2, 3]),
            name: 'photo.png',
            mimeType: 'image/png',
          ),
        ),
        throwsA(isA<PostgrestException>()),
      );

      final storageRequests = harness.requests
          .where((request) => request.url.path.startsWith('/storage/v1/object'))
          .toList();
      expect(storageRequests.map((request) => request.method), ['POST', 'DELETE']);
      final removedPrefixes =
          (jsonDecode(storageRequests.last.body) as Map<String, dynamic>)['prefixes']
              as List<dynamic>;
      expect(
        removedPrefixes.single,
        matches(RegExp(r'^resident-1/[^/]+/foto\.png$')),
      );
    }
  });

  test('myTickets filters by reporter and maps returned ticket fields',
      () async {
    final harness = SupabaseTestHarness(
      responder: (_) async => SupabaseTestHarness.jsonResponse([_ticketRow()]),
    );
    addTearDown(harness.close);
    await harness.signInAs(_resident.id);

    final tickets = await SupabaseTicketGateway(harness.client)
        .myTickets(_resident.id);

    expect(tickets, hasLength(1));
    expect(tickets.single.id, 'ticket-1');
    expect(tickets.single.category, 'fasilitas');
    expect(tickets.single.address, 'Jalan Mawar · No. 08 · RT 05 · RW 03');
    expect(tickets.single.photoPath, 'resident-1/ticket-1/foto.png');
    expect(tickets.single.responseDueAt, DateTime.utc(2026, 11, 27, 11));
    final request = harness.requests.singleWhere(
      (request) => request.url.path == '/rest/v1/tiket',
    );
    expect(request.method, 'GET');
    expect(request.url.queryParameters['pelapor_id'], 'eq.resident-1');
    expect(
      request.url.queryParameters['order'],
      'created_at.desc.nullslast',
    );
  });

  test('history filters by ticket and parses nullable history fields',
      () async {
    final harness = SupabaseTestHarness(
      responder: (_) async => SupabaseTestHarness.jsonResponse([
        {
          'aksi': 'status_diubah',
          'status_sebelum': 'baru',
          'status_sesudah': 'diproses',
          'level_sebelum': 'rt',
          'level_sesudah': 'rw',
          'catatan': 'Diteruskan ke RW',
          'created_at': '2026-11-27T11:00:00Z',
        },
      ]),
    );
    addTearDown(harness.close);
    await harness.signInAs(_resident.id);

    final events = await SupabaseTicketGateway(harness.client).history('ticket-1');

    expect(events, hasLength(1));
    expect(events.single.action, 'status_diubah');
    expect(events.single.statusBefore, 'baru');
    expect(events.single.statusAfter, 'diproses');
    expect(events.single.levelBefore, 'rt');
    expect(events.single.levelAfter, 'rw');
    expect(events.single.note, 'Diteruskan ke RW');
    expect(events.single.actorName, isNull);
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

  test('dispose is safe before a realtime subscription is created', () async {
    final harness = SupabaseTestHarness();
    addTearDown(harness.close);

    await SupabaseTicketGateway(harness.client).dispose();

    expect(harness.requests, isEmpty);
  });

  test('signed photo URLs use the ticket bucket and expiry', () async {
    final harness = SupabaseTestHarness(
      responder: (_) async => SupabaseTestHarness.jsonResponse({
        'signedURL':
            '/object/sign/ticket-photos/resident-1/ticket-1/foto.jpg?token=test',
      }),
    );
    addTearDown(harness.close);

    final url = await SupabaseTicketGateway(harness.client)
        .signedPhotoUrl('resident-1/ticket-1/foto.jpg');

    expect(url, contains('ticket-photos/resident-1/ticket-1/foto.jpg'));
    final request = harness.requests.single;
    expect(request.method, 'POST');
    expect(
      request.url.path,
      '/storage/v1/object/sign/ticket-photos/resident-1/ticket-1/foto.jpg',
    );
    expect(jsonDecode(request.body), {'expiresIn': 600});
  });
}
