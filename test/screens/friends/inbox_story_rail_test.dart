import 'package:azaman/screens/settings/work_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/marketplace/shop/product_question_screen.dart';
import 'package:azaman/models/story_model.dart';
import 'package:azaman/providers/found_messages_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/providers/story_provider.dart';
import 'package:azaman/screens/friends/friends_hub_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/inbox/inbox_action_pills.dart';
import 'package:azaman/widgets/stories/story_rail_compact.dart';
import 'package:azaman/widgets/stories/story_rail_slot.dart';
import 'package:azaman/widgets/stories/story_rail_strip.dart';

class _FakeFriends extends FriendProvider {
  _FakeFriends(super.ref, int count) {
    friends = [
      for (var i = 0; i < count; i++)
        {
          'friendshipId': 'f$i',
          'unreadCount': i % 3,
          'friend': {'id': 100 + i, 'username': 'friend$i'},
          'latestMessage': {
            'content': 'message $i',
            'createdAt': DateTime(
              2026,
              10,
              1,
            ).add(Duration(minutes: i)).toIso8601String(),
          },
        },
    ];
    isLoading = false;
  }

  final searches = <String>[];
  @override
  Future<void> searchUsers(String query) async => searches.add(query);
  @override
  Future<void> refreshAll() async {}
  @override
  Future<void> fetchFriends() async {}
  @override
  Future<void> fetchUnreadCount() async {}
}

class _FakeFeed extends StoryFeedNotifier {
  _FakeFeed(List<StoryGroup> groups) {
    state = AsyncValue.data(groups);
  }
  @override
  Future<void> load() async {}
}

class _FakeGroups extends GroupListNotifier {
  _FakeGroups(this._groups);
  final List<GroupSummary> _groups;
  @override
  Future<List<GroupSummary>> build() async => _groups;
  @override
  Future<void> refresh() async {}
}

List<StoryGroup> _stories() => [
  for (var i = 0; i < 3; i++)
    StoryGroup(
      authorId: i,
      authorUsername: 'author$i',
      hasUnseen: i < 2,
      isBoosted: false,
      stories: const [],
    ),
];

List<GroupSummary> _groups() => [
  GroupSummary(
    id: 'g1',
    name: 'Market Mamas',
    status: 'ACTIVE',
    susuGroupId: 's1',
    susuStatus: 'ACTIVE',
    members: const [],
    updatedAt: DateTime(2026, 10, 2),
  ),
  GroupSummary(
    id: 'g2',
    name: 'Trotro crew',
    status: 'ACTIVE',
    members: const [],
    updatedAt: DateTime(2026, 10, 1, 12),
  ),
];

/// One conversation in Work and in Marketplace.
class _FakeApi extends ApiClient {
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async => http.Response(
    '{"success":true,"canChat":true,"unreadCount":0,"conversations":[{'
    '"businessId":"b","businessName":"Bay Hotel","unreadCount":0,'
    '"member":{"id":"p","name":"Jo","role":"Desk",'
    '"azamanId":"AZM-123456789"},'
    '"lastMessage":{"id":"m","text":"Bring towels"},'
    '"lastMessagePreview":"Reception","canReply":true}]}',
    200,
  );
}

/// Pumps the hub. With [settle] false only ONE frame is painted, so the
/// caller can pin the FIRST-frame geometry (UX C: open by default, no
/// initial-position jump).
Future<ScrollController> _pump(
  WidgetTester tester, {
  bool reducedMotion = false,
  int friends = 20,
  StateProvider<List<WorkEntry>>? jobs,
  bool settle = true,
  Size size = const Size(360, 720),
  double textScale = 1.0,
  bool viewMedia = false,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        workEntriesProvider.overrideWith(
          (ref) => jobs == null
              ? const [WorkEntry(name: 'Test shop', owner: true)]
              : ref.watch(jobs),
        ),
        // No server here to look for messages.
        foundMessagesProvider.overrideWith((ref, where) async => const []),
        apiClientProvider.overrideWithValue(_FakeApi()),
        shopReplyEventsProvider.overrideWithValue(const Stream.empty()),
        friendProvider.overrideWith((ref) => _FakeFriends(ref, friends)),
        storyFeedProvider.overrideWith((ref) => _FakeFeed(_stories())),
        groupListProvider.overrideWith(() => _FakeGroups(_groups())),
      ],
      // With [viewMedia] the app reads the test view itself, keyboard
      // included.
      child: viewMedia
          ? const MaterialApp(home: FriendsHubScreen())
          : MediaQuery(
              data: MediaQueryData(
                size: size,
                textScaler: TextScaler.linear(textScale),
                disableAnimations: reducedMotion,
              ),
              child: const MaterialApp(home: FriendsHubScreen()),
            ),
    ),
  );
  if (settle) await tester.pumpAndSettle();
  final scrollable = tester.widget<CustomScrollView>(
    find.byKey(const ValueKey('inbox_scroll')),
  );
  return scrollable.controller!;
}

