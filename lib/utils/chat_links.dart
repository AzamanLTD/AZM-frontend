// The links inside a chat message: web addresses, emails and phone numbers.
//
// A link is only ever what the text shows. The address a tap opens is built
// from the same characters, and [ChatLink.host] is the exact host the phone
// would connect to: a name written with foreign look-alike letters comes out
// as its "xn--" form, and "https://azaman.me@other.com" as other.com.

import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:azaman/router/pending_deep_link.dart';

enum ChatLinkKind { web, email, phone }

@immutable
class ChatLink {
  const ChatLink({
    required this.start,
    required this.end,
    required this.kind,
    required this.uri,
  });

  /// Where the link stands in the message.
  final int start;
  final int end;
  final ChatLinkKind kind;

  /// What a tap opens.
  final Uri uri;

  /// The exact host of a web link.
  String get host => uri.host;

  /// Whether the host is one of Azaman's own.
  bool get isAzaman => _isAzamanHost(host);

  /// The address is built in a way that often hides where it leads, so it is
  /// confirmed before it opens: a name before an "@", look-alike letters, a
  /// bare number, or our own name on somebody else's host.
  bool get needsCare =>
      kind == ChatLinkKind.web &&
      (uri.userInfo.isNotEmpty ||
          host.split('.').any((label) => label.startsWith('xn--')) ||
          _ipAddress.hasMatch(host) ||
          (host.contains('azaman') && !isAzaman));
}

/// The links in [text], in order. They never overlap.
List<ChatLink> findChatLinks(String text) {
  final found = <ChatLink>[];
  void add(ChatLink? link) {
    if (link == null) return;
    if (found.any((f) => link.start < f.end && f.start < link.end)) return;
    found.add(link);
  }

  if (text.contains('://')) {
    for (final m in _explicit.allMatches(text)) {
      add(_web(text, m.start, m.end));
    }
  }
  if (text.contains('@')) {
    for (final m in _email.allMatches(text)) {
      add(
        ChatLink(
          start: m.start,
          end: m.end,
          kind: ChatLinkKind.email,
          uri: Uri(scheme: 'mailto', path: m[0]),
        ),
      );
    }
  }
  if (text.contains('.')) {
    for (final m in _bare.allMatches(text)) {
      if (_isLikelyDomain(m)) add(_web(text, m.start, m.end));
    }
  }
  for (final m in _phone.allMatches(text)) {
    final shown = m[0]!;
    // "+233 (0)24…" is written for people; the zero is not dialled.
    final digits = shown.replaceFirst('(0)', '').replaceAll(RegExp(r'\D'), '');
    if (digits.length < 8 || digits.length > 15) continue;
    add(
      ChatLink(
        start: m.start,
        end: m.end,
        kind: ChatLinkKind.phone,
        uri: Uri(
          scheme: 'tel',
          path: shown.startsWith('+') ? '+$digits' : digits,
        ),
      ),
    );
  }
  return found..sort((a, b) => a.start.compareTo(b.start));
}

/// The first web address in [text], the one its preview card shows.
ChatLink? firstWebLink(String text) =>
    findChatLinks(text).where((l) => l.kind == ChatLinkKind.web).firstOrNull;

/// The page of this app that [uri] names, when it is one of our own links that
/// has a page here. Null for every other address.
String? azamanLocation(Uri uri) {
  final ours = azamanLink(uri);
  if (ours == null) return null;
  final listing = marketplaceLocation(ours);
  if (listing != null) return listing;
  final id = RegExp(
    r'^/(?:storefront|susu/invite)/[A-Za-z0-9_-]{1,128}$',
  ).firstMatch(ours.path);
  return id?.group(0);
}

/// [uri] on the app's own link domain when its host is one of ours, otherwise
/// null.
Uri? azamanLink(Uri uri) {
  if (!const {'http', 'https'}.contains(uri.scheme) ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort ||
      !_linkHosts.contains(uri.host)) {
    return null;
  }
  return uri.replace(scheme: 'https', host: kAzamanLinkHost);
}

