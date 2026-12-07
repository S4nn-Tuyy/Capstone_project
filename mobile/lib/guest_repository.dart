import 'package:supabase_flutter/supabase_flutter.dart';

import 'm0_repository.dart';

enum GuestInvitationState { upcoming, active, expired, cancelled }

class GuestInvitation {
  const GuestInvitation({
    required this.id,
    required this.guestName,
    required this.qrToken,
    required this.validFrom,
    required this.validUntil,
    required this.createdAt,
    this.cancelledAt,
  });

  final String id;
  final String guestName;
  final String qrToken;
  final DateTime validFrom;
  final DateTime validUntil;
  final DateTime createdAt;
  final DateTime? cancelledAt;

  GuestInvitationState stateAt(DateTime now) {
    if (cancelledAt != null) return GuestInvitationState.cancelled;
    if (now.isBefore(validFrom)) return GuestInvitationState.upcoming;
    if (now.isAfter(validUntil)) return GuestInvitationState.expired;
    return GuestInvitationState.active;
  }

  factory GuestInvitation.fromJson(Map<String, dynamic> json) =>
      GuestInvitation(
        id: json['id'] as String,
        guestName: json['nama_tamu'] as String,
        qrToken: json['token_qr'] as String,
        validFrom: DateTime.parse(json['berlaku_mulai_at'] as String),
        validUntil: DateTime.parse(json['berlaku_sampai_at'] as String),
        createdAt: DateTime.parse(json['created_at'] as String),
        cancelledAt: json['dibatalkan_at'] == null
            ? null
            : DateTime.parse(json['dibatalkan_at'] as String),
      );
}

class GuestScanResult {
  const GuestScanResult({
    required this.valid,
    required this.status,
    required this.message,
    this.guestName,
    this.hostName,
    this.unitAddress,
    this.entryAt,
  });

  final bool valid;
  final String status;
  final String message;
  final String? guestName;
  final String? hostName;
  final String? unitAddress;
  final DateTime? entryAt;

  factory GuestScanResult.fromJson(Map<String, dynamic> json) =>
      GuestScanResult(
        valid: json['valid'] as bool,
        status: json['status'] as String,
        message: json['message'] as String,
        guestName: json['guest_name'] as String?,
        hostName: json['host_name'] as String?,
        unitAddress: json['unit_address'] as String?,
        entryAt: json['entry_at'] == null
            ? null
            : DateTime.parse(json['entry_at'] as String),
      );
}

abstract interface class GuestGateway {
  Future<List<GuestInvitation>> invitations(ResidentProfile profile);

  Future<GuestInvitation> createInvitation({
    required ResidentProfile profile,
    required String guestName,
    required DateTime validFrom,
    required DateTime validUntil,
  });

  Future<void> cancelInvitation({
    required ResidentProfile profile,
    required String invitationId,
  });

  Future<GuestScanResult> scanQr({
    required ResidentProfile profile,
    required String qrToken,
    required String localUuid,
  });
}

class SupabaseGuestGateway implements GuestGateway {
  const SupabaseGuestGateway(this.client);

  final SupabaseClient client;

  static const _invitationSelect = 'id, nama_tamu, token_qr, '
      'berlaku_mulai_at, berlaku_sampai_at, dibatalkan_at, created_at';
  static final _uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-'
    r'[89aAbB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
  );

  void _requireResident(ResidentProfile profile) {
    final userId = client.auth.currentUser?.id;
    if (userId == null || userId != profile.id) {
      throw StateError('Sesi warga tidak valid. Silakan masuk kembali.');
    }
    if (profile.role != 'warga' ||
        !profile.isVerified ||
        profile.unitId == null) {
      throw StateError('Hanya warga terverifikasi dengan unit yang dapat '
          'mengelola undangan tamu.');
    }
  }

  void _requireSecurity(ResidentProfile profile) {
    final userId = client.auth.currentUser?.id;
    if (userId == null || userId != profile.id) {
      throw StateError('Sesi security tidak valid. Silakan masuk kembali.');
    }
    if (profile.role != 'security' || !profile.isVerified) {
      throw StateError(
          'Hanya security terverifikasi yang dapat memvalidasi QR.');
    }
  }

  @override
  Future<List<GuestInvitation>> invitations(ResidentProfile profile) async {
    _requireResident(profile);
    final rows = await client
        .from('undangan_tamu')
        .select(_invitationSelect)
        .eq('tuan_rumah_id', profile.id)
        .order('created_at', ascending: false);
    return rows.map(GuestInvitation.fromJson).toList();
  }

  @override
  Future<GuestInvitation> createInvitation({
    required ResidentProfile profile,
    required String guestName,
    required DateTime validFrom,
    required DateTime validUntil,
  }) async {
    _requireResident(profile);
    final normalizedName = guestName.trim();
    if (normalizedName.isEmpty || normalizedName.length > 120) {
      throw ArgumentError.value(guestName, 'guestName',
          'Nama tamu wajib diisi dan maksimal 120 karakter.');
    }
    if (!validUntil.isAfter(validFrom)) {
      throw ArgumentError.value(
          validUntil, 'validUntil', 'Waktu akhir harus setelah waktu mulai.');
    }

    final row = await client
        .from('undangan_tamu')
        .insert({
          'tuan_rumah_id': profile.id,
          'unit_id': profile.unitId,
          'nama_tamu': normalizedName,
          'berlaku_mulai_at': validFrom.toUtc().toIso8601String(),
          'berlaku_sampai_at': validUntil.toUtc().toIso8601String(),
        })
        .select(_invitationSelect)
        .single();
    return GuestInvitation.fromJson(row);
  }

  @override
  Future<void> cancelInvitation({
    required ResidentProfile profile,
    required String invitationId,
  }) async {
    _requireResident(profile);
    final rows = await client
        .from('undangan_tamu')
        .update({'dibatalkan_at': DateTime.now().toUtc().toIso8601String()})
        .eq('id', invitationId)
        .eq('tuan_rumah_id', profile.id)
        .isFilter('dibatalkan_at', null)
        .select('id');
    if (rows.isEmpty) {
      throw StateError('Undangan tidak ditemukan atau sudah dibatalkan.');
    }
  }

  @override
  Future<GuestScanResult> scanQr({
    required ResidentProfile profile,
    required String qrToken,
    required String localUuid,
  }) async {
    _requireSecurity(profile);
    if (!_uuidPattern.hasMatch(qrToken)) {
      return const GuestScanResult(
        valid: false,
        status: 'invalid_format',
        message:
            'QR tidak dikenali. Minta tamu menunjukkan QR undangan Wesbar.',
      );
    }
    if (!_uuidPattern.hasMatch(localUuid)) {
      throw ArgumentError.value(
          localUuid, 'localUuid', 'ID pemindaian tidak valid.');
    }

    final response = await client.rpc('scan_guest_qr', params: {
      'p_token_qr': qrToken,
      'p_local_uuid': localUuid,
    });
    if (response is! Map) {
      throw const FormatException('Respons validasi QR tidak dikenali.');
    }
    return GuestScanResult.fromJson(Map<String, dynamic>.from(response));
  }
}
