import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wesbar/manual_gate_log_pages.dart';
import 'package:wesbar/manual_gate_log_repository.dart';
import 'package:wesbar/m0_repository.dart';

const _security = ResidentProfile(
  id: 'security-1',
  name: 'Security Uji',
  role: 'security',
  verificationStatus: 'terverifikasi',
);

class _SlowManualGateGateway extends _FakeManualGateGateway {
  final entry = Completer<void>();

  @override
  Future<void> recordEntry({
    required ResidentProfile profile,
    required String destinationId,
    required String guestName,
    required String phone,
    required String plate,
    required String decision,
  }) =>
      entry.future;
}

class _FakeManualGateGateway implements ManualGateGateway {
  final destinationsList = const [
    GateDestination(
      id: 'unit-1',
      address: 'Jalan Contoh No. 02 · RT DEMO-01 · RW 05',
    ),
  ];
  final logs = <ManualGateEntry>[];
  String? recordedName;
  String? recordedPhone;
  String? recordedPlate;
  String? recordedDestinationId;
  String? recordedDecision;

  @override
  Future<List<GateDestination>> destinations(ResidentProfile profile) async =>
      destinationsList;

  @override
  Future<List<ManualGateEntry>> entries(ResidentProfile profile) async =>
      List.of(logs);

  @override
  Future<void> recordEntry({
    required ResidentProfile profile,
    required String destinationId,
    required String guestName,
    required String phone,
    required String plate,
    required String decision,
  }) async {
    recordedName = guestName;
    recordedPhone = phone;
    recordedPlate = plate;
    recordedDestinationId = destinationId;
    recordedDecision = decision;
    final now = DateTime.utc(2026, 12, 5, 9);
    logs.insert(
      0,
      ManualGateEntry(
        id: 'manual-${logs.length + 1}',
        guestName: guestName.trim(),
        phone: phone.trim(),
        plate: plate.trim().toUpperCase(),
        destination: destinationsList
            .singleWhere((destination) => destination.id == destinationId)
            .address,
        decision: decision,
        createdAt: now,
        enteredAt: decision == 'diizinkan' ? now : null,
      ),
    );
  }

  @override
  Future<void> recordExit({
    required ResidentProfile profile,
    required String entryId,
  }) async {
    final index = logs.indexWhere((entry) => entry.id == entryId);
    if (index < 0 || !logs[index].canRecordExit) {
      throw StateError('Log tamu tidak dapat ditutup.');
    }
    final old = logs[index];
    logs[index] = ManualGateEntry(
      id: old.id,
      guestName: old.guestName,
      phone: old.phone,
      plate: old.plate,
      destination: old.destination,
      decision: old.decision,
      createdAt: old.createdAt,
      enteredAt: old.enteredAt,
      exitedAt: DateTime.utc(2026, 12, 5, 10),
    );
  }
}

Future<void> _enterRequiredFields(WidgetTester tester) async {
  const fields = {
    'manual_guest_name': 'Tamu Uji',
    'manual_guest_phone': '08123456789',
    'manual_guest_plate': 'D 1234 AB',
  };
  for (final field in fields.entries) {
    final finder = find.byKey(Key(field.key));
    await tester.ensureVisible(finder);
    await tester.enterText(finder, field.value);
  }
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
}

Future<void> _pumpManualGatePage(
  WidgetTester tester,
  _FakeManualGateGateway gateway,
) async {
  tester.view.physicalSize = const Size(800, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    home: ManualGateLogPage(profile: _security, gateway: gateway),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('manual guest form validates required fields', (tester) async {
    final gateway = _FakeManualGateGateway();
    await _pumpManualGatePage(tester, gateway);

    final submit = find.byKey(const Key('submit_manual_guest'));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(find.text('Nama tamu wajib diisi.'), findsOneWidget);
    expect(find.text('Nomor HP wajib diisi.'), findsOneWidget);
    expect(find.text('Plat kendaraan wajib diisi.'), findsOneWidget);
    expect(gateway.logs, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('security saves a guest and records the exit time',
      (tester) async {
    final gateway = _FakeManualGateGateway();
    await _pumpManualGatePage(tester, gateway);
    await _enterRequiredFields(tester);

    final submit = find.byKey(const Key('submit_manual_guest'));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(gateway.recordedName, 'Tamu Uji');
    expect(gateway.recordedPhone, '08123456789');
    expect(gateway.recordedPlate, 'D 1234 AB');
    expect(gateway.recordedDestinationId, 'unit-1');
    expect(gateway.recordedDecision, 'diizinkan');
    expect(find.text('Tamu Uji'), findsOneWidget);
    expect(find.textContaining('Tujuan: Jalan Contoh No. 02'), findsOneWidget);
    expect(find.text('Tamu dicatat masuk.'), findsOneWidget);

    final recordExit = find.byKey(const Key('record_guest_exit_manual-1'));
    await tester.dragUntilVisible(
      recordExit,
      find.byType(ListView),
      const Offset(0, -300),
    );
    await tester.tap(recordExit);
    await tester.pumpAndSettle();

    expect(gateway.logs.single.exitedAt, isNotNull);
    expect(find.textContaining('Keluar:'), findsOneWidget);
    expect(find.text('Catat waktu keluar'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('closing the page during a save does not touch disposed UI',
      (tester) async {
    final gateway = _SlowManualGateGateway();
    await _pumpManualGatePage(tester, gateway);
    await _enterRequiredFields(tester);

    final submit = find.byKey(const Key('submit_manual_guest'));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());

    gateway.entry.complete();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('denied access is logged without an exit action', (tester) async {
    final gateway = _FakeManualGateGateway();
    await _pumpManualGatePage(tester, gateway);
    await _enterRequiredFields(tester);

    final decision = find.byKey(const Key('manual_guest_decision'));
    await tester.ensureVisible(decision);
    await tester.tap(decision);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Akses ditolak'));
    await tester.pumpAndSettle();

    final submit = find.byKey(const Key('submit_manual_guest'));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(gateway.recordedDecision, 'ditolak');
    expect(gateway.logs.single.enteredAt, isNull);
    expect(gateway.logs.single.canRecordExit, isFalse);
    expect(find.text('Penolakan akses dicatat.'), findsOneWidget);
    expect(find.text('Ditolak'), findsOneWidget);
    expect(find.byKey(const Key('record_guest_exit_manual-1')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
