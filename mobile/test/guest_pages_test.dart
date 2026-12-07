import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:wesbar/guest_invitation_pages.dart';
import 'package:wesbar/guest_repository.dart';
import 'package:wesbar/guest_scanner_page.dart';
import 'package:wesbar/m0_repository.dart';

const _resident = ResidentProfile(
  id: 'resident-1',
  name: 'Warga Uji',
  role: 'warga',
  verificationStatus: 'terverifikasi',
  unitId: 'unit-1',
);

const _security = ResidentProfile(
  id: 'security-1',
  name: 'Security Uji',
  role: 'security',
  verificationStatus: 'terverifikasi',
);

const _token = '10000000-0000-4000-8000-000000000001';

class _SlowCreateGuestGateway extends _FakeGuestGateway {
  final completer = Completer<GuestInvitation>();

  @override
  Future<GuestInvitation> createInvitation({
    required ResidentProfile profile,
    required String guestName,
    required DateTime validFrom,
    required DateTime validUntil,
  }) =>
      completer.future;
}

class _SlowCancelGuestGateway extends _FakeGuestGateway {
  final completer = Completer<void>();

  @override
  Future<void> cancelInvitation({
    required ResidentProfile profile,
    required String invitationId,
  }) =>
      completer.future;
}

class _FakeGuestGateway implements GuestGateway {
  final List<GuestInvitation> items = [];
  String? createdName;
  String? scannedToken;
  final localUuids = <String>[];
  bool failFirstScan = false;
  int scanCalls = 0;
  GuestScanResult scanResult = const GuestScanResult(
    valid: true,
    status: 'allowed',
    message: 'QR valid. Akses masuk diizinkan.',
    guestName: 'Tamu Uji',
    hostName: 'Warga Uji',
    unitAddress: 'Jalan Uji No. 1',
  );

  GuestInvitation _newInvitation(String guestName) {
    final now = DateTime.now();
    return GuestInvitation(
      id: 'invite-${items.length + 1}',
      guestName: guestName,
      qrToken: _token,
      validFrom: now.subtract(const Duration(minutes: 1)),
      validUntil: now.add(const Duration(hours: 2)),
      createdAt: now,
    );
  }

  @override
  Future<List<GuestInvitation>> invitations(ResidentProfile profile) async =>
      List.of(items);

  @override
  Future<GuestInvitation> createInvitation({
    required ResidentProfile profile,
    required String guestName,
    required DateTime validFrom,
    required DateTime validUntil,
  }) async {
    createdName = guestName;
    final invitation = _newInvitation(guestName);
    items.insert(0, invitation);
    return invitation;
  }

  @override
  Future<void> cancelInvitation({
    required ResidentProfile profile,
    required String invitationId,
  }) async {
    final index = items.indexWhere((item) => item.id == invitationId);
    final old = items[index];
    items[index] = GuestInvitation(
      id: old.id,
      guestName: old.guestName,
      qrToken: old.qrToken,
      validFrom: old.validFrom,
      validUntil: old.validUntil,
      createdAt: old.createdAt,
      cancelledAt: DateTime.now(),
    );
  }

  @override
  Future<GuestScanResult> scanQr({
    required ResidentProfile profile,
    required String qrToken,
    required String localUuid,
  }) async {
    scannedToken = qrToken;
    localUuids.add(localUuid);
    scanCalls++;
    if (failFirstScan && scanCalls == 1) {
      throw StateError('timeout');
    }
    return scanResult;
  }
}

