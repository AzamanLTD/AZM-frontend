// News to followers: what the server counts is what is shown, the words go out
// once after they were seen, and a full week or nobody to read it closes the
// door. And the other side: somebody who follows can stop the news and stay.

import 'package:azaman/business_news/news_screen.dart';
import 'package:azaman/marketplace/following_sheet.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';

class _Shop extends BusinessServer {
  bool? newsOverride;
  _Shop({super.rights, super.owner});

  @override
  String get kind => 'RETAIL';

  Json people = {'total': 14, 'wantNews': 12, 'newThisMonth': 3};
  Json week = {'perWeek': 3, 'leftThisWeek': 2, 'nextAt': null};
  bool down = false;
  List<Json> sent = [
    {
      'id': 'n1',
      'title': 'Friday',
      'message': 'Fresh fish from ten.',
      'recipientCount': 1,
      'sentAt': '2026-12-20T10:00:00Z',
    },
  ];

  @override
  Answer read(String path, Map<String, String> query) {
    if (down) return (503, {'success': false, 'message': 'We are resting.'});
    if (path.startsWith('/ad-posts/active/')) {
      return (200, {'success': true, 'ads': const <Json>[]});
    }
    return path.endsWith('/followers')
        ? (200, {'data': people})
        : (200, {'success': true, 'broadcasts': sent, ...week});
  }

  @override
  Answer act(String method, String path, Json body) {
    if (path.startsWith('/follows/')) {
      return (200, {'success': true, 'news': newsOverride ?? body['wanted']});
    }
    sent = [
      {
        'id': 'n2',
        'title': body['title'],
        'message': body['message'],
        'recipientCount': 12,
        'sentAt': '2026-12-26T10:00:00Z',
      },
      ...sent,
    ];
    week = {...week, 'leftThisWeek': 1};
    return (200, {'ok': true, 'sentTo': 12});
  }
}

Future<void> _open(WidgetTester t, _Shop s) =>
    showPage(t, s, const NewsScreen(businessId: 'b1'));

SettingsButton _button(WidgetTester t, String key) =>
    t.widget<SettingsButton>(byKey(key));

