import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> requestTicketPushNotification({
  required SupabaseClient client,
  required String profileId,
  required String ticketId,
  required String action,
}) async {
  if (!const {'dibuat', 'status', 'eskalasi'}.contains(action)) return;

  try {
    final history = await client
        .from('tiket_riwayat')
        .select('id')
        .eq('tiket_id', ticketId)
        .eq('actor_id', profileId)
        .eq('aksi', action)
        .order('created_at', ascending: false)
        .limit(1)
        .maybeSingle();
    final historyId = history?['id'];
    if (historyId is! String) return;

    final response = await client.functions.invoke(
      'ticket-notify',
      body: {'history_id': historyId},
    );
    if (response.status >= 400) {
      debugPrint('Ticket push request failed (${response.status}).');
    }
  } catch (error) {
    debugPrint('Could not request a ticket push notification: $error');
  }
}
