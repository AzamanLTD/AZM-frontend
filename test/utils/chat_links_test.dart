// What counts as a link in a message, and exactly where it leads.
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/utils/chat_links.dart';

/// Every link as "shown text -> address".
Map<String, String> links(String text) => {
  for (final l in findChatLinks(text))
    text.substring(l.start, l.end): l.uri.toString(),
};

void main() {
  test('web addresses, with and without http', () {
    for (final (text, shown, uri) in [
      ('See https://example.com', 'https://example.com', null),
      ('http://example.com/a?b=c#d ok', 'http://example.com/a?b=c#d', null),
      (
        'HTTPS://Example.COM/Path',
        'HTTPS://Example.COM/Path',
        'https://example.com/Path',
      ),
      (
        'go to example.com/path now',
        'example.com/path',
        'https://example.com/path',
      ),
      ('example.com', 'example.com', 'https://example.com'),
      ('www.example.shop', 'www.example.shop', 'https://www.example.shop'),
      (
        'news.myjoyonline.com.gh',
        'news.myjoyonline.com.gh',
        'https://news.myjoyonline.com.gh',
      ),
      (
        'wa.me/233241234567',
        'wa.me/233241234567',
        'https://wa.me/233241234567',
      ),
      ('azaman.me', 'azaman.me', 'https://azaman.me'),
      (
        'example.com:8080/x',
        'example.com:8080/x',
        'https://example.com:8080/x',
      ),
    ]) {
      expect(links(text), {shown: uri ?? shown}, reason: text);
    }
  });

  test('the sentence around an address is not part of it', () {
    for (final (text, shown) in [
      ('Look at https://example.com/a.', 'https://example.com/a'),
      ('Is it example.com?', 'example.com'),
      ('(see example.com/a)', 'example.com/a'),
      ('"https://example.com/a"', 'https://example.com/a'),
      (
        'https://example.com/Accra_(city) is good',
        'https://example.com/Accra_(city)',
      ),
      ('*https://example.com/a*', 'https://example.com/a'),
      ('https://example.com/a👍🏾 nice', 'https://example.com/a'),
      ('👩🏾‍🍳 example.com/a 🎉', 'example.com/a'),
      ('شوف https://example.com/a، الآن', 'https://example.com/a'),
      ('a\nexample.com/a\nb', 'example.com/a'),
    ]) {
      expect(links(text).keys, [shown], reason: text);
    }
  });

  test('ordinary words and figures are left alone', () {
    for (final text in [
      'I like it.So do we',
      'see you.so soon',
      'call me.is that ok',
      'e.g. this, i.e. that',
      'GHS 3.50 or 1,200.00',
      'v1.2.3',
      'menu.pdf',
      'Done.Net price',
      'On 01-12-2026 10:30',
      '02.12.2026',
      'Order 0241234567890',
      '#0241234567',
      '@AZM-024-123-456',
      'AZM-0241234567',
      'code 123456',
      'http://',
      'https://localhost/a',
      'ftp://example.com',
      'javascript://example.com',
      'https://.com',
      'a@b',
    ]) {
      expect(links(text), isEmpty, reason: text);
    }
  });

  test('emails and phone numbers', () {
    expect(links('Write ama.k+shop@example.com.gh.'), {
      'ama.k+shop@example.com.gh': 'mailto:ama.k+shop@example.com.gh',
    });
    for (final (text, shown, uri) in [
      ('Call 0241234567', '0241234567', 'tel:0241234567'),
      ('024 123 4567!', '024 123 4567', 'tel:0241234567'),
      ('(024) 123-4567', '(024) 123-4567', 'tel:0241234567'),
      ('+233 24 123 4567', '+233 24 123 4567', 'tel:+233241234567'),
      ('+233 (0)24 123 4567', '+233 (0)24 123 4567', 'tel:+233241234567'),
      ('send +233241234567 500 cedis', '+233241234567', 'tel:+233241234567'),
      ('+1 415-555-0132.', '+1 415-555-0132', 'tel:+14155550132'),
      ('رقمي 0241234567', '0241234567', 'tel:0241234567'),
    ]) {
      expect(links(text), {shown: uri}, reason: text);
    }
  });

  test('several links keep their order and never overlap', () {
    const text =
        'example.com/0241234567 ama@example.com 0241234567 https://a.org/b@c.com';
    expect(links(text).keys, [
      'example.com/0241234567',
      'ama@example.com',
      '0241234567',
      'https://a.org/b@c.com',
    ]);
  });

  test('an address that hides where it leads shows its real host', () {
    for (final (text, host) in [
      ('https://azaman.me@evil.com/pay', 'evil.com'),
      ('https://azaman.me:443@evil.com', 'evil.com'),
      // The first letter is Cyrillic.
      ('https://\u0430zaman.me/business/BIZ-1', 'xn--zaman-3ve.me'),
      ('\u0430zaman.me/business/BIZ-1', 'xn--zaman-3ve.me'),
      ('https://azaman.me.evil.com', 'azaman.me.evil.com'),
      ('azaman-pay.com', 'azaman-pay.com'),
      ('http://192.168.1.4/login', '192.168.1.4'),
    ]) {
      final link = firstWebLink(text)!;
      expect(link.host, host, reason: text);
      expect(link.needsCare, isTrue, reason: text);
      expect(azamanLocation(link.uri), isNull, reason: text);
    }
    // A backslash or an invisible turn-around character ends the address.
    expect(
      links('https://evil.com\\@azaman.me').keys.first,
      'https://evil.com',
    );
    expect(
      links('https://evil.com/\u202Eem.namaza').keys.first,
      'https://evil.com/',
    );
    expect(firstWebLink('https://azaman.me%2F@evil.com')!.host, 'evil.com');
    expect(links('https://azaman.me%2Fevil.com/a'), isEmpty);
    expect(firstWebLink('https://example.com')!.needsCare, isFalse);
    expect(firstWebLink('https://shop.azaman.me')!.needsCare, isFalse);
  });

  test('foreign names use the standard spelling', () {
    expect(
      firstWebLink('https://bücher.example')!.host,
      'xn--bcher-kva.example',
    );
    expect(
      firstWebLink('https://münchen.de/ä')!.uri.toString(),
      'https://xn--mnchen-3ya.de/%C3%A4',
    );
    expect(firstWebLink('https://例え.jp')!.host, 'xn--r8jz45g.jp');
  });

  test('only our own pages open inside the app', () {
    String? at(String url) => azamanLocation(Uri.parse(url));
    expect(at('https://azaman.me/business/BIZ-1'), '/business/BIZ-1');
    expect(at('http://www.azaman.me/business/BIZ-1'), '/business/BIZ-1');
    expect(
      at('https://azaman.tech/business/BIZ-1?product=p1'),
      '/business/BIZ-1?product=p1',
    );
    expect(at('https://azaman.me/ride/r1'), '/ride/r1');
    expect(at('https://azaman.me/storefront/s1'), '/storefront/s1');
    expect(at('https://azaman.me/susu/invite/tok_1'), '/susu/invite/tok_1');
    for (final url in [
      'https://azaman.me/',
      'https://azaman.me/about',
      'https://azaman.me/shell',
      'https://azaman.me/deposit',
      'https://azaman.me/susu/123',
      'https://azaman.me/storefront/a/b',
      'https://azaman.me/invite/code',
      'https://azaman.me:8443/business/BIZ-1',
      'https://x@azaman.me/business/BIZ-1',
      'https://evil.com/business/BIZ-1',
      'azaman://business/BIZ-1',
    ]) {
      expect(at(url), isNull, reason: url);
    }
  });

  test('a very long message is read quickly', () {
    final watch = Stopwatch()..start();
    for (final piece in ['a.', '0 ', 'a@', 'a-', '+2 ', 'https://', '(0']) {
      findChatLinks(piece * 4000);
    }
    expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
  });
}