void main() {
  testWidgets('who reads it, what is left, what went out', (t) async {
    await _open(t, _Shop());
    expect(t.widget<Text>(byKey('news-readers')).data, '12');
    expect(find.text('14 people follow you, 3 new this month'), findsOneWidget);
    expect(find.textContaining('2 of 3 left this week'), findsOneWidget);
    expect(find.text('Fresh fish from ten.'), findsOneWidget);
    expect(find.text('To 1 person, 20 December 2026'), findsOneWidget);
  });

  testWidgets('written, seen, then sent once', (t) async {
    final shop = _Shop();
    await _open(t, shop);
    await tapKey(t, 'news-write');
    await typeIn(t, 'news-words', '  Open until ten tonight.  ');
    await tapKey(t, 'news-next');
    expect(shop.said, isEmpty);
    expect(find.textContaining('It goes to 12 people now.'), findsOneWidget);
    expect(find.text('News from Ours'), findsOneWidget);
    await typeIn(t, 'news-title', 'Tonight');
    expect(find.text('Ours: Tonight'), findsOneWidget);

    shop.refuse = (409, 'PAUSED', 'Your store is paused.');
    await tapKey(t, 'news-send');
    expect(find.textContaining('Your store is paused.'), findsOneWidget);
    await tapKey(t, 'news-send');
    expect(shop.said, hasLength(2));
    expect(shop.last.path, '/marketing/broadcast');
    expect(shop.last.body, {
      'message': 'Open until ten tonight.',
      'title': 'Tonight',
    });
    expect(find.text('Sent to 12 people.'), findsOneWidget);
    expect(find.text('Open until ten tonight.'), findsOneWidget);
    expect(find.textContaining('1 of 3 left this week'), findsOneWidget);
  });

  testWidgets('back from the look keeps the words', (t) async {
    await _open(t, _Shop());
    await tapKey(t, 'news-write');
    await typeIn(t, 'news-words', 'New shoes');
    await tapKey(t, 'news-next');
    await _goBack(t);
    expect(byKey('news-words'), findsOneWidget);
    expect(find.text('New shoes'), findsOneWidget);
  });

  testWidgets('a full week says when, and does not open the page', (t) async {
    final shop = _Shop()
      ..week = {
        'perWeek': 3,
        'leftThisWeek': 0,
        'nextAt': '2026-12-29T12:00:00Z',
      };
    await _open(t, shop);
    expect(_button(t, 'news-write').onTap, isNull);
    expect(find.textContaining('on 29 December 2026'), findsOneWidget);
  });

  testWidgets('nobody to read it is said, not hidden', (t) async {
    await _open(
      t,
      _Shop()
        ..people = {'total': 0, 'wantNews': 0, 'newThisMonth': 0}
        ..sent = [],
    );
    expect(_button(t, 'news-write').onTap, isNull);
    expect(find.textContaining('Nobody follows you yet'), findsOneWidget);
  });

  testWidgets('a server that does not say what is left is not made to', (
    t,
  ) async {
    await _open(
      t,
      _Shop()
        ..week = {}
        ..people = {'total': 5, 'newThisMonth': 0},
    );
    expect(t.widget<Text>(byKey('news-readers')).data, '5');
    expect(find.textContaining('left this week'), findsNothing);
    expect(_button(t, 'news-write').onTap, isNotNull);
  });

  testWidgets('rights: to look, to send, and neither', (t) async {
    await _open(t, _Shop(owner: false, rights: ['marketing.view']));
    expect(find.text('Fresh fish from ten.'), findsOneWidget);
    expect(byKey('news-write'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await _open(t, _Shop(owner: false, rights: ['orders.view']));
    expect(find.textContaining('Ask the owner'), findsOneWidget);
  });

  testWidgets('a failed read is said', (t) async {
    await _open(t, _Shop()..down = true);
    expect(find.byType(SettingsProblem), findsOneWidget);
    expect(find.textContaining('Nobody follows you'), findsNothing);
  });

  testWidgets('following: stop the news, stay, or leave', (t) async {
    final shop = _Shop();
    final heard = <bool>[];
    bool? left;
    await showPage(
      t,
      shop,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => left = await showFollowing(
              context,
              businessId: 'b1',
              name: 'Ours',
              news: true,
              onNews: heard.add,
            ),
            child: const Text('Following'),
          ),
        ),
      ),
    );
    await t.tap(find.text('Following'));
    await settle(t);
    expect(find.text('You follow Ours'), findsOneWidget);

    shop.refuse = (500, 'X', 'Try later.');
    await tapKey(t, 'following-news');
    expect(heard, isEmpty);
    expect(t.widget<SettingsSwitchRow>(byKey('following-news')).value, isTrue);

    shop.newsOverride = true;
    await tapKey(t, 'following-news');
    expect(heard, isEmpty);
    expect(t.widget<SettingsSwitchRow>(byKey('following-news')).value, isTrue);

    shop.newsOverride = null;
    await tapKey(t, 'following-news');
    expect(shop.last, (
      method: 'PUT',
      path: '/follows/b1/news',
      body: shop.last.body,
    ));
    expect(shop.last.body, {'wanted': false});
    expect(heard, [false]);
    expect(find.text('You follow it without its news'), findsOneWidget);

    await tapKey(t, 'following-stop');
    expect(left, isTrue);
  });

  testWidgets('large words on a small phone', (t) async {
    await showPage(
      t,
      _Shop(),
      const NewsScreen(businessId: 'b1'),
      text: 2,
      size: const Size(320, 640),
    );
    expect(t.takeException(), isNull);
  });
}

Future<void> _goBack(WidgetTester t) async {
  await t.binding.handlePopRoute();
  await settle(t);
}
