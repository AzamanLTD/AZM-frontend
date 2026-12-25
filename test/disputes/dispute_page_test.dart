// A dispute notice lands on a page that says what it is about and always has
// a next step, whatever the server answers.

import 'dart:async';

import 'package:azaman/disputes/dispute.dart';
import 'package:azaman/disputes/dispute_page.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/utils/support_contact.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

Map<String, dynamic> _json({
  String kind = 'ORDER',
  String side = 'PAYER',
  String? outcome,
  Map<String, dynamic> more = const {},
}) => {
  'id': 'd1',
  'state': outcome == null ? 'IN_REVIEW' : 'DECIDED',
  'side': side,
  'openedByMe': side == 'PAYER',
  'reason': side == 'PAYER' ? 'It never came.' : null,
  'openedAt': '2026-12-20T12:00:00.000Z',
  'decidedAt': outcome == null ? null : '2026-12-22T12:00:00.000Z',
  'outcome': outcome,
  'payerPercent': null,
  'payeePercent': null,
  'amountGhs': '1250.50',
  'about': {
    'kind': kind,
    'id': 'x1',
    'reference': 'ORD-1',
    'businessName': 'Makola Trading',
  },
  ...more,
};

Future<List<String>> _open(
  WidgetTester tester,
  FutureOr<Dispute?> Function() answer, {
  double textScale = 1,
}) async {
  tester.view.physicalSize = const Size(400, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final went = <String>[];
  final router = GoRouter(
    initialLocation: '/dispute/d1',
    routes: [
      GoRoute(
        path: '/dispute/:id',
        builder: (_, state) =>
            DisputePage(disputeId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/orders/:id/tracking',
        builder: (_, state) {
          went.add('${state.uri}');
          return const SizedBox();
        },
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [disputeProvider.overrideWith((ref, id) => answer())],
      child: MaterialApp.router(
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  return went;
}

void main() {
  testWidgets('says what it is about, what is held and where it stands', (
    tester,
  ) async {
    final went = await _open(tester, () => Dispute.fromJson(_json()));
    expect(find.text('Being looked at'), findsOneWidget);
    expect(find.text('Order ORD-1'), findsOneWidget);
    expect(find.text('Makola Trading'), findsOneWidget);
    expect(find.textContaining('1,250.50'), findsOneWidget);
    expect(find.text('It never came.'), findsOneWidget);
    expect(find.text('20 Dec 2026'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('dispute-open')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(went.last, '/orders/x1/tracking?orderRef=ORD-1');
  });

  testWidgets('an amount the server does not give is a dash', (tester) async {
    await _open(
      tester,
      () => Dispute.fromJson(_json(more: {'amountGhs': null})),
    );
    expect(find.text('—'), findsOneWidget);
  });

  testWidgets('without details there is still somebody to write to', (
    tester,
  ) async {
    final before = openMail;
    final mails = <Uri>[];
    openMail = (uri) async {
      mails.add(uri);
      return true;
    };
    addTearDown(() => openMail = before);
    await _open(tester, () => null);
    expect(find.text('We cannot show this dispute'), findsOneWidget);
    expect(find.byKey(const ValueKey('dispute-open')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('dispute-write')));
    await tester.pump();
    expect(Uri.decodeFull('${mails.single}'), contains('Dispute number: d1'));
  });

  testWidgets('a failed read offers another try and claims nothing', (
    tester,
  ) async {
    var tries = 0;
    await _open(tester, () {
      if (tries++ == 0) throw ApiException(message: 'down', statusCode: 500);
      return Dispute.fromJson(_json());
    });
    expect(find.text('We could not load this'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Order ORD-1'), findsOneWidget);
  });

  testWidgets('fits at large text', (tester) async {
    await _open(tester, () => Dispute.fromJson(_json()), textScale: 1.6);
    expect(tester.takeException(), isNull);
  });

  group('the decision in words', () {
    String said(String side, String outcome, [Map<String, dynamic>? more]) =>
        disputeStanding(
          Dispute.fromJson(
            _json(side: side, outcome: outcome, more: more ?? const {}),
          ),
        );

    test('each side reads its own', () {
      expect(said('PAYER', 'REFUNDED'), 'The money goes back to you.');
      expect(said('PAYEE', 'REFUNDED'), 'The money goes back to the customer.');
      expect(said('PAYER', 'PAID_OUT'), 'The money goes to Makola Trading.');
      expect(said('PAYEE', 'PAID_OUT'), 'The money goes to you.');
      const share = {'payerPercent': 40, 'payeePercent': 60};
      expect(
        said('PAYER', 'SPLIT', share),
        '40% of the money goes to you and 60% to Makola Trading.',
      );
      expect(
        said('PAYEE', 'SPLIT', share),
        '60% of the money goes to you and 40% to the customer.',
      );
    });

    test('a decision this app does not know is not guessed', () {
      expect(said('PAYER', 'SOMETHING'), startsWith('Write to us'));
      expect(said('PAYER', 'SPLIT'), startsWith('Write to us'));
    });
  });

  test('each thing opens on the reader\'s own side', () {
    String? place(String kind, String side) =>
        disputePlace(Dispute.fromJson(_json(kind: kind, side: side)))?.$2;
    expect(place('TRIP', 'PAYER'), '/bookings?tab=trips');
    expect(place('TRIP', 'PAYEE'), '/marketplace/business/trips');
    expect(place('RESERVATION', 'PAYER'), '/bookings?tab=reservations');
    expect(place('TABLE', 'PAYER'), '/business-market/dine-in/x1');
    expect(place('ORDER', 'PAYEE'), '/business-market/dashboard');
    expect(place('AGREEMENT', 'PAYER'), isNull);
  });
}