void main() {
  test('invitation parser and state checks cancellation and validity window',
      () {
    final invitation = GuestInvitation.fromJson({
      'id': 'invite-1',
      'nama_tamu': 'Tamu Uji',
      'token_qr': _token,
      'berlaku_mulai_at': '2026-11-29T10:00:00Z',
      'berlaku_sampai_at': '2026-11-29T12:00:00Z',
      'dibatalkan_at': null,
      'created_at': '2026-11-29T09:00:00Z',
    });

    expect(invitation.stateAt(DateTime.parse('2026-11-29T09:30:00Z')),
        GuestInvitationState.upcoming);
    expect(invitation.stateAt(DateTime.parse('2026-11-29T11:00:00Z')),
        GuestInvitationState.active);
    expect(invitation.stateAt(DateTime.parse('2026-11-29T12:30:00Z')),
        GuestInvitationState.expired);
    final cancelled = GuestInvitation(
      id: invitation.id,
      guestName: invitation.guestName,
      qrToken: invitation.qrToken,
      validFrom: invitation.validFrom,
      validUntil: invitation.validUntil,
      createdAt: invitation.createdAt,
      cancelledAt: DateTime.parse('2026-11-29T09:30:00Z'),
    );
    expect(cancelled.stateAt(DateTime.parse('2026-11-29T11:00:00Z')),
        GuestInvitationState.cancelled);
  });

  testWidgets('resident can create invitation and display its QR',
      (tester) async {
    final gateway = _FakeGuestGateway();
    await tester.pumpWidget(MaterialApp(
      home: GuestInvitationsPage(profile: _resident, gateway: gateway),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Belum ada undangan tamu.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('create_guest_invitation')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Tamu Uji');
    await tester.tap(find.text('Buat QR'));
    await tester.pumpAndSettle();

    expect(gateway.createdName, 'Tamu Uji');
    expect(find.text('Tamu Uji'), findsOneWidget);
    await tester.tap(find.text('Tampilkan QR'));
    await tester.pumpAndSettle();
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.textContaining('dapat dipakai untuk beberapa kali masuk'),
        findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'leaving while creating an invitation does not update disposed UI',
      (tester) async {
    final gateway = _SlowCreateGuestGateway();
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => GuestInvitationsPage(
                    profile: _resident,
                    gateway: gateway,
                  ),
                ),
              ),
              child: const Text('Buka undangan'),
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Buka undangan'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('create_guest_invitation')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Tamu Uji');
    await tester.tap(find.text('Buat QR'));
    await tester.pump();

    Navigator.of(tester.element(find.byType(GuestInvitationsPage))).pop();
    await tester.pumpAndSettle();
    final now = DateTime.now();
    gateway.completer.complete(GuestInvitation(
      id: 'invite-1',
      guestName: 'Tamu Uji',
      qrToken: _token,
      validFrom: now,
      validUntil: now.add(const Duration(hours: 2)),
      createdAt: now,
    ));
    await tester.pump();

    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'leaving while cancelling an invitation does not update disposed UI',
      (tester) async {
    final gateway = _SlowCancelGuestGateway();
    final now = DateTime.now();
    gateway.items.add(GuestInvitation(
      id: 'invite-1',
      guestName: 'Tamu Uji',
      qrToken: _token,
      validFrom: now.subtract(const Duration(minutes: 1)),
      validUntil: now.add(const Duration(hours: 2)),
      createdAt: now,
    ));
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => GuestInvitationsPage(
                    profile: _resident,
                    gateway: gateway,
                  ),
                ),
              ),
              child: const Text('Buka undangan'),
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Buka undangan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Batalkan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Batalkan undangan'));
    await tester.pump();

    Navigator.of(tester.element(find.byType(GuestInvitationsPage))).pop();
    await tester.pumpAndSettle();
    gateway.completer.complete();
    await tester.pump();

    expect(tester.takeException(), isNull);
  });

  testWidgets('security can validate scanned QR and start the next scan',
      (tester) async {
    final gateway = _FakeGuestGateway();
    await tester.pumpWidget(MaterialApp(
      home: GuestQrScannerPage(
        profile: _security,
        gateway: gateway,
        scannerBuilder: (_, onCode) => Center(
          child: FilledButton(
            onPressed: () => onCode(_token),
            child: const Text('Simulasikan scan'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Simulasikan scan'));
    await tester.pumpAndSettle();
    expect(gateway.scannedToken, _token);
    expect(find.text('QR valid — akses diizinkan'), findsOneWidget);
    expect(find.text('Alamat: Jalan Uji No. 1'), findsOneWidget);

    await tester.tap(find.text('Pindai QR berikutnya'));
    await tester.pumpAndSettle();
    expect(find.text('Simulasikan scan'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('security retry reuses the scan id after a network error',
      (tester) async {
    final gateway = _FakeGuestGateway()..failFirstScan = true;
    await tester.pumpWidget(MaterialApp(
      home: GuestQrScannerPage(
        profile: _security,
        gateway: gateway,
        scannerBuilder: (_, onCode) => FilledButton(
          onPressed: () => onCode(_token),
          child: const Text('Simulasikan scan'),
        ),
      ),
    ));

    await tester.tap(find.text('Simulasikan scan'));
    await tester.pumpAndSettle();
    expect(find.text('Belum dapat divalidasi'), findsOneWidget);
    final firstId = gateway.localUuids.single;

    await tester.tap(find.text('Coba lagi'));
    await tester.pumpAndSettle();
    expect(gateway.localUuids, [firstId, firstId]);
    expect(find.text('QR valid — akses diizinkan'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('resident guest screen fits a narrow phone viewport',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final gateway = _FakeGuestGateway();
    await tester.pumpWidget(MaterialApp(
      home: GuestInvitationsPage(profile: _resident, gateway: gateway),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Buat satu QR untuk kunjungan tamu'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('security sees a clear rejection for an invalid QR',
      (tester) async {
    final gateway = _FakeGuestGateway()
      ..scanResult = const GuestScanResult(
        valid: false,
        status: 'expired',
        message: 'Undangan sudah kedaluwarsa.',
      );
    await tester.pumpWidget(MaterialApp(
      home: GuestQrScannerPage(
        profile: _security,
        gateway: gateway,
        scannerBuilder: (_, onCode) => FilledButton(
          onPressed: () => onCode(_token),
          child: const Text('Simulasikan scan'),
        ),
      ),
    ));

    await tester.tap(find.text('Simulasikan scan'));
    await tester.pumpAndSettle();
    expect(find.text('QR tidak valid'), findsOneWidget);
    expect(find.text('Undangan sudah kedaluwarsa.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
