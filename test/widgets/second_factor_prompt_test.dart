// The one second-factor prompt, as the app installs it: the API client is
// refused for a factor, the sheet opens over whatever route is on top, and
// what the person types goes out on the retry of the same request.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/second_factor_gate.dart';
import 'package:azaman/widgets/security/second_factor.dart';

http.Response _json(int status, Map<String, dynamic> body) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

class _Server {
  _Server(this.answers);
  final List<http.Response> answers;
  final requests = <http.Request>[];
  late final http.Client client = MockClient((request) async {
    requests.add(request);
    return answers.removeAt(0);
  });
  Map<String, dynamic> body(int i) =>
      jsonDecode(requests[i].body) as Map<String, dynamic>;
}

const _field = ValueKey('second-factor-field');
const _submit = ValueKey('second-factor-submit');

void main() {
  late GlobalKey<NavigatorState> navigatorKey;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    navigatorKey = GlobalKey<NavigatorState>();
    installSecondFactorPrompt(navigatorKey);
  });

  tearDown(SecondFactorGate.uninstall);

  Future<void> pumpApp(WidgetTester tester) => tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        navigatorKey: navigatorKey,
        home: const Scaffold(body: Center(child: Text('withdraw screen'))),
      ),
    ),
  );

  testWidgets('a password challenge opens the prompt; the typed password '
      'goes out on the retry', (tester) async {
    await pumpApp(tester);
    final server = _Server([
      _json(401, {'success': false, 'code': 'PASSWORD_REQUIRED'}),
      _json(202, {'success': true}),
    ]);
    Object? outcome;
    ApiClient(client: server.client)
        .post('/withdraw/fiat', {'amount': 5})
        .then<Object?>(
          (r) => outcome = r.statusCode,
          onError: (Object e) => outcome = e,
        );
    await tester.pumpAndSettle();

    expect(find.text('Confirm your withdrawal'), findsOneWidget);
    expect(find.text('Confirm with your Azaman password.'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byKey(_submit)).onPressed,
      isNull,
      reason: 'nothing to send until something is typed',
    );

    await tester.enterText(find.byKey(_field), 'hunter2');
    await tester.pump();
    await tester.tap(find.byKey(_submit));
    await tester.pumpAndSettle();

    expect(outcome, 202);
    expect(find.text('Confirm your withdrawal'), findsNothing);
    expect(server.requests, hasLength(2));
    expect(server.body(1), {'amount': 5, 'password': 'hunter2'});
  });

  testWidgets('a wrong password asks again, with the reason shown in the '
      'next prompt', (tester) async {
    await pumpApp(tester);
    final server = _Server([
      _json(401, {'success': false, 'code': 'PASSWORD_REQUIRED'}),
      _json(401, {'success': false, 'message': 'Invalid password.'}),
      _json(200, {'success': true}),
    ]);
    Object? outcome;
    ApiClient(client: server.client)
        .post('/friends/transfer/send', {'amount': 5})
        .then<Object?>(
          (r) => outcome = r.statusCode,
          onError: (Object e) => outcome = e,
        );
    await tester.pumpAndSettle();
    expect(find.text('Confirm this transfer'), findsOneWidget);

    await tester.enterText(find.byKey(_field), 'wrong');
    await tester.pump();
    await tester.tap(find.byKey(_submit));
    await tester.pumpAndSettle();

    expect(
      find.text('That password did not match. Try again.'),
      findsOneWidget,
    );
    expect(outcome, isNull, reason: 'still waiting on the person');

    await tester.enterText(find.byKey(_field), 'right');
    await tester.pump();
    await tester.tap(find.byKey(_submit));
    await tester.pumpAndSettle();

    expect(outcome, 200);
    expect(server.body(2)['password'], 'right');
  });

  testWidgets('an authenticator account gets the six-digit field; closing '
      'the prompt sends nothing more', (tester) async {
    await pumpApp(tester);
    final server = _Server([
      _json(401, {'success': false, 'code': '2FA_REQUIRED'}),
    ]);
    Object? outcome;
    ApiClient(client: server.client)
        .post('/escrow/fund', {'escrowId': 'e-1'})
        .then<Object?>(
          (r) => outcome = r.statusCode,
          onError: (Object e) => outcome = e,
        );
    await tester.pumpAndSettle();

    expect(find.text('Confirm this payment'), findsOneWidget);
    expect(
      find.text('Enter the 6-digit code from your authenticator app.'),
      findsOneWidget,
    );
    await tester.enterText(find.byKey(_field), '12345');
    await tester.pump();
    expect(
      tester.widget<FilledButton>(find.byKey(_submit)).onPressed,
      isNull,
      reason: 'a code is six digits',
    );

    // Dismiss: tap the scrim above the sheet.
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();

    expect(outcome, isA<SecondFactorCancelled>());
    expect(server.requests, hasLength(1));
  });
}
