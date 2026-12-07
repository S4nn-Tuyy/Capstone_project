import 'package:supabase_flutter/supabase_flutter.dart';

import 'm0_repository.dart';
import 'ticket_repository.dart';

class TicketSlaRule {
  const TicketSlaRule({
    required this.id,
    required this.category,
    required this.priority,
    required this.level,
    required this.responseMinutes,
    required this.completionMinutes,
  });

  final String id;
  final String category;
  final String priority;
  final String level;
  final int responseMinutes;
  final int completionMinutes;

  factory TicketSlaRule.fromJson(Map<String, dynamic> json) => TicketSlaRule(
        id: json['id'] as String,
        category: json['kategori'] as String,
        priority: json['prioritas'] as String,
        level: json['level'] as String,
        responseMinutes: json['target_respons_menit'] as int,
        completionMinutes: json['target_selesai_menit'] as int,
      );
}

abstract final class TicketSlaValues {
  static const priorities = {
    'rendah': 'Rendah',
    'sedang': 'Sedang',
    'tinggi': 'Tinggi',
    'mendesak': 'Mendesak',
  };
  static const levels = {'rt': 'RT', 'rw': 'RW'};
  static const maxResponseMinutes = 48 * 60;
}

abstract interface class TicketSlaGateway {
  Future<List<TicketSlaRule>> rules(ResidentProfile profile);

  Future<void> saveRule({
    required ResidentProfile profile,
    String? id,
    required String category,
    required String priority,
    required String level,
    required int responseMinutes,
    required int completionMinutes,
  });
}

class SupabaseTicketSlaGateway implements TicketSlaGateway {
  SupabaseTicketSlaGateway(this.client);

  final SupabaseClient client;

  void _requireAdmin(ResidentProfile profile) {
    final userId = client.auth.currentUser?.id;
    if (userId == null || userId != profile.id) {
      throw StateError('Sesi admin tidak valid. Silakan masuk kembali.');
    }
    if (profile.role != 'admin' ||
        profile.verificationStatus != 'terverifikasi') {
      throw StateError('Hanya admin terverifikasi yang dapat mengatur SLA.');
    }
  }

  @override
  Future<List<TicketSlaRule>> rules(ResidentProfile profile) async {
    _requireAdmin(profile);
    final rows = await client
        .from('sla_aturan')
        .select(
          'id, kategori, prioritas, level, target_respons_menit, '
          'target_selesai_menit',
        )
        .order('kategori')
        .order('prioritas')
        .order('level');
    return rows.map(TicketSlaRule.fromJson).toList();
  }

  @override
  Future<void> saveRule({
    required ResidentProfile profile,
    String? id,
    required String category,
    required String priority,
    required String level,
    required int responseMinutes,
    required int completionMinutes,
  }) async {
    _requireAdmin(profile);
    if (!TicketCategories.labels.containsKey(category)) {
      throw ArgumentError.value(category, 'category');
    }
    if (!TicketSlaValues.priorities.containsKey(priority)) {
      throw ArgumentError.value(priority, 'priority');
    }
    if (!TicketSlaValues.levels.containsKey(level)) {
      throw ArgumentError.value(level, 'level');
    }
    if (responseMinutes <= 0 ||
        responseMinutes > TicketSlaValues.maxResponseMinutes) {
      throw ArgumentError.value(responseMinutes, 'responseMinutes');
    }
    if (completionMinutes <= 0) {
      throw ArgumentError.value(completionMinutes, 'completionMinutes');
    }

    final values = {
      'kategori': category,
      'prioritas': priority,
      'level': level,
      'target_respons_menit': responseMinutes,
      'target_selesai_menit': completionMinutes,
    };
    if (id == null) {
      await client.from('sla_aturan').insert(values);
      return;
    }

    final updated = await client
        .from('sla_aturan')
        .update(values)
        .eq('id', id)
        .select('id');
    if (updated.isEmpty) throw StateError('Aturan SLA tidak ditemukan.');
  }
}
