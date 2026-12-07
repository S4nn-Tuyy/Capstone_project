import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wesbar/m0_repository.dart';
import 'package:wesbar/ticket_sla_pages.dart';
import 'package:wesbar/ticket_sla_repository.dart';

class _FakeTicketSlaGateway implements TicketSlaGateway {
  _FakeTicketSlaGateway(this.items);

  List<TicketSlaRule> items;
  bool failLoad = false;
  TicketSlaRule? savedRule;

  @override
  Future<List<TicketSlaRule>> rules(ResidentProfile profile) async {
    if (failLoad) throw StateError('offline');
    return items;
  }

  @override
  Future<void> saveRule({
    required ResidentProfile profile,
    String? id,
    required String category,
    required String priority,
    required String level,
    required int responseMinutes,
    required int completionMinutes,
  }) async {
    savedRule = TicketSlaRule(
      id: id ?? 'rule-new',
      category: category,
      priority: priority,
      level: level,
      responseMinutes: responseMinutes,
      completionMinutes: completionMinutes,
    );
    items = [savedRule!];
  }
}

void main() {
  const admin = ResidentProfile(
    id: 'admin-1',
    name: 'Admin',
    role: 'admin',
    verificationStatus: 'terverifikasi',
  );

  testWidgets('admin adds a rule only after filling agreed values',
      (tester) async {
    final gateway = _FakeTicketSlaGateway([]);
    await tester.pumpWidget(MaterialApp(
      home: TicketSlaManagementPage(profile: admin, gateway: gateway),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('Belum ada aturan SLA.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('ticket_sla_add')));
    await tester.pumpAndSettle();

    expect(find.text('Tambah aturan SLA'), findsOneWidget);
    expect(find.text('Masukkan jumlah menit lebih dari 0.'), findsNothing);
    await tester.tap(find.byKey(const Key('ticket_sla_save')));
    await tester.pumpAndSettle();
    expect(find.text('Pilih kategori.'), findsOneWidget);
    expect(gateway.savedRule, isNull);

    await tester.tap(find.byKey(const Key('sla_category')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fasilitas').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sla_priority')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tinggi').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sla_level')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('RW').last);
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const Key('sla_response_minutes')), '1440');
    await tester.enterText(
      find.byKey(const Key('sla_completion_minutes')),
      '10080',
    );
    await tester.tap(find.byKey(const Key('ticket_sla_save')));
    await tester.pumpAndSettle();

    expect(gateway.savedRule?.category, 'fasilitas');
    expect(gateway.savedRule?.priority, 'tinggi');
    expect(gateway.savedRule?.level, 'rw');
    expect(gateway.savedRule?.responseMinutes, 1440);
    expect(gateway.savedRule?.completionMinutes, 10080);
    expect(find.text('Fasilitas · Tinggi · RW'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('SLA rules can be retried after a load error', (tester) async {
    final gateway = _FakeTicketSlaGateway([])..failLoad = true;
    await tester.pumpWidget(MaterialApp(
      home: TicketSlaManagementPage(profile: admin, gateway: gateway),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Aturan SLA belum dapat dimuat.'), findsOneWidget);
    gateway.failLoad = false;
    await tester.tap(find.byKey(const Key('retry_ticket_sla')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Belum ada aturan SLA.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('SLA management fits a narrow screen with enlarged text',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final gateway = _FakeTicketSlaGateway([
      const TicketSlaRule(
        id: 'rule-1',
        category: 'fasilitas',
        priority: 'sedang',
        level: 'rt',
        responseMinutes: 60,
        completionMinutes: 1440,
      ),
    ]);
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.8),
          ),
          child: TicketSlaManagementPage(profile: admin, gateway: gateway),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('sla_rule_rule-1')),
      200,
      scrollable: find.byType(Scrollable).first,
    );

    expect(find.byKey(const Key('sla_rule_rule-1')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
