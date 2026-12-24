// What a web page says about itself (title, picture), for the card under a
// message. Each address is asked for once, however many bubbles show it.

import 'package:flutter/foundation.dart';

import 'package:azaman/services/chat_media_service.dart';

class LinkPreviews {
  LinkPreviews._();
  static final instance = LinkPreviews._();

  static const _most = 200;

  /// The server may have been out of reach, so a missing preview is asked for
  /// again after a while.
  static const _emptyFor = Duration(minutes: 10);

  final _known = <String, (LinkPreview?, DateTime)>{};
  final _asked = <String, Future<LinkPreview?>>{};

  static String _key(Uri url) => url.removeFragment().toString();

  /// The preview when it is already here.
  LinkPreview? known(Uri url) => _known[_key(url)]?.$1;

  Future<LinkPreview?> of(Uri url) {
    final key = _key(url);
    final held = _known[key];
    if (held != null &&
        (held.$1 != null || DateTime.now().difference(held.$2) < _emptyFor)) {
      return SynchronousFuture(held.$1);
    }
    return _asked[key] ??= _ask(key);
  }

  Future<LinkPreview?> _ask(String key) async {
    final answer = await ChatMediaService.instance.fetchLinkPreview(key);
    final preview = answer != null && answer.hasUsefulMetadata ? answer : null;
    _asked.remove(key);
    if (_known.length >= _most) _known.remove(_known.keys.first);
    _known[key] = (preview, DateTime.now());
    return preview;
  }

  @visibleForTesting
  void clearForTest() {
    _known.clear();
    _asked.clear();
  }
}
