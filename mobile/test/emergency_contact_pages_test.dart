import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wesbar/emergency_contact_pages.dart';
import 'package:wesbar/emergency_contact_repository.dart';
import 'package:wesbar/m0_repository.dart';

class _FakeEmergencyContactGateway
    implements EmergencyContactManagementGateway {
  _FakeEmergencyContactGateway({this.items = const []});

  List<ManagedEmergencyContact> items;
  String? savedName;
  String? savedPhone;
  String? savedType;
  String? changedContactId;
  bool? changedActive;
  int _nextId = 1;

  @override
  Future<List<ManagedEmergencyContact>> contacts(
          ResidentProfile profile) async =>
      List.of(items);

  @override
  Future<void> save({
    required ResidentProfile profile,
    String? contactId,
    required String name,
    required String phone,
    String? type,
  }) async {
    savedName = name;
    savedPhone = phone;
    savedType = type;
    if (contactId == null) {
      items = [
        ...items,
        ManagedEmergencyContact(
          id: 'contact-${_nextId++}',
          name: name,
          phone: phone,
          type: type,
          active: true,
        ),
      ];
      return;
    }
    items = [
      for (final item in items)
        if (item.id == contactId)
          ManagedEmergencyContact(
            id: item.id,
            name: name,
            phone: phone,
            type: type,
            active: item.active,
          )
        else
          item,
    ];
  }

  @override
  Future<void> setActive({
    required ResidentProfile profile,
    required String contactId,
    required bool active,
  }) async {
    changedContactId = contactId;
    changedActive = active;
    items = [
      for (final item in items)
        if (item.id == contactId)
          ManagedEmergencyContact(
            id: item.id,
            name: item.name,
            phone: item.phone,
            type: item.type,
            active: active,
          )
        else
          item,
    ];
  }
}

void main() {
  const rtManager = ResidentProfile(
    id: 'rt-manager-1',
    name: 'Pengurus RT',
    role: 'pengurus_rt',
    verificationStatus: 'terverifikasi',
    rtId: 'rt-01',
  );

  testWidgets('RT manager can add a confirmed emergency contact',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final gateway = _FakeEmergencyContactGateway();

    await tester.pumpWidget(MaterialApp(
      home: EmergencyContactManagementPage(
        profile: rtManager,
        gateway: gateway,
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Belum ada kontak untuk RT ini.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('emergency_contact_add_empty')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('emergency_contact_save')));
    await tester.pumpAndSettle();
    expect(find.text('Nama wajib diisi.'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('emergency_contact_name')),
      'Pos RT',
    );
    await tester.enterText(
      find.byKey(const Key('emergency_contact_phone')),
      '081200000001',
    );
    await tester.tap(find.byKey(const Key('emergency_contact_save')));
    await tester.pumpAndSettle();

    expect(gateway.savedName, 'Pos RT');
    expect(gateway.savedPhone, '081200000001');
    expect(gateway.savedType, isNull);
    expect(find.text('Pos RT'), findsOneWidget);
    expect(find.textContaining('081200000001'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('RT manager can update an existing contact', (tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final gateway = _FakeEmergencyContactGateway(
      items: const [
        ManagedEmergencyContact(
          id: 'contact-1',
          name: 'Pos RT',
          phone: '081200000001',
          type: 'keamanan',
          active: true,
        ),
      ],
    );

    await tester.pumpWidget(MaterialApp(
      home: EmergencyContactManagementPage(
        profile: rtManager,
        gateway: gateway,
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Aksi untuk Pos RT'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ubah'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('emergency_contact_name')),
      'Pos Keamanan RT',
    );
    await tester.enterText(
      find.byKey(const Key('emergency_contact_phone')),
      '081200000002',
    );
    await tester.tap(find.byKey(const Key('emergency_contact_save')));
    await tester.pumpAndSettle();

    expect(gateway.savedName, 'Pos Keamanan RT');
    expect(gateway.savedPhone, '081200000002');
    expect(gateway.savedType, 'keamanan');
    expect(gateway.items.single.active, isTrue);
    expect(find.text('Pos Keamanan RT'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('RT manager can deactivate a contact without deleting it',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final gateway = _FakeEmergencyContactGateway(
      items: const [
        ManagedEmergencyContact(
          id: 'contact-1',
          name: 'Pos RT',
          phone: '081200000001',
          active: true,
        ),
      ],
    );

    await tester.pumpWidget(MaterialApp(
      home: EmergencyContactManagementPage(
        profile: rtManager,
        gateway: gateway,
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Aksi untuk Pos RT'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nonaktifkan'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('emergency_contact_confirm_toggle')));
    await tester.pumpAndSettle();

    expect(gateway.changedContactId, 'contact-1');
    expect(gateway.changedActive, isFalse);
    expect(gateway.items.single.active, isFalse);
    expect(find.textContaining('Nonaktif'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
