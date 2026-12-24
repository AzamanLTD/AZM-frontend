// The report sheet, the block question and the "Blocked people" list. Nothing
// is said to be done before the server confirms it.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/safety/blocked_people.dart';
import 'package:azaman/safety/safety_service.dart';
import 'package:azaman/safety/safety_sheets.dart';
import 'package:azaman/screens/blocked_people_screen.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/widgets/inbox/inbox_entry.dart';

import '../support/chat_server_fake.dart';
import '../support/safety_fake.dart';

const _ama = SafetyPerson(id: 2, name: 'ama');
const _target = ReportTarget(ReportTargetType.user, '2');

void main() {
  late FakeSafetyService safety;
  late ProviderContainer container;

  setUpAll(() => FakeChatServer.install(FakeChatServer.new));
  setUp(() {
    prepareChat().connected = false;
    safety = FakeSafetyService();
    container = ProviderContainer(
      overrides: [
        authProvider.overrideWith((ref) => SignedInMember()),
        safetyServiceProvider.overrideWithValue(safety),
      ],
    );
    addTearDown(container.dispose);
  });
  tearDown(() => SocketService.instance.rawSocketForTesting = null);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> host(
    WidgetTester tester,
    void Function(BuildContext context) onTap,
  ) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => onTap(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
  }

  void openReport(BuildContext context) => showReportSheet(
    context,
    target: _target,
    reportWhat: 'ama',
    person: _ama,
  );

  Finder key(String name) => find.byKey(ValueKey(name));

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.tap(what);
    await settle(tester);
  }

  testWidgets('a report needs a reason, and is sent only when confirmed', (
    tester,
  ) async {
    await host(tester, openReport);
    await tap(tester, key('report_send'));
    expect(safety.asked, isEmpty);

    safety.gate = Completer<void>();
    await tap(tester, key('report_reason_scam'));
    // The note is below the reasons, behind the fixed button until scrolled.
    await tester.drag(key('report_form'), const Offset(0, -400));
    await settle(tester);
    await tester.enterText(key('report_note'), 'Asked me for my PIN');
    await tap(tester, key('report_send'));
    expect(safety.asked, ['report USER 2']);
    expect(find.text('Report sent'), findsNothing);

    safety.gate!.complete();
    await settle(tester);
    expect(find.text('Report sent'), findsOneWidget);
    expect(safety.reports.single.$2, ReportReason.scam);
    expect(safety.reports.single.$3, 'Asked me for my PIN');
  });

  testWidgets('a report that did not go through says so and can be repeated', (
    tester,
  ) async {
    await host(tester, openReport);
    safety.refusal = 'Your report could not be sent. Try again.';
    await tap(tester, key('report_reason_spam'));
    await tap(tester, key('report_send'));
    expect(find.text(safety.refusal!), findsOneWidget);
    expect(find.text('Report sent'), findsNothing);

    safety.refusal = null;
    await tap(tester, key('report_send'));
    expect(key('report_problem'), findsNothing);
    expect(find.text('Report sent'), findsOneWidget);
  });

  testWidgets('after the report it offers to block', (tester) async {
    await host(tester, openReport);
    await tap(tester, key('report_reason_hate'));
    await tap(tester, key('report_send'));
    expect(find.text('Block ama'), findsOneWidget);

    safety.refusal = 'This person could not be blocked. Try again.';
    await tap(tester, key('report_block'));
    expect(find.text(safety.refusal!), findsOneWidget);
    expect(find.text('You blocked ama'), findsNothing);

    safety.refusal = null;
    await tap(tester, key('report_block'));
    expect(find.text('You blocked ama'), findsOneWidget);
    expect(key('report_block'), findsNothing);
    expect(container.read(isBlockedProvider(2)), isTrue);
    await tap(tester, key('report_close'));
    expect(find.text('Report sent'), findsNothing);
  });

  testWidgets('no offer to block someone already blocked, or nobody', (
    tester,
  ) async {
    await container.read(blockedPeopleProvider.notifier).block(_ama);
    await host(tester, openReport);
    await tap(tester, key('report_reason_spam'));
    await tap(tester, key('report_send'));
    expect(find.text('Report sent'), findsOneWidget);
    expect(key('report_block'), findsNothing);
    await tap(tester, key('report_close'));

    await tester.pumpWidget(const SizedBox());
    await host(
      tester,
      (context) => showReportSheet(
        context,
        target: const ReportTarget(ReportTargetType.group, 'g1'),
        reportWhat: 'this group',
      ),
    );
    await tap(tester, key('report_reason_spam'));
    await tap(tester, key('report_send'));
    expect(key('report_block'), findsNothing);
  });

  testWidgets('the menu asks before it blocks', (tester) async {
    await host(
      tester,
      (context) => showSafetyMenu(
        context,
        target: _target,
        reportWhat: 'ama',
        person: _ama,
      ),
    );
    await tap(tester, key('safety_block'));
    await tap(tester, find.text('Cancel'));
    expect(safety.asked, isEmpty);

    await tap(tester, find.text('open'));
    await tap(tester, key('safety_block'));
    await tap(tester, find.text('Block'));
    expect(safety.asked, ['block 2']);
    expect(find.text('You blocked ama'), findsOneWidget);
  });

  testWidgets('a block that did not go through leaves nothing blocked', (
    tester,
  ) async {
    safety.refusal =
        'Blocking is not available right now. This person is not blocked.';
    await host(tester, (context) => blockPerson(context, _ama));
    await tap(tester, find.text('Block'));
    expect(find.text(safety.refusal!), findsOneWidget);
    expect(container.read(isBlockedProvider(2)), isFalse);
  });

  Future<void> openList(WidgetTester tester) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: BlockedPeopleScreen()),
      ),
    );
    await settle(tester);
  }

  testWidgets('the list names each person and unblocks them', (tester) async {
    safety.people.addAll([
      BlockedPerson(
        id: 2,
        username: 'ama',
        displayName: 'Ama Owusu',
        blockedAt: DateTime(2026, 12, 20, 12),
      ),
      const BlockedPerson(id: 3, username: 'kofi'),
    ]);
    await openList(tester);
    expect(find.text('Ama Owusu'), findsOneWidget);
    expect(find.text('Blocked 20 Dec 2026'), findsOneWidget);
    expect(find.text('Blocked'), findsOneWidget);

    await tap(tester, key('unblock_2'));
    safety.gate = Completer<void>();
    await tap(tester, find.text('Unblock').last);
    expect(find.text('Ama Owusu'), findsOneWidget);
    safety.gate!.complete();
    await settle(tester);
    expect(find.text('Ama Owusu'), findsNothing);
    expect(find.text('kofi'), findsOneWidget);
  });

  testWidgets('an empty list and one that could not be read differ', (
    tester,
  ) async {
    safety.refusal = 'Your blocked list is not available right now.';
    await openList(tester);
    expect(find.text(safety.refusal!), findsOneWidget);
    expect(find.text('You have not blocked anyone.'), findsNothing);

    safety.refusal = null;
    await tap(tester, find.text('Try again'));
    expect(find.text('You have not blocked anyone.'), findsOneWidget);
  });

  group('who is blocked', () {
    test('the friends list says it for friends', () async {
      final friends = container.read(friendProvider);
      friends.friends = [
        {
          'friendshipId': 'f1',
          'friend': {'id': 2, 'username': 'ama'},
          'blockedByMe': true,
        },
      ];
      expect(container.read(isBlockedProvider(2)), isTrue);
      expect(container.read(isBlockedProvider(3)), isFalse);
      await container.read(blockedPeopleProvider.notifier).unblock(2);
      expect(friends.friends.single['blockedByMe'], isFalse);
      expect(container.read(isBlockedProvider(2)), isFalse);
    });

    test('a list read before a block does not undo it', () async {
      final notifier = container.read(blockedPeopleProvider.notifier);
      final slow = Completer<void>();
      safety.gate = slow;
      final reading = notifier.load();
      safety.gate = null;
      await notifier.block(_ama);
      slow.complete();
      await reading;
      expect(container.read(isBlockedProvider(2)), isTrue);
      expect(container.read(blockedPeopleProvider).people!.map((p) => p.id), [
        2,
      ]);
    });

    test('someone unblocked elsewhere is no longer blocked here', () async {
      final notifier = container.read(blockedPeopleProvider.notifier);
      await notifier.block(_ama);
      safety.people.clear();
      await notifier.load();
      expect(container.read(isBlockedProvider(2)), isFalse);
    });
  });

  test('the chat list row of a blocked person says Blocked', () {
    Map<String, dynamic> friend({bool? blocked}) => {
      'friendshipId': 'f1',
      'friend': {'id': 2, 'username': 'ama', 'isOnline': true},
      'latestMessage': {
        'content': '[TRANSFER SENT]',
        'messageType': 'TRANSFER_SENT',
      },
      'blockedByMe': ?blocked,
    };
    final blocked = InboxEntry.fromFriend(friend(blocked: true));
    expect(blocked.preview, 'Blocked');
    expect(blocked.isOnline, isFalse);
    expect(blocked.signal, InboxSignal.none);
    for (final row in [friend(blocked: false), friend()]) {
      expect(InboxEntry.fromFriend(row).preview, '[TRANSFER SENT]');
      expect(InboxEntry.fromFriend(row).isOnline, isTrue);
    }
  });
}
