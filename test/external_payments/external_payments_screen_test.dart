import 'dart:async';
import 'dart:convert';

import 'package:azaman/external_payments/external_payments_api.dart';
import 'package:azaman/external_payments/external_payments_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/phone_lock.dart';
import 'package:azaman/widgets/amount_keypad.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/money_access_test_support.dart';
import '../support/unlock_test_support.dart';
import 'external_payments_api_test.dart' show paymentRecord, response;

Future<void> tap(WidgetTester tester, String label) async {
  final target = find.text(label);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> key(WidgetTester tester, String label) async {
  await tester.tap(
    find.descendant(of: find.byType(AmountKeypad), matching: find.text(label)),
  );
  await tester.pumpAndSettle();
}

Future<void> note(WidgetTester tester, String text) async {
  final line = find.byKey(const ValueKey('pay-note-line'));
  await tester.ensureVisible(line);
  await tester.pumpAndSettle();
  await tester.tap(line);
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const ValueKey('pay-note-field')), text);
  await tester.tap(find.byKey(const ValueKey('pay-note-save')));
  await tester.pumpAndSettle();
}

Future<void> launch(WidgetTester tester, MockClient client, {String? kind}) =>
    tester.pumpWidget(
      ProviderScope(
        overrides: [
          unlockedMoneyAccess(),
          phoneLockProvider.overrideWithValue(FakePhone(answer: true)),
        ],
        child: MaterialApp(
          home: ExternalPaymentsScreen(
            friendshipId: 'friend-1',
            friendName: 'Ama',
            initialKind: kind,
            api: ExternalPaymentsApi(client: ApiClient(client: client)),
          ),
        ),
      ),
    );

