import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Initializes Firebase from `.env` values.
///
/// All Firebase Web config values are *public identifiers* (they're
/// embedded in the shipped JS anyway), so it's safe to keep them in
/// `.env` and in the Docker image. Access is gated by `firestore.rules`,
/// which per project decision is currently wide-open
/// (`allow read, write: if true`).
///
/// Required env keys (fail fast if missing):
///   FIREBASE_API_KEY
///   FIREBASE_APP_ID
///   FIREBASE_MESSAGING_SENDER_ID
///   FIREBASE_PROJECT_ID
///
/// Optional:
///   FIREBASE_AUTH_DOMAIN       (defaults to `<projectId>.firebaseapp.com`)
///   FIREBASE_STORAGE_BUCKET    (defaults to `<projectId>.appspot.com`)
///   FIREBASE_MEASUREMENT_ID
class FirebaseBootstrap {
  FirebaseBootstrap._();

  /// Returns `true` on successful init, `false` if env is incomplete.
  /// On failure, the app can still run but any persistence calls will
  /// throw a clear error.
  static Future<bool> ensureInitialized() async {
    final apiKey = dotenv.env['FIREBASE_API_KEY'];
    final appId = dotenv.env['FIREBASE_APP_ID'];
    final senderId = dotenv.env['FIREBASE_MESSAGING_SENDER_ID'];
    final projectId = dotenv.env['FIREBASE_PROJECT_ID'];

    if (_blank(apiKey) ||
        _blank(appId) ||
        _blank(senderId) ||
        _blank(projectId)) {
      debugPrint(
        '[Firebase] .env is missing FIREBASE_API_KEY / FIREBASE_APP_ID / '
        'FIREBASE_MESSAGING_SENDER_ID / FIREBASE_PROJECT_ID — skipping init.',
      );
      return false;
    }

    try {
      await Firebase.initializeApp(
        options: FirebaseOptions(
          apiKey: apiKey!,
          appId: appId!,
          messagingSenderId: senderId!,
          projectId: projectId!,
          authDomain: _nonEmpty(dotenv.env['FIREBASE_AUTH_DOMAIN']) ??
              '$projectId.firebaseapp.com',
          storageBucket: _nonEmpty(dotenv.env['FIREBASE_STORAGE_BUCKET']) ??
              '$projectId.appspot.com',
          measurementId: _nonEmpty(dotenv.env['FIREBASE_MEASUREMENT_ID']),
        ),
      );
      return true;
    } catch (e, st) {
      debugPrint('[Firebase] init failed: $e\n$st');
      return false;
    }
  }

  static bool _blank(String? v) => v == null || v.trim().isEmpty;
  static String? _nonEmpty(String? v) =>
      (v == null || v.trim().isEmpty) ? null : v.trim();
}
