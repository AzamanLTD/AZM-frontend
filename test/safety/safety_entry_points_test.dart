// Every place that offers Report or Block opens it for the right thing.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/experience/gateways/story_gateway.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/models/story_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/safety/blocked_people.dart';
import 'package:azaman/safety/safety_service.dart';
import 'package:azaman/safety/store_report.dart';
import 'package:azaman/screens/friends/friend_chat_screen.dart';
import 'package:azaman/screens/group_chat/group_profile_screen.dart';
import 'package:azaman/screens/marketplace/business_reviews_section.dart';
import 'package:azaman/screens/person_profile_screen.dart';
import 'package:azaman/screens/settings_screen.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/widgets/chat/chat_message_menu.dart';
import 'package:azaman/widgets/premium_chat_input.dart';
import 'package:azaman/widgets/premium_message_bubble.dart';
import 'package:azaman/widgets/stories/viewer/story_viewer_screen.dart';

import '../support/chat_server_fake.dart';
import '../support/safety_fake.dart';

const _business = BusinessProfile(
  id: 'biz-row-1',
  bizId: 'BIZ-1',
  businessName: 'Makola Market',
  category: 'RETAIL',
  isVerified: true,
  isSuspended: false,
  kybStatus: 'VERIFIED',
  totalEscrows: 0,
  completedEscrows: 0,
  userId: 1,
  totalVolume: 0,
  averageRating: 4,
  username: 'makola',
);

BusinessReview _review(String id, int reviewer, String name) => BusinessReview(
  id: id,
  businessProfileId: 'biz-row-1',
  reviewerId: reviewer,
  rating: 2,
  comment: 'Hmm',
  sourceType: 'ORDER',
  createdAt: DateTime(2026, 12, 1),
  reviewerUsername: name,
);

StoryItem _story(String id, {String? business}) => StoryItem(
  id: id,
  mediaUrl: 'https://cdn.example.com/$id.jpg',
  mediaType: 'IMAGE',
  linkedBizId: business,
  durationSeconds: 5,
  boosted: false,
  seen: false,
  createdAt: DateTime(2026, 12, 1),
);

