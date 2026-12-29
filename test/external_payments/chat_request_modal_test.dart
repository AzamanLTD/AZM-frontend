import 'external_payments_api_test.dart' show paymentRecord;
import 'dart:async';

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

class _Api extends Fake implements ExternalPaymentsApi {
  @override
  bool get shop => false;
  final ids = <String>[];
  bool mismatch = false;
  Completer<void>? hold;

  @override
  Future<ReceivingMethod?> method() async => const ReceivingMethod(
    channel: 'BANK',
    provider: 'Bank',
    accountName: 'Name Example',
    accountNumber: '1112223334',
  );

  @override
  Future<ExternalPayment> create({
    required String friendshipId,
    required String kind,
    required String amount,
    required String description,
    required String clientRequestId,
  }) async {
    ids.add(clientRequestId);
    if (hold != null) await hold!.future;
    return ExternalPayment.fromJson({
      ...paymentRecord(role: 'RECIPIENT'),
      'kind': kind,
      'friendshipId': mismatch ? 'other' : friendshipId,
      'amount': amount,
      'description': description,
    });
  }
}

void main() {
  late _Api api;
  late _Member member;
  late ChatRequestDraft draft;
  ExternalPayment? result;
  setUp(() {
    api = _Api();
    member = _Member();
    result = null;
    draft = ChatRequestDraft();
    addTearDown(draft.dispose);
  });
  Future<void> open(WidgetTester t, {Size size = const Size(390, 844)}) async {
    t.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(t.view.reset);
    final access = MoneyAccessController();
    access.finishUnlock(access.beginUnlock());
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => member),
          moneyAccessProvider.overrideWith((ref) => access),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await showChatRequest(
                    context,
                    accountId: '7',
                    friendshipId: 'friend-1',
                    friendName: 'Ama',
                    draft: draft,
                    api: api,
                  );
                },
                child: const Text('Request'),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Request'));
    await t.pumpAndSettle();
  }

  Finder part(String name) => find.byKey(ValueKey('chat-request-$name'));
  Future<void> hit(WidgetTester t, String name) async {
    await t.ensureVisible(part(name));
    await t.pumpAndSettle();
    await t.tap(part(name));
    await t.pumpAndSettle();
  }

  Future<void> enter(WidgetTester t) async {
    for (final digit in ['1', '2', '.', '5']) {
      await hit(t, 'key-$digit');
    }
    await t.enterText(part('note'), 'Friday tickets');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
  }

  testWidgets('review keeps the recipient visible and waits for the server', (
    t,
  ) async {
    await open(t);
    await enter(t);
    await hit(t, 'review');
    expect(find.textContaining('Name Example'), findsOneWidget);
    expect(find.textContaining('3334'), findsOneWidget);
    expect(find.textContaining('1112223334'), findsNothing);
    expect(api.ids, isEmpty);
    api.hold = Completer<void>();
    await t.ensureVisible(part('send'));
    await t.tap(part('send'));
    await t.pump();
    await t.binding.handlePopRoute();
    await t.pump();
    expect(api.ids, hasLength(1));
    expect(result, isNull);
    expect(part('send'), findsOneWidget);
    api.hold!.complete();
    await t.pumpAndSettle();
    expect(result?.amount, '12.50');
    expect(result?.description, 'Friday tickets');
    expect(find.byType(ChatRequestTicket), findsNothing);
  });
  testWidgets(
    'compact sheet keeps draft and id on retry, rejects foreign response',
    (t) async {
      await open(t, size: const Size(320, 568));
      await enter(t);
      await hit(t, 'review');
      api.mismatch = true;
      await hit(t, 'send');
      expect(result, isNull);
      expect(find.textContaining('Could not verify'), findsOneWidget);
      await hit(t, 'edit');
      await hit(t, 'close');
      await t.tap(find.text('Request'));
      await t.pumpAndSettle();
      expect(find.text('Friday tickets'), findsOneWidget);
      await hit(t, 'review');
      api.mismatch = false;
      await hit(t, 'send');
      expect(api.ids, hasLength(2));
      expect(api.ids.first, api.ids.last);
      expect(result?.friendshipId, 'friend-1');
    },
  );
  testWidgets('switching accounts clears the previous request surface', (
    t,
  ) async {
    await open(t);
    await enter(t);
    member.change('42');
    await t.pumpAndSettle();
    expect(find.byType(ChatRequestTicket), findsNothing);
    expect(part('send'), findsNothing);
    expect(api.ids, isEmpty);
  });
}
