import 'package:supabase_flutter/supabase_flutter.dart';

import 'm0_repository.dart';
import 'm1_repository.dart';

class ManagedEmergencyContact {
  const ManagedEmergencyContact({
    required this.id,
    required this.name,
    required this.phone,
    required this.active,
    this.type,
  });

  final String id;
  final String name;
  final String phone;
  final String? type;
  final bool active;

  factory ManagedEmergencyContact.fromJson(Map<String, dynamic> json) =>
      ManagedEmergencyContact(
        id: json['id'] as String,
        name: json['nama'] as String,
        phone: json['nomor_telepon'] as String,
        type: json['jenis'] as String?,
        active: json['aktif'] as bool,
      );
}

abstract interface class EmergencyContactManagementGateway {
  Future<List<ManagedEmergencyContact>> contacts(ResidentProfile profile);
  Future<void> save({
    required ResidentProfile profile,
    String? contactId,
    required String name,
    required String phone,
    String? type,
  });
  Future<void> setActive({
    required ResidentProfile profile,
    required String contactId,
    required bool active,
  });
}

class SupabaseEmergencyContactManagementGateway
    implements EmergencyContactManagementGateway {
  const SupabaseEmergencyContactManagementGateway(this.client);

  final SupabaseClient client;

  void _requireRtManager(ResidentProfile profile) {
    final currentUserId = client.auth.currentUser?.id;
    if (currentUserId == null || currentUserId != profile.id) {
      throw StateError('Sesi pengurus tidak valid. Silakan masuk kembali.');
    }
    if (profile.role != 'pengurus_rt' || profile.rtId == null) {
      throw StateError('Hanya pengurus RT yang dapat mengelola kontak RT.');
    }
  }

  @override
  Future<List<ManagedEmergencyContact>> contacts(
    ResidentProfile profile,
  ) async {
    _requireRtManager(profile);
    final rows = await client
        .from('kontak_darurat')
        .select('id, nama, nomor_telepon, jenis, aktif')
        .eq('rt_id', profile.rtId!)
        .order('nama');
    return rows.map(ManagedEmergencyContact.fromJson).toList();
  }

  @override
  Future<void> save({
    required ResidentProfile profile,
    String? contactId,
    required String name,
    required String phone,
    String? type,
  }) async {
    _requireRtManager(profile);
    final normalizedName = name.trim();
    final normalizedPhone = phone.trim();
    if (normalizedName.isEmpty) {
      throw ArgumentError.value(name, 'name', 'Nama wajib diisi.');
    }
    if (normalizedPhone.isEmpty) {
      throw ArgumentError.value(phone, 'phone', 'Nomor telepon wajib diisi.');
    }
    if (type != null && !PanicTypes.values.contains(type)) {
      throw ArgumentError.value(type, 'type');
    }

    final values = {
      'nama': normalizedName,
      'nomor_telepon': normalizedPhone,
      'jenis': type,
    };
    if (contactId == null) {
      await client.from('kontak_darurat').insert({
        ...values,
        'rt_id': profile.rtId,
      });
      return;
    }

    final updated = await client
        .from('kontak_darurat')
        .update(values)
        .eq('id', contactId)
        .eq('rt_id', profile.rtId!)
        .select('id')
        .maybeSingle();
    if (updated == null) {
      throw StateError('Kontak tidak ditemukan atau berada di luar RT Anda.');
    }
  }

  @override
  Future<void> setActive({
    required ResidentProfile profile,
    required String contactId,
    required bool active,
  }) async {
    _requireRtManager(profile);
    final updated = await client
        .from('kontak_darurat')
        .update({'aktif': active})
        .eq('id', contactId)
        .eq('rt_id', profile.rtId!)
        .select('id')
        .maybeSingle();
    if (updated == null) {
      throw StateError('Kontak tidak ditemukan atau berada di luar RT Anda.');
    }
  }
}
