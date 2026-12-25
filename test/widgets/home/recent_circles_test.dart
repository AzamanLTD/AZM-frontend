// Recent: people & circles, coming up, filters, day labels (owner, 8 Dec
// 2026) — plus captures of the Recent top on both tones.

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/models/susu_model.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/providers/susu_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/transaction_history_provider.dart';
import 'package:azaman/services/bills/bills_gateway.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/widgets/home/recent_circles.dart';

class _FakeFriends extends FriendProvider {
  _FakeFriends(super.ref, List<String> names) {
    friends = [
      for (var i = 0; i < names.length; i++)
        {
          'friendshipId': 'f$i',
          'friend': {'id': 100 + i, 'username': names[i]},
          'latestMessage': {
            'content': 'hi',
            'createdAt': DateTime(2026, 12, 8, 12 - i).toIso8601String(),
          },
        },
      // Never messaged: not a "recent" person.
      {
        'friendshipId': 'quiet',
        'friend': {'id': 999, 'username': 'quiet'},
      },
    ];
    isLoading = false;
  }

  @override
  Future<void> refreshAll() async {}
  @override
  Future<void> fetchFriends() async {}
  @override
  Future<void> fetchUnreadCount() async {}
}

class _FakeGroups extends GroupListNotifier {
  _FakeGroups(this._groups);
  final List<GroupSummary> _groups;
  @override
  Future<List<GroupSummary>> build() async => _groups;
  @override
  Future<void> refresh() async {}
}

class _FakeSusus extends SusuListNotifier {
  _FakeSusus(this._s);
  final List<SusuSummary> _s;
  @override
  Future<List<SusuSummary>> build() async => _s;
}

SusuSummary _susu(String id, String name, {SusuCycleSummary? next}) =>
    SusuSummary(
      id: id,
      name: name,
      status: SusuStatus.active,
      contributionUsdc: 5,
      frequency: SusuFrequency.weekly,
      totalCycles: 10,
      myCycleSlot: 4,
      myStatus: SusuMemberStatus.active,
      myRole: 'MEMBER',
      nextCycle: next,
    );

final _groups = [
  GroupSummary(
    id: 'g1',
    name: 'Market Mamas',
    status: 'ACTIVE',
    susuGroupId: 's1',
    susuStatus: 'ACTIVE',
    members: const [],
    updatedAt: DateTime(2026, 12, 2),
  ),
  GroupSummary(
    id: 'g2',
    name: 'Trotro crew',
    status: 'ACTIVE',
    members: const [],
    updatedAt: DateTime(2026, 12, 1),
  ),
];

List<Override> _overrides({List<String>? people, List<SusuSummary>? susus}) => [
  launchEditionServerProvider.overrideWith((ref) => false),
  friendProvider.overrideWith(
    (ref) => _FakeFriends(ref, people ?? ['Ama', 'Kojo', 'Esi', 'Yaw']),
  ),
  groupListProvider.overrideWith(() => _FakeGroups(_groups)),
  susuListProvider.overrideWith(
    () => _FakeSusus(
      susus ??
          [
            _susu(
              's1',
              'Market Mamas',
              next: SusuCycleSummary(
                id: 'c3',
                cycleNumber: 3,
                scheduledRunAt: DateTime.now().add(const Duration(days: 1)),
                payoutUserId: 7,
                isMe: false,
              ),
            ),
            _susu('s2', 'Office pot'),
          ],
    ),
  ),
  billsHubProvider.overrideWith((ref) async => BillsHubSnapshot.empty),
];

