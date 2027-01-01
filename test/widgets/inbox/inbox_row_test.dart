import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/chat_unread_badge.dart';
import 'package:azaman/widgets/inbox/inbox_entry.dart';
import 'package:azaman/widgets/inbox/inbox_row.dart';
import 'package:azaman/widgets/inbox/inbox_tone.dart';

Future<void> _pump(
  WidgetTester tester,
  InboxEntry entry, {
  VoidCallback? onTap,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: InboxRow(
            entry: entry,
            onTap: onTap ?? () {},
            now: DateTime(2026, 10, 10, 12),
          ),
        ),
      ),
    ),
  );
  // Badge/avatar entrance animations (flutter_animate) must finish before teardown.
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('unread friend row: badge, mention marker, money glyph, time', (
    tester,
  ) async {
    var taps = 0;
    await _pump(
      tester,
      InboxEntry(
        kind: InboxKind.friend,
        id: 'f1',
        title: 'kofi',
        preview: 'sent you 20 @ama',
        lastAt: DateTime(2026, 10, 10, 9),
        unread: 2,
        mentioned: true,
        signal: InboxSignal.moneyIn,
        friendId: 7,
      ),
      onTap: () => taps++,
    );
    expect(find.text('kofi'), findsOneWidget);
    expect(find.byType(ChatUnreadBadge), findsOneWidget);
    expect(find.byKey(const ValueKey('inbox_row_mention')), findsOneWidget);
    expect(find.byKey(const ValueKey('inbox_signal_moneyIn')), findsOneWidget);
    expect(find.text('3h'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('inbox_row_friend_f1')));
    expect(taps, 1);
  });

  testWidgets('read row has no badge and shows the placeholder preview', (
    tester,
  ) async {
    await _pump(
      tester,
      const InboxEntry(kind: InboxKind.friend, id: 'f2', title: 'ama'),
    );
    expect(find.byType(ChatUnreadBadge), findsNothing);
    expect(find.text('Start chatting...'), findsOneWidget);
    expect(find.byKey(const ValueKey('inbox_row_mention')), findsNothing);
  });

  testWidgets('group row with active Susu shows the glyph, never a ring', (
    tester,
  ) async {
    final g = GroupSummary(
      id: 'g1',
      name: 'Market Mamas',
      status: 'ACTIVE',
      susuGroupId: 's1',
      susuStatus: 'ACTIVE',
      members: const [],
      updatedAt: DateTime(2026, 10, 1),
    );
    await _pump(tester, InboxEntry.fromGroup(g));
    expect(find.text('Market Mamas'), findsOneWidget);
    // No ring or border on a group avatar: the Susu reads from the glyph.
    expect(find.byKey(const ValueKey('group_susu_ring_active')), findsNothing);
    final gap = tester.widget<Container>(
      find.byKey(const ValueKey('group_avatar_gap')),
    );
    expect((gap.decoration! as BoxDecoration).border, isNull);
    expect(
      find.byKey(const ValueKey('inbox_signal_susuActive')),
      findsOneWidget,
    );
    // Membership belongs in the group profile, never beside the unread count.
    expect(find.byKey(const ValueKey('inbox_row_member_count')), findsNothing);
    expect(find.text('0'), findsNothing);
  });

  testWidgets('quiet group avatar keeps two overlapping circular portraits', (
    tester,
  ) async {
    GroupMember m(int id, String name) => GroupMember(
      id: 'm$id',
      userId: id,
      username: name,
      role: 'MEMBER',
      joinedAt: DateTime(2026),
    );
    final g = GroupSummary(
      id: 'g2',
      name: 'Trotro crew',
      status: 'ACTIVE',
      members: [m(1, 'kofi'), m(2, 'yaw'), m(3, 'esi')],
      updatedAt: DateTime(2026, 10, 1),
    );
    await _pump(tester, InboxEntry.fromGroup(g));

    final back = find.byKey(const ValueKey('group_avatar_back'));
    final front = find.byKey(const ValueKey('group_avatar_front'));
    expect(back, findsOneWidget);
    expect(front, findsOneWidget);

    // Both tiles are circular. The front
    // face is the first member; the back tile is the second member, whose
    // initial sits in the corner the front tile leaves uncovered.
    final frontAvatar = tester.widget<ChatAvatar>(
      find.descendant(of: front, matching: find.byType(ChatAvatar)),
    );
    expect(frontAvatar.circular, isTrue);
    expect(frontAvatar.cornerRadius, isNull);
    expect(tester.getSize(front), Size.square(frontAvatar.size));
    final backTile = tester.widget<Container>(
      find.descendant(of: back, matching: find.byType(Container)).first,
    );
    final backBox = backTile.decoration! as BoxDecoration;
    expect(backBox.shape, BoxShape.circle);
    expect(backBox.borderRadius, isNull);
    expect(tester.getSize(back), Size.square(frontAvatar.size));
    expect(
      find.descendant(
        of: front,
        matching: find.byWidgetPredicate(
          (w) =>
              w is ClipPath &&
              w.clipper is ShapeBorderClipper &&
              (w.clipper! as ShapeBorderClipper).shape is CircleBorder,
        ),
      ),
      findsOneWidget,
    );

    // They overlap: the front (bottom-left) covers part of the back
    // (top-right), and neither sits fully inside the other.
    final b = tester.getRect(back);
    final fr = tester.getRect(front);
    expect(b.overlaps(fr), isTrue);
    expect(fr.left, lessThan(b.left));
    expect(fr.bottom, greaterThan(b.bottom));

    // The faces are the first two members, and the preview names the
    // members instead of inventing a message.
    expect(find.text('K'), findsOneWidget);
    expect(find.text('Y'), findsOneWidget);
    expect(find.text('kofi, yaw, esi'), findsOneWidget);

    // The back initial is fully visible: clear of the front tile and its
    // cut-out gap.
    final gapFinder = find.byKey(const ValueKey('group_avatar_gap'));
    final backInitial = tester.getRect(
      find.byKey(const ValueKey('group_avatar_back_initial')),
    );
    expect(backInitial.overlaps(tester.getRect(gapFinder)), isFalse);

    // The tiles are separated by a thin cut-out in the row's background
    // colour, not a dark border.
    final gap = tester.widget<Container>(gapFinder);
    final gapBox = gap.decoration! as BoxDecoration;
    expect(gapBox.shape, BoxShape.circle);
    expect(gapBox.border, isNull);
    expect(gap.padding, const EdgeInsets.all(2));
    final theme = ProviderScope.containerOf(
      tester.element(gapFinder),
    ).read(themeProvider);
    expect(gapBox.color, InboxTone.of(theme).lowerFill);
  });

  testWidgets(
    'a group photo can anchor the member cluster without portrait photos',
    (tester) async {
      final group = GroupSummary(
        id: 'club',
        recentSenderIds: const [3, 1, 2],
        name: 'Book club',
        status: 'ACTIVE',
        updatedAt: DateTime(2026),
        avatarUrl: 'https://example.invalid/club.png',
        members: [
          for (var i = 1; i <= 3; i++)
            GroupMember(
              id: 'm$i',
              userId: i,
              username: 'reader$i',
              role: 'MEMBER',
              joinedAt: DateTime(2025),
            ),
        ],
      );
      await _pump(tester, InboxEntry.fromGroup(group));
      final faces = tester
          .widgetList<ChatAvatar>(find.byType(ChatAvatar))
          .toList();
      expect(faces, hasLength(4));
      expect(faces.every((f) => f.circular), isTrue);
      expect(faces.last.size, greaterThan(faces.first.size));
      expect(faces.last.imageUrl, group.avatarUrl);
      expect(faces.take(3).map((f) => f.name), [
        'reader3',
        'reader1',
        'reader2',
      ]);
      expect(
        find.byKey(const ValueKey('inbox_row_member_count')),
        findsNothing,
      );
      expect(find.text('3'), findsNothing);
    },
  );

  testWidgets(
    'photo cluster excludes former members and anchors the group below writers',
    (tester) async {
      final g = GroupSummary(
        id: 'crew',
        recentSenderIds: const [4, 0, 2],
        name: 'Crew',
        status: 'ACTIVE',
        updatedAt: DateTime(2026),
        members: [
          for (var i = 0; i < 5; i++)
            GroupMember(
              id: 'm$i',
              userId: i,
              username: 'member$i',
              role: 'MEMBER',
              profilePictureUrl: 'https://example.invalid/$i.png',
              joinedAt: DateTime(2025),
              removedAt: i == 0 ? DateTime(2026) : null,
            ),
        ],
      );
      await _pump(tester, InboxEntry.fromGroup(g));
      final faces = tester
          .widgetList<ChatAvatar>(find.byType(ChatAvatar))
          .toList();
      expect(faces.map((f) => f.name), ['member4', 'member2', 'Crew']);
      expect(faces.every((f) => f.circular), isTrue);
      expect(
        find.byKey(const ValueKey('inbox_row_member_count')),
        findsNothing,
      );
      expect(find.text('4'), findsNothing);
      expect(faces.last.size, greaterThan(faces.first.size * 1.5));
      expect(
        tester.getCenter(find.byType(ChatAvatar).last).dy,
        greaterThan(tester.getCenter(find.byType(ChatAvatar).first).dy),
      );
    },
  );

  testWidgets('a friend squircle gets a thin ring only when online', (
    tester,
  ) async {
    await _pump(
      tester,
      const InboxEntry(
        kind: InboxKind.friend,
        id: 'f3',
        title: 'esi',
        friendId: 9,
        isOnline: true,
      ),
    );
    final ringFinder = find.byKey(const ValueKey('inbox_row_online_ring'));
    expect(ringFinder, findsOneWidget);
    final avatar = tester.widget<ChatAvatar>(find.byType(ChatAvatar));

    // A 1.5dp hairline with a 2dp gap to the squircle: the ring's outer
    // edge sits 3.5dp outside the face and the border is 1.5dp wide.
    final ring = tester.widget<DecoratedBox>(ringFinder);
    final border = (ring.decoration as BoxDecoration).border! as Border;
    expect(border.isUniform, isTrue);
    expect(border.top.width, 1.5);
    final face = tester.getRect(find.byType(ChatAvatar));
    final ringRect = tester.getRect(ringFinder);
    expect(face.left - ringRect.left, closeTo(3.5, 0.01));
    expect(ringRect.bottom - face.bottom, closeTo(3.5, 0.01));
    expect(avatar.cornerRadius, InboxRow.avatarRadius);
    expect(avatar.size, InboxRow.avatarSize);
    // No pulsing online dot any more.
    expect(avatar.showOnlineDot, isFalse);

    await _pump(
      tester,
      const InboxEntry(kind: InboxKind.friend, id: 'f4', title: 'abena'),
    );
    expect(find.byKey(const ValueKey('inbox_row_online_ring')), findsNothing);
  });
}