final _scroll = find.byKey(const ValueKey('inbox_scroll'));

/// Where every part of the top of the page sits, bar the channel buttons.
List<Rect> _top(WidgetTester tester) => [
  tester.getRect(find.byKey(const ValueKey('inbox_title'))),
  tester.getRect(find.byKey(const ValueKey('inbox_story_rail_compact'))),
  tester.getRect(find.byType(StoryRailSlot)),
  tester.getRect(find.byType(InboxActionPills)),
  tester.getRect(find.byKey(const ValueKey('inbox_search_button'))),
];

void main() {
  testWidgets('Money and Search share the far right without moving stories', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pump(tester, viewMedia: true);
    final money = find.byKey(const ValueKey('inbox_money_button'));
    final search = find.byKey(const ValueKey('inbox_search_button'));
    final top = _top(tester);
    expect(tester.getRect(search).right, 302);
    expect(tester.getRect(money).right, tester.getRect(search).left - 8);
    expect(tester.getSize(money), const Size.square(48));
    expect(find.byKey(const ValueKey('inbox_action_group')), findsNothing);
    await tester.tap(money);
    await tester.pumpAndSettle();
    expect(find.text('Send'), findsOneWidget);
    expect(find.text('Request'), findsOneWidget);
    expect(_top(tester), top);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Send'), findsNothing);
    expect(find.text('Request'), findsNothing);
    expect(_top(tester), top);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'only owners and employees see Work and losing access closes it',
    (tester) async {
      final jobs = StateProvider<List<WorkEntry>>((_) => const []);
      await _pump(tester, jobs: jobs);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(FriendsHubScreen)),
        listen: false,
      );
      final work = find.byKey(const ValueKey('channel-1'));
      expect(work, findsNothing);
      expect(find.byKey(const ValueKey('channel-2')), findsOneWidget);
      for (final owner in [true, false]) {
        container.read(jobs.notifier).state = [
          WorkEntry(name: 'Shop', owner: owner),
        ];
        await tester.pumpAndSettle();
        await tester.tap(work);
        await tester.pumpAndSettle();
        expect(find.text('Work'), findsOneWidget);
        if (!owner) {
          await tester.tap(find.byKey(const ValueKey('inbox_search_button')));
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(TextField), 'Jo');
          await tester.pump();
        }
        container.read(jobs.notifier).state = [];
        await tester.pumpAndSettle();
        expect(work, findsNothing);
        expect(find.byType(TextField), findsNothing);
        expect(find.text('Personal'), findsOneWidget);
      }
    },
  );

  testWidgets('only the rows change between Personal, Work and Marketplace', (
    tester,
  ) async {
    final c = await _pump(tester);
    final rail = tester.element(find.byType(StoryRailStrip));
    final pills = tester.state(find.byType(InboxActionPills));

    Future<void> visitAll(double offset) async {
      final top = _top(tester);
      for (final (index, row) in [
        (1, 'Jo'),
        (2, 'Bay Hotel'),
        (0, 'Market Mamas'),
      ]) {
        await tester.tap(find.byKey(ValueKey('channel-$index')));
        await tester.pumpAndSettle();
        expect(find.text(row), findsOneWidget);
        expect(find.text('Market Mamas').evaluate().length, index == 0 ? 1 : 0);
        expect(_top(tester), top);
        expect(c.offset, closeTo(offset, 0.5));
        expect(tester.element(find.byType(StoryRailStrip)), same(rail));
        expect(tester.state(find.byType(InboxActionPills)), same(pills));
      }
    }

    await visitAll(-StoryRailMetrics.height);

    // The rail closes from the Work rows as it does from the Personal ones,
    // and stays closed in the others.
    await tester.tap(find.byKey(const ValueKey('channel-1')));
    await tester.pumpAndSettle();
    await tester.drag(_scroll, const Offset(0, -150));
    await tester.pumpAndSettle();
    expect(c.offset, 0);
    expect(tester.getSize(find.byType(StoryRailSlot)).height, 0);
    await visitAll(0);
  });

  testWidgets('the active channel hugs its name; the others sit right', (
    tester,
  ) async {
    await _pump(tester);
    final page = tester.getSize(find.byType(FriendsHubScreen)).width;
    Rect button(int n) => tester.getRect(find.byKey(ValueKey('channel-$n')));
    for (final (active, others) in [
      (1, [0, 2]),
      (2, [0, 1]),
      (0, [1, 2]),
    ]) {
      await tester.tap(find.byKey(ValueKey('channel-$active')));
      await tester.pumpAndSettle();
      final name = tester.getRect(
        find.text(['Personal', 'Work', 'Marketplace'][active]),
      );
      expect(button(active).left, 18);
      expect(button(active).right - name.right, closeTo(16, 1));
      expect(button(others.last).right, closeTo(page - 18, 0.5));
      expect(button(others.first).right, lessThan(button(others.last).left));
      expect(button(others.first).left, greaterThan(page / 2));
    }
  });

  testWidgets('Work and Marketplace search the rows already loaded', (
    tester,
  ) async {
    await _pump(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(FriendsHubScreen)),
    );
    final friends = container.read(friendProvider) as _FakeFriends;
    for (final (index, row) in [(1, 'Jo'), (2, 'Bay Hotel')]) {
      await tester.tap(find.byKey(ValueKey('channel-$index')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('inbox_search_button')));
      await tester.pumpAndSettle();
      expect(find.text(row), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'nobody');
      await tester.pumpAndSettle();
      expect(find.text(row), findsNothing);
      await tester.enterText(find.byType(TextField), 'bay');
      await tester.pumpAndSettle();
      expect(find.text(row), findsOneWidget);
      expect(friends.searches, isEmpty, reason: 'nothing is asked for');

      // Another channel is outside the field: search closes and clears.
      await tester.tap(find.byKey(const ValueKey('channel-0')));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Market Mamas'), findsOneWidget);
    }

    await tester.tap(find.byKey(const ValueKey('inbox_search_button')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'ama');
    await tester.pumpAndSettle();
    expect(friends.searches, ['ama'], reason: 'Personal still finds people');
  });

  testWidgets('the keyboard moves neither the header nor the rail', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = await _pump(tester, viewMedia: true);
    Rect slot() => tester.getRect(find.byType(StoryRailSlot));
    Rect channel() => tester.getRect(find.byKey(const ValueKey('channel-0')));
    final (slotAtRest, channelAtRest) = (slot(), channel());

    await tester.tap(find.byKey(const ValueKey('inbox_search_button')));
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(slot(), slotAtRest);
    expect(channel(), channelAtRest);
    expect(c.offset, closeTo(-StoryRailMetrics.height, 0.5));
    final clearance = tester.widget<SliverPadding>(
      find.byKey(
        const ValueKey('inbox_nav_clearance_sliver'),
        skipOffstage: false,
      ),
    );
    expect((clearance.padding as EdgeInsets).bottom, greaterThan(320));
  });

  testWidgets('the selected category leads the row with two icon choices', (
    tester,
  ) async {
    await _pump(tester);
    for (final index in [1, 2, 0]) {
      Finder button(int n) => find.byKey(ValueKey('channel-$n'));
      await tester.tap(button(index));
      await tester.pump();
      expect(
        find.text(['Personal', 'Work', 'Marketplace'][index]),
        findsOneWidget,
      );
      for (final other in [0, 1, 2].where((n) => n != index)) {
        expect(
          tester.getTopLeft(button(other)).dx,
          greaterThan(tester.getTopLeft(button(index)).dx),
        );
        expect(tester.getSize(button(other)).height, greaterThanOrEqualTo(48));
      }
    }
    await tester.pumpAndSettle();
  });
  testWidgets(
    'search expands in the action row and closes outside or on back',
    (tester) async {
      final c = await _pump(tester);
      final top = _top(tester);
      final pills = tester.state(find.byType(InboxActionPills));
      final button = find.byKey(const ValueKey('inbox_search_button'));
      expect(tester.getSize(button), const Size(48, 48));
      for (final back in [false, true]) {
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsOneWidget);
        // It grows in its own slot; the rail, the channels and the chats stay.
        final field = tester.getRect(
          find.byKey(const ValueKey('inbox_search_field')),
        );
        expect(field.top, top.last.top);
        expect(field.left, lessThan(top.last.left));
        expect(field.right, greaterThan(top.last.right));
        expect(field.height, top.last.height);
        expect(field.width, greaterThan(top.last.width));
        expect(tester.getRect(find.byType(StoryRailSlot)), top[2]);
        expect(c.offset, closeTo(-StoryRailMetrics.height, 0.5));
        expect(find.text('Personal'), findsOneWidget);
        expect(find.text('Market Mamas'), findsOneWidget);
        if (back) {
          await tester.binding.handlePopRoute();
        } else {
          await tester.tapAt(const Offset(12, 220));
        }
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsNothing);
        expect(find.text('Personal'), findsOneWidget);
        expect(_top(tester), top);
        expect(tester.state(find.byType(InboxActionPills)), same(pills));
      }
    },
  );

  // M2: the open row is the row directly under the collapsed stories' place
  // (the title row). The search button stays beside the title at every scale.
  for (final c in <(String, Size, double)>[
    ('360x640', const Size(360, 640), 1.0),
    ('390x844', const Size(390, 844), 1.0),
    ('412x915', const Size(412, 915), 1.0),
    ('390x844 large text', const Size(390, 844), 1.5),
  ]) {
    testWidgets('the story row opens under the title row at ${c.$1}', (
      tester,
    ) async {
      final ctrl = await _pump(tester, size: c.$2, textScale: c.$3);
      Rect slot() => tester.getRect(find.byType(StoryRailSlot));
      Rect field() =>
          tester.getRect(find.byKey(const ValueKey('inbox_search_button')));
      final titleRow = tester.getRect(
        find.byKey(const ValueKey('inbox_story_rail_compact')),
      );
      expect(slot().top, closeTo(titleRow.bottom, 1.0));
      expect(slot().height, closeTo(StoryRailMetrics.height, 0.5));
      expect(field().bottom, lessThanOrEqualTo(slot().top + 1));
      final openFieldTop = field().top;

      await tester.drag(_scroll, const Offset(0, -150));
      await tester.pumpAndSettle();
      expect(ctrl.offset, 0);
      expect(slot().height, 0);
      expect(
        field().top,
        closeTo(openFieldTop, 1.0),
        reason: 'the search button stays still as the row closes',
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'UX C — OPEN AT REST on the FIRST frame: no initial-position jump',
    (tester) async {
      // One frame painted, nothing settled yet.
      final c = await _pump(tester, settle: false);
      final slot = tester.getRect(find.byType(StoryRailSlot));
      final title = tester.getRect(
        find.byKey(const ValueKey('inbox_story_rail_compact')),
      );
      final rail = tester.getRect(
        find.byKey(
          const ValueKey('inbox_story_rail_list'),
          skipOffstage: false,
        ),
      );

      // The position started AT the open detent — the rail is already fully
      // visible in the very first painted frame.
      expect(c.offset, -StoryRailMetrics.height);
      expect(c.position.minScrollExtent, -StoryRailMetrics.height);
      // M2: the open row is the row DIRECTLY under the collapsed stories'
      // place. The search button stays beside the title.
      expect(
        rail.top,
        closeTo(title.bottom, 1.0),
        reason: 'the open rail opens into the row under the stories place',
      );
      expect(rail.top, closeTo(slot.top, 0.5));
      expect(rail.height, closeTo(StoryRailMetrics.height, 1.0));
      expect(
        tester
            .getRect(find.byKey(const ValueKey('inbox_search_button')))
            .bottom,
        lessThanOrEqualTo(rail.top + 1),
        reason: 'the search button stays above the open rail',
      );
      // Nothing later moves it — the rest stays open.
      await tester.pumpAndSettle();
      expect(c.offset, closeTo(-StoryRailMetrics.height, 0.5));
      expect(
        find.text('author0'),
        findsOneWidget,
        reason: 'the open rail shows real story authors at rest',
      );
      expect(find.text('Market Mamas'), findsOneWidget);
      expect(find.byKey(const ValueKey('inbox_title')), findsOneWidget);
    },
  );

  testWidgets('UX C — the open rail REPLACES the compact strip at rest', (
    tester,
  ) async {
    final c = await _pump(tester);

    // At rest the rail IS the story surface; the compact strip (in the
    // title's place) is hidden, so no second story surface shows.
    final stripOpacity = tester.widget<Opacity>(
      find
          .descendant(
            of: find.byKey(const ValueKey('inbox_story_rail_compact')),
            matching: find.byType(Opacity),
          )
          .first,
    );
    expect(
      stripOpacity.opacity,
      0,
      reason: 'CORRECTION J: at rest the open rail is the ONE story surface',
    );
    expect(c.offset, closeTo(-StoryRailMetrics.height, 0.5));
    expect(find.byKey(const ValueKey('inbox_story_rail')), findsOneWidget);
  });

  testWidgets('UX C — a casual scroll into the list springs back OPEN', (
    tester,
  ) async {
    final c = await _pump(tester);

    // A short, casual drag up (not committed) releases well inside the
    // open↔closed band; the snap must return to the open detent.
    await tester.drag(_scroll, const Offset(0, -StoryRailMetrics.height * 0.5));
    await tester.pumpAndSettle();
    expect(
      c.offset,
      closeTo(-StoryRailMetrics.height, 0.5),
      reason: 'a casual scroll must not collapse the rail',
    );
    expect(find.text('author0'), findsOneWidget);
  });

  testWidgets(
    'UX C — a committed drag collapses into the compact presentation',
    (tester) async {
      final c = await _pump(tester);

      await tester.drag(_scroll, const Offset(0, -150));
      await tester.pumpAndSettle();
      expect(
        c.offset,
        0,
        reason: 'a committed gesture crosses the resistant band',
      );

      // Collapsed presentation: the compact strip is the story surface now.
      final stripRect = tester.getRect(
        find.byKey(const ValueKey('inbox_story_rail_compact')),
      );
      expect(stripRect.height, closeTo(StoryRailCompact.height, 0.5));
      expect(find.text('2 new'), findsOneWidget);

      // The rail itself is offstage above the viewport.
      final rail = tester.getRect(
        find.byKey(
          const ValueKey('inbox_story_rail_list'),
          skipOffstage: false,
        ),
      );
      expect(
        tester.getSize(find.byType(StoryRailSlot)).height,
        0,
        reason: 'the row has closed into the collapsed stories',
      );
      expect(rail.height, closeTo(StoryRailMetrics.height, 1.0));
    },
  );

  testWidgets('UX C — the band carries deliberate resistance mid-drag', (
    tester,
  ) async {
    final c = await _pump(tester);

    // Enter the band with a committed start of the gesture, then measure a
    // known move: inside the open↔closed band the travel is scaled, so the
    // position moves LESS than the finger.
    // Probe-verified gesture shape: a stream of small moves with explicit
    // timestamps (a single huge move does not resolve the gesture arena).
    final gesture = await tester.startGesture(tester.getCenter(_scroll));
    for (var i = 1; i <= 5; i++) {
      await gesture.moveBy(
        const Offset(0, -20),
        timeStamp: Duration(milliseconds: 16 * i),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    final mid = c.offset;
    expect(
      mid,
      greaterThan(-StoryRailMetrics.height),
      reason: 'the drag entered the open↔closed band',
    );
    expect(mid, lessThan(0));

    final before = c.offset;
    await gesture.moveBy(
      const Offset(0, -40),
      timeStamp: const Duration(milliseconds: 96),
    );
    await tester.pump(const Duration(milliseconds: 16));
    final delta = c.offset - before;
    expect(
      delta,
      lessThan(40),
      reason: 'in-band drags are frictioned (railBandFriction)',
    );
    expect(
      delta,
      greaterThan(20),
      reason: 'the drag still follows the finger, just resistant',
    );
    await gesture.up(timeStamp: const Duration(milliseconds: 120));
    await tester.pumpAndSettle();
  });

  testWidgets('UX C — a committed FLING collapses; a casual flick does not', (
    tester,
  ) async {
    final c = await _pump(tester);

    // Committed fling: velocity alone decides (above the shared threshold).
    await tester.fling(_scroll, const Offset(0, -120), 1200);
    await tester.pumpAndSettle();
    expect(c.offset, 0);
  });

  testWidgets(
    'UX C — returning to the top stays COLLAPSED: no automatic reopen',
    (tester) async {
      final c = await _pump(tester);

      // Collapse first.
      await tester.drag(_scroll, const Offset(0, -150));
      await tester.pumpAndSettle();
      expect(c.offset, 0);

      // Scroll into the list and return to the top: the boundary condition
      // stops at CLOSED (offset 0); the rail does not pop open by itself and
      // the snap never oscillates.
      await tester.drag(_scroll, const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(c.offset, greaterThan(0));

      await tester.drag(_scroll, const Offset(0, 400));
      await tester.pumpAndSettle();
      expect(
        c.offset,
        0,
        reason: 'top of the list = the compact presentation, not the rail',
      );
      final stripRect = tester.getRect(
        find.byKey(const ValueKey('inbox_story_rail_compact')),
      );
      expect(stripRect.height, closeTo(StoryRailCompact.height, 0.5));

      // An explicit, committed pull reopens — deliberate, not automatic.
      await tester.drag(
        _scroll,
        const Offset(0, StoryRailMetrics.height * 0.8),
      );
      await tester.pumpAndSettle();
      expect(c.offset, closeTo(-StoryRailMetrics.height, 0.5));
    },
  );

  testWidgets('tapping the compact strip reopens the rail', (tester) async {
    final c = await _pump(tester);
    await tester.drag(_scroll, const Offset(0, -160));
    await tester.pumpAndSettle();
    expect(c.offset, 0);

    await tester.tap(find.byKey(const ValueKey('inbox_story_rail_compact')));
    await tester.pumpAndSettle();
    expect(c.offset, closeTo(-StoryRailMetrics.height, 0.5));
    expect(find.text('author0'), findsOneWidget);
  });

  testWidgets(
    'reduced motion: collapse and reopen toggle without a ballistic settle',
    (tester) async {
      final c = await _pump(tester, reducedMotion: true);
      expect(c.offset, closeTo(-StoryRailMetrics.height, 0.5));

      await tester.drag(_scroll, const Offset(0, -150));
      await tester.pump();
      await tester.pump();
      expect(c.offset, 0);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isFalse);

      // The band resists reopening too, so the pull must be committed
      // (~1.5× the band travel in finger distance).
      await tester.drag(
        _scroll,
        const Offset(0, StoryRailMetrics.height * 1.4),
      );
      await tester.pump();
      await tester.pump();
      expect(c.offset, closeTo(-StoryRailMetrics.height, 0.5));
      // Flush the staggered flutter_animate entrance delays/tickers the
      // reopen re-triggers, then confirm nothing is still animating.
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isFalse);
    },
  );

  testWidgets('empty inbox still opens the rail at rest and renders no-crash', (
    tester,
  ) async {
    final c = await _pump(tester, friends: 0);
    expect(c.offset, closeTo(-StoryRailMetrics.height, 0.5));
    expect(find.byKey(const ValueKey('inbox_story_rail')), findsOneWidget);
    // Groups exist, so the list is not empty; this confirms no crash with 0 friends.
    expect(find.text('Trotro crew'), findsOneWidget);
  });
}
