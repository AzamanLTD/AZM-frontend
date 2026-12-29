// Send and Request choose a person and an amount, then show the number the
// money goes to. Records lists every transaction the server returns.
import 'dart:async';
import 'dart:convert';

import 'package:azaman/external_payments/external_payments_api.dart';
import 'package:azaman/external_payments/external_payments_screen.dart';
import 'package:azaman/providers/transaction_history_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/phone_lock.dart';
import 'package:azaman/widgets/amount_keypad.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'external_payments_api_test.dart' show paymentRecord, response;
import 'external_payments_screen_test.dart' show key, note, tap;

import '../support/money_access_test_support.dart';
import '../support/unlock_test_support.dart';

const momo = {
  'channel': 'MOMO',
  'provider': 'MTN',
  'accountName': 'Ama Mensah',
  'accountNumber': '0240000001',
};

const friends = {
  'friends': [
    {
      'friendshipId': 'friend-1',
      'friend': {'id': 101, 'username': 'ama', 'displayName': 'Ama Mensah'},
    },
    {
      'friendshipId': 'friend-2',
      'friend': {'id': 102, 'username': 'kojo', 'displayName': 'Kojo Annan'},
    },
  ],
};

PaymentJson page(String list, List<Object> rows, [String? next]) => {
  'success': true,
  list: rows,
  'nextCursor': next,
};

PaymentJson payment(String id, String at, {String description = 'Lunch'}) => {
  ...paymentRecord(),
  'id': id,
  'description': description,
  'createdAt': at,
};

PaymentJson ledger(
  String id,
  String at, {
  Object? amountGhs,
  PaymentJson? metadata,
  String status = 'COMPLETED',
}) => {
  'id': id,
  'type': 'DEPOSIT_FIAT',
  'amountUsdc': 0,
  'feeUsdc': 0,
  'amountGhs': amountGhs,
  'metadata': metadata,
  'status': status,
  'createdAt': at,
};

