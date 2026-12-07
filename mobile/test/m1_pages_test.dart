import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wesbar/m0_pages.dart';
import 'package:wesbar/m0_repository.dart';
import 'package:wesbar/m1_pages.dart';
import 'package:wesbar/m1_repository.dart';

class _FakePanicGateway implements PanicGateway {
  int sends = 0;
  int contactLoads = 0;
  final changes = StreamController<void>.broadcast();
  List<EmergencyContact> emergencyContacts = [];
  List<IncidentSummary> incoming = [];
  List<IncidentSummary> mine = [];
  List<IncidentSummary> history = [];
  List<IncidentSummary> active = [];
  bool failMine = false;
  bool failHistory = false;
  bool failStatusUpdate = false;
  String? lastResponse;
  String? lastRespondedIncident;
  String? lastUpdatedStatus;

  @override
  Future<PanicSubmission> send(String kind) async {
    sends++;
    return const PanicSubmission(queued: false, incidentId: 'incident-1');
  }

  @override
  Future<int> retryPending() async => 0;

  @override
  Future<List<EmergencyContact>> contacts(String rtId) async {
    contactLoads++;
    return emergencyContacts;
  }

  @override
  Future<List<IncidentSummary>> myActiveIncidents(String profileId) async {
    if (failMine) throw StateError('offline');
    return mine;
  }

  @override
  Future<List<IncidentSummary>> myIncidentHistory(String profileId) async {
    if (failHistory) throw StateError('offline');
    return history;
  }

  @override
  Future<List<IncidentSummary>> incomingIncidents(String profileId) async =>
      incoming;

  @override
  Future<List<IncidentSummary>> activeIncidents() async => active;

  @override
  Future<int> responders(String incidentId) async => 0;

  @override
  Future<void> respond(String incidentId, String response) async {
    lastRespondedIncident = incidentId;
    lastResponse = response;
  }

  @override
  Future<void> updateStatus(String incidentId, String status) async {
    if (failStatusUpdate) throw StateError('offline');
    lastUpdatedStatus = status;
  }

  @override
  Stream<void> watchChanges(String profileId) => changes.stream;

  @override
  Future<void> dispose() async {
    if (!changes.isClosed) await changes.close();
  }
}

