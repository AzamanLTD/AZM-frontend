import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/widgets/inbox/inbox_entry.dart';
import 'package:azaman/widgets/inbox/inbox_preview.dart';
import 'package:azaman/widgets/inbox/inbox_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('group previews put the sender before a single media label', () {
    InboxEntry from(Map<String, dynamic> message) => InboxEntry.fromGroup(
      GroupSummary.fromJson({
        'id': 'one',
        'latestMessage': {'senderUsername': 'Adwoa', ...message},
      }),
    );
    for (final message in [
      {'content': '[Sticker]'},
      {'content': 'id/458.tgs', 'type': 'sticker'},
      {'content': 'id/458.tgs', 'kind': 'STICKER'},
    ]) {
      final entry = from(message);
      expect(entry.previewKind, InboxPreview.sticker);
      expect(entry.preview, 'Adwoa: Sticker');
    }
    expect(from({'content': '[Photo]'}).preview, 'Adwoa: Photo');
    final literal = from({'messageType': 'TEXT', 'content': '[Sticker]'});
    expect(literal.preview, 'Adwoa: [Sticker]');
    expect(literal.previewKind, isNull);
    expect(from({'content': '[Transfer]'}).previewKind, isNull);
    final timed = from({
      'type': 'STICKER',
      'content': 'id/458.tgs',
      'disappearAfterSeconds': 60,
    });
    expect(timed.previewKind, isNull);
    expect(timed.preview, 'Adwoa: Disappearing message');
  });

  test(
    'legacy previews keep prose but turn media placeholders into labels',
    () {
      for (final pair in {
        '[IMAGE]': 'Photo',
        '[Sticker]': 'Sticker',
        '[AUDIO]': 'Voice message',
        '[DOCUMENT]': 'File',
        '[TRANSFER REQUEST]': 'Request',
        '[meet at five]': '[meet at five]',
        'Please send [Image]': 'Please send [Image]',
      }.entries) {
        expect(
          InboxEntry.fromFriend({'lastMessage': pair.key}).preview,
          pair.value,
        );
      }
      expect(InboxPreview.of('TEXT', '[IMAGE]'), isNull);
      expect(InboxPreview.photo.text('A caption'), 'A caption');
      expect(InboxPreview.sticker.text('raw-path.tgs'), 'Sticker');
      expect(
        InboxEntry.fromFriend({
          'blockedByMe': true,
          'lastMessage': '[IMAGE]',
        }).previewKind,
        isNull,
      );
    },
  );

  testWidgets('sticker preview sits below the name and timestamp', (
    tester,
  ) async {
    final entry = InboxEntry.fromFriend({
      'friend': {'username': 'Kwame'},
      'latestMessage': {
        'messageType': 'STICKER',
        'content': '[STICKER]',
        'createdAt': DateTime(2026, 10, 10, 8),
      },
      'unreadCount': 2,
    });
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 320,
              child: InboxRow(
                entry: entry,
                onTap: () {},
                now: DateTime(2026, 10, 10, 10),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('inbox_preview_sticker')), findsOneWidget);
    expect(find.text('[STICKER]'), findsNothing);
    expect(find.byIcon(InboxPreview.sticker.icon), findsNothing);
    final name = tester.getCenter(find.text(entry.title));
    final time = tester.getCenter(find.text('2h'));
    expect(time.dy, closeTo(name.dy, 0.1));
    expect(time.dx, greaterThan(name.dx));
    expect(tester.getCenter(find.text('Sticker')).dy, greaterThan(time.dy));
  });
}
