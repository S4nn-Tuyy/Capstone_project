import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:wesbar/m0_repository.dart';
import 'package:wesbar/ticket_pages.dart';
import 'package:wesbar/ticket_repository.dart';

class _FakeTicketGateway implements TicketGateway {
  final StreamController<void> changes = StreamController<void>.broadcast();
  List<ResidentTicket> tickets = [];
  int ticketLoads = 0;
  String? createdCategory;
  String? createdDescription;
  ResidentProfile? createdBy;
  XFile? createdPhoto;
  List<TicketHistoryEvent> historyEvents = [];
  bool failHistoryOnce = false;
  int historyCalls = 0;

  @override
  Future<List<ResidentTicket>> myTickets(String profileId) async {
    ticketLoads++;
    return tickets;
  }

  @override
  Stream<void> watchChanges(String profileId) => changes.stream;

  @override
  Future<void> dispose() => changes.close();

  @override
  Future<List<TicketHistoryEvent>> history(String ticketId) async {
    historyCalls++;
    if (failHistoryOnce) {
      failHistoryOnce = false;
      throw StateError('Riwayat belum tersedia.');
    }
    return historyEvents;
  }

  @override
  Future<void> createTicket({
    required ResidentProfile profile,
    required String category,
    required String description,
    XFile? photo,
  }) async {
    createdBy = profile;
    createdCategory = category;
    createdDescription = description;
    createdPhoto = photo;
    tickets = [
      ResidentTicket(
        id: 'ticket-1',
        category: category,
        description: description,
        status: 'baru',
        createdAt: DateTime.utc(2026, 11, 19),
        address: 'Jalan Melati No. 7 · RT 01 · RW 05',
        photoPath: photo == null ? null : 'resident-1/ticket-1/foto.png',
      ),
    ];
  }

  @override
  Future<String> signedPhotoUrl(String path) async =>
      'https://example.test/$path';
}