void main() {
  setUp(
    () =>
        FlutterSecureStorage.setMockInitialValues({'auth_token': 'test-token'}),
  );

  testWidgets('a late payment history cannot follow a different friend', (
    tester,
  ) async {
    final pending = Completer<http.Response>();
    final seen = <String?>[];
    final client = MockClient((request) async {
      final friend = request.url.queryParameters['friendshipId'];
      seen.add(friend);
      if (friend == 'friend-1') return pending.future;
      return response({'success': true, 'records': []});
    });
    final api = ExternalPaymentsApi(client: ApiClient(client: client));
    final selected = ValueNotifier('friend-1');
    addTearDown(selected.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [unlockedMoneyAccess()],
        child: MaterialApp(
          home: ValueListenableBuilder<String>(
            valueListenable: selected,
            builder: (_, id, _) => ExternalPaymentsScreen(
              friendshipId: id,
              friendName: id,
              api: api,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(seen, ['friend-1']);
    selected.value = 'friend-2';
    await tester.pumpAndSettle();
    expect(seen, ['friend-1', 'friend-2']);
    pending.complete(
      response({
        'success': true,
        'records': [paymentRecord()],
      }),
    );
    await tester.pumpAndSettle();
    expect(find.text('No payment records yet.'), findsOneWidget);
    expect(find.text('Waiting for receipt'), findsNothing);
  });

  testWidgets(
    'a response for another conversation cannot populate a payment list',
    (tester) async {
      await launch(
        tester,
        MockClient(
          (_) async => response({
            'success': true,
            'records': [
              {...paymentRecord(), 'friendshipId': 'other'},
            ],
          }),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Waiting for receipt'), findsNothing);
    },
  );

  testWidgets(
    'archived payment shows its outcome without opening private details',
    (tester) async {
      var opens = 0;
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/record-1')) opens++;
        return response({
          'success': true,
          'records': [
            {
              ...paymentRecord(status: 'RECIPIENT_CONFIRMED', version: 3),
              'archived': true,
              'otherName': null,
              'description': 'Archived payment',
            },
          ],
        });
      });
      await launch(tester, client);
      await tester.pumpAndSettle();
      expect(find.text('Confirmed by recipient'), findsOneWidget);
      await tester.tap(find.text('Payment as payer'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(opens, 0);
    },
  );

  testWidgets('removing a destination waits for explicit confirmation', (
    tester,
  ) async {
    var removed = false;
    await launch(
      tester,
      MockClient((request) async {
        if (request.url.path.endsWith('/security/sign-in-methods')) {
          return response({'hasPassword': true});
        }
        if (request.method == 'PUT' || request.method == 'DELETE') {
          expect(jsonDecode(request.body)['password'], 'sample-password');
        }

        if (request.url.path.endsWith('/method')) {
          if (request.method == 'DELETE') removed = true;
          return response({
            'success': true,
            'method': removed
                ? null
                : {
                    'channel': 'MOMO',
                    'provider': 'Provider',
                    'accountName': 'Ama',
                    'accountNumber': '0000000001',
                  },
          });
        }
        return response({'success': true, 'records': []});
      }),
    );
    await tester.pumpAndSettle();
    await tap(tester, 'Receiving details');
    await tap(tester, 'Remove receiving details');
    expect(removed, isFalse);
    await tap(tester, 'Stop sharing');
    expect(removed, isFalse);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(removed, isFalse);
    await tap(tester, 'Remove receiving details');
    await tap(tester, 'Stop sharing');
    await tester.enterText(
      find.byKey(const ValueKey('second-factor-field')),
      'sample-password',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('second-factor-submit')));
    await tester.pumpAndSettle();
    expect(removed, isTrue);
    expect(find.text('Remove receiving details'), findsNothing);
  });

  testWidgets(
    'receiving details form keeps a clean, keyboard-friendly layout',
    (tester) async {
      await launch(
        tester,
        MockClient((request) async {
          if (request.url.path.endsWith('/method')) {
            return response({'success': true, 'method': null});
          }
          return response({'success': true, 'records': []});
        }),
      );
      await tester.pumpAndSettle();
      await tap(tester, 'Receiving details');

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 640);
      addTearDown(tester.view.reset);
      await tester.pumpAndSettle();
      final instruction = find.textContaining('Any accepted friend');
      final before = tester.getTopLeft(instruction);
      await tester.drag(find.byType(TextField).last, const Offset(0, -240));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(instruction), before);

      // The channel chooser reads as a single clean dropdown selector.
      expect(find.byType(DropdownButtonFormField<String>), findsOneWidget);

      // Every single-line input advances with the keyboard's Next key, so the
      // following field scrolls into view instead of hiding under the keyboard.
      final singleLine = tester
          .widgetList<TextField>(find.byType(TextField))
          .where((field) => field.maxLines == 1);
      expect(singleLine, isNotEmpty);
      for (final field in singleLine) {
        expect(field.textInputAction, TextInputAction.next);
      }
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(TextField).last);
      await tester.pumpAndSettle();
      expect(
        tester.getBottomLeft(find.byType(TextField).last).dy,
        lessThanOrEqualTo(340),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'retries a refused send with the same request ID and waits for proof',
    (tester) async {
      final attempts = <PaymentJson>[];
      final record = paymentRecord();
      final client = MockClient((request) async {
        if (request.method == 'POST') {
          attempts.add(jsonDecode(request.body) as PaymentJson);
          if (attempts.length == 1) {
            return response({'success': false, 'code': 'METHOD_REQUIRED'}, 409);
          }
          return response({'success': true, 'record': record});
        }
        if (request.url.path.endsWith('/record-1')) {
          return response({'success': true, 'record': record});
        }
        return response({'success': true, 'records': [], 'nextCursor': null});
      });
      await launch(tester, client, kind: 'SEND');
      await tester.pumpAndSettle();
      await key(tester, '1');
      await key(tester, '2');
      await note(tester, 'Lunch');
      await tap(tester, 'Continue');
      expect(attempts, isEmpty);
      await tap(tester, 'Create payment record');
      expect(
        find.textContaining('recipient needs to add receiving details'),
        findsOneWidget,
      );
      expect(find.text('Waiting for receipt'), findsNothing);
      await tap(tester, 'Create payment record');
      expect(attempts, hasLength(2));
      expect(attempts[0], attempts[1]);
      expect(attempts.first, containsPair('amount', '12.00'));
      expect(attempts.first, containsPair('description', 'Lunch'));
      expect(attempts.first['clientRequestId'], matches(r'^[a-f0-9-]{36}$'));
      await tap(tester, 'Continue to receipt');
      expect(find.text('Waiting for receipt'), findsOneWidget);
      expect(find.text('Upload receipt'), findsOneWidget);
      expect(find.text('Confirmed by recipient'), findsNothing);
      await tap(tester, 'Upload receipt');
      expect(find.text('Photograph receipt'), findsOneWidget);
      expect(find.text('Choose receipt image'), findsOneWidget);
      expect(find.text('Receipt selected'), findsNothing);
      expect(attempts, hasLength(2));
    },
  );

  testWidgets('shows confirmation only after the recipient review returns', (
    tester,
  ) async {
    final pending = {
      ...paymentRecord(
        role: 'RECIPIENT',
        status: 'AWAITING_RECIPIENT',
        version: 2,
      ),
      'proof': {
        'amount': '12.00',
        'sender': 'Kojo',
        'reference': 'TX-example',
        'paidAt': '2026-12-20T12:00:00Z',
      },
    };
    final confirmed = {
      ...pending,
      'version': 3,
      'status': 'RECIPIENT_CONFIRMED',
      'received': '12.00',
    };
    final answer = Completer<http.Response>();
    final reviews = <Object?>[];
    final client = MockClient((request) async {
      if (request.method == 'POST') {
        reviews.add(jsonDecode(request.body));
        return answer.future;
      }
      final record = answer.isCompleted ? confirmed : pending;
      return request.url.path.endsWith('/record-1')
          ? response({'success': true, 'record': record})
          : response({
              'success': true,
              'records': [record],
              'nextCursor': null,
            });
    });

    await launch(tester, client);
    await tester.pumpAndSettle();
    await tap(tester, 'Lunch');
    expect(find.text('View private receipt'), findsOneWidget);
    expect(find.text('Upload receipt'), findsNothing);
    await tap(tester, 'Confirm amount received');
    await tester.enterText(find.byType(TextFormField), '11.00');
    await tap(tester, 'Confirm payment received');
    expect(
      find.text('The amounts differ. Go back and report an issue.'),
      findsOneWidget,
    );
    expect(reviews, isEmpty);
    await tester.enterText(find.byType(TextFormField), '12.00');
    await tap(tester, 'Confirm payment received');
    // A matching amount alone is not enough: the recipient must state that
    // the money reached their account.
    expect(find.textContaining('tick the box'), findsOneWidget);
    expect(reviews, isEmpty);
    await tap(tester, 'I checked my account and this money arrived.');
    await tap(tester, 'Confirm payment received');
    expect(reviews, [
      {'version': 2, 'type': 'CONFIRM', 'received': '12.00'},
    ]);
    expect(find.text('Submitting…'), findsOneWidget);
    expect(find.text('Confirmed by recipient'), findsNothing);
    answer.complete(response({'success': true, 'record': confirmed}));
    await tester.pumpAndSettle();
    expect(find.text('Confirmed by recipient'), findsOneWidget);
    expect(find.text('Confirm amount received'), findsNothing);
  });

  const proof = {
    'amount': '12.00',
    'sender': 'Kojo',
    'reference': 'TX-example',
    'paidAt': '2026-12-20T12:00:00Z',
  };

  Future<void> open(WidgetTester tester, PaymentJson record) async {
    await launch(
      tester,
      MockClient(
        (request) async => request.url.path.endsWith('/record-1')
            ? response({'success': true, 'record': record})
            : response({
                'success': true,
                'records': [record],
                'nextCursor': null,
              }),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, 'Lunch');
  }

  testWidgets('the payer is told a sent receipt is not a confirmed payment', (
    tester,
  ) async {
    final record = {
      ...paymentRecord(status: 'AWAITING_RECIPIENT', version: 2),
      'proof': proof,
    };
    await open(tester, record);
    expect(
      find.text(
        'Receipt sent. Waiting for Ama to check their account. This payment is not confirmed yet.',
      ),
      findsOneWidget,
    );
    expect(find.text('Confirmed by recipient'), findsNothing);
    expect(find.text('Confirm amount received'), findsNothing);
    expect(find.text('Upload receipt'), findsNothing);
    record
      ..['status'] = 'RECIPIENT_CONFIRMED'
      ..['version'] = 3
      ..['received'] = '12.00';
    await tap(tester, 'Check status');
    expect(find.text('Confirmed by recipient'), findsOneWidget);
    expect(find.textContaining('not confirmed yet'), findsNothing);
  });

  testWidgets('a disputed payment never reads as confirmed to the payer', (
    tester,
  ) async {
    await open(tester, {
      ...paymentRecord(status: 'DISPUTED', version: 3),
      'proof': proof,
      'dispute': {'reason': 'NOT_RECEIVED'},
    });
    expect(
      find.textContaining('This payment is not confirmed. Contact Ama'),
      findsOneWidget,
    );
    expect(find.text('Payment not received'), findsOneWidget);
    expect(find.text('Amount confirmed'), findsNothing);
  });

  testWidgets('a receipt for another amount can only be reported', (
    tester,
  ) async {
    await open(tester, {
      ...paymentRecord(
        role: 'RECIPIENT',
        status: 'AWAITING_RECIPIENT',
        version: 2,
      ),
      'proof': {...proof, 'amount': '11.00'},
    });
    expect(find.text('Confirm amount received'), findsNothing);
    expect(find.textContaining('reports GH₵ 11.00'), findsOneWidget);
    expect(find.text('Report an issue'), findsOneWidget);
  });

  testWidgets('a lost answer does not claim the decision was saved', (
    tester,
  ) async {
    final pending = {
      ...paymentRecord(
        role: 'RECIPIENT',
        status: 'AWAITING_RECIPIENT',
        version: 2,
      ),
      'proof': proof,
    };
    await launch(
      tester,
      MockClient((request) async {
        if (request.method == 'POST') throw http.ClientException('lost');
        return request.url.path.endsWith('/record-1')
            ? response({'success': true, 'record': pending})
            : response({
                'success': true,
                'records': [pending],
                'nextCursor': null,
              });
      }),
    );
    await tester.pumpAndSettle();
    await tap(tester, 'Lunch');
    await tap(tester, 'Confirm amount received');
    await tester.enterText(find.byType(TextFormField), '12');
    await tap(tester, 'I checked my account and this money arrived.');
    await tap(tester, 'Confirm payment received');
    expect(
      find.textContaining('could not confirm this was saved'),
      findsOneWidget,
    );
    expect(find.text('Confirmed by recipient'), findsNothing);
  });
}
