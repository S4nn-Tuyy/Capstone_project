import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wesbar/m1_repository.dart';

import 'support/supabase_test_harness.dart';

String _queueKey(String userId) => 'wesbar.panic.outbox.$userId';

String _queueEntry(String requestId, String kind) =>
    jsonEncode({'request_id': requestId, 'jenis': kind});

Map<String, dynamic> _incidentJson({
  String id = 'incident-1',
  String status = 'aktif',
  String? reporterId = 'resident-1',
}) => {
      'id': id,
      'pelapor_id': reporterId,
      'jenis': 'keamanan',
      'status': status,
      'lokasi': 'Jalan Mawar No. 7',
      'created_at': '2026-06-01T09:00:00Z',
      'eskalasi_at': null,
    };

_functionRequest(SupabaseTestHarness harness) => harness.requests.singleWhere(
      (request) => request.url.path.endsWith('/functions/v1/panic-create'),
    );

Map<String, dynamic> _requestBody(request) =>
    Map<String, dynamic>.from(jsonDecode(request.body) as Map);


void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('SupabasePanicGateway dispatch and outbox', () {
    test('send returns a successful incident and sends the expected payload',
        () async {
      final harness = SupabaseTestHarness(
        responder: (_) => SupabaseTestHarness.jsonResponse({
          'incident': {'incident_id': 'incident-123'},
        }),
      );
      addTearDown(harness.close);
      await harness.signInAs('resident-1');
      harness.requests.clear();

      final result = await SupabasePanicGateway(harness.client).send('medis');

      expect(result.queued, isFalse);
      expect(result.incidentId, 'incident-123');
      expect(result.message, contains('diterima server'));
      final request = _functionRequest(harness);
      expect(request.method, 'POST');
      expect(request.url.path, endsWith('/functions/v1/panic-create'));
      final body = _requestBody(request);
      expect(body['jenis'], 'medis');
      expect(body['is_latihan'], isFalse);
      expect(body['request_id'], isA<String>());
      expect(body['request_id'], isNotEmpty);
    });

    test('send rejects unsupported kinds without making a request', () async {
      final harness = SupabaseTestHarness();
      addTearDown(harness.close);

      await expectLater(
        SupabasePanicGateway(harness.client).send('tidak-valid'),
        throwsArgumentError,
      );
      expect(harness.requests, isEmpty);
    });

    test('send turns a 4xx function error detail into a StateError', () async {
      final harness = SupabaseTestHarness(
        responder: (_) => SupabaseTestHarness.jsonResponse({
          'error': 'panic is not allowed',
        }, 403),
      );
      addTearDown(harness.close);
      await harness.signInAs('resident-1');

      await expectLater(
        SupabasePanicGateway(harness.client).send('keamanan'),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            'panic is not allowed',
          ),
        ),
      );
      expect(
        (await SharedPreferences.getInstance())
            .getStringList(_queueKey('resident-1')),
        isNull,
      );
    });

    test('send uses the fallback message for a 4xx without an error detail',
        () async {
      final harness = SupabaseTestHarness(
        responder: (_) => SupabaseTestHarness.jsonResponse({
          'message': 'request rejected',
        }, 400),
      );
      addTearDown(harness.close);
      await harness.signInAs('resident-1');

      await expectLater(
        SupabasePanicGateway(harness.client).send('medis'),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            'Permintaan alert ditolak server.',
          ),
        ),
      );
    });

    test('send queues a 5xx function failure', () async {
      final harness = SupabaseTestHarness(
        responder: (_) => SupabaseTestHarness.jsonResponse({
          'error': 'temporarily unavailable',
        }, 503),
      );
      addTearDown(harness.close);
      await harness.signInAs('resident-1');
      harness.requests.clear();

      final result = await SupabasePanicGateway(harness.client).send('medis');

      expect(result.queued, isTrue);
      expect(result.message, contains('Server belum merespons'));
      final sent = _requestBody(_functionRequest(harness));
      final queue = (await SharedPreferences.getInstance())
          .getStringList(_queueKey('resident-1'))!;
      expect(queue, hasLength(1));
      expect(jsonDecode(queue.single), {
        'request_id': sent['request_id'],
        'jenis': 'medis',
      });
    });

    test('send queues a 2xx response with malformed incident data', () async {
      final harness = SupabaseTestHarness(
        responder: (_) => SupabaseTestHarness.jsonResponse({
          'incident': 'not-an-object',
        }),
      );
      addTearDown(harness.close);
      await harness.signInAs('resident-1');
      harness.requests.clear();

      final result = await SupabasePanicGateway(harness.client).send('medis');

      expect(result.queued, isTrue);
      expect(result.message, contains('Koneksi belum tersedia'));
      final sent = _requestBody(_functionRequest(harness));
      final queue = (await SharedPreferences.getInstance())
          .getStringList(_queueKey('resident-1'))!;
      expect(jsonDecode(queue.single), {
        'request_id': sent['request_id'],
        'jenis': 'medis',
      });
    });

    test('retryPending returns zero without a session or with an empty queue',
        () async {
      final signedOutHarness = SupabaseTestHarness();
      addTearDown(signedOutHarness.close);
      expect(await SupabasePanicGateway(signedOutHarness.client).retryPending(), 0);
      expect(signedOutHarness.requests, isEmpty);

      final emptyHarness = SupabaseTestHarness();
      addTearDown(emptyHarness.close);
      await emptyHarness.signInAs('resident-1');
      emptyHarness.requests.clear();
      expect(await SupabasePanicGateway(emptyHarness.client).retryPending(), 0);
      expect(emptyHarness.requests, isEmpty);
    });

    test('retryPending removes successful and 4xx entries but retains 5xx',
        () async {
      final first = _queueEntry('success-1', 'medis');
      final serverFailure = _queueEntry('server-1', 'keamanan');
      final rejected = _queueEntry('rejected-1', 'lainnya');
      final harness = SupabaseTestHarness(
        responder: (request) {
          final body = _requestBody(request);
          return switch (body['request_id']) {
            'success-1' => SupabaseTestHarness.jsonResponse({'ok': true}, 201),
            'server-1' => SupabaseTestHarness.jsonResponse(
                {'error': 'unavailable'}, 503),
            'rejected-1' => SupabaseTestHarness.jsonResponse(
                {'error': 'invalid'}, 400),
            _ => SupabaseTestHarness.jsonResponse({'error': 'unexpected'}, 500),
          };
        },
      );
      addTearDown(harness.close);
      await harness.signInAs('resident-1');
      harness.requests.clear();
      final preferences = await SharedPreferences.getInstance();
      await preferences.setStringList(
        _queueKey('resident-1'),
        [first, serverFailure, rejected],
      );

      final delivered = await SupabasePanicGateway(harness.client).retryPending();

      expect(delivered, 1);
      expect(
        preferences.getStringList(_queueKey('resident-1')),
        [serverFailure],
      );
      expect(harness.requests, hasLength(3));
      for (final request in harness.requests) {
        expect(request.url.path, endsWith('/functions/v1/panic-create'));
        expect(_requestBody(request)['is_latihan'], isFalse);
      }
    });

    test('retryPending returns zero while another retry is in progress',
        () async {
      final enteredDispatch = Completer<void>();
      final releaseDispatch = Completer<void>();
      final harness = SupabaseTestHarness(
        responder: (_) async {
          if (!enteredDispatch.isCompleted) enteredDispatch.complete();
          await releaseDispatch.future;
          return SupabaseTestHarness.jsonResponse({'ok': true}, 200);
        },
      );
      addTearDown(() {
        if (!releaseDispatch.isCompleted) releaseDispatch.complete();
        harness.close();
      });
      await harness.signInAs('resident-1');
      harness.requests.clear();
      final preferences = await SharedPreferences.getInstance();
      await preferences.setStringList(
        _queueKey('resident-1'),
        [_queueEntry('request-1', 'medis')],
      );
      final gateway = SupabasePanicGateway(harness.client);

      final firstRetry = gateway.retryPending();
      await enteredDispatch.future;
      expect(await gateway.retryPending(), 0);
      releaseDispatch.complete();
      expect(await firstRetry, 1);
      expect(preferences.getStringList(_queueKey('resident-1')), isEmpty);
    });

    test('retryPanicQueueEntries applies status and function-error rules',
        () async {
      final entries = [
        _queueEntry('delivered', 'medis'),
        _queueEntry('redirect', 'medis'),
        _queueEntry('below-range', 'medis'),
        _queueEntry('server', 'keamanan'),
        _queueEntry('retryable-client', 'medis'),
        _queueEntry('rejected', 'lainnya'),
      ];
      var call = 0;

      final result = await retryPanicQueueEntries(entries, (_) async {
        call++;
        if (call == 2) return 302;
        if (call == 3) return 199;
        if (call == 4) {
          throw FunctionException(status: 503, details: 'unavailable');
        }
        if (call == 5) {
          throw FunctionException(status: 399, details: 'retryable');
        }
        if (call == 6) {
          throw FunctionException(status: 400, details: 'rejected');
        }
        return 202;
      });
      final emptyResult = await retryPanicQueueEntries([], (_) async => 200);

      expect(result.delivered, 1);
      expect(result.pending, [entries[1], entries[2], entries[3], entries[4]]);
      expect(emptyResult.delivered, 0);
      expect(emptyResult.pending, isEmpty);
    });

    test('retryPanicQueueEntries keeps unattempted entries after a generic error',
        () async {
      final entries = [
        _queueEntry('first', 'medis'),
        _queueEntry('second', 'keamanan'),
        _queueEntry('third', 'lainnya'),
      ];
      final attempted = <String>[];

      final result = await retryPanicQueueEntries(entries, (item) async {
        attempted.add(item['request_id']!);
        if (item['request_id'] == 'second') throw Exception('offline');
        return 200;
      });

      expect(attempted, ['first', 'second']);
      expect(result.delivered, 1);
      expect(result.pending, entries.skip(1).toList());
    });
  });

  group('SupabasePanicGateway read queries', () {
    test('contacts and incident reads map rows and apply their filters',
        () async {
      final harness = SupabaseTestHarness(
        responder: (request) {
          final path = request.url.path;
          if (path.endsWith('/kontak_darurat')) {
            return SupabaseTestHarness.jsonResponse([
              {
                'nama': 'Posko RT',
                'nomor_telepon': '0800000000',
                'jenis': 'keamanan',
              },
            ]);
          }
          if (path.endsWith('/insiden_penerima')) {
            return SupabaseTestHarness.jsonResponse([
              {'insiden_id': 'incoming-1', 'respons': 'menunggu'},
            ]);
          }
          if (path.endsWith('/insiden')) {
            final status = request.url.queryParameters['status'] ?? '';
            if (request.url.queryParameters.containsKey('id')) {
              return SupabaseTestHarness.jsonResponse([
                _incidentJson(id: 'incoming-1', reporterId: 'other-resident'),
              ]);
            }
            if (status.contains('selesai')) {
              return SupabaseTestHarness.jsonResponse([
                _incidentJson(id: 'history-1', status: 'selesai'),
              ]);
            }
            if (request.url.queryParameters.containsKey('pelapor_id')) {
              return SupabaseTestHarness.jsonResponse([
                _incidentJson(id: 'mine-1'),
              ]);
            }
            return SupabaseTestHarness.jsonResponse([
              _incidentJson(id: 'active-1'),
            ]);
          }
          return SupabaseTestHarness.jsonResponse([]);
        },
      );
      addTearDown(harness.close);
      final gateway = SupabasePanicGateway(harness.client);

      final contacts = await gateway.contacts('rt-01');
      final mine = await gateway.myActiveIncidents('resident-1');
      final history = await gateway.myIncidentHistory('resident-1');
      final active = await gateway.activeIncidents();
      final incoming = await gateway.incomingIncidents('resident-1');

      expect(contacts.single.name, 'Posko RT');
      expect(contacts.single.phone, '0800000000');
      expect(contacts.single.type, 'keamanan');
      expect(mine.single.id, 'mine-1');
      expect(history.single.status, 'selesai');
      expect(active.single.id, 'active-1');
      expect(incoming.single.id, 'incoming-1');
      expect(incoming.single.recipientResponse, 'menunggu');

      final contactRequest = harness.requests.singleWhere(
        (request) => request.url.path.endsWith('/kontak_darurat'),
      );
      expect(contactRequest.url.queryParameters['aktif'], 'eq.true');
      expect(
        contactRequest.url.queryParameters['or'],
        contains('rt_id.eq.rt-01'),
      );
      expect(contactRequest.url.queryParameters['order'],
          'nama.desc.nullslast');

      final incidentRequests = harness.requests
          .where((request) => request.url.path.endsWith('/insiden'))
          .toList();
      expect(incidentRequests, hasLength(4));
      expect(incidentRequests[0].url.queryParameters['pelapor_id'],
          'eq.resident-1');
      expect(incidentRequests[0].url.queryParameters['status'],
          contains('aktif'));
      expect(incidentRequests[0].url.queryParameters['order'],
          'created_at.desc.nullslast');
      expect(incidentRequests[1].url.queryParameters['status'],
          contains('selesai'));
      expect(incidentRequests[2].url.queryParameters['pelapor_id'], isNull);
      expect(incidentRequests[3].url.queryParameters['id'],
          contains('incoming-1'));
      expect(incidentRequests[3].url.queryParameters['status'],
          contains('aktif'));

      final assignmentRequest = harness.requests.singleWhere(
        (request) => request.url.path.endsWith('/insiden_penerima'),
      );
      expect(assignmentRequest.url.queryParameters['profile_id'],
          'eq.resident-1');
    });

    test('incomingIncidents returns early when there are no assignments',
        () async {
      final harness = SupabaseTestHarness(
        responder: (_) => SupabaseTestHarness.jsonResponse([]),
      );
      addTearDown(harness.close);

      expect(
        await SupabasePanicGateway(harness.client)
            .incomingIncidents('resident-1'),
        isEmpty,
      );
      expect(harness.requests, hasLength(1));
      expect(
        harness.requests.single.url.path,
        endsWith('/rest/v1/insiden_penerima'),
      );
    });

    test('read queries propagate Supabase request errors', () async {
      final harness = SupabaseTestHarness(
        responder: (_) => SupabaseTestHarness.jsonResponse({
          'code': 'XX000',
          'details': null,
          'hint': null,
          'message': 'read failed',
        }, 500),
      );
      addTearDown(harness.close);
      final gateway = SupabasePanicGateway(harness.client);

      await expectLater(gateway.contacts('rt-01'),
          throwsA(isA<PostgrestException>()));
      await expectLater(gateway.activeIncidents(),
          throwsA(isA<PostgrestException>()));
    });
  });

  group('SupabasePanicGateway response updates', () {
    test('respond accepts both response values and scopes to the signed-in user',
        () async {
      final harness = SupabaseTestHarness(
        responder: (_) => SupabaseTestHarness.jsonResponse([
          {'id': 'assignment-1'},
        ]),
      );
      addTearDown(harness.close);
      await harness.signInAs('responder-1');
      harness.requests.clear();
      final gateway = SupabasePanicGateway(harness.client);

      for (final response in ['menuju', 'tidak_bisa']) {
        await gateway.respond('incident-1', response);
      }

      expect(harness.requests, hasLength(2));
      for (var index = 0; index < harness.requests.length; index++) {
        final request = harness.requests[index];
        expect(request.method, 'PATCH');
        expect(request.url.path, endsWith('/rest/v1/insiden_penerima'));
        expect(_requestBody(request)['respons'], ['menuju', 'tidak_bisa'][index]);
        expect(request.url.queryParameters['insiden_id'], 'eq.incident-1');
        expect(request.url.queryParameters['profile_id'], 'eq.responder-1');
        expect(request.url.queryParameters['respons'], 'eq.menunggu');
      }
    });

    test('respond rejects invalid values before requesting and errors on no row',
        () async {
      final invalidHarness = SupabaseTestHarness();
      addTearDown(invalidHarness.close);
      await expectLater(
        SupabasePanicGateway(invalidHarness.client)
            .respond('incident-1', 'invalid'),
        throwsArgumentError,
      );
      expect(invalidHarness.requests, isEmpty);

      final emptyHarness = SupabaseTestHarness(
        responder: (_) => SupabaseTestHarness.jsonResponse([]),
      );
      addTearDown(emptyHarness.close);
      await emptyHarness.signInAs('responder-1');
      await expectLater(
        SupabasePanicGateway(emptyHarness.client)
            .respond('incident-1', 'menuju'),
        throwsA(isA<StateError>()),
      );
    });

    test('updateStatus accepts every supported status', () async {
      final harness = SupabaseTestHarness(
        responder: (_) => SupabaseTestHarness.jsonResponse([
          {'id': 'incident-1'},
        ]),
      );
      addTearDown(harness.close);
      final gateway = SupabasePanicGateway(harness.client);

      for (final status in ['ditangani', 'selesai', 'alarm_palsu']) {
        await gateway.updateStatus('incident-1', status);
      }

      expect(harness.requests, hasLength(3));
      for (var index = 0; index < harness.requests.length; index++) {
        final request = harness.requests[index];
        expect(request.method, 'PATCH');
        expect(request.url.path, endsWith('/rest/v1/insiden'));
        expect(_requestBody(request)['status'],
            ['ditangani', 'selesai', 'alarm_palsu'][index]);
        expect(request.url.queryParameters['id'], 'eq.incident-1');
      }
    });

    test('updateStatus rejects invalid values and errors on no row', () async {
      final invalidHarness = SupabaseTestHarness();
      addTearDown(invalidHarness.close);
      await expectLater(
        SupabasePanicGateway(invalidHarness.client)
            .updateStatus('incident-1', 'invalid'),
        throwsArgumentError,
      );
      expect(invalidHarness.requests, isEmpty);

      final emptyHarness = SupabaseTestHarness(
        responder: (_) => SupabaseTestHarness.jsonResponse([]),
      );
      addTearDown(emptyHarness.close);
      await expectLater(
        SupabasePanicGateway(emptyHarness.client)
            .updateStatus('incident-1', 'ditangani'),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('SupabasePanicGateway responder count', () {
    test('responders counts assignments that are on the way', () async {
      final harness = SupabaseTestHarness(
        responder: (_) => SupabaseTestHarness.jsonResponse([
          {'id': 'assignment-1'},
          {'id': 'assignment-2'},
        ]),
      );
      addTearDown(harness.close);

      expect(
        await SupabasePanicGateway(harness.client).responders('incident-1'),
        2,
      );
      final request = harness.requests.single;
      expect(request.method, 'GET');
      expect(request.url.path, endsWith('/rest/v1/insiden_penerima'));
      expect(request.url.queryParameters['insiden_id'], 'eq.incident-1');
      expect(request.url.queryParameters['respons'], 'eq.menuju');
    });
  });
}
