// The invite page shares the server's code for this member, never one it made
// up, and promises nothing it cannot keep.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/screens/referral_screen.dart';
import 'package:azaman/services/api_client.dart';

class _Server extends ApiClient {
  _Server(this.answer);
  http.Response Function() answer;

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    expect(endpoint, '/users/profile');
    return answer();
  }
}

http.Response _person(Map<String, Object?> person) =>
    http.Response(jsonEncode({'success': true, 'data': person}), 200);

void main() {
  final shared = <String>[];

  Future<_Server> open(
    WidgetTester tester,
    http.Response Function() answer,
  ) async {
    shared.clear();
    final server = _Server(answer);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(server)],
        child: MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 844),
              disableAnimations: true,
            ),
            child: ReferralScreen(share: (text) async => shared.add(text)),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    return server;
  }

  testWidgets('shares and copies the link of the member', (tester) async {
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
    await open(
      tester,
      () => _person({'inviteCode': 'Kofi_99', 'influencerCode': null}),
    );
    expect(find.text('azaman.tech/invite/Kofi_99'), findsOneWidget);

    await tester.tap(find.text('Share link'));
    expect(shared, ['Join me on Azaman: https://azaman.tech/invite/Kofi_99']);

    await tester.tap(find.text('Copy link'));
    await tester.pump();
    expect(copied, 'https://azaman.tech/invite/Kofi_99');
    expect(find.text('Link copied'), findsOneWidget);
  });

  testWidgets('promises no earnings', (tester) async {
    await open(tester, () => _person({'inviteCode': 'Kofi_99'}));
    expect(
      find.textContaining(
        RegExp('earn|1%|withdraw|trade', caseSensitive: false),
      ),
      findsNothing,
    );
  });

  testWidgets('an older server still gives an issued code', (tester) async {
    await open(tester, () => _person({'influencerCode': 'AMA10'}));
    expect(find.text('azaman.tech/invite/AMA10'), findsOneWidget);
  });

  testWidgets('without a username there is no link to share', (tester) async {
    await open(
      tester,
      () => _person({'inviteCode': null, 'influencerCode': null}),
    );
    expect(find.textContaining('Pick a username first'), findsOneWidget);
    expect(find.text('Share link'), findsNothing);
  });

  testWidgets('a failed load says so and can be tried again', (tester) async {
    final server = await open(tester, () => http.Response('{}', 500));
    expect(find.textContaining('could not be loaded'), findsOneWidget);
    expect(find.text('Share link'), findsNothing);

    server.answer = () => _person({'inviteCode': 'Kofi_99'});
    await tester.tap(find.text('Try again'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Share link'), findsOneWidget);
  });
}
