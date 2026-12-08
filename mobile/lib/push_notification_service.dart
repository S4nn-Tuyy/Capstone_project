import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'm0_repository.dart';

Future<void> registerPushInstallation({
  required SupabaseClient client,
  required String installationId,
}) async {
  await client.rpc(
    'register_fcm_token',
    params: {
      'p_token': installationId,
      'p_platform': 'web',
    },
  );
}

class PushNotificationService {
  PushNotificationService(this._client);

  static const _apiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const _appId = String.fromEnvironment('FIREBASE_APP_ID');
  static const _messagingSenderId =
      String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID');
  static const _projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const _vapidKey = String.fromEnvironment('FIREBASE_VAPID_KEY');

  final SupabaseClient _client;
  StreamSubscription<String>? _registration;
  String? _registeredProfileId;
  String? _registeredInstallationId;

  bool get isConfigured =>
      kIsWeb &&
      _apiKey.isNotEmpty &&
      _appId.isNotEmpty &&
      _messagingSenderId.isNotEmpty &&
      _projectId.isNotEmpty &&
      _vapidKey.isNotEmpty;

  Future<bool> enableFor(ResidentProfile profile) async {
    if (!isConfigured) return false;
    if (_client.auth.currentUser?.id != profile.id) {
      throw StateError('Sesi tidak sesuai dengan profil aktif.');
    }
    if (!profile.isVerified) {
      throw StateError(
          'Akun harus terverifikasi untuk mengaktifkan notifikasi.');
    }

    final messaging = await _messaging();
    if (!await messaging.isSupported()) return false;

    final settings = await messaging.requestPermission();
    if (settings.authorizationStatus != AuthorizationStatus.authorized &&
        settings.authorizationStatus != AuthorizationStatus.provisional) {
      return false;
    }

    await _registration?.cancel();
    _registeredProfileId = profile.id;
    _registeredInstallationId = null;
    final registered = Completer<String>();
    _registration = messaging.onRegistered.listen(
      (installationId) {
        _registeredInstallationId = installationId;
        if (!registered.isCompleted) {
          registered.complete(installationId);
        } else {
          unawaited(_saveRefreshedInstallationId(installationId));
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!registered.isCompleted) {
          registered.completeError(error, stackTrace);
        }
      },
    );

    try {
      await messaging.register(
        vapidKey: _vapidKey,
        serviceWorkerScriptPath: 'firebase-messaging-sw.js',
      );
      final installationId = await registered.future.timeout(
        const Duration(seconds: 15),
      );
      await _saveInstallationId(installationId);
      return true;
    } catch (_) {
      await _registration?.cancel();
      _registration = null;
      _registeredProfileId = null;
      _registeredInstallationId = null;
      rethrow;
    }
  }

  Future<void> unregisterCurrentUser() async {
    await _registration?.cancel();
    _registration = null;

    final profileId = _client.auth.currentUser?.id;
    var installationId = _registeredInstallationId;
    _registeredProfileId = null;
    _registeredInstallationId = null;
    if (!isConfigured || profileId == null) return;

    try {
      final messaging = await _messaging();
      if (installationId == null) {
        final settings = await messaging.getNotificationSettings();
        if (settings.authorizationStatus == AuthorizationStatus.authorized ||
            settings.authorizationStatus == AuthorizationStatus.provisional) {
          final registered = Completer<String>();
          final subscription = messaging.onRegistered.listen((id) {
            if (!registered.isCompleted) registered.complete(id);
          });
          try {
            await messaging.register(
              vapidKey: _vapidKey,
              serviceWorkerScriptPath: 'firebase-messaging-sw.js',
            );
            installationId = await registered.future.timeout(
              const Duration(seconds: 5),
            );
          } catch (error) {
            debugPrint(
                'Could not identify this device push registration: $error');
          } finally {
            await subscription.cancel();
          }
        }
      }

      if (installationId != null) {
        try {
          await _client
              .from('fcm_token')
              .delete()
              .eq('profile_id', profileId)
              .eq('token', installationId);
        } catch (error) {
          debugPrint('Could not remove this device push registration: $error');
        }
      }
      await messaging.unregister();
    } catch (error) {
      debugPrint('Could not unregister this device from push: $error');
    }
  }

  Future<void> dispose() async {
    await _registration?.cancel();
    _registration = null;
    _registeredProfileId = null;
    _registeredInstallationId = null;
  }

  Future<FirebaseMessaging> _messaging() async {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: const FirebaseOptions(
          apiKey: _apiKey,
          appId: _appId,
          messagingSenderId: _messagingSenderId,
          projectId: _projectId,
        ),
      );
    }
    return FirebaseMessaging.instance;
  }

  Future<void> _saveInstallationId(String installationId) =>
      registerPushInstallation(
        client: _client,
        installationId: installationId,
      );

  Future<void> _saveRefreshedInstallationId(String installationId) async {
    final profileId = _registeredProfileId;
    if (profileId == null || _client.auth.currentUser?.id != profileId) return;

    try {
      await _saveInstallationId(installationId);
    } catch (error) {
      debugPrint('Could not refresh this device push registration: $error');
    }
  }
}
