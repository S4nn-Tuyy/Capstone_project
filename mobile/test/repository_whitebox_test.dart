import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wesbar/broadcast_repository.dart';
import 'package:wesbar/emergency_contact_repository.dart';
import 'package:wesbar/m0_repository.dart';
import 'package:wesbar/m1_repository.dart';
import 'package:wesbar/resident_repository.dart';
import 'package:wesbar/ticket_management_repository.dart';

SupabaseClient _client() =>
    SupabaseClient('https://example.supabase.co', 'test-publishable-key');

void main() {
  group('Resident profile and management parsers', () {
    test('profile parser builds a complete address and verification state', () {
      final profile = ResidentProfile.fromJson({
        'id': 'resident-1',
        'full_name': 'Warga Uji',
        'role': 'warga',
        'verification_status': 'terverifikasi',
        'rt_id': 'rt-1',
        'unit_id': 'unit-1',
        'unit': {
          'nomor': '08',
          'jalan': {'nama': 'Jalan Mawar'},
          'rt': {
            'kode': '05',
            'rw': {'kode': '05'},
          },
        },
      });

      expect(profile.address, 'Jalan Mawar No. 08 · RT 05 · RW 05');
      expect(profile.isVerified, isTrue);
      expect(profile.rtId, 'rt-1');
    });

    test('profile parser handles absent unit and address relations', () {
      final noUnit = ResidentProfile.fromJson({
        'id': 'resident-2',
        'full_name': 'Tanpa Unit',
        'role': 'warga',
        'verification_status': 'menunggu',
        'unit': null,
      });
      final partialUnit = ResidentProfile.fromJson({
        'id': 'resident-3',
        'full_name': 'Unit Parsial',
        'role': 'warga',
        'verification_status': 'ditolak',
        'unit': {'nomor': '02'},
      });

      expect(noUnit.address, isNull);
      expect(noUnit.isVerified, isFalse);
      expect(partialUnit.address, 'Jalan tidak diketahui No. 02');
    });

    test('resident parser formats complete and missing address data', () {
      final complete = ManagedResident.fromJson({
        'id': 'resident-1',
        'full_name': 'Warga Uji',
        'rt_id': 'rt-1',
        'unit_id': 'unit-1',
        'verification_status': 'terverifikasi',
        'unit': {
          'nomor': '08',
          'jalan': {'nama': 'Jalan Mawar'},
          'rt': {
            'kode': '05',
            'rw': {'kode': '05'},
          },
        },
      });
      final noAddress = ManagedResident.fromJson({
        'id': 'resident-2',
        'full_name': 'Tanpa Alamat',
        'rt_id': 'rt-1',
        'unit_id': 'unit-2',
        'verification_status': 'menunggu',
        'unit': null,
      });

      expect(complete.address, 'Jalan Mawar · No. 08 · RT 05 · RW 05');
      expect(noAddress.address, 'Alamat belum tersedia');
    });

    test('house parser applies fallback labels to missing relations', () {
      final complete = ResidentHouse.fromJson({
        'id': 'unit-1',
        'rt_id': 'rt-1',
        'nomor': '08',
        'jalan': {'nama': 'Jalan Mawar'},
        'rt': {
          'kode': '05',
          'rw': {'kode': '05'}
        },
      });
      final partial = ResidentHouse.fromJson({
        'id': 'unit-2',
        'rt_id': 'rt-1',
        'nomor': '09',
      });

      expect(complete.label, 'Jalan Mawar No. 08 · RT 05 · RW 05');
      expect(partial.streetName, 'Jalan tidak diketahui');
      expect(partial.rtCode, '—');
      expect(partial.rwCode, '—');
    });
  });

  group('Ticket management model and guards', () {
    Map<String, dynamic> ticketJson({
      dynamic responseDue,
      dynamic completionDue,
      dynamic respondedAt,
      Map<String, dynamic>? reporter,
      Map<String, dynamic>? unit,
      Map<String, dynamic>? rt,
    }) =>
        {
          'id': 'ticket-1',
          'rt_id': 'rt-1',
          'kategori': 'fasilitas',
          'prioritas': 'sedang',
          'level': 'rt',
          'status': 'baru',
          'deskripsi': 'Lampu jalan mati',
          'created_at': '2026-11-27T10:00:00Z',
          'pelapor': reporter,
          'unit': unit,
          'rt': rt,
          'foto_path': null,
          'tenggat_respons_at': responseDue,
          'tenggat_selesai_at': completionDue,
          'direspons_at': respondedAt,
        };

    test('managed ticket parser reads address, reporter and SLA timestamps',
        () {
      final ticket = ManagedTicket.fromJson(ticketJson(
        responseDue: '2026-11-27T11:00:00Z',
        completionDue: '2026-11-28T10:00:00Z',
        reporter: {'full_name': 'Warga Uji'},
        unit: {
          'nomor': '08',
          'jalan': {'nama': 'Jalan Mawar'},
        },
        rt: {
          'kode': '05',
          'rw': {'kode': '05'}
        },
      ));

      expect(ticket.reporterName, 'Warga Uji');
      expect(ticket.address, 'Jalan Mawar · No. 08 · RT 05 · RW 05');
      expect(ticket.responseDueAt, DateTime.utc(2026, 11, 27, 11));
      expect(ticket.completionDueAt, DateTime.utc(2026, 11, 28, 10));
      expect(ticket.respondedAt, isNull);
    });

    test('managed ticket parser uses fallbacks and nullable dates', () {
      final ticket = ManagedTicket.fromJson(ticketJson());

      expect(ticket.reporterName, 'Warga tidak diketahui');
      expect(ticket.address, 'Alamat tidak tersedia');
      expect(ticket.responseDueAt, isNull);
      expect(ticket.completionDueAt, isNull);
      expect(ticket.respondedAt, isNull);
    });

    test('response-overdue calculation covers deadline and response states',
        () {
      final pending = ManagedTicket.fromJson(ticketJson(
        responseDue: '2026-11-27T11:00:00Z',
      ));
      final responded = ManagedTicket.fromJson(ticketJson(
        responseDue: '2026-11-27T11:00:00Z',
        respondedAt: '2026-11-27T10:30:00Z',
      ));
      final beforeDeadline = DateTime.utc(2026, 11, 27, 10, 59);
      final atDeadline = DateTime.utc(2026, 11, 27, 11);

      expect(pending.isResponseOverdueAt(beforeDeadline), isFalse);
      expect(pending.isResponseOverdueAt(atDeadline), isTrue);
      expect(responded.isResponseOverdueAt(atDeadline), isFalse);
    });

    test('ticket management methods reject missing sessions before requests',
        () async {
      final gateway = SupabaseTicketManagementGateway(_client());
      const resident = ResidentProfile(
        id: 'resident-1',
        name: 'Warga Uji',
        role: 'warga',
        verificationStatus: 'terverifikasi',
      );

      await expectLater(gateway.tickets(resident), throwsA(isA<StateError>()));
      await expectLater(
        gateway.updateStatus(
          profile: resident,
          ticketId: 'ticket-1',
          status: 'diproses',
        ),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        gateway.escalate(
          profile: resident,
          ticketId: 'ticket-1',
          reason: 'Perlu ditangani RW',
        ),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('Broadcast models and session guards', () {
    test('announcement parser handles unsent, unread and populated dates', () {
      final draft = BroadcastAnnouncement.fromJson({
        'id': 'announcement-1',
        'jenis': 'informasi',
        'audiens': 'rt',
        'judul': 'Informasi warga',
        'isi': 'Isi pengumuman',
        'created_at': '2026-11-27T10:00:00Z',
        'terkirim_at': null,
        'dibaca_at': null,
      });
      final read = BroadcastAnnouncement.fromJson({
        'id': 'announcement-2',
        'jenis': 'darurat',
        'audiens': 'semua',
        'judul': 'Pemberitahuan',
        'isi': 'Isi pemberitahuan',
        'created_at': '2026-11-27T10:00:00Z',
        'terkirim_at': '2026-11-27T10:01:00Z',
        'dibaca_at': '2026-11-27T10:02:00Z',
      });

      expect(draft.sentAt, isNull);
      expect(draft.readAt, isNull);
      expect(read.sentAt, DateTime.utc(2026, 11, 27, 10, 1));
      expect(read.readAt, DateTime.utc(2026, 11, 27, 10, 2));
    });

    test('RT parser maps identifier, code and name', () {
      final rt = BroadcastRt.fromJson({
        'id': 'rt-1',
        'kode': '05',
        'nama': 'Rukun Tetangga 05',
      });

      expect(rt.id, 'rt-1');
      expect(rt.code, '05');
      expect(rt.name, 'Rukun Tetangga 05');
    });

    test('broadcast read operations reject unauthenticated sessions', () async {
      final gateway = SupabaseBroadcastGateway(_client());

      await expectLater(
        gateway.received('resident-1'),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        gateway.sent('resident-1'),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        gateway.markRead('announcement-1', 'resident-1'),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('Emergency contact model and access guard', () {
    test('managed contact parser maps active state and optional type', () {
      final active = ManagedEmergencyContact.fromJson({
        'id': 'contact-1',
        'nama': 'Posko RW',
        'nomor_telepon': '0800000000',
        'jenis': 'keamanan',
        'aktif': true,
      });
      final unspecified = ManagedEmergencyContact.fromJson({
        'id': 'contact-2',
        'nama': 'Ambulans',
        'nomor_telepon': '0811111111',
        'jenis': null,
        'aktif': false,
      });

      expect(active.type, 'keamanan');
      expect(active.active, isTrue);
      expect(unspecified.type, isNull);
      expect(unspecified.active, isFalse);
    });

    test('contact management rejects a missing manager session', () async {
      const profile = ResidentProfile(
        id: 'manager-1',
        name: 'Pengurus RT',
        role: 'pengurus_rt',
        verificationStatus: 'terverifikasi',
        rtId: 'rt-1',
      );
      final gateway = SupabaseEmergencyContactManagementGateway(_client());

      await expectLater(gateway.contacts(profile), throwsA(isA<StateError>()));
      await expectLater(
        gateway.save(
          profile: profile,
          name: 'Posko',
          phone: '0800000000',
        ),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        gateway.setActive(
          profile: profile,
          contactId: 'contact-1',
          active: false,
        ),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('M0 and Panic repository guards', () {
    test('profile repository returns no profile without a signed-in user',
        () async {
      final repository = M0Repository(_client());

      expect(repository.signedInUser, isNull);
      expect(await repository.getMyProfile(), isNull);
      await expectLater(
        repository.registerResident(
          name: 'Warga Uji',
          phone: '',
          rtCode: '05',
          jalanName: 'Jalan Mawar',
          houseNumber: '08',
          consent: true,
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('panic gateway validates inputs and skips retry while signed out',
        () async {
      final gateway = SupabasePanicGateway(_client());

      await expectLater(gateway.send('tidak_valid'), throwsArgumentError);
      await expectLater(
        gateway.respond('incident-1', 'tidak_valid'),
        throwsArgumentError,
      );
      await expectLater(
        gateway.updateStatus('incident-1', 'tidak_valid'),
        throwsArgumentError,
      );
      expect(await gateway.retryPending(), 0);
    });
  });
}
