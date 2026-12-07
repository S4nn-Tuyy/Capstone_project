import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wesbar/m1_repository.dart';

void main() {
  test('panic outbox removes successfully delivered entries safely', () async {
    final entries = [
      jsonEncode({'request_id': 'request-1', 'jenis': 'keamanan'}),
      jsonEncode({'request_id': 'request-2', 'jenis': 'medis'}),
    ];
    final attempted = <String>[];

    final result = await retryPanicQueueEntries(entries, (item) async {
      attempted.add(item['request_id']!);
      return 200;
    });

    expect(attempted, ['request-1', 'request-2']);
    expect(result.delivered, 2);
    expect(result.pending, isEmpty);
  });

  test('panic outbox keeps failed and unattempted entries', () async {
    final entries = [
      jsonEncode({'request_id': 'request-1', 'jenis': 'keamanan'}),
      jsonEncode({'request_id': 'request-2', 'jenis': 'medis'}),
      jsonEncode({'request_id': 'request-3', 'jenis': 'kebakaran'}),
    ];
    final attempted = <String>[];

    final result = await retryPanicQueueEntries(entries, (item) async {
      final requestId = item['request_id']!;
      attempted.add(requestId);
      if (requestId == 'request-2') throw StateError('offline');
      return 200;
    });

    expect(attempted, ['request-1', 'request-2']);
    expect(result.delivered, 1);
    expect(result.pending, entries.skip(1).toList());
  });

  test('panic outbox preserves non-2xx and server errors but drops 4xx',
      () async {
    final entries = [
      jsonEncode({'request_id': 'ok', 'jenis': 'medis'}),
      jsonEncode({'request_id': 'redirect', 'jenis': 'medis'}),
      jsonEncode({'request_id': 'server', 'jenis': 'medis'}),
      jsonEncode({'request_id': 'rejected', 'jenis': 'medis'}),
    ];
    var call = 0;

    final result = await retryPanicQueueEntries(entries, (_) async {
      call++;
      if (call == 3) {
        throw FunctionException(status: 503, details: 'unavailable');
      }
      if (call == 4) {
        throw FunctionException(status: 400, details: 'invalid request');
      }
      return call == 1 ? 201 : 302;
    });

    expect(result.delivered, 1);
    expect(result.pending, [entries[1], entries[2]]);
  });

  test('panic outbox retains malformed and later entries after decode failure',
      () async {
    final entries = [
      jsonEncode({'request_id': 'first', 'jenis': 'medis'}),
      '{invalid json',
      jsonEncode({'request_id': 'last', 'jenis': 'keamanan'}),
    ];
    final attempted = <String>[];

    final result = await retryPanicQueueEntries(entries, (item) async {
      attempted.add(item['request_id']!);
      return 200;
    });

    expect(attempted, ['first']);
    expect(result.delivered, 1);
    expect(result.pending, entries.skip(1).toList());
  });

  test('incident parser reads optional escalation and recipient response', () {
    final ordinary = IncidentSummary.fromJson({
      'id': 'incident-1',
      'jenis': 'medis',
      'status': 'aktif',
      'lokasi': 'RT 05',
      'created_at': '2026-11-27T10:00:00Z',
      'eskalasi_at': null,
      'pelapor_id': null,
      'recipient_response': null,
    });
    final escalated = IncidentSummary.fromJson({
      'id': 'incident-2',
      'jenis': 'keamanan',
      'status': 'ditangani',
      'lokasi': 'RT 05',
      'created_at': '2026-11-27T10:00:00Z',
      'eskalasi_at': '2026-11-27T10:01:00Z',
      'pelapor_id': 'resident-1',
      'recipient_response': 'menuju',
    });

    expect(ordinary.escalatedAt, isNull);
    expect(ordinary.reporterId, isNull);
    expect(ordinary.recipientResponse, isNull);
    expect(escalated.escalatedAt, DateTime.utc(2026, 11, 27, 10, 1));
    expect(escalated.reporterId, 'resident-1');
    expect(escalated.recipientResponse, 'menuju');
  });

  test('emergency contact parser allows an unspecified type', () {
    final contact = EmergencyContact.fromJson({
      'nama': 'Kontak demo',
      'nomor_telepon': '0800000000',
      'jenis': null,
    });

    expect(contact.name, 'Kontak demo');
    expect(contact.phone, '0800000000');
    expect(contact.type, isNull);
  });
}