void main() {
  const profile = ResidentProfile(
    id: 'resident-1',
    name: 'Warga Demo',
    role: 'warga',
    verificationStatus: 'terverifikasi',
    rtId: 'rt-demo',
    unitId: 'unit-1',
  );

  testWidgets('panic countdown can be cancelled before sending',
      (tester) async {
    final gateway = _FakePanicGateway();
    await tester.pumpWidget(MaterialApp(
      home: PanicButtonPage(profile: profile, gateway: gateway),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('panic_button')));
    await tester.pump();
    expect(find.text('Alert dikirim dalam 3 detik'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Alert dikirim dalam 1 detik'), findsOneWidget);
    await tester.tap(find.byKey(const Key('cancel_panic_countdown')));
    await tester.pump();

    expect(gateway.sends, 0);
    expect(find.byKey(const Key('panic_button')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('panic list error can be retried', (tester) async {
    tester.view.physicalSize = const Size(900, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final gateway = _FakePanicGateway()..failMine = true;
    await tester.pumpWidget(MaterialApp(
      home: PanicButtonPage(profile: profile, gateway: gateway),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Insiden aktif belum dapat dimuat.'), findsOneWidget);
    final retryButton = find.byKey(const Key('retry_active_incidents'));
    expect(retryButton, findsOneWidget);

    gateway.failMine = false;
    await tester.tap(retryButton);
    await tester.pumpAndSettle();

    expect(find.text('Tidak ada insiden aktif.'), findsOneWidget);
    expect(
      find.byKey(const Key('refresh_active_incidents')),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('resident sees their resolved incident history', (tester) async {
    tester.view.physicalSize = const Size(900, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final gateway = _FakePanicGateway()
      ..history = [
        IncidentSummary(
          id: 'history-1',
          kind: 'medis',
          status: 'selesai',
          location: 'Lokasi laporan uji',
          createdAt: DateTime.utc(2026, 11, 9),
        ),
      ];
    await tester.pumpWidget(MaterialApp(
      home: PanicButtonPage(profile: profile, gateway: gateway),
    ));
    await tester.pumpAndSettle();

    final historyTile = find.byKey(const Key('incident_history_history-1'));
    await tester.scrollUntilVisible(
      historyTile,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Medis · Selesai'), findsOneWidget);
    expect(find.textContaining('Lokasi laporan uji'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('incident history error can be retried', (tester) async {
    tester.view.physicalSize = const Size(900, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final gateway = _FakePanicGateway()..failHistory = true;
    await tester.pumpWidget(MaterialApp(
      home: PanicButtonPage(profile: profile, gateway: gateway),
    ));
    await tester.pumpAndSettle();

    final retryButton = find.byKey(const Key('retry_incident_history'));
    await tester.scrollUntilVisible(
      retryButton,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Riwayat insiden belum dapat dimuat.'), findsOneWidget);

    gateway.failHistory = false;
    await tester.tap(retryButton);
    await tester.pumpAndSettle();
    expect(find.text('Belum ada insiden selesai atau alarm palsu.'),
        findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('panic screen refreshes emergency contacts on realtime changes',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final gateway = _FakePanicGateway();
    await tester.pumpWidget(MaterialApp(
      home: PanicButtonPage(profile: profile, gateway: gateway),
    ));
    await tester.pumpAndSettle();

    expect(gateway.contactLoads, 1);
    gateway.emergencyContacts = const [
      EmergencyContact(name: 'Kontak uji', phone: '000', type: 'Posko'),
    ];
    gateway.changes.add(null);
    await tester.pumpAndSettle();

    expect(gateway.contactLoads, 2);
    await tester.scrollUntilVisible(
      find.text('Kontak uji'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Kontak uji'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('panic screen fits 360px with enlarged text', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final gateway = _FakePanicGateway();
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.8),
          ),
          child: PanicButtonPage(profile: profile, gateway: gateway),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('panic_button')),
      200,
      scrollable: find.byType(Scrollable).first,
    );

    expect(find.byKey(const Key('panic_button')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('assigned incident is shown and can be acknowledged',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final gateway = _FakePanicGateway();
    await tester.pumpWidget(MaterialApp(
      home: PanicButtonPage(profile: profile, gateway: gateway),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Tidak ada alert masuk yang aktif.'), findsOneWidget);

    gateway
      ..mine = [
        IncidentSummary(
          id: 'sent-1',
          kind: 'keamanan',
          status: 'aktif',
          location: 'Jalan Pengirim No. 01',
          createdAt: DateTime.utc(2026, 11, 9),
        ),
      ]
      ..incoming = [
        IncidentSummary(
          id: 'incoming-1',
          kind: 'medis',
          status: 'aktif',
          location: 'Jalan Penerima No. 02',
          createdAt: DateTime.utc(2026, 11, 9),
          recipientResponse: 'menunggu',
        ),
      ];
    gateway.changes.add(null);
    await tester.pumpAndSettle();

    expect(find.text('Insiden aktif saya'), findsOneWidget);
    expect(find.text('Jalan Pengirim No. 01'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Alert untuk saya'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Alert untuk saya'), findsOneWidget);
    expect(find.text('Jalan Penerima No. 02'), findsOneWidget);
    final respondButton = find.byKey(const Key('respond_incoming-1_menuju'));
    expect(respondButton, findsOneWidget);
    await tester.ensureVisible(respondButton);
    await tester.pumpAndSettle();
    await tester.tap(respondButton);
    await tester.pumpAndSettle();

    expect(gateway.lastRespondedIncident, 'incoming-1');
    expect(gateway.lastResponse, 'menuju');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'RT active-incident banner appears on realtime changes and opens inbox',
      (tester) async {
    const rtProfile = ResidentProfile(
      id: 'rt-1',
      name: 'Pengurus Demo',
      role: 'pengurus_rt',
      verificationStatus: 'terverifikasi',
      rtId: 'rt-demo',
    );
    final gateway = _FakePanicGateway();
    var openedInbox = false;
    var openedTickets = false;
    var openedEmergencyContacts = false;
    await tester.pumpWidget(MaterialApp(
      home: RtVerificationPage(
        profile: rtProfile,
        loadPending: (_) async => const [],
        verify: (_, __, ___) async {},
        panicGateway: gateway,
        onSignOut: () async {},
        onOpenIncidents: () => openedInbox = true,
        onManageTickets: () => openedTickets = true,
        onManageEmergencyContacts: () => openedEmergencyContacts = true,
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('rt_active_incidents_banner')), findsNothing);
    await tester.tap(find.byKey(const Key('manage_tickets')));
    expect(openedTickets, isTrue);
    await tester.tap(find.byKey(const Key('manage_emergency_contacts')));
    expect(openedEmergencyContacts, isTrue);

    gateway.active = [
      IncidentSummary(
        id: 'active-1',
        kind: 'keamanan',
        status: 'aktif',
        location: 'DEMO-01 / Jalan Contoh No. 02',
        createdAt: DateTime.utc(2026, 11, 9),
      ),
    ];
    gateway.changes.add(null);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('rt_active_incidents_banner')), findsOneWidget);
    expect(find.text('1 insiden aktif perlu diperhatikan'), findsOneWidget);
    await tester.tap(find.byKey(const Key('rt_active_incidents_banner')));
    expect(openedInbox, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('training mode completes without creating an alert',
      (tester) async {
    final gateway = _FakePanicGateway();
    await tester.pumpWidget(MaterialApp(
      home: PanicButtonPage(profile: profile, gateway: gateway),
    ));
    await tester.pumpAndSettle();

    expect(find.text('MINTA BANTUAN'), findsOneWidget);
    await tester.tap(find.text('Latihan'));
    await tester.pump();
    expect(find.byKey(const Key('training_mode_notice')), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('LATIHAN'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('LATIHAN'), findsOneWidget);
    await tester.tap(find.byKey(const Key('panic_button')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(gateway.sends, 0);
    expect(
        find.text(
            'Mode latihan: alert tidak disimpan dan tidak dikirim ke penerima.'),
        findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('admin can open resident management from the incident inbox',
      (tester) async {
    const adminProfile = ResidentProfile(
      id: 'admin-1',
      name: 'Admin',
      role: 'admin',
      verificationStatus: 'terverifikasi',
    );
    final gateway = _FakePanicGateway();
    var openedManagement = false;
    var openedTickets = false;
    var openedSlaRules = false;
    await tester.pumpWidget(MaterialApp(
      home: IncidentInboxPage(
        profile: adminProfile,
        gateway: gateway,
        onSignOut: () async {},
        onManageResidents: () => openedManagement = true,
        onManageTickets: () => openedTickets = true,
        onManageSlaRules: () => openedSlaRules = true,
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('manage_residents')));
    expect(openedManagement, isTrue);
    await tester.tap(find.byKey(const Key('manage_tickets')));
    expect(openedTickets, isTrue);
    await tester.tap(find.byKey(const Key('manage_ticket_sla')));
    expect(openedSlaRules, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('security gate actions fit a phone and open their flows',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const security = ResidentProfile(
      id: 'security-1',
      name: 'Security Demo',
      role: 'security',
      verificationStatus: 'terverifikasi',
    );
    final gateway = _FakePanicGateway();
    var openedQr = false;
    var openedManualLog = false;
    await tester.pumpWidget(MaterialApp(
      home: IncidentInboxPage(
        profile: security,
        gateway: gateway,
        onSignOut: () async {},
        onOpenGate: () => openedQr = true,
        onRecordManualGuest: () => openedManualLog = true,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Akses gerbang'), findsOneWidget);
    await tester.tap(find.byKey(const Key('open_guest_qr_scanner')));
    expect(openedQr, isTrue);
    await tester.tap(find.byKey(const Key('open_manual_guest_log')));
    expect(openedManualLog, isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('incident inbox exercises response and status update paths',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const manager = ResidentProfile(
      id: 'manager-1',
      name: 'Pengurus Demo',
      role: 'pengurus_rw',
      verificationStatus: 'terverifikasi',
    );
    final gateway = _FakePanicGateway()
      ..active = [
        IncidentSummary(
          id: 'active-1',
          kind: 'keamanan',
          status: 'aktif',
          location: 'Lokasi uji',
          createdAt: DateTime.utc(2026, 11, 27),
        ),
      ];

    await tester.pumpWidget(MaterialApp(
      home: IncidentInboxPage(
        profile: manager,
        gateway: gateway,
        onSignOut: () async {},
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Saya menuju'));
    await tester.pumpAndSettle();
    expect(gateway.lastRespondedIncident, 'active-1');
    expect(gateway.lastResponse, 'menuju');

    gateway.failStatusUpdate = true;
    await tester.tap(find.text('Tandai ditangani'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Gagal:'), findsOneWidget);

    gateway.failStatusUpdate = false;
    await tester.tap(find.text('Tandai ditangani'));
    await tester.pumpAndSettle();
    expect(gateway.lastUpdatedStatus, 'ditangani');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('handled incident can be resolved or confirmed as false alarm',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const manager = ResidentProfile(
      id: 'manager-1',
      name: 'Pengurus Demo',
      role: 'pengurus_rw',
      verificationStatus: 'terverifikasi',
    );
    final gateway = _FakePanicGateway()
      ..active = [
        IncidentSummary(
          id: 'handled-1',
          kind: 'medis',
          status: 'ditangani',
          location: 'Lokasi uji',
          createdAt: DateTime.utc(2026, 11, 27),
        ),
      ];

    await tester.pumpWidget(MaterialApp(
      home: IncidentInboxPage(
        profile: manager,
        gateway: gateway,
        onSignOut: () async {},
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Selesai').last);
    await tester.pumpAndSettle();
    expect(gateway.lastUpdatedStatus, 'selesai');

    await tester.tap(find.text('Alarm palsu'));
    await tester.pumpAndSettle();
    expect(find.text('Tandai alarm palsu?'), findsOneWidget);
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();
    expect(gateway.lastUpdatedStatus, 'selesai');

    await tester.tap(find.text('Alarm palsu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Konfirmasi'));
    await tester.pumpAndSettle();
    expect(gateway.lastUpdatedStatus, 'alarm_palsu');
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