void main() {
  late FakeSafetyService safety;
  late FakeChatServer server;
  late ProviderContainer container;

  ProviderContainer makeContainer([List<Override> extra = const []]) {
    final made = ProviderContainer(
      overrides: [
        authProvider.overrideWith((ref) => SignedInMember()),
        safetyServiceProvider.overrideWithValue(safety),
        ...extra,
      ],
    );
    addTearDown(made.dispose);
    return made;
  }

  setUpAll(() => FakeChatServer.install(() => server));
  setUp(() {
    server = FakeChatServer()..add(1, 3);
    prepareChat();
    safety = FakeSafetyService();
    container = makeContainer();
  });
  tearDown(() => SocketService.instance.rawSocketForTesting = null);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> show(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: page),
      ),
    );
    await settle(tester);
  }

  /// Lets anything the page still waits for run out.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(minutes: 2));
  }

  Finder key(String name) => find.byKey(ValueKey(name));

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.tap(what);
    await settle(tester);
  }

  /// Sends the open report sheet and gives back what it reported.
  Future<ReportTarget> sendReport(WidgetTester tester) async {
    await tap(tester, key('report_reason_scam'));
    await tap(tester, key('report_send'));
    expect(find.text('Report sent'), findsOneWidget);
    return safety.reports.last.$1;
  }

  group('a friend chat', () {
    const chat = FriendChatScreen(
      friendshipId: 'f1',
      friendUsername: 'ama',
      friendId: friend,
    );

    testWidgets('blocking swaps the composer for the way back', (tester) async {
      await show(tester, chat);
      expect(find.byType(PremiumChatInput), findsOneWidget);

      await tap(tester, find.byTooltip('Chat options'));
      await tap(tester, find.text('Report or block'));
      await tap(tester, key('safety_block'));
      await tap(tester, find.text('Block'));
      expect(safety.asked, contains('block $friend'));
      expect(find.text('You blocked this person'), findsOneWidget);
      expect(find.byType(PremiumChatInput), findsNothing);
      // The messages stay.
      expect(find.text('Message 3'), findsOneWidget);

      await tap(tester, key('blocked_chat_unblock'));
      await tap(tester, find.text('Unblock').last);
      expect(safety.asked, contains('unblock $friend'));
      expect(find.byType(PremiumChatInput), findsOneWidget);
      await close(tester);
    });

    testWidgets('someone blocked before opens blocked', (tester) async {
      safety.people.add(const BlockedPerson(id: friend, username: 'ama'));
      await show(tester, chat);
      expect(find.text('You blocked this person'), findsOneWidget);
      await close(tester);
    });

    testWidgets('the menu reports the person', (tester) async {
      await show(tester, chat);
      await tap(tester, find.byTooltip('Chat options'));
      await tap(tester, find.text('Report or block'));
      await tap(tester, key('safety_report'));
      final target = await sendReport(tester);
      expect((target.type, target.id), (ReportTargetType.user, '$friend'));
      await close(tester);
    });
  });

  group('the long-press menu', () {
    ChatMessage message({bool mine = false, String id = 'm1'}) => ChatMessage(
      id: id,
      localId: 'l1',
      senderId: mine ? '$me' : '$friend',
      isMe: mine,
      text: 'Send me money now',
      kind: MessageKind.text,
      timestamp: DateTime(2026, 12, 1, 10),
      status: MessageStatus.read,
    );

    test('only something another person sent and the server holds', () {
      expect(chatMessageCanReport(message()), isTrue);
      expect(chatMessageCanReport(message(mine: true)), isFalse);
      expect(chatMessageCanReport(message(id: '')), isFalse);
      expect(
        chatMessageCanReport(message().copyWith(isDeleted: true)),
        isFalse,
      );
    });

    Future<void> open(
      WidgetTester tester,
      ChatMessage m, {
      void Function(ChatMessage)? onReply,
      void Function(ChatMessage)? onReport,
      void Function(ChatMessage)? onBlock,
      bool Function(ChatMessage)? canBlock,
    }) async {
      await show(
        tester,
        Scaffold(
          body: Center(
            child: ChatSafetyScope(
              onReport: onReport ?? (_) {},
              onBlock: onBlock,
              canBlock: canBlock,
              child: PremiumMessageBubble(
                message: m,
                myUserId: me,
                onReply: onReply,
              ),
            ),
          ),
        ),
      );
      await tester.longPress(find.text(m.text));
      // The bubble is captured with the engine, which needs real time.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await settle(tester);
    }

    testWidgets('one-to-one: Report and no Block', (tester) async {
      final reported = <String>[];
      await open(tester, message(), onReport: (m) => reported.add(m.id));
      expect(find.text('Block'), findsNothing);
      await tap(tester, find.text('Report'));
      expect(reported, ['m1']);
    });

    testWidgets('a group: Block too', (tester) async {
      final blocked = <String>[];
      await open(tester, message(), onBlock: (m) => blocked.add(m.senderId));
      expect(find.text('Report'), findsOneWidget);
      await tap(tester, find.text('Block'));
      expect(blocked, ['$friend']);
    });

    testWidgets('no Block for someone already blocked', (tester) async {
      await open(tester, message(), onBlock: (_) {}, canBlock: (_) => false);
      expect(find.text('Report'), findsOneWidget);
      expect(find.text('Block'), findsNothing);
    });

    testWidgets('neither on my own message', (tester) async {
      final replies = <String>[];
      await open(
        tester,
        message(mine: true),
        onBlock: (_) {},
        onReply: (m) => replies.add(m.id),
      );
      expect(find.text('Reply'), findsOneWidget);
      expect(find.text('Report'), findsNothing);
      expect(find.text('Block'), findsNothing);
      await tap(tester, find.text('Reply'));
      expect(replies, ['m1']);
    });

    testWidgets('a read-only bubble has no dead reply action', (tester) async {
      await open(tester, message(mine: true), onBlock: (_) {});
      expect(find.text('Reply'), findsNothing);
      expect(find.text('Report'), findsNothing);
      expect(find.text('Block'), findsNothing);
      expect(find.text('Copy'), findsOneWidget);
    });
  });

  testWidgets('a stranger\'s profile: block, then Unblock leads', (
    tester,
  ) async {
    await show(
      tester,
      PersonProfileScreen(
        userId: 9,
        username: 'esi',
        loader: (_) async => const PublicProfile(id: 9, username: 'esi'),
      ),
    );
    await tap(tester, key('person-more'));
    expect(find.text('Report esi'), findsOneWidget);
    await tap(tester, key('safety_block'));
    await tap(tester, find.text('Block'));
    expect(key('person-add-friend'), findsNothing);
    expect(find.text('Blocked'), findsOneWidget);
    await tap(tester, key('person-unblock'));
    await tap(tester, find.text('Unblock').last);
    expect(key('person-add-friend'), findsOneWidget);
    expect(container.read(isBlockedProvider(9)), isFalse);
  });

  testWidgets('a group\'s info page: the group, and each other member', (
    tester,
  ) async {
    final group = GroupSummary.fromJson({
      'id': 'g1',
      'name': 'Hikers',
      'members': [
        {
          'userId': me,
          'role': 'ADMIN',
          'user': {'username': 'me'},
        },
        {
          'userId': friend,
          'role': 'MEMBER',
          'user': {'username': 'ama'},
        },
      ],
    });
    container = makeContainer([
      launchEditionServerProvider.overrideWith((ref) => true),
      currentUserProvider.overrideWith(
        (ref) => Stream.value(SignedInMember().user),
      ),
      groupDetailProvider.overrideWith((ref, id) async => group),
      susuInitiationStatusProvider.overrideWith((ref, id) async => null),
    ]);
    await show(tester, const GroupProfileScreen(groupId: 'g1'));
    expect(key('member-more-$me'), findsNothing);
    await tap(tester, key('group-report'));
    var target = await sendReport(tester);
    expect((target.type, target.id), (ReportTargetType.group, 'g1'));
    await tap(tester, key('report_close'));

    await tap(tester, key('member-more-$friend'));
    expect(find.text('Block ama'), findsOneWidget);
    await tap(tester, key('safety_report'));
    target = await sendReport(tester);
    expect((target.type, target.id), (ReportTargetType.user, '$friend'));
    await tap(tester, key('report_close'));

    // The row opens the member's own page; mine opens nothing.
    expect(key('member-$me'), findsNothing);
    await tap(tester, key('member-$friend'));
    expect(find.byType(PersonProfileScreen), findsOneWidget);
  });

  testWidgets('a review: report it, never my own', (tester) async {
    final business = BusinessProfile(
      id: _business.id,
      bizId: _business.bizId,
      businessName: _business.businessName,
      category: _business.category,
      isVerified: true,
      isSuspended: false,
      kybStatus: 'VERIFIED',
      totalEscrows: 0,
      completedEscrows: 0,
      userId: 1,
      totalVolume: 0,
      averageRating: 2,
      username: 'makola',
      reviews: [_review('r1', friend, 'ama'), _review('r2', me, 'me')],
    );
    await show(
      tester,
      Scaffold(
        body: ListView(
          children: [
            BusinessReviewsSection(
              business: business,
              colors: container.read(themeProvider).colors,
            ),
          ],
        ),
      ),
    );
    expect(key('review-more-r2'), findsNothing);
    await tap(tester, key('review-more-r1'));
    expect(find.text('Block ama'), findsOneWidget);
    await tap(tester, key('safety_report'));
    final target = await sendReport(tester);
    expect((target.type, target.id), (ReportTargetType.review, 'r1'));
  });

  testWidgets('a store: only the store is reported', (tester) async {
    await show(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => reportStore(context, _business),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tap(tester, find.text('go'));
    expect(find.text('Report Makola Market'), findsOneWidget);
    final target = await sendReport(tester);
    expect((target.type, target.id), (ReportTargetType.business, 'biz-row-1'));
    expect(key('report_block'), findsNothing);
  });

  testWidgets('what a shop sells: the product itself', (tester) async {
    final product = BusinessProduct.fromJson({
      'id': 'p1',
      'name': 'Fake phone',
      'businessProfileId': 'biz-row-1',
    });
    await show(
      tester,
      Scaffold(
        body: ReportGoodLink(product: product, color: Colors.black),
      ),
    );
    await tap(tester, find.text('Report this product'));
    expect(find.text('Report Fake phone'), findsOneWidget);
    final target = await sendReport(tester);
    expect((target.type, target.id), (ReportTargetType.product, 'p1'));
    expect(key('report_block'), findsNothing);
  });

  group('a story', () {
    Future<void> open(
      WidgetTester tester, {
      int author = friend,
      String? business,
    }) async {
      container = makeContainer([
        storyGatewayProvider.overrideWithValue(
          FakeStoryGateway({StoryCapability.view}),
        ),
      ]);
      await show(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => StoryViewerScreen(
                    groups: [
                      StoryGroup(
                        authorId: author,
                        authorUsername: 'ama',
                        hasUnseen: true,
                        isBoosted: false,
                        stories: [
                          _story('s1', business: business),
                          _story('s2', business: business),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              child: const Text('watch'),
            ),
          ),
        ),
      );
      await tap(tester, find.text('watch'));
    }

    testWidgets('waits while it is reported', (tester) async {
      await open(tester);
      await tap(tester, key('story-more'));
      // Longer than a story lasts: it must not have moved on.
      await tester.pump(const Duration(seconds: 8));
      await tap(tester, key('safety_report'));
      final target = await sendReport(tester);
      expect((target.type, target.id), (ReportTargetType.story, 's1'));
      await tap(tester, key('report_close'));
      expect(find.text('1 of 2'), findsOneWidget);
      await close(tester);
    });

    testWidgets('closes once its author is blocked', (tester) async {
      await open(tester);
      await tap(tester, key('story-more'));
      await tap(tester, key('safety_block'));
      await tap(tester, find.text('Block'));
      expect(safety.asked, contains('block $friend'));
      expect(find.byType(StoryViewerScreen), findsNothing);
      await close(tester);
    });

    testWidgets('has no such menu on my own', (tester) async {
      await open(tester, author: me);
      expect(find.text('1 of 2'), findsOneWidget);
      expect(key('story-more'), findsNothing);
      await close(tester);
    });
  });

  test('Settings finds Blocked people by the words people use', () {
    for (final word in ['block', 'Unblock', 'blocked people']) {
      expect(SettingsDestination.blocked.matches(word), isTrue, reason: word);
    }
  });
}
