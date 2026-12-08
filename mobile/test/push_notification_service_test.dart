import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:wesbar/push_notification_service.dart';

import 'support/supabase_test_harness.dart';

void main() {
  test('registers the browser FID through the authenticated RPC', () async {
    final harness = SupabaseTestHarness(
      responder: (_) async => SupabaseTestHarness.jsonResponse(null),
    );
    addTearDown(harness.close);
    await harness.signInAs('profile-1');

    await registerPushInstallation(
      client: harness.client,
      installationId: 'fid-1',
    );

    final request = harness.requests.singleWhere(
      (request) => request.url.path == '/rest/v1/rpc/register_fcm_token',
    );
    expect(request.method, 'POST');
    expect(jsonDecode(request.body), {
      'p_token': 'fid-1',
      'p_platform': 'web',
    });
  });
}