Future<void> _loadFace(String family, String path) async {
  final bytes = await File(path).readAsBytes();
  final loader = FontLoader(family)
    ..addFont(
      Future<ByteData>.value(ByteData.view(Uint8List.fromList(bytes).buffer)),
    );
  await loader.load();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('circles: susus first with their progress, then people by '
      'last message, then groups that are not susus', () async {
    final c = ProviderContainer(overrides: _overrides());
    addTearDown(c.dispose);
    await c.read(susuListProvider.future);
    await c.read(groupListProvider.future);
    final circles = c.read(recentCirclesProvider);

    expect(circles.map((x) => x.kind.name).toList(), [
      'susu',
      'susu',
      'person',
      'person',
      'person',
      'person',
      'group',
    ]);
    expect(circles[0].progress, closeTo(0.2, 1e-9));
    expect(circles[0].due, isTrue);
    // No next cycle: progress unknown, never an empty ring.
    expect(circles[1].progress, isNull);
    expect(circles[1].due, isFalse);
    expect(
      circles.where((x) => x.kind == RecentCircleKind.person).first.title,
      'Ama',
    );
    expect(circles.any((x) => x.title == 'quiet'), isFalse);
    expect(circles.last.title, 'Trotro crew');
  });

  test('filters decide from the record itself', () {
    TransactionRecord t(String type, double amt, [String? dir]) =>
        TransactionRecord(
          id: type,
          rawType: type,
          amountUsdc: amt,
          createdAt: DateTime(2026, 12, 8),
          metadata: dir == null ? null : {'direction': dir},
        );
    expect(RecentFilter.sent.matches(t('INTERNAL_TRANSFER', -5)), isTrue);
    expect(RecentFilter.received.matches(t('INTERNAL_TRANSFER', 5)), isTrue);
    expect(RecentFilter.susu.matches(t('SUSU_CONTRIBUTION', -5)), isTrue);
    expect(RecentFilter.bills.matches(t('BILL_PAYMENT', -5)), isTrue);
    expect(RecentFilter.stores.matches(t('ESCROW_RELEASE', -5)), isTrue);
    expect(RecentFilter.susu.matches(t('DEPOSIT_FIAT', 5)), isFalse);
    expect(RecentFilter.all.matches(t('ANYTHING', 0)), isTrue);
  });

  test('day labels: Today, Yesterday, then weekday and date', () {
    final now = DateTime(2026, 12, 8, 15);
    expect(recentDayLabel(DateTime(2026, 12, 8, 1), now), 'Today');
    expect(recentDayLabel(DateTime(2026, 12, 7, 23), now), 'Yesterday');
    expect(recentDayLabel(DateTime(2026, 12, 6), now), 'Sun 6 Dec');
    expect(recentDayLabel(DateTime(2025, 12, 6), now), 'Sat 6 Dec 2025');
  });

  Widget host(Widget child, {bool dark = false}) => ProviderScope(
    overrides: _overrides(),
    child: MaterialApp(
      home: Scaffold(
        body: Consumer(
          builder: (context, ref, _) {
            final colors = homeLowerColors(ref.watch(themeProvider));
            return HomePanelScope(colors: colors, child: child);
          },
        ),
      ),
    ),
  );

  testWidgets('a person opens Send, Request and Chat; the drift ends', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        Consumer(
          builder: (context, ref, _) =>
              RecentCirclesStrip(colors: homeColors(context, ref)),
        ),
      ),
    );
    // Bounded drift: settles (no endless loop).
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('recent-circles')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('recent-circle-person-f0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('recent-person-send')), findsOneWidget);
    expect(find.byKey(const ValueKey('recent-person-request')), findsOneWidget);
    expect(find.byKey(const ValueKey('recent-person-chat')), findsOneWidget);
  });

  testWidgets('the drift moves the bubbles without building them again', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        Consumer(
          builder: (context, ref, _) =>
              RecentCirclesStrip(colors: homeColors(context, ref)),
        ),
      ),
    );
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final bubble = find.byType(RecentCircleBubble).first;
    final from = tester.getTopLeft(bubble);
    var built = 0;
    debugOnRebuildDirtyWidget = (element, _) {
      if (element.widget is RecentCircleBubble) built++;
    };
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    debugOnRebuildDirtyWidget = null;
    expect(tester.getTopLeft(bubble), isNot(from));
    expect(built, 0);
    await tester.pumpAndSettle();
  });

  testWidgets('coming up shows the due susu, with its date', (tester) async {
    await tester.pumpWidget(
      host(
        Consumer(
          builder: (context, ref, _) =>
              ComingUpStrip(colors: homeColors(context, ref)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Market Mamas'), findsOneWidget);
    expect(find.textContaining('SUSU ·'), findsOneWidget);
    // No next cycle: nothing invented for "Office pot".
    expect(find.text('Office pot'), findsNothing);
  });

  for (final dark in [false, true]) {
    final tag = dark ? 'dark' : 'light';
    testWidgets('capture recent_top_$tag', (tester) async {
      SharedPreferences.setMockInitialValues({'azaman_theme': dark ? 1 : 0});
      await tester.runAsync(() async {
        await _loadFace('Inter', 'assets/fonts/Inter-Variable.ttf');
        await _loadFace(
          'packages/hugeicons_pro/HugeIconsSolid',
          'test/goldens/fonts/hugeicons-solid.ttf',
        );
        await _loadFace(
          'packages/hugeicons_pro/HugeIconsStroke',
          'test/goldens/fonts/hugeicons-stroke.ttf',
        );
      });
      await tester.binding.setSurfaceSize(const Size(390, 520));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const key = ValueKey('recent-capture');
      await tester.pumpWidget(
        ProviderScope(
          overrides: _overrides(),
          child: Consumer(
            builder: (context, ref, _) {
              final theme = ref.watch(themeProvider);
              final colors = homeLowerColors(theme);
              final fill = homeLowerFill(colors.isDark, theme.cardVariant);
              return MaterialApp(
                theme: ThemeData(fontFamily: 'Inter'),
                home: RepaintBoundary(
                  key: key,
                  child: ColoredBox(
                    color: fill,
                    child: Stack(
                      children: [
                        HomePanelScope(
                          colors: colors,
                          child: Material(
                            type: MaterialType.transparency,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const SizedBox(height: 24),
                                RecentCirclesStrip(colors: colors),
                                const SizedBox(height: 16),
                                ComingUpStrip(colors: colors),
                                const SizedBox(height: 16),
                                RecentFilterChips(
                                  selected: RecentFilter.all,
                                  onChanged: (_) {},
                                  colors: colors,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final b = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
        final img = await b.toImage(pixelRatio: 2);
        final png = (await img.toByteData(format: ImageByteFormat.png))!;
        final dir = Directory('.screenshots/recent_page')
          ..createSync(recursive: true);
        await File(
          '${dir.path}/recent_top_$tag.png',
        ).writeAsBytes(png.buffer.asUint8List());
      });
    });
  }
}
