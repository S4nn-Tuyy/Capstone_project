import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wesbar/m0_repository.dart';
import 'package:wesbar/ticket_repository.dart';

void main() {
  test('resident ticket parser assembles a complete address and photo path',
      () {
    final ticket = ResidentTicket.fromJson({
      'id': 'ticket-1',
      'kategori': 'listrik',
      'deskripsi': 'Lampu jalan mati',
      'status': 'baru',
      'created_at': '2026-11-27T10:00:00Z',
      'foto_path': 'resident-1/ticket-1/foto.jpg',
      'tenggat_respons_at': '2026-11-29T10:00:00Z',
      'tenggat_selesai_at': '2026-12-01T10:00:00Z',
      'direspons_at': '2026-11-27T11:00:00Z',
      'selesai_at': null,
      'unit': {
        'nomor': '08',
        'jalan': {'nama': 'Jalan Mawar'},
        'rt': {
          'kode': '05',
          'rw': {'kode': '05'},
        },
      },
    });

    expect(ticket.id, 'ticket-1');
    expect(ticket.category, 'listrik');
    expect(ticket.address, 'Jalan Mawar · No. 08 · RT 05 · RW 05');
    expect(ticket.photoPath, 'resident-1/ticket-1/foto.jpg');
    expect(ticket.responseDueAt, DateTime.utc(2026, 11, 29, 10));
    expect(ticket.completionDueAt, DateTime.utc(2026, 12, 1, 10));
    expect(ticket.respondedAt, DateTime.utc(2026, 11, 27, 11));
    expect(ticket.completedAt, isNull);
    expect(ticket.createdAt, DateTime.utc(2026, 11, 27, 10));
  });

  test('resident ticket parser uses fallback when address relations are absent',
      () {
    final ticket = ResidentTicket.fromJson({
      'id': 'ticket-2',
      'kategori': 'fasilitas',
      'deskripsi': 'Saluran tersumbat',
      'status': 'baru',
      'created_at': '2026-11-27T10:00:00Z',
      'foto_path': null,
      'tenggat_respons_at': null,
      'tenggat_selesai_at': null,
      'direspons_at': null,
      'selesai_at': null,
      'unit': null,
    });

    expect(ticket.address, 'Alamat tidak tersedia');
    expect(ticket.photoPath, isNull);
    expect(ticket.responseDueAt, isNull);
    expect(ticket.completionDueAt, isNull);
  });

  test('ticket creation is rejected when there is no authenticated session',
      () async {
    final gateway = SupabaseTicketGateway(
      SupabaseClient('https://example.supabase.co', 'test-key'),
    );
    const profile = ResidentProfile(
      id: 'resident-1',
      name: 'Warga uji',
      role: 'warga',
      verificationStatus: 'terverifikasi',
      rtId: 'rt-1',
      unitId: 'unit-1',
    );

    await expectLater(
      gateway.createTicket(
        profile: profile,
        category: 'fasilitas',
        description: 'Saluran tersumbat',
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('ticket history parser handles missing actor and optional fields', () {
    final anonymous = TicketHistoryEvent.fromJson({
      'aksi': 'dibuat',
      'created_at': '2026-11-27T10:00:00Z',
      'status_sebelum': null,
      'status_sesudah': 'baru',
      'level_sebelum': null,
      'level_sesudah': 'rt',
      'actor': null,
      'catatan': null,
    });
    final attributed = TicketHistoryEvent.fromJson({
      'aksi': 'status_diubah',
      'created_at': '2026-11-27T11:00:00Z',
      'status_sebelum': 'baru',
      'status_sesudah': 'diproses',
      'level_sebelum': 'rt',
      'level_sesudah': 'rw',
      'actor': {'full_name': 'Pengurus Demo'},
      'catatan': 'Diteruskan ke RW',
    });

    expect(anonymous.actorName, isNull);
    expect(anonymous.note, isNull);
    expect(anonymous.statusBefore, isNull);
    expect(attributed.actorName, 'Pengurus Demo');
    expect(attributed.note, 'Diteruskan ke RW');
    expect(attributed.levelBefore, 'rt');
    expect(attributed.levelAfter, 'rw');
  });
}
