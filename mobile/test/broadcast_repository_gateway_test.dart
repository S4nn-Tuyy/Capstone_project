import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wesbar/broadcast_repository.dart';

import 'support/supabase_test_harness.dart';

Map<String, dynamic> _announcement({String id = 'announcement-1'}) => {
      'id': id,
      'jenis': 'penting',
      'audiens': 'rt',
      'judul': 'Kerja bakti',
      'isi': 'Kerja bakti hari Minggu pukul 07.00.',
      'created_at': '2026-11-09T08:00:00Z',
      'terkirim_at': '2026-11-09T09:00:00Z',
    };

void main() {
  test('received announcements map announcement and recipient read timestamps',
      () async {
    final harness = SupabaseTestHarness(
      responder: (request) async {
        if (request.url.path == '/rest/v1/pengumuman_penerima') {
          return SupabaseTestHarness.jsonResponse([
            {
              'pengumuman_id': 'announcement-1',
              'dibaca_at': '2026-11-09T10:00:00Z',
            },
          ]);
        }
        return SupabaseTestHarness.jsonResponse([_announcement()]);
      },
    );
    addTearDown(harness.close);
    await harness.signInAs('resident-1');

    final received = await SupabaseBroadcastGateway(harness.client)
        .received('resident-1');

    expect(received, hasLength(1));
    expect(received.single.id, 'announcement-1');
    expect(received.single.kind, 'penting');
    expect(received.single.audience, 'rt');
    expect(received.single.title, 'Kerja bakti');
    expect(received.single.content, 'Kerja bakti hari Minggu pukul 07.00.');
    expect(received.single.createdAt, DateTime.utc(2026, 11, 9, 8));
    expect(received.single.sentAt, DateTime.utc(2026, 11, 9, 9));
    expect(received.single.readAt, DateTime.utc(2026, 11, 9, 10));

    final requestPaths = harness.requests.map((request) => request.url.path);
    expect(requestPaths, contains('/rest/v1/pengumuman_penerima'));
    expect(requestPaths, contains('/rest/v1/pengumuman'));
  });

  test('received announcements returns empty when there are no assignments',
      () async {
    final harness = SupabaseTestHarness(
      responder: (_) async => SupabaseTestHarness.jsonResponse([]),
    );
    addTearDown(harness.close);
    await harness.signInAs('resident-1');

    expect(
      await SupabaseBroadcastGateway(harness.client).received('resident-1'),
      isEmpty,
    );
    expect(
      harness.requests.where((request) => request.url.path == '/rest/v1/pengumuman'),
      isEmpty,
    );
  });

  test('sent announcements map successful rows and handle an empty outbox',
      () async {
    final harness = SupabaseTestHarness(
      responder: (_) async => SupabaseTestHarness.jsonResponse([_announcement()]),
    );
    addTearDown(harness.close);
    await harness.signInAs('resident-1');

    final sent = await SupabaseBroadcastGateway(harness.client).sent('resident-1');

    expect(sent, hasLength(1));
    expect(sent.single.id, 'announcement-1');
    expect(sent.single.title, 'Kerja bakti');
    expect(sent.single.sentAt, DateTime.utc(2026, 11, 9, 9));
    expect(sent.single.readAt, isNull);
    expect(harness.requests.last.url.queryParameters['penulis_id'], 'eq.resident-1');

    final emptyHarness = SupabaseTestHarness(
      responder: (_) async => SupabaseTestHarness.jsonResponse([]),
    );
    addTearDown(emptyHarness.close);
    await emptyHarness.signInAs('resident-1');
    expect(
      await SupabaseBroadcastGateway(emptyHarness.client).sent('resident-1'),
      isEmpty,
    );
  });

  test('broadcast reads and mark-read reject missing or mismatched identities',
      () async {
    final signedOutHarness = SupabaseTestHarness();
    addTearDown(signedOutHarness.close);
    final signedOutGateway = SupabaseBroadcastGateway(signedOutHarness.client);

    await expectLater(
      signedOutGateway.received('resident-1'),
      throwsA(isA<StateError>()),
    );
    await expectLater(
      signedOutGateway.sent('resident-1'),
      throwsA(isA<StateError>()),
    );
    await expectLater(
      signedOutGateway.markRead('announcement-1', 'resident-1'),
      throwsA(isA<StateError>()),
    );
    expect(signedOutHarness.requests, isEmpty);

    final harness = SupabaseTestHarness();
    addTearDown(harness.close);
    await harness.signInAs('resident-1');
    final gateway = SupabaseBroadcastGateway(harness.client);

    await expectLater(gateway.received('other-profile'), throwsA(isA<StateError>()));
    await expectLater(gateway.sent('other-profile'), throwsA(isA<StateError>()));
    await expectLater(
      gateway.markRead('announcement-1', 'other-profile'),
      throwsA(isA<StateError>()),
    );
    expect(
      harness.requests.where((request) => request.url.path.startsWith('/rest/v1')),
      isEmpty,
    );
  });

  test('available RTs map the successful response', () async {
    final harness = SupabaseTestHarness(
      responder: (_) async => SupabaseTestHarness.jsonResponse([
        {'id': 'rt-04', 'kode': '04', 'nama': 'Melati'},
      ]),
    );
    addTearDown(harness.close);

    final rts = await SupabaseBroadcastGateway(harness.client).availableRts();

    expect(rts, hasLength(1));
    expect(rts.single.id, 'rt-04');
    expect(rts.single.code, '04');
    expect(rts.single.name, 'Melati');
    expect(harness.requests.last.url.path, '/rest/v1/rt');
  });

  test('publish maps the edge-function result and sends requested fields',
      () async {
    final harness = SupabaseTestHarness(
      responder: (_) async => SupabaseTestHarness.jsonResponse({
        'announcement': {
          'announcement_id': 'announcement-2',
          'recipient_count': 7,
        },
      }),
    );
    addTearDown(harness.close);

    final result = await SupabaseBroadcastGateway(harness.client).publish(
      kind: 'penting',
      audience: 'rt',
      targetRtId: 'rt-04',
      title: 'Kerja bakti',
      content: 'Hari Minggu pukul 07.00.',
    );

    expect(result.id, 'announcement-2');
    expect(result.recipientCount, 7);
    final request = harness.requests.single;
    expect(request.method, 'POST');
    expect(request.url.path, '/functions/v1/broadcast-publish');
    expect(jsonDecode(request.body), {
      'jenis': 'penting',
      'audiens': 'rt',
      'target_rt_id': 'rt-04',
      'target_peran': null,
      'judul': 'Kerja bakti',
      'isi': 'Hari Minggu pukul 07.00.',
    });
  });

  test('mark-read updates only the matching unread recipient assignment',
      () async {
    final harness = SupabaseTestHarness(
      responder: (_) async => SupabaseTestHarness.emptyResponse(),
    );
    addTearDown(harness.close);
    await harness.signInAs('resident-1');

    await SupabaseBroadcastGateway(harness.client)
        .markRead('announcement-1', 'resident-1');

    final request = harness.requests.last;
    expect(request.method, 'PATCH');
    expect(request.url.path, '/rest/v1/pengumuman_penerima');
    expect(request.url.queryParameters['pengumuman_id'], 'eq.announcement-1');
    expect(request.url.queryParameters['profile_id'], 'eq.resident-1');
    expect(request.url.queryParameters['dibaca_at'], 'is.null');
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    expect(DateTime.parse(body['dibaca_at'] as String).isUtc, isTrue);
  });

  test('broadcast HTTP failures propagate from PostgREST and the function API',
      () async {
    final postgrestHarness = SupabaseTestHarness(
      responder: (_) async => SupabaseTestHarness.jsonResponse(
        {'message': 'database unavailable', 'code': 'XX000'},
        503,
      ),
    );
    addTearDown(postgrestHarness.close);
    await postgrestHarness.signInAs('resident-1');
    await expectLater(
      SupabaseBroadcastGateway(postgrestHarness.client).sent('resident-1'),
      throwsA(isA<PostgrestException>()),
    );

    final functionHarness = SupabaseTestHarness(
      responder: (_) async => SupabaseTestHarness.jsonResponse(
        {'message': 'broadcast service unavailable'},
        500,
      ),
    );
    addTearDown(functionHarness.close);
    await expectLater(
      SupabaseBroadcastGateway(functionHarness.client).publish(
        kind: 'umum',
        audience: 'rt',
        title: 'Info',
        content: 'Informasi.',
      ),
      throwsA(isA<FunctionException>()),
    );
  });
}
