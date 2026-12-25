// One thing at a time: the PIN of today is checked before a new one is asked
// for, and the page says so. Never three rows of boxes at once.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:azaman/screens/settings/security/security_facts.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/app_unlock_gateway.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/services/phone_lock.dart';
import 'package:azaman/widgets/security/pin_change_steps.dart';
import 'package:azaman/widgets/security/step_words.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

import '../../support/chat_server_fake.dart';
import '../../support/pin_steps.dart';
import '../../support/unlock_test_support.dart';

class _Server implements AppUnlockGateway {
  AppUnlockRefusal? refuses;
  final asked = <String>[];

  @override
  Future<AppUnlockCapabilities> capabilities() async =>
      AppUnlockCapabilities.none;
  @override
  Future<void> verifyPin(String pin) async {
    asked.add(pin);
    if (refuses != null) throw refuses!;
  }

  @override
  Future<void> verifyTotp(String token) async {}
}

void main() {
  late _Server server;
  late List<String> written;
  late List<String> told;
  var status = 200;

  setUp(() {
    useSecureStorage({});
    server = _Server();
    written = [];
    told = [];
    status = 200;
  });

  Future<void> show(
    WidgetTester tester, {
    bool hasPin = true,
    double text = 1,
  }) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          phoneLockProvider.overrideWithValue(FakePhone(answer: true)),
          appUnlockGatewayProvider.overrideWithValue(server),
          securityApiClientProvider.overrideWithValue(
            ApiClient(
              client: MockClient((request) async {
                written.add(request.body);
                return http.Response(
                  status == 200 ? '{"success":true}' : '{"message":"No."}',
                  status,
                );
              }),
            ),
          ),
        ],
        child: MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(360, 640),
              textScaler: TextScaler.linear(text),
              disableAnimations: true,
            ),
            child: Consumer(
              builder: (context, ref, _) => AzTwoToneFrame(
                title: 'PIN',
                upper: (_, _) => const SizedBox(height: 20),
                lower: (context, tone) => PinChangeSteps(
                  tone: tone,
                  hasPin: hasPin,
                  onStale: () => told.add('stale'),
                  onSaved: () => told.add('saved'),
                  onLeave: () => told.add('leave'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('one question on the page at every step', (tester) async {
    await show(tester);
    expect(find.text('Enter your current PIN'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);

    await typePin(tester, 'current', '1739');
    expect(server.asked, ['1739']);
    expect(find.text('PIN is correct'), findsOneWidget);
    expect(find.byType(TextField), findsNothing, reason: 'it only says so');

    await tester.pump(StepTick.sayRight);
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Choose a new PIN'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);

    await typePin(tester, 'choose', '5824');
    expect(find.text('Type it again'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(written, isEmpty, reason: 'nothing is written before the last step');

    await typePin(tester, 'again', '5824');
    expect(find.text('Your PIN is changed'), findsOneWidget);
    expect(told, ['saved']);
    await tester.tap(find.byKey(const ValueKey('pin-change-leave')));
    expect(told, ['saved', 'leave']);
  });

  testWidgets('a wrong PIN stays at the first step and says so there', (
    tester,
  ) async {
    server.refuses = const AppUnlockRefusal('PIN_INVALID', attemptsLeft: 4);
    await show(tester);
    await typePin(tester, 'current', '1739');
    expect(find.text('That PIN is not right. 4 tries left.'), findsOneWidget);
    expect(find.text('PIN is correct'), findsNothing);
    expect(pinStep('current'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '',
    );
  });

  testWidgets('no connection is not a wrong PIN', (tester) async {
    server.refuses = const AppUnlockRefusal('PIN_REJECTED');
    await show(tester);
    await typePin(tester, 'current', '1739');
    expect(find.text('PIN is correct'), findsNothing);
    expect(pinStep('choose'), findsNothing);
  });

  testWidgets('the same PIN, an easy one and two that differ are put right at '
      'the step they belong to', (tester) async {
    await show(tester);
    await typePin(tester, 'current', '1739');
    await tester.pump(StepTick.sayRight);
    await tester.pump(const Duration(milliseconds: 350));
    await typePin(tester, 'choose', '1739');
    expect(find.textContaining('the PIN you have now'), findsOneWidget);
    await typePin(tester, 'choose', '1234');
    expect(find.byKey(const ValueKey('pin-change-error')), findsOneWidget);
    await typePin(tester, 'choose', '5824');
    await typePin(tester, 'again', '5825');
    expect(find.textContaining('not the same'), findsOneWidget);
    expect(pinStep('choose'), findsOneWidget);
    expect(written, isEmpty);
  });

  testWidgets('a save that failed is never called done', (tester) async {
    status = 500;
    await show(tester, hasPin: false);
    await typeNewPin(tester, '5824');
    expect(find.textContaining('Your PIN is'), findsNothing);
    expect(pinStep('again'), findsOneWidget);
    expect(told, isEmpty);
  });

  testWidgets('leaving while "PIN is correct" is up breaks nothing', (
    tester,
  ) async {
    await show(tester);
    await typePin(tester, 'current', '1739');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('it fits a small phone with large words', (tester) async {
    await show(tester, text: 1.6);
    expect(tester.takeException(), isNull);
    await typePin(tester, 'current', '1739');
    expect(tester.takeException(), isNull);
  });
}
