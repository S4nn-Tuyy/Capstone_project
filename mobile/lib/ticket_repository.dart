import 'dart:async';

import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import 'm0_repository.dart';
import 'ticket_push_notifications.dart';

abstract final class TicketCategories {
  static const labels = {
    'fasilitas': 'Fasilitas',
    'keamanan': 'Keamanan',
    'hewan': 'Hewan',
    'listrik': 'Listrik',
  };
}

class ResidentTicket {
  static DateTime? _parseDate(dynamic value) =>
      value == null ? null : DateTime.parse(value as String);

  const ResidentTicket({
    required this.id,
    required this.category,
    required this.description,
    required this.status,
    required this.createdAt,
    required this.address,
    this.photoPath,
    this.responseDueAt,
    this.completionDueAt,
    this.respondedAt,
    this.completedAt,
  });

  final String id;
  final String category;
  final String description;
  final String status;
  final DateTime createdAt;
  final String address;
  final String? photoPath;
  final DateTime? responseDueAt;
  final DateTime? completionDueAt;
  final DateTime? respondedAt;
  final DateTime? completedAt;

  factory ResidentTicket.fromJson(Map<String, dynamic> json) {
    final unit = json['unit'] as Map<String, dynamic>?;
    final road = unit?['jalan'] as Map<String, dynamic>?;
    final rt = unit?['rt'] as Map<String, dynamic>?;
    final rw = rt?['rw'] as Map<String, dynamic>?;
    final addressParts = [
      if (road?['nama'] is String) road!['nama'] as String,
      if (unit?['nomor'] is String) 'No. ${unit!['nomor']}',
      if (rt?['kode'] is String) 'RT ${rt!['kode']}',
      if (rw?['kode'] is String) 'RW ${rw!['kode']}',
    ];
    return ResidentTicket(
      id: json['id'] as String,
      category: json['kategori'] as String,
      description: json['deskripsi'] as String,
      status: json['status'] as String,
      createdAt: DateTime.parse(json['created_at'] as String),
      address: addressParts.isEmpty
          ? 'Alamat tidak tersedia'
          : addressParts.join(' · '),
      photoPath: json['foto_path'] as String?,
      responseDueAt: _parseDate(json['tenggat_respons_at']),
      completionDueAt: _parseDate(json['tenggat_selesai_at']),
      respondedAt: _parseDate(json['direspons_at']),
      completedAt: _parseDate(json['selesai_at']),
    );
  }
}

class TicketHistoryEvent {
  const TicketHistoryEvent({
    required this.action,
    required this.createdAt,
    this.statusBefore,
    this.statusAfter,
    this.levelBefore,
    this.levelAfter,
    this.actorName,
    this.note,
  });

  final String action;
  final DateTime createdAt;
  final String? statusBefore;
  final String? statusAfter;
  final String? levelBefore;
  final String? levelAfter;
  final String? actorName;
  final String? note;

  factory TicketHistoryEvent.fromJson(Map<String, dynamic> json) {
    final actor = json['actor'] as Map<String, dynamic>?;
    return TicketHistoryEvent(
      action: json['aksi'] as String,
      createdAt: DateTime.parse(json['created_at'] as String),
      statusBefore: json['status_sebelum'] as String?,
      statusAfter: json['status_sesudah'] as String?,
      levelBefore: json['level_sebelum'] as String?,
      levelAfter: json['level_sesudah'] as String?,
      actorName: actor?['full_name'] as String?,
      note: json['catatan'] as String?,
    );
  }
}

abstract interface class TicketGateway {
  Future<List<ResidentTicket>> myTickets(String profileId);
  Future<List<TicketHistoryEvent>> history(String ticketId);
  Stream<void> watchChanges(String profileId);
  Future<void> dispose();
  Future<void> createTicket({
    required ResidentProfile profile,
    required String category,
    required String description,
    XFile? photo,
  });
  Future<String> signedPhotoUrl(String path);
}

class SupabaseTicketGateway implements TicketGateway {
  SupabaseTicketGateway(this.client);

  static const bucket = 'ticket-photos';
  static const maxPhotoBytes = 5 * 1024 * 1024;
  static const photoExpirySeconds = 600;
  static const _uuid = Uuid();
  static const _ticketSelect =
      'id, kategori, deskripsi, status, created_at, foto_path, '
      'tenggat_respons_at, tenggat_selesai_at, direspons_at, selesai_at, '
      'unit:unit_rumah!tiket_unit_id_fkey('
      'nomor, jalan:jalan!unit_rumah_jalan_id_fkey(nama), '
      'rt:rt!unit_rumah_rt_id_fkey(kode, rw:rw!rt_rw_id_fkey(kode)))';

  final SupabaseClient client;
  RealtimeChannel? _channel;
  StreamController<void>? _changes;
  String? _watchingProfileId;

