import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Startup and a fast tap on Welcome can race to initialise the same app.
Future<void>? _pending;
Future<void> ensureFirebaseApp() =>
    _pending ??= _start().whenComplete(() => _pending = null);

Future<void> _start() async {
  if (Firebase.apps.isNotEmpty) return;
  if (!kIsWeb) {
    await Firebase.initializeApp();
    return;
  }
  const project = String.fromEnvironment('FIREBASE_PROJECT_ID');
  const key = String.fromEnvironment('FIREBASE_API_KEY');
  const app = String.fromEnvironment('FIREBASE_WEB_APP_ID');
  const sender = String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID');
  const domain = String.fromEnvironment('FIREBASE_AUTH_DOMAIN');
  if ([project, key, app, sender].any((value) => value.trim().isEmpty)) {
    throw StateError('Firebase web configuration is incomplete.');
  }
  await Firebase.initializeApp(
    options: const FirebaseOptions(
      apiKey: key,
      appId: app,
      messagingSenderId: sender,
      projectId: project,
      authDomain: domain == '' ? '$project.firebaseapp.com' : domain,
    ),
  );
}