const _linkHosts = {
  kAzamanLinkHost,
  'www.$kAzamanLinkHost',
  'azaman.tech',
  'www.azaman.tech',
};

bool _isAzamanHost(String host) =>
    _linkHosts.contains(host) ||
    host.endsWith('.$kAzamanLinkHost') ||
    host.endsWith('.azaman.tech');

// ── Patterns ───────────────────────────────────────────────────────────────

/// What may stand in an address: letters and digits of any script, and the
/// characters the web standard allows. Spaces, quotes, emoji, backslashes and
/// the invisible characters that turn text around all end it.
const _urlChar = r"[\p{L}\p{M}\p{N}\-._~:/?#\[\]@!$&'()*+,;=%]";
const _label = r'[\p{L}\p{N}](?:[\p{L}\p{M}\p{N}-]{0,61}[\p{L}\p{M}\p{N}])?';

final _explicit = RegExp(
  '(?<![\\p{L}\\p{N}])https?://$_urlChar+',
  caseSensitive: false,
  unicode: true,
);

final _email = RegExp(
  r'(?<![\p{L}\p{N}._%+\-@/:])[A-Za-z0-9][A-Za-z0-9._%+\-]{0,63}'
  r'@(?:[A-Za-z0-9][A-Za-z0-9-]{0,62}\.)+[A-Za-z]{2,24}'
  r'(?![\p{L}\p{N}@_-]|\.[\p{L}\p{N}])',
  unicode: true,
);

/// Endings that are never an English word, so "example.com" is a link.
const _endings =
    'com|org|net|biz|edu|gov|mil|dev|tech|xyz|cloud|africa|io|ai|tv|fm|gg|'
    'gh|ng|ke|za|tz|ug|rw|ci|sn|tg|bj|bf|cm|et|eg|zw|zm|bw|'
    'uk|eu|ie|fr|de|nl|ch|se|dk|fi|pl|pt|tr|ru|ae|cn|jp|kr|ca|au|nz|br|mx';

/// Endings that are also words. A forgotten space ("see you.so") must not
/// become a link, so these need "www.", another part or a path.
const _wordEndings =
    'me|be|to|so|in|it|is|us|no|at|am|my|co|cc|ly|gl|es|la|app|page|link|'
    'live|site|store|shop|online|info|news|life|world|today|club|space';

final _bare = RegExp(
  '(?<![\\p{L}\\p{M}\\p{N}@._/:=&%+-])'
  '((?:$_label\\.){1,8})($_endings|$_wordEndings)'
  '(?![\\p{L}\\p{M}\\p{N}@_-]|\\.[\\p{L}\\p{N}])'
  '(:\\d{2,5})?([/?#]$_urlChar*)?',
  unicode: true,
);

final _wordEnding = RegExp('^(?:$_wordEndings)\$');

bool _isLikelyDomain(RegExpMatch m) {
  final name = m[1]!;
  if (!_wordEnding.hasMatch(m[2]!)) return true;
  return '.'.allMatches(name).length > 1 ||
      (m[4]?.length ?? 0) > 1 ||
      _linkHosts.contains('$name${m[2]}'.toLowerCase());
}

/// A number written with its country code, or a ten-digit local one. Dates,
/// amounts, order numbers and Azaman IDs do not look like either.
final _phone = RegExp(
  r'(?<![\p{L}\p{N}_@#+./:$₵=&-])'
  r'(?:\+\d{8,15}'
  r'|(?:\+|00)[1-9]\d{0,2}[ -]?(?:\(0\)[ -]?)?\(?\d{1,4}\)?(?:[ -]?\d{2,4}){1,4}'
  r'|\(?0\d{2}\)?[ -]?\d{3}[ -]?\d{4})'
  r'(?![\p{L}\p{N}_%@-]|[.,:/]\d)',
  unicode: true,
);

final _ipAddress = RegExp(r'^\d{1,3}(?:\.\d{1,3}){3}$');