  @override
  Future<List<ResidentTicket>> myTickets(String profileId) async {
    final rows = await client
        .from('tiket')
        .select(_ticketSelect)
        .eq('pelapor_id', profileId)
        .order('created_at', ascending: false);
    return rows.map(ResidentTicket.fromJson).toList();
  }

  @override
  Future<List<TicketHistoryEvent>> history(String ticketId) async {
    final rows = await client
        .from('tiket_riwayat')
        .select('aksi, status_sebelum, status_sesudah, level_sebelum, '
            'level_sesudah, catatan, created_at')
        .eq('tiket_id', ticketId)
        .order('created_at');
    return rows.map(TicketHistoryEvent.fromJson).toList();
  }

  @override
  Stream<void> watchChanges(String profileId) {
    final current = _changes;
    if (current != null) {
      if (_watchingProfileId != profileId) {
        throw StateError('Gateway tiket sedang digunakan oleh profil lain.');
      }
      return current.stream;
    }

    final changes = StreamController<void>.broadcast();
    _changes = changes;
    _watchingProfileId = profileId;
    void notifyChange(_) {
      if (!changes.isClosed) changes.add(null);
    }

    _channel = client
        .channel('tickets-$profileId')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'tiket',
          callback: notifyChange,
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'tiket_riwayat',
          callback: notifyChange,
        )
        .subscribe();
    return changes.stream;
  }

  @override
  Future<void> dispose() async {
    final channel = _channel;
    _channel = null;
    if (channel != null) await client.removeChannel(channel);

    final changes = _changes;
    _changes = null;
    _watchingProfileId = null;
    await changes?.close();
  }

  @override
  Future<void> createTicket({
    required ResidentProfile profile,
    required String category,
    required String description,
    XFile? photo,
  }) async {
    final currentUserId = client.auth.currentUser?.id;
    if (currentUserId == null || currentUserId != profile.id) {
      throw StateError('Sesi warga tidak valid. Silakan masuk kembali.');
    }
    if (profile.role != 'warga' ||
        profile.rtId == null ||
        profile.unitId == null) {
      throw StateError('Hanya warga terverifikasi yang dapat membuat tiket.');
    }
    if (!TicketCategories.labels.containsKey(category)) {
      throw ArgumentError.value(category, 'category');
    }
    if (description.trim().isEmpty) {
      throw ArgumentError.value(description, 'description');
    }

    final ticketId = _uuid.v4();
    String? photoPath;
    try {
      if (photo != null) {
        final bytes = await photo.readAsBytes();
        if (bytes.isEmpty || bytes.length > maxPhotoBytes) {
          throw StateError('Ukuran foto harus antara 1 byte dan 5 MB.');
        }
        final extension = _photoExtension(photo);
        photoPath = '$currentUserId/$ticketId/foto.$extension';
        await client.storage.from(bucket).uploadBinary(
              photoPath,
              bytes,
              fileOptions: FileOptions(
                contentType: _contentType(extension),
                upsert: false,
              ),
            );
      }

      await client.from('tiket').insert({
        'id': ticketId,
        'pelapor_id': currentUserId,
        'rt_id': profile.rtId,
        'unit_id': profile.unitId,
        'kategori': category,
        'deskripsi': description.trim(),
        if (photoPath != null) 'foto_path': photoPath,
      });
    } catch (_) {
      if (photoPath != null) {
        try {
          await client.storage.from(bucket).remove([photoPath]);
        } catch (_) {
          // Keep the original ticket error; storage cleanup is best-effort.
        }
      }
      rethrow;
    }

    await requestTicketPushNotification(
      client: client,
      profileId: currentUserId,
      ticketId: ticketId,
      action: 'dibuat',
    );
  }

  @override
  Future<String> signedPhotoUrl(String path) =>
      client.storage.from(bucket).createSignedUrl(path, photoExpirySeconds);

  String _photoExtension(XFile photo) {
    final mimeType = photo.mimeType?.toLowerCase();
    if (mimeType == 'image/jpeg' || mimeType == 'image/jpg') return 'jpg';
    if (mimeType == 'image/png') return 'png';
    if (mimeType == 'image/webp') return 'webp';

    final extension = photo.name.split('.').last.toLowerCase();
    if (const ['jpg', 'jpeg'].contains(extension)) return 'jpg';
    if (const ['png', 'webp'].contains(extension)) return extension;
    throw StateError('Format foto yang didukung: JPG, PNG, atau WebP.');
  }

  String _contentType(String extension) => switch (extension) {
        'jpg' => 'image/jpeg',
        'png' => 'image/png',
        'webp' => 'image/webp',
        _ => throw ArgumentError.value(extension, 'extension'),
      };
}
