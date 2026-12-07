import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import 'm0_repository.dart';

class GateDestination {
  const GateDestination({required this.id, required this.address});

  final String id;
  final String address;

  factory GateDestination.fromJson(Map<String, dynamic> json) =>
      GateDestination(
        id: json['unit_id'] as String,
        address: json['address'] as String,
      );
}

class ManualGateEntry {
  const ManualGateEntry({
    required this.id,
    required this.guestName,
    required this.phone,
    required this.plate,
    required this.destination,
    required this.decision,
    required this.createdAt,
    this.enteredAt,
    this.exitedAt,
  });

  final String id;
  final String guestName;
  final String phone;
  final String plate;
  final String destination;
  final String decision;
  final DateTime createdAt;
  final DateTime? enteredAt;
  final DateTime? exitedAt;

  bool get canRecordExit => decision == 'diizinkan' && exitedAt == null;

  factory ManualGateEntry.fromJson(Map<String, dynamic> json) =>
      ManualGateEntry(
        id: json['log_id'] as String,
        guestName: json['nama_tamu'] as String,
        phone: json['nomor_telepon'] as String,
        plate: json['plat_kendaraan'] as String,
        destination: json['tujuan'] as String,
        decision: json['keputusan'] as String,
        createdAt: DateTime.parse(json['created_at'] as String),
        enteredAt: json['masuk_at'] == null
            ? null
            : DateTime.parse(json['masuk_at'] as String),
        exitedAt: json['keluar_at'] == null
            ? null
            : DateTime.parse(json['keluar_at'] as String),
      );
}

abstract interface class ManualGateGateway {
  Future<List<GateDestination>> destinations(ResidentProfile profile);
  Future<List<ManualGateEntry>> entries(ResidentProfile profile);

  Future<void> recordEntry({
    required ResidentProfile profile,
    required String destinationId,
    required String guestName,
    required String phone,
    required String plate,
    required String decision,
  });

  Future<void> recordExit({
    required ResidentProfile profile,
    required String entryId,
  });
}

class SupabaseManualGateGateway implements ManualGateGateway {
  SupabaseManualGateGateway(this.client);

  static const _uuid = Uuid();
  final SupabaseClient client;

  void _requireSecurity(ResidentProfile profile) {
    final userId = client.auth.currentUser?.id;
    if (userId == null || userId != profile.id) {
      throw StateError('Sesi security tidak valid. Silakan masuk kembali.');
    }
    if (profile.role != 'security' || !profile.isVerified) {
      throw StateError(
          'Hanya security terverifikasi yang dapat mengelola log tamu.');
    }
  }

  @override
  Future<List<GateDestination>> destinations(ResidentProfile profile) async {
    _requireSecurity(profile);
    final response = await client.rpc('list_gate_destinations');
    if (response is! List) {
      throw const FormatException('Daftar tujuan gerbang tidak dikenali.');
    }
    return response
        .map((row) =>
            GateDestination.fromJson(Map<String, dynamic>.from(row as Map)))
        .toList();
  }

  @override
  Future<List<ManualGateEntry>> entries(ResidentProfile profile) async {
    _requireSecurity(profile);
    final response = await client.rpc('list_manual_gate_logs');
    if (response is! List) {
      throw const FormatException('Riwayat gerbang tidak dikenali.');
    }
    return response
        .map((row) =>
            ManualGateEntry.fromJson(Map<String, dynamic>.from(row as Map)))
        .toList();
  }

  @override
  Future<void> recordEntry({
    required ResidentProfile profile,
    required String destinationId,
    required String guestName,
    required String phone,
    required String plate,
    required String decision,
  }) async {
    _requireSecurity(profile);
    final name = guestName.trim();
    final normalizedPhone = phone.trim();
    final normalizedPlate = plate.trim().toUpperCase();
    if (destinationId.trim().isEmpty) {
      throw ArgumentError.value(
          destinationId, 'destinationId', 'Tujuan rumah wajib dipilih.');
    }
    if (name.isEmpty || name.length > 120) {
      throw ArgumentError.value(guestName, 'guestName',
          'Nama tamu wajib diisi (maksimal 120 karakter).');
    }
    if (normalizedPhone.isEmpty || normalizedPhone.length > 32) {
      throw ArgumentError.value(
          phone, 'phone', 'Nomor HP wajib diisi (maksimal 32 karakter).');
    }
    if (normalizedPlate.isEmpty || normalizedPlate.length > 24) {
      throw ArgumentError.value(
          plate, 'plate', 'Plat kendaraan wajib diisi (maksimal 24 karakter).');
    }
    if (!const ['diizinkan', 'ditolak'].contains(decision)) {
      throw ArgumentError.value(
          decision, 'decision', 'Keputusan akses tidak valid.');
    }

    await client.rpc('record_manual_gate_entry', params: {
      'p_local_uuid': _uuid.v4(),
      'p_unit_id': destinationId,
      'p_guest_name': name,
      'p_phone': normalizedPhone,
      'p_plate': normalizedPlate,
      'p_decision': decision,
    });
  }

  @override
  Future<void> recordExit({
    required ResidentProfile profile,
    required String entryId,
  }) async {
    _requireSecurity(profile);
    if (entryId.trim().isEmpty) {
      throw ArgumentError.value(
          entryId, 'entryId', 'ID log gerbang wajib diisi.');
    }
    await client.rpc('record_manual_gate_exit', params: {'p_log_id': entryId});
  }
}
