// Backup codes in Security settings: how many are left, a new set from a fresh
// code, and the codes shown once.
import 'dart:convert';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/security/backup_codes.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

final _codes = [for (var i = 0; i < 10; i++) 'K7M2Q-9XR4$i'];

class _Server extends ApiClient {
  Object? left = 8;
  ApiException? failure;
  ApiException? refusal;
  final posts = <Map<String, dynamic>>[];

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    if (failure case final failure?) throw failure;
    return http.Response(
      jsonEncode({'authenticatorOn': true, 'left': left, 'total': 10}),
      200,
    );
  }

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    expect(endpoint, '/security/2fa/backup-codes');
    posts.add(body);
    if (refusal case final refusal?) throw refusal;
    left = 10;
    return http.Response(jsonEncode({'backupCodes': _codes}), 201);
  }
}

void main() {
  late _Server server;
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    server = _Server();
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BackupCodesRow(api: server, colors: ThemeProvider().colors),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> make(WidgetTester tester, String button) async {
    await tester.tap(find.text(button));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), '123456');
    await tester.tap(find.text('Make codes'));
    await tester.pumpAndSettle();
  }

  test('a sign-in code is six digits or a backup code', () {
    for (final good in ['123456', ' 123456 ', 'K7M2Q-9XR4T', 'k7m2q9xr4t']) {
      expect(looksLikeSignInCode(good), isTrue, reason: good);
    }
    for (final bad in ['', '12345', '1234567', 'K7M2Q-9XR4', 'K7M2Q_9XR4T']) {
      expect(looksLikeSignInCode(bad), isFalse, reason: bad);
    }
  });

  testWidgets('a new set needs a fresh code and is shown once', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await open(tester);
    expect(find.textContaining('8 codes left'), findsOneWidget);
    await make(tester, 'Make new ones');
    expect(server.posts.single, {'token': '123456'});
    for (final code in _codes) {
      expect(find.text(code), findsOneWidget);
    }
    await tester.tap(find.text('Copy'));
    await tester.pumpAndSettle();
    expect(copied, _codes.join('\n'));
    expect(find.text('Copied.'), findsOneWidget);

    // A tap outside does not lose them.
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    expect(find.text(_codes.first), findsOneWidget);
    await tester.tap(find.text('I have kept them'));
    await tester.pumpAndSettle();
    expect(find.text(_codes.first), findsNothing);
    expect(find.textContaining('10 codes left'), findsOneWidget);
  });

  testWidgets('a wrong code says why and shows no codes', (tester) async {
    server
      ..left = 0
      ..refusal = ApiException(message: 'Wrong code.', statusCode: 400);
    await open(tester);
    await make(tester, 'Make backup codes');
    expect(find.text('Wrong code.'), findsOneWidget);
    expect(find.byKey(const ValueKey('backup-codes-once')), findsNothing);
  });

  testWidgets('few left is said', (tester) async {
    server.left = 1;
    await open(tester);
    expect(find.textContaining('1 code left'), findsOneWidget);
    expect(find.textContaining('Make new ones soon.'), findsOneWidget);
  });

  testWidgets('a failed load is never shown as none', (tester) async {
    server.failure = ApiException(message: 'Down', statusCode: 500);
    await open(tester);
    expect(find.textContaining('could not be loaded'), findsOneWidget);
    expect(find.textContaining('You have no backup codes'), findsNothing);
    server.failure = null;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.textContaining('8 codes left'), findsOneWidget);
  });

  testWidgets('an answer without a count is a failure, not a zero', (
    tester,
  ) async {
    server.left = null;
    await open(tester);
    expect(find.textContaining('could not be loaded'), findsOneWidget);
  });

  testWidgets('a server without backup codes shows nothing', (tester) async {
    server.failure = ApiException(message: 'Not found', statusCode: 404);
    await open(tester);
    expect(find.byKey(const ValueKey('backup-codes-row')), findsNothing);
  });
}
