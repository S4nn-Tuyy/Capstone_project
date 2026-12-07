import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

typedef SupabaseTestResponder = FutureOr<http.Response> Function(
  http.Request request,
);

class SupabaseTestHarness {
  SupabaseTestHarness({SupabaseTestResponder? responder})
      : _responder = responder ?? _emptyResponse {
    httpClient = MockClient((request) async {
      requests.add(request);
      final response = request.url.path.endsWith('/auth/v1/user')
          ? _userId == null
              ? jsonResponse({'message': 'not signed in'}, 401)
              : jsonResponse(_userJson(_userId!))
          : await _responder(request);
      return http.Response.bytes(
        response.bodyBytes,
        response.statusCode,
        headers: response.headers,
        request: request,
        reasonPhrase: response.reasonPhrase,
      );
    });
    client = SupabaseClient(
      'https://unit-test.supabase.co',
      'unit-test-publishable-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: httpClient,
    );
  }

  final SupabaseTestResponder _responder;
  final requests = <http.Request>[];
  late final MockClient httpClient;
  late final SupabaseClient client;
  String? _userId;

  Future<void> signInAs(String userId) async {
    _userId = userId;
    await client.auth.setSession(
      'refresh-$userId',
      accessToken: _accessToken(userId),
    );
  }

  void close() => httpClient.close();

  static http.Response jsonResponse(Object? value, [int statusCode = 200]) =>
      http.Response(
        jsonEncode(value),
        statusCode,
        headers: const {'content-type': 'application/json'},
      );


  static http.Response emptyResponse([int statusCode = 204]) =>
      http.Response('', statusCode);

  static Future<http.Response> _emptyResponse(http.Request _) async =>
      jsonResponse([]);

  static Map<String, dynamic> _userJson(String id) => {
        'id': id,
        'aud': 'authenticated',
        'role': 'authenticated',
        'email': 'test@example.invalid',
        'email_confirmed_at': '2026-01-01T00:00:00Z',
        'app_metadata': {
          'provider': 'email',
          'providers': ['email'],
        },
        'user_metadata': <String, dynamic>{},
        'created_at': '2026-01-01T00:00:00Z',
        'updated_at': '2026-01-01T00:00:00Z',
      };

  static String _accessToken(String subject) {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final header = base64Url.encode(utf8.encode('{"alg":"HS256","typ":"JWT"}'));
    final payload = base64Url.encode(utf8.encode(jsonEncode({
      'sub': subject,
      'role': 'authenticated',
      'iat': now,
      'exp': now + 3600,
    })));
    return '${header.replaceAll('=', '')}.'
        '${payload.replaceAll('=', '')}.c2lnbmF0dXJl';
  }
}
