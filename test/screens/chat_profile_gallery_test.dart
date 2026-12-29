import 'package:azaman/screens/chat_profile_screen.dart';
import 'package:azaman/services/chat_profile_service.dart';
import 'package:flutter_test/flutter_test.dart';

VaultItem _item(String type, String? url, {String source = 'DIRECT'}) =>
    VaultItem(
      source: source,
      id: 'item',
      senderId: 1,
      type: type,
      createdAt: DateTime.utc(2026),
      mediaUrl: url,
      content: 'Caption',
    );

void main() {
  test(
    'profile gallery keeps order and ticket markers while skipping unsupported files',
    () {
      final items = sharedChatGallery([
        _item('IMAGE', '/media/one.jpg'),
        _item('DOCUMENT', '/media/notes.pdf'),
        _item('IMAGE', null),
        _item('VIDEO', 'https://example.org/two.mp4?x=1', source: 'TICKET'),
        _item('IMAGE', '//other.example/path'),
        _item('IMAGE', 'file:///photo'),
      ]);
      expect(items, hasLength(2));
      expect(items.first.media.url, endsWith('/media/one.jpg'));
      expect(items.first.ticket, isFalse);
      expect(items.last.media.url, 'https://example.org/two.mp4?x=1');
      expect(items.last.ticket, isTrue);
      expect(items.last.media.caption, 'Caption');
    },
  );
  test('shared links open only web addresses with a host', () {
    for (final invalid in [
      '',
      'file:///document',
      '//example.org',
      'mailto:name@example.org',
      'https://user@example.org',
      'https:invalid',
    ]) {
      expect(sharedWebLink(invalid), isNull);
    }
    expect(sharedWebLink(' https://example.org/path ')?.host, 'example.org');
  });
}