/// The address standing at [start]..[end] of [text], or null when it is not a
/// usable one.
ChatLink? _web(String text, int start, int end) {
  final stop = _withoutTrailing(text, start, end);
  final shown = text.substring(start, stop);
  final address = shown.contains(RegExp('^https?://', caseSensitive: false))
      ? shown
      : 'https://$shown';
  final parts = RegExp(
    r'^(https?)://([^/?#]*)(.*)$',
    caseSensitive: false,
    dotAll: true,
  ).firstMatch(address);
  if (parts == null) return null;
  final authority = parts[2]!;
  final at = authority.lastIndexOf('@');
  final site = RegExp(
    r'^([^:]+)(:\d{1,5})?$',
  ).firstMatch(authority.substring(at + 1));
  final host = site == null ? null : _asciiHost(site[1]!);
  if (host == null) return null;
  final uri = Uri.tryParse(
    '${parts[1]!.toLowerCase()}://${authority.substring(0, at + 1)}'
    '$host${site![2] ?? ''}${parts[3]}',
  );
  if (uri == null || uri.host != host) return null;
  return ChatLink(start: start, end: stop, kind: ChatLinkKind.web, uri: uri);
}

/// Punctuation that ends the sentence, not the address. A closing bracket
/// stays when the address opened one ("…/wiki/Accra_(city)").
int _withoutTrailing(String text, int start, int end) {
  while (end > start) {
    final last = text[end - 1];
    if (".,!?;:'*_~&".contains(last)) {
      end--;
      continue;
    }
    final open = switch (last) {
      ')' => '(',
      ']' => '[',
      _ => null,
    };
    if (open == null) break;
    final body = text.substring(start, end);
    if (open.allMatches(body).length >= last.allMatches(body).length) break;
    end--;
  }
  return end;
}

/// [host] as the network knows it, or null when it is not a public name.
String? _asciiHost(String host) {
  final labels = host.toLowerCase().split('.');
  if (labels.length < 2) return null;
  final ascii = <String>[];
  for (final label in labels) {
    final plain = label.codeUnits.every((u) => u < 0x80)
        ? label
        : 'xn--${_punycode(label)}';
    if (!RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$').hasMatch(plain)) {
      return null;
    }
    ascii.add(plain);
  }
  final name = ascii.join('.');
  if (name.length > 253) return null;
  final ending = ascii.last;
  final named = RegExp(r'^(?:[a-z]{2,63}|xn--[a-z0-9-]+)$').hasMatch(ending);
  return named || _ipAddress.hasMatch(name) ? name : null;
}

/// RFC 3492, encoding only.
String _punycode(String label) {
  final input = label.runes.toList();
  final out = StringBuffer(
    ascii.decode([
      for (final c in input)
        if (c < 0x80) c,
    ]),
  );
  final basic = out.length;
  var handled = basic;
  if (basic > 0) out.write('-');

  var n = 128, delta = 0, bias = 72;
  while (handled < input.length) {
    final m = input.where((c) => c >= n).reduce((a, b) => a < b ? a : b);
    delta += (m - n) * (handled + 1);
    n = m;
    for (final c in input) {
      if (c < n) delta++;
      if (c != n) continue;
      var q = delta;
      for (var k = 36; ; k += 36) {
        final t = k <= bias ? 1 : (k >= bias + 26 ? 26 : k - bias);
        if (q < t) break;
        out.write(_digit(t + (q - t) % (36 - t)));
        q = (q - t) ~/ (36 - t);
      }
      out.write(_digit(q));
      delta = handled == basic ? delta ~/ 700 : delta ~/ 2;
      delta += delta ~/ (handled + 1);
      var k = 0;
      while (delta > 455) {
        delta ~/= 35;
        k += 36;
      }
      bias = k + 36 * delta ~/ (delta + 38);
      delta = 0;
      handled++;
    }
    delta++;
    n++;
  }
  return out.toString();
}

String _digit(int d) => String.fromCharCode(d < 26 ? 97 + d : 22 + d);