void main() {
  const resident = ResidentProfile(
    id: 'resident-1',
    name: 'Ani Warga',
    role: 'warga',
    verificationStatus: 'terverifikasi',
    rtId: 'rt-01',
    unitId: 'unit-7',
    address: 'Jalan Melati No. 7 · RT 01 · RW 05',
  );

  testWidgets('resident can create a ticket with category and description',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final gateway = _FakeTicketGateway();

    await tester.pumpWidget(MaterialApp(
      home: ResidentTicketsPage(profile: resident, gateway: gateway),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Belum ada tiket.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('ticket_create')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('ticket_description')),
      'Lampu jalan di depan rumah mati.',
    );
    await tester.tap(find.byKey(const Key('ticket_submit')));
    await tester.pumpAndSettle();

    expect(gateway.createdBy?.id, resident.id);
    expect(gateway.createdCategory, 'fasilitas');
    expect(gateway.createdDescription, 'Lampu jalan di depan rumah mati.');
    expect(gateway.createdPhoto, isNull);
    expect(find.byKey(const Key('ticket_ticket-1')), findsOneWidget);
    expect(find.text('Baru'), findsOneWidget);
    expect(find.textContaining('RW 05'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('resident can inspect ticket status and escalation history',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final gateway = _FakeTicketGateway()
      ..tickets = [
        ResidentTicket(
          id: 'ticket-history',
          category: 'fasilitas',
          description: 'Lampu jalan mati.',
          status: 'ditugaskan',
          createdAt: DateTime.utc(2026, 11, 19),
          address: 'Jalan Melati No. 7 · RT 01 · RW 05',
        ),
      ]
      ..historyEvents = [
        TicketHistoryEvent(
          action: 'dibuat',
          createdAt: DateTime.utc(2026, 11, 19, 8),
          statusAfter: 'baru',
        ),
        TicketHistoryEvent(
          action: 'status',
          createdAt: DateTime.utc(2026, 11, 19, 9),
          statusBefore: 'baru',
          statusAfter: 'ditugaskan',
        ),
        TicketHistoryEvent(
          action: 'eskalasi',
          createdAt: DateTime.utc(2026, 11, 19, 10),
          levelBefore: 'rt',
          levelAfter: 'rw',
          note: 'Perlu penanganan wilayah.',
        ),
      ];

    await tester.pumpWidget(MaterialApp(
      home: ResidentTicketsPage(profile: resident, gateway: gateway),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ticket_ticket-history')));
    await tester.pumpAndSettle();

    expect(find.text('Riwayat tiket'), findsOneWidget);
    expect(find.text('Tiket dibuat'), findsOneWidget);
    expect(find.text('Status Baru → Ditugaskan'), findsOneWidget);
    expect(find.text('Diteruskan dari RT ke RW'), findsOneWidget);
    expect(find.text('Catatan: Perlu penanganan wilayah.'), findsOneWidget);
    expect(gateway.historyCalls, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('resident can retry loading ticket history', (tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final gateway = _FakeTicketGateway()
      ..tickets = [
        ResidentTicket(
          id: 'ticket-history-retry',
          category: 'fasilitas',
          description: 'Lampu jalan mati.',
          status: 'baru',
          createdAt: DateTime.utc(2026, 11, 19),
          address: 'Jalan Melati No. 7 · RT 01 · RW 05',
        ),
      ]
      ..failHistoryOnce = true
      ..historyEvents = [
        TicketHistoryEvent(
          action: 'dibuat',
          createdAt: DateTime.utc(2026, 11, 19, 8),
          statusAfter: 'baru',
        ),
      ];

    await tester.pumpWidget(MaterialApp(
      home: ResidentTicketsPage(profile: resident, gateway: gateway),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ticket_ticket-history-retry')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ticket_history_retry')), findsOneWidget);

    await tester.tap(find.byKey(const Key('ticket_history_retry')));
    await tester.pumpAndSettle();

    expect(find.text('Tiket dibuat'), findsOneWidget);
    expect(gateway.historyCalls, 2);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('resident sees ticket and history updates in realtime',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final gateway = _FakeTicketGateway()
      ..tickets = [
        ResidentTicket(
          id: 'ticket-live',
          category: 'fasilitas',
          description: 'Lampu jalan mati.',
          status: 'baru',
          createdAt: DateTime.utc(2026, 11, 19),
          address: 'Jalan Melati No. 7 · RT 01 · RW 05',
        ),
      ]
      ..historyEvents = [
        TicketHistoryEvent(
          action: 'dibuat',
          createdAt: DateTime.utc(2026, 11, 19, 8),
          statusAfter: 'baru',
        ),
      ];

    await tester.pumpWidget(MaterialApp(
      home: ResidentTicketsPage(profile: resident, gateway: gateway),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Baru'), findsOneWidget);

    await tester.tap(find.byKey(const Key('ticket_ticket-live')));
    await tester.pumpAndSettle();
    expect(find.text('Tiket dibuat'), findsOneWidget);

    gateway.tickets = [
      ResidentTicket(
        id: 'ticket-live',
        category: 'fasilitas',
        description: 'Lampu jalan mati.',
        status: 'ditugaskan',
        createdAt: DateTime.utc(2026, 11, 19),
        address: 'Jalan Melati No. 7 · RT 01 · RW 05',
      ),
    ];
    gateway.historyEvents = [
      ...gateway.historyEvents,
      TicketHistoryEvent(
        action: 'status',
        createdAt: DateTime.utc(2026, 11, 19, 9),
        statusBefore: 'baru',
        statusAfter: 'ditugaskan',
      ),
    ];
    final previousTicketLoads = gateway.ticketLoads;
    gateway.changes.add(null);
    await tester.pumpAndSettle();

    expect(find.text('Ditugaskan'), findsOneWidget);
    expect(find.text('Status Baru → Ditugaskan'), findsOneWidget);
    expect(gateway.ticketLoads, greaterThan(previousTicketLoads));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('resident sees stored ticket deadlines at phone width',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final gateway = _FakeTicketGateway()
      ..tickets = [
        ResidentTicket(
          id: 'ticket-deadlines',
          category: 'fasilitas',
          description: 'Lampu jalan mati.',
          status: 'baru',
          createdAt: DateTime.utc(2026, 11, 19),
          address: 'Jalan Melati No. 7 · RT 01 · RW 05',
          responseDueAt: DateTime.utc(2099, 1, 2, 3, 4),
        ),
      ];

    await tester.pumpWidget(MaterialApp(
      home: ResidentTicketsPage(profile: resident, gateway: gateway),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ticket_ticket-deadlines')));
    await tester.pumpAndSettle();

    expect(find.text('Tenggat tiket'), findsOneWidget);
    expect(find.text('Respons'), findsOneWidget);
    expect(find.textContaining('Batas:'), findsOneWidget);
    expect(find.textContaining('2099'), findsOneWidget);
    expect(find.text('Penyelesaian'), findsOneWidget);
    expect(find.text('Tenggat belum ditetapkan'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('resident can attach an optional photo before submission',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final gateway = _FakeTicketGateway();
    final image = XFile.fromData(
      Uint8List.fromList([1, 2, 3]),
      name: 'bukti.png',
      path: 'bukti.png',
      mimeType: 'image/png',
    );
    await tester.pumpWidget(MaterialApp(
      home: ResidentTicketsPage(
        profile: resident,
        gateway: gateway,
        pickImage: () async => image,
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('ticket_create')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('ticket_description')),
      'Perlu pemeriksaan fasilitas.',
    );
    await tester.tap(find.byKey(const Key('ticket_add_photo')));
    await tester.pumpAndSettle();

    expect(find.text('bukti.png'), findsOneWidget);
    await tester.tap(find.byKey(const Key('ticket_submit')));
    await tester.pumpAndSettle();

    expect(gateway.createdPhoto?.name, 'bukti.png');
    expect(find.textContaining('Foto terlampir'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