Future<void> open(
  WidgetTester tester,
  Future<http.Response> Function(http.Request request) answer, {
  String? kind,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        unlockedMoneyAccess(),
        phoneLockProvider.overrideWithValue(FakePhone(answer: true)),
      ],
      child: MaterialApp(
        home: ExternalPaymentsScreen(
          initialKind: kind,
          api: ExternalPaymentsApi(
            client: ApiClient(client: MockClient(answer)),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

String shownNumber(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey('payment-number'))).data!;

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'auth_token': 'test-token'});
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('rapid entry moves just the new digit and keeps pesewas exact', (
    tester,
  ) async {
    await open(tester, (request) async => response(friends), kind: 'SEND');
    final arrival = find.byKey(const ValueKey('composer-digit-arrival'));
    final figure = find.byKey(const ValueKey('composer-figure'));
    final pad = find.byType(AmountKeypad);
    expect(arrival, findsNothing);
    for (final digit in '1234.50'.split('')) {
      await tester.tap(find.descendant(of: pad, matching: find.text(digit)));
      await tester.pump(const Duration(milliseconds: 36));
      expect(arrival, digit == '.' ? findsNothing : findsOneWidget);
    }
    expect(find.bySemanticsLabel('1,234.50 cedis'), findsOneWidget);
    expect(
      find.descendant(of: figure, matching: find.text('1,234.5')),
      findsOneWidget,
    );
    final digit = find.descendant(of: arrival, matching: find.text('0'));
    final start = tester.getCenter(digit);
    await tester.pumpAndSettle();
    expect(tester.getCenter(digit).dy, lessThan(start.dy));
    await key(tester, '9');
    expect(find.bySemanticsLabel('1,234.50 cedis'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Delete'));
    await tester.pump();
    expect(find.bySemanticsLabel('1,234.5 cedis'), findsOneWidget);
    expect(arrival, findsNothing);
  });

  testWidgets(
    'compact Request keeps the figure above a 48 dp keypad without motion',
    (tester) async {
      tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await open(tester, (request) async => response(friends), kind: 'REQUEST');
      tester.view.physicalSize = const Size(320, 568);
      await tester.pumpAndSettle();
      await key(tester, '8');
      final pad = find.byType(AmountKeypad);
      final figure = find.byKey(const ValueKey('composer-figure'));
      expect(
        find.byKey(const ValueKey('composer-digit-arrival')),
        findsNothing,
      );
      expect(find.bySemanticsLabel('8 cedis'), findsOneWidget);
      expect(tester.getSize(pad).height, greaterThanOrEqualTo(4 * 48));
      expect(
        tester.getBottomLeft(figure).dy,
        lessThanOrEqualTo(tester.getTopLeft(pad).dy),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('returning to Request cannot restore an older receiving number', (
    tester,
  ) async {
    final old = Completer<http.Response>();
    var reads = 0;
    await open(tester, (request) async {
      if (request.url.path == '/api/friends') return response(friends);
      if (request.url.path == '/api/external-payments/method') {
        if (++reads == 1) return old.future;
        return response({'success': true, 'method': null});
      }
      return response(page('records', []));
    }, kind: 'REQUEST');
    await tester.tap(find.byKey(const ValueKey('send-recent-ama')));
    await tester.pumpAndSettle();
    await key(tester, '6');
    await note(tester, 'Meal');
    await tester.tap(find.text('Continue'));
    await tester.pump();
    expect(find.text('Loading your number…'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('composer-back')));
    await tester.pumpAndSettle();
    await tap(tester, 'Continue');
    expect(reads, 2);
    expect(find.text('Add receiving details'), findsOneWidget);
    old.complete(response({'success': true, 'method': momo}));
    await tester.pumpAndSettle();
    expect(shownNumber(tester), '—');
    expect(find.text('Create payment request'), findsNothing);
    expect(find.text('Add receiving details'), findsOneWidget);
  });

  testWidgets('Send picks a friend and amount, then shows their number', (
    tester,
  ) async {
    final posts = <PaymentJson>[];
    final record = {...paymentRecord(), 'destination': momo};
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
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await open(tester, (request) async {
      if (request.url.path == '/api/saved-momo/lookup') {
        return response({
          'success': true,
          'name': 'Ama Mensah',
          'msisdn': '0240000001',
          'provider': 'MTN',
        });
      }
      if (request.method == 'POST') {
        posts.add(jsonDecode(request.body) as PaymentJson);
        return response({'success': true, 'record': record});
      }
      return switch (request.url.path) {
        '/api/friends' => response(friends),
        '/api/finance/transactions' => response(page('transactions', [])),
        '/api/external-payments/record-1' => response({
          'success': true,
          'record': record,
        }),
        _ => response(page('records', [])),
      };
    }, kind: 'SEND');

    // An amount without a person cannot go on.
    await key(tester, '1');
    await key(tester, '2');
    await tap(tester, 'Continue');
    expect(find.byKey(const ValueKey('payment-number')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('send-recent-ama')));
    await tester.pumpAndSettle();
    expect(find.text('Ama Mensah'), findsOneWidget);
    await note(tester, 'Lunch');
    await tap(tester, 'Continue');

    // Nothing is created, and no number is claimed, before the member says so.
    expect(posts, isEmpty);
    expect(shownNumber(tester), '—');

    // Going back keeps what was chosen.
    await tester.tap(find.byKey(const ValueKey('composer-back')));
    await tester.pumpAndSettle();
    expect(find.text('Ama Mensah'), findsOneWidget);
    expect(find.text('Lunch'), findsOneWidget);
    await tap(tester, 'Continue');

    await tap(tester, 'Create payment record');
    expect(posts.single, containsPair('friendshipId', 'friend-1'));
    expect(posts.single, containsPair('kind', 'SEND'));
    expect(posts.single, containsPair('amount', '12.00'));
    expect(shownNumber(tester), '0240000001');
    expect(find.text('Registered name matches'), findsOneWidget);
    await tap(tester, 'Copy number');
    expect(copied, '0240000001');
    expect(find.text('Copied'), findsOneWidget);

    await tap(tester, 'Continue to receipt');
    expect(find.text('Waiting for receipt'), findsOneWidget);
    expect(posts, hasLength(1));
  });

  testWidgets('Request shows the number the member is paid on first', (
    tester,
  ) async {
    final posts = <PaymentJson>[];
    PaymentJson? method;
    final record = {...paymentRecord(role: 'RECIPIENT'), 'kind': 'REQUEST'};
    await open(tester, (request) async {
      if (request.url.path.endsWith('/security/sign-in-methods')) {
        return response({'hasPassword': true});
      }
      if (request.url.path == '/api/saved-momo/lookup') {
        return response({
          'success': true,
          'name': 'Ama Mensah',
          'msisdn': '0240000001',
          'provider': 'MTN',
        });
      }
      if (request.method == 'PUT' || request.method == 'DELETE') {
        expect(jsonDecode(request.body)['password'], 'sample-password');
      }

      if (request.method == 'POST') {
        posts.add(jsonDecode(request.body) as PaymentJson);
        return response({'success': true, 'record': record});
      }
      if (request.method == 'PUT') {
        method = jsonDecode(request.body) as PaymentJson;
      }
      return switch (request.url.path) {
        '/api/friends' => response(friends),
        '/api/external-payments/method' => response({
          'success': true,
          'method': method,
        }),
        '/api/finance/transactions' => response(page('transactions', [])),
        '/api/external-payments/record-1' => response({
          'success': true,
          'record': record,
        }),
        _ => response(page('records', [])),
      };
    }, kind: 'REQUEST');

    expect(find.text('Request from'), findsOneWidget);
    expect(find.bySemanticsLabel('Request from Kojo Annan'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('send-recent-kojo')));
    await tester.pumpAndSettle();
    await key(tester, '5');
    await note(tester, 'Fuel');
    await tap(tester, 'Continue');
    expect(shownNumber(tester), '—');
    expect(find.text('Create payment request'), findsNothing);

    await tap(tester, 'Add receiving details');
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.first, '0240000001');
    await tester.pumpAndSettle();
    await tap(tester, 'MTN');
    expect(find.textContaining('Ama Mensah'), findsOneWidget);
    await tester.enterText(fields.first, '0240000002');
    await tester.pumpAndSettle();
    expect(find.textContaining('Ama Mensah'), findsNothing);
    await tap(tester, 'MTN');
    expect(find.textContaining('Could not confirm'), findsOneWidget);
    await tester.enterText(fields.first, '0240000001');
    await tester.pumpAndSettle();
    await tap(tester, 'MTN');
    expect(find.textContaining('Ama Mensah'), findsOneWidget);
    await tap(tester, 'Save receiving details');
    expect(method, isNull);
    await tester.enterText(
      find.byKey(const ValueKey('second-factor-field')),
      'sample-password',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('second-factor-submit')));
    await tester.pumpAndSettle();

    expect(shownNumber(tester), '0240000001');
    expect(find.text('Registered name matches'), findsOneWidget);
    expect(posts, isEmpty);
    await tap(tester, 'Create payment request');
    expect(posts.single, containsPair('friendshipId', 'friend-2'));
    expect(posts.single, containsPair('kind', 'REQUEST'));
    expect(posts.single, containsPair('amount', '5.00'));
    expect(find.text('Waiting for receipt'), findsOneWidget);
  });

  testWidgets('Records merges both lists and pages through all of them', (
    tester,
  ) async {
    await open(tester, (request) async {
      if (request.url.path.endsWith('/shop/records')) {
        return response(
          page('records', [
            {
              ...payment(
                'order1',
                '2026-01-09T17:00:00Z',
                description: 'Order #1',
              ),
              'kind': 'SHOP',
              'role': 'PAYER',
            },
          ]),
        );
      }
      final cursor = request.url.queryParameters['cursor'];
      if (request.url.path == '/api/finance/transactions') {
        return response(
          cursor == null
              ? page('transactions', [
                  ledger('t-3', '2026-01-09T12:00:00Z', amountGhs: 30),
                  ledger('t-2', '2026-01-03T12:00:00Z', amountGhs: 20),
                ], 't-2')
              : page('transactions', [
                  ledger('t-1', '2026-01-01T12:00:00Z', status: 'PENDING'),
                ]),
        );
      }
      return response(
        cursor == null
            ? page('records', [
                payment('r-3', '2026-01-10T12:00:00Z', description: 'Newest'),
                payment('r-2', '2026-01-08T12:00:00Z', description: 'Middle'),
              ], '2')
            : page('records', [
                payment('r-1', '2026-01-02T12:00:00Z', description: 'Oldest'),
              ]),
      );
    });

    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('Newest'), lessThan(top('Order #1')));
    expect(top('Order #1'), lessThan(top('GH₵ 30.00')));
    expect(top('GH₵ 30.00'), lessThan(top('Middle')));

    // Scrolling near the end loads by itself; the button covers short lists.
    final more = find.text('Load more');
    for (var i = 0; i < 4 && more.evaluate().isNotEmpty; i++) {
      await tester.ensureVisible(more);
      await tester.pumpAndSettle();
      if (more.evaluate().isEmpty) break;
      if (more.hitTestable().evaluate().isEmpty) {
        await tester.dragFrom(const Offset(195, 600), const Offset(0, -200));
        await tester.pumpAndSettle();
        if (more.evaluate().isEmpty) break;
      }
      await tester.tap(more);
      await tester.pumpAndSettle();
    }
    expect(more, findsNothing);
    for (final text in ['Newest', 'GH₵ 30.00', 'Middle', 'GH₵ 20.00']) {
      expect(find.text(text), findsOneWidget);
    }
    expect(top('GH₵ 20.00'), lessThan(top('Oldest')));
    // The last entry carries no cedi figure and is still pending.
    expect(find.text('—'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    expect(top('Oldest'), lessThan(top('—')));
  });

  testWidgets('one list failing keeps the other and offers a retry', (
    tester,
  ) async {
    var broken = true;
    await open(tester, (request) async {
      if (request.url.path == '/api/finance/transactions') {
        return broken
            ? response({'success': false, 'message': 'Ledger is down'}, 400)
            : response(
                page('transactions', [
                  ledger('t-1', '2026-01-01T12:00:00Z', amountGhs: 30),
                ]),
              );
      }
      return response(
        page('records', [payment('r-1', '2026-01-02T12:00:00Z')]),
      );
    });
    expect(find.text('Lunch'), findsOneWidget);
    expect(find.text('Ledger is down'), findsOneWidget);
    broken = false;
    await tap(tester, 'Retry');
    expect(find.text('Lunch'), findsOneWidget);
    expect(find.text('GH₵ 30.00'), findsOneWidget);
    expect(find.text('Ledger is down'), findsNothing);
  });

  test('ledger entries accept cedi figures as numbers or strings', () {
    TransactionRecord read(Object? column, [PaymentJson? metadata]) =>
        TransactionRecord.fromJson(
          ledger(
            't-1',
            '2026-01-01T12:00:00Z',
            amountGhs: column,
            metadata: metadata,
          ),
        );
    expect(read(12.5).amountGhs, 12.5);
    expect(read('12.50').amountGhs, 12.5);
    expect(read('-12.50').isOutbound, isTrue);
    expect(read('-12.50', {'direction': 'in'}).isOutbound, isFalse);
    expect(read(null, {'amountGhs': '48.00'}).amountGhs, 48);
    expect(read(null).amountGhs, 0);
  });
}
