import 'dart:async';

import 'package:azaman/external_payments/chat_request_context.dart';
import 'package:azaman/external_payments/external_payments_api.dart';
import 'package:azaman/external_payments/external_payments_screen.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Member extends AuthProvider {
  String? _account = '7';

  void change(String? value) {
    _account = value;
    notifyListeners();
  }

  @override
  User? get user => _account == null
      ? null
      : User(
          id: _account!,
          username: 'member',
          email: 'member@example.com',
          token: 'test',
          role: 'USER',
          availableBalance: 0,
        );
}

ExternalPayment _row(
  String id, {
  String friendship = 'f1',
  String kind = 'REQUEST',
  String status = 'AWAITING_PROOF',
  String role = 'PAYER',
  bool archived = false,
  int version = 1,
}) => ExternalPayment.fromJson({
  'id': id,
  'friendshipId': friendship,
  'description': 'Dinner $id',
  'amount': '10.25',
  'version': version,
  'archived': archived,
  'kind': kind,
  'role': role,
  'status': status,
  'createdAt': '2026-12-01T12:00:00Z',
  'updatedAt': '2026-12-01T12:00:00Z',
  'proof': {
    'reference': 'private reference',
    'amount': '10.25',
    'sender': 'test',
    'paidAt': '2026-12-01T12:00:00Z',
  },
  'destination': {
    'provider': 'provider',
    'accountName': 'private name',
    'accountNumber': 'private number',
    'channel': 'BANK',
  },
});

class _Api extends Fake implements ExternalPaymentsApi {
  @override
  bool get shop => false;

  final lookups = <String?>[];
  final opened = <String>[];
  List<ExternalPayment> rows = [_row('first')];
  Completer<List<ExternalPayment>>? wait;
  bool fail = false;

  @override
  Future<({List<ExternalPayment> records, String? nextCursor})> list({
    String? friendshipId,
    String? cursor,
  }) async {
    lookups.add(friendshipId);
    if (fail) throw StateError('unavailable');
    final result = wait == null ? rows : await wait!.future;
    return (records: result, nextCursor: null);
  }

  @override
  Future<ExternalPayment> detail(String id) async {
    opened.add(id);
    return rows.firstWhere((row) => row.id == id);
  }
}

void main() {
  late _Api api;
  late _Member member;
  late MoneyAccessController access;
  late ProviderContainer container;
  const scope = ('7', 'f1');
  final requests = chatRequestsProvider(scope);
  final ticket = find.byType(ChatRequestTicket);

  void unlock() => access.finishUnlock(access.beginUnlock());

  setUp(() {
    api = _Api();
    member = _Member();
    access = MoneyAccessController();
    unlock();
    container = ProviderContainer(
      overrides: [
        chatRequestApiProvider.overrideWithValue(api),
        authProvider.overrideWith((ref) => member),
        moneyAccessProvider.overrideWith((ref) => access),
      ],
    );
    addTearDown(container.dispose);
  });

  Future<void> show(WidgetTester tester, {String? freshId}) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                ChatRequestContext(
                  friendshipId: 'f1',
                  friendName: 'Ama',
                  accountId: '7',
                  freshId: freshId,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  test('no unfiltered lookup, wrong member or locked money lookup', () async {
    for (final key in [('7', ''), ('7', '  '), ('8', 'f1'), ('', 'f1')]) {
      expect(await container.read(chatRequestsProvider(key).future), isNull);
    }
    access.lock();
    expect(await container.read(requests.future), isNull);
    expect(api.lookups, isEmpty);
  });

  test(
    'uses the first eligible server record and strips private details',
    () async {
      api.rows = [
        _row('other', friendship: 'f2'),
        _row('sent', kind: 'SEND'),
        _row('archived', archived: true),
        _row('dispute', status: 'DISPUTED'),
        _row('confirmed', status: 'RECIPIENT_CONFIRMED'),
        _row('unknown', role: 'OTHER'),
        _row('current'),
        _row('older'),
      ];
      final row = await container.read(requests.future);
      expect(api.lookups, ['f1']);
      expect(row!.id, 'current');
      expect(row.destination, isNull);
      expect(row.proof, isNull);
    },
  );

  testWidgets('requester, status, dismissal, refresh and failed reads', (
    tester,
  ) async {
    await show(tester, freshId: 'first');
    final incoming = tester.widget<ChatRequestTicket>(ticket);
    expect(incoming.isMe, isFalse);
    expect(incoming.amount, '10.25');
    expect(incoming.status, 'Add receipt');
    expect(incoming.animateEntry, isTrue);
    expect(find.textContaining('private'), findsNothing);
    await tester.tap(find.byTooltip('Dismiss request preview'));
    await tester.pump();
    expect(ticket, findsNothing);
    container.invalidate(requests);
    expect((await container.read(requests.future))?.version, 1);
    await tester.pumpAndSettle();
    expect(ticket, findsNothing);
    api.rows = [
      _row(
        'first',
        role: 'RECIPIENT',
        version: 2,
        status: 'AWAITING_RECIPIENT',
      ),
    ];
    container.invalidate(requests);
    expect((await container.read(requests.future))?.version, 2);
    await tester.pumpAndSettle();
    expect(ticket, findsOneWidget);
    final outgoing = tester.widget<ChatRequestTicket>(ticket);
    expect(outgoing.isMe, isTrue);
    expect(outgoing.status, 'Review receipt');
    expect(outgoing.animateEntry, isFalse);
    api.fail = true;
    container.invalidate(requests);
    await expectLater(container.read(requests.future), throwsStateError);
    await tester.pumpAndSettle();
    expect(ticket, findsNothing);
  });

  testWidgets(
    'one tap opens the matching protected detail and Back refreshes pending state',
    (tester) async {
      await show(tester);
      await tester.tap(ticket);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(api.opened, ['first']);
      api.rows = [_row('first', status: 'RECIPIENT_CONFIRMED')];
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      expect(api.lookups, ['f1', 'f1']);
      expect(ticket, findsNothing);
    },
  );

  testWidgets('a late result cannot cross an account switch', (tester) async {
    api.wait = Completer<List<ExternalPayment>>();
    await show(tester);
    member.change('8');
    await tester.pump();
    api.wait!.complete([_row('late')]);
    await tester.pump();
    await tester.pump();
    expect(ticket, findsNothing);
    expect(api.lookups, ['f1']);
  });

  testWidgets(
    'no content on lock or under the keyboard, bounded on small phones',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      addTearDown(tester.view.reset);
      await show(tester);
      expect(ticket, findsOneWidget);
      expect(
        tester.getSize(find.byType(ChatRequestContext)).height,
        lessThan(176),
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 200);
      await tester.pump();
      expect(ticket, findsNothing);
      tester.view.resetViewInsets();
      await tester.pump();
      expect(ticket, findsOneWidget);
      access.lock();
      await tester.pump();
      expect(ticket, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
