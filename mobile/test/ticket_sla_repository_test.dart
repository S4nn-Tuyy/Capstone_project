import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wesbar/m0_repository.dart';
import 'package:wesbar/ticket_sla_repository.dart';

import 'support/supabase_test_harness.dart';

void main() {
  test('SLA rules cannot be read without a signed-in admin session', () async {
    final gateway = SupabaseTicketSlaGateway(
      SupabaseClient('https://example.supabase.co', 'test-key'),
    );
    const profile = ResidentProfile(
      id: 'admin-1',
      name: 'Admin uji',
      role: 'admin',
      verificationStatus: 'terverifikasi',
    );

    await expectLater(gateway.rules(profile), throwsA(isA<StateError>()));
  });

  test('SLA rules map the successful Supabase response', () async {
    final harness = SupabaseTestHarness(
      responder: (_) async => SupabaseTestHarness.jsonResponse([
        {
          'id': 'rule-1',
          'kategori': 'fasilitas',
          'prioritas': 'sedang',
          'level': 'rt',
          'target_respons_menit': 120,
          'target_selesai_menit': 1440,
        },
      ]),
    );
    addTearDown(harness.close);
    await harness.signInAs('admin-1');
    const profile = ResidentProfile(
      id: 'admin-1',
      name: 'Admin uji',
      role: 'admin',
      verificationStatus: 'terverifikasi',
    );

    final rules = await SupabaseTicketSlaGateway(harness.client).rules(profile);

    expect(rules, hasLength(1));
    expect(rules.single.responseMinutes, 120);
    expect(rules.single.completionMinutes, 1440);
    expect(harness.requests.last.url.path, '/rest/v1/sla_aturan');
  });

  test('SLA admin guard rejects a mismatched, unverified or wrong-role profile',
      () async {
    final harness = SupabaseTestHarness();
    addTearDown(harness.close);
    await harness.signInAs('admin-1');
    final gateway = SupabaseTicketSlaGateway(harness.client);

    await expectLater(
      gateway.rules(const ResidentProfile(
        id: 'admin-2',
        name: 'Admin lain',
        role: 'admin',
        verificationStatus: 'terverifikasi',
      )),
      throwsA(isA<StateError>()),
    );
    await expectLater(
      gateway.rules(const ResidentProfile(
        id: 'admin-1',
        name: 'Belum diverifikasi',
        role: 'admin',
        verificationStatus: 'menunggu',
      )),
      throwsA(isA<StateError>()),
    );
    await expectLater(
      gateway.rules(const ResidentProfile(
        id: 'admin-1',
        name: 'Pengurus RT',
        role: 'pengurus_rt',
        verificationStatus: 'terverifikasi',
      )),
      throwsA(isA<StateError>()),
    );
    expect(harness.requests, hasLength(1)); // Auth fixture only.
  });

  test('SLA save validates every field before sending a request', () async {
    final harness = SupabaseTestHarness();
    addTearDown(harness.close);
    await harness.signInAs('admin-1');
    final gateway = SupabaseTicketSlaGateway(harness.client);
    const profile = ResidentProfile(
      id: 'admin-1',
      name: 'Admin uji',
      role: 'admin',
      verificationStatus: 'terverifikasi',
    );

    Future<void> invalid({
      String category = 'fasilitas',
      String priority = 'sedang',
      String level = 'rt',
      int responseMinutes = 60,
      int completionMinutes = 1440,
    }) async {
      await expectLater(
        gateway.saveRule(
          profile: profile,
          category: category,
          priority: priority,
          level: level,
          responseMinutes: responseMinutes,
          completionMinutes: completionMinutes,
        ),
        throwsA(isA<ArgumentError>()),
      );
    }

    await invalid(category: 'invalid');
    await invalid(priority: 'invalid');
    await invalid(level: 'invalid');
    await invalid(responseMinutes: 0);
    await invalid(responseMinutes: TicketSlaValues.maxResponseMinutes + 1);
    await invalid(completionMinutes: 0);
    expect(harness.requests, hasLength(1)); // Auth fixture only.
  });

  test('SLA save inserts and updates validated values', () async {
    final methods = <String>[];
    final harness = SupabaseTestHarness(
      responder: (request) async {
        methods.add(request.method);
        if (request.method == 'PATCH') {
          return SupabaseTestHarness.jsonResponse([
            {'id': 'rule-1'},
          ]);
        }
        return SupabaseTestHarness.jsonResponse([]);
      },
    );
    addTearDown(harness.close);
    await harness.signInAs('admin-1');
    const profile = ResidentProfile(
      id: 'admin-1',
      name: 'Admin uji',
      role: 'admin',
      verificationStatus: 'terverifikasi',
    );
    final gateway = SupabaseTicketSlaGateway(harness.client);

    await gateway.saveRule(
      profile: profile,
      category: 'fasilitas',
      priority: 'mendesak',
      level: 'rw',
      responseMinutes: TicketSlaValues.maxResponseMinutes,
      completionMinutes: 1,
    );
    await gateway.saveRule(
      profile: profile,
      id: 'rule-1',
      category: 'keamanan',
      priority: 'tinggi',
      level: 'rt',
      responseMinutes: 60,
      completionMinutes: 120,
    );

    expect(methods, ['POST', 'PATCH']);
    expect(harness.requests.last.url.queryParameters['id'], 'eq.rule-1');
  });

  test('SLA update reports a missing rule and query errors propagate', () async {
    final emptyHarness = SupabaseTestHarness(
      responder: (_) async => SupabaseTestHarness.jsonResponse([]),
    );
    addTearDown(emptyHarness.close);
    await emptyHarness.signInAs('admin-1');
    const profile = ResidentProfile(
      id: 'admin-1',
      name: 'Admin uji',
      role: 'admin',
      verificationStatus: 'terverifikasi',
    );
    final emptyGateway = SupabaseTicketSlaGateway(emptyHarness.client);

    await expectLater(
      emptyGateway.saveRule(
        profile: profile,
        id: 'missing',
        category: 'fasilitas',
        priority: 'sedang',
        level: 'rt',
        responseMinutes: 30,
        completionMinutes: 60,
      ),
      throwsA(isA<StateError>()),
    );

    final errorHarness = SupabaseTestHarness(
      responder: (_) async => SupabaseTestHarness.jsonResponse(
        {'code': 'XX000', 'message': 'simulated failure'},
        500,
      ),
    );
    addTearDown(errorHarness.close);
    await errorHarness.signInAs('admin-1');
    await expectLater(
      SupabaseTicketSlaGateway(errorHarness.client).rules(profile),
      throwsA(isA<PostgrestException>()),
    );
  });

  test('SLA rules cannot be saved without a signed-in admin session', () async {
    final gateway = SupabaseTicketSlaGateway(
      SupabaseClient('https://example.supabase.co', 'test-key'),
    );
    const profile = ResidentProfile(
      id: 'admin-1',
      name: 'Admin uji',
      role: 'admin',
      verificationStatus: 'terverifikasi',
    );

    await expectLater(
      gateway.saveRule(
        profile: profile,
        category: 'fasilitas',
        priority: 'sedang',
        level: 'rt',
        responseMinutes: 60,
        completionMinutes: 1440,
      ),
      throwsA(isA<StateError>()),
    );
  });
}
