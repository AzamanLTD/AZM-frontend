import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/chat_unread_badge.dart';
import 'package:azaman/widgets/inbox/inbox_entry.dart';
import 'package:azaman/widgets/inbox/inbox_row.dart';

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

  testWidgets('group row with active Susu shows the ring and glyph', (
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
    expect(
      find.byKey(const ValueKey('group_susu_ring_active')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('inbox_signal_susuActive')),
      findsOneWidget,
    );
    // The member count sits beside the name now (the preview says who is
    // in the group); this group has no members on the list payload.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('inbox_row_member_count')),
        matching: find.text('0'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('group avatar is two overlapping squircles, never circles', (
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

    // Both tiles are rounded squares (squircles), not ovals. The front
    // face is the first member; the back tile has no photo here, so it is
    // a plain muted squircle rather than a half-hidden initial.
    final frontAvatar = tester.widget<ChatAvatar>(
      find.descendant(of: front, matching: find.byType(ChatAvatar)),
    );
    expect(frontAvatar.circular, isFalse);
    expect(frontAvatar.cornerRadius, isNotNull);
    expect(frontAvatar.cornerRadius!, lessThan(frontAvatar.size / 2));
    final backTile = tester.widget<Container>(
      find.descendant(of: back, matching: find.byType(Container)).first,
    );
    final backBox = backTile.decoration! as BoxDecoration;
    expect(backBox.shape, BoxShape.rectangle);
    final backRadius = (backBox.borderRadius! as BorderRadius).topLeft.x;
    expect(backRadius, greaterThan(0));
    expect(backRadius, lessThan(tester.getSize(back).width / 2));
    expect(find.byType(ClipOval), findsNothing);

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
    expect(find.text('Y'), findsNothing);
    expect(find.text('kofi, yaw, esi'), findsOneWidget);
  });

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
    expect(find.byKey(const ValueKey('inbox_row_online_ring')), findsOneWidget);
    final avatar = tester.widget<ChatAvatar>(find.byType(ChatAvatar));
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
