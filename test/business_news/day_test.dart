// A picture for a day: chosen, worded, seen, then shown once; what is up is
// what the server says is up, and who may show one may take it down.

import 'dart:io';

import 'package:azaman/business_news/day_data.dart';
import 'package:azaman/business_news/day_step.dart';
import 'package:azaman/business_news/news_screen.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/services/business_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';

class _Shop extends BusinessServer {
  _Shop({super.rights, super.owner});

  @override
  String get kind => 'RETAIL';

  bool lost = false;
  List<Json> ads = [];

  static Json row(String id, String title, Duration left) => {
    'id': id,
    'title': title,
    'bodyText': 'Come early.',
    'mediaUrl': null,
    'expiresAt': DateTime.now().toUtc().add(left).toIso8601String(),
  };

  @override
  Answer read(String path, Map<String, String> query) => switch (path) {
    '/ad-posts/active/b1' => (200, {'success': true, 'ads': ads}),
    '/marketing/followers' => (
      200,
      {
        'data': {'total': 4, 'wantNews': 4, 'newThisMonth': 0},
      },
    ),
    _ => (200, {'success': true, 'broadcasts': const <Json>[]}),
  };

  @override
  Answer act(String method, String path, Json body) {
    if (method == 'DELETE') {
      ads = [
        for (final a in ads)
          if (!path.endsWith('/${a['id']}')) a,
      ];
      return (200, {'success': true});
    }
    final ad = {
      ...row('new', '${body['title']}', const Duration(hours: 24)),
      'mediaUrl': body['mediaUrl'],
    };
    ads = [ad];
    if (lost) {
      lost = false;
      return (502, {'message': 'Lost on the way.'});
    }
    return (201, ad);
  }
}

class _Uploads extends BusinessService {
  int sent = 0;
  String? folder;

  @override
  Future<String> uploadBusinessImage(
    File file, {
    String folder = 'products',
    Map<String, String>? headers,
  }) async {
    sent++;
    this.folder = folder;
    return 'https://x.test/day.jpg';
  }
}

class _Opener extends StatelessWidget {
  const _Opener();

  @override
  Widget build(BuildContext context) => Scaffold(
    body: TextButton(
      key: const ValueKey('open'),
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ShowDayStep(
            businessId: 'b1',
            name: 'Ours',
            choosePicture: () async => File('assets/none.jpg'),
          ),
        ),
      ),
      child: const Text('News'),
    ),
  );
}

void main() {
  testWidgets('one question at a time, and a lost answer is tried again once', (
    t,
  ) async {
    final shop = _Shop()..lost = true;
    final uploads = _Uploads();
    await showPage(
      t,
      shop,
      const _Opener(),
      more: [businessServiceProvider.overrideWithValue(uploads)],
    );
    await tapKey(t, 'open');
    await tapKey(t, 'day-next');
    expect(byKey('day-title'), findsNothing);
    await tapKey(t, 'day-next');
    await typeIn(t, 'day-title', ' Fish on Friday ');
    await tapKey(t, 'day-see');
    expect(byKey('day-preview'), findsNothing);
    await typeIn(t, 'day-words', 'From ten.');
    await tapKey(t, 'day-see');
    expect(find.text('Fish on Friday — From ten.'), findsOneWidget);
    expect(uploads.sent, 0);
    expect(shop.said, isEmpty);

    await tapKey(t, 'day-show');
    expect(byKey('day-error'), findsOneWidget);
    await tapKey(t, 'day-show');
    expect(find.text('It is up for 24 hours.'), findsOneWidget);
    expect(byKey('day-preview'), findsNothing);
    // The second try is the same in every word, so the server knows it.
    expect(uploads.sent, 1);
    expect(uploads.folder, 'adverts');
    expect(shop.said, hasLength(2));
    expect(shop.said.first.body, shop.said.last.body);
    expect(shop.last.body, {
      'businessProfileId': 'b1',
      'templateType': 'PROMO',
      'title': 'Fish on Friday',
      'bodyText': 'From ten.',
      'mediaUrl': 'https://x.test/day.jpg',
    });
  });

  testWidgets('back goes one question back and keeps the words', (t) async {
    await showPage(t, _Shop(), const _Opener());
    await tapKey(t, 'open');
    await tapKey(t, 'day-next');
    await tapKey(t, 'day-next');
    await typeIn(t, 'day-title', 'Fish');
    await typeIn(t, 'day-words', 'Fresh');
    await tapKey(t, 'day-see');
    await t.binding.handlePopRoute();
    await settle(t);
    expect(find.text('Fish'), findsOneWidget);
    await t.binding.handlePopRoute();
    await settle(t);
    expect(byKey('day-choose'), findsOneWidget);
    await t.binding.handlePopRoute();
    await settle(t);
    expect(byKey('open'), findsOneWidget);
  });

  testWidgets('what is up is listed and can be taken down', (t) async {
    final shop = _Shop()
      ..ads = [
        _Shop.row('a1', 'Fish on Friday', const Duration(hours: 14)),
        _Shop.row('a2', 'New shoes', const Duration(minutes: 1, seconds: 30)),
      ];
    await showPage(t, shop, const NewsScreen(businessId: 'b1'));
    expect(find.text('14 hours left'), findsOneWidget);
    expect(find.text('1 minute left'), findsOneWidget);
    await tapKey(t, 'day-down-a1');
    expect(shop.said, isEmpty);
    await tapKey(t, 'day-down-yes');
    expect((shop.last.method, shop.last.path), ('DELETE', '/ad-posts/a1'));
    expect(byKey('day-a1'), findsNothing);
    expect(byKey('day-a2'), findsOneWidget);
  });

  testWidgets('who may only send news is not offered a picture', (t) async {
    await showPage(
      t,
      _Shop(owner: false, rights: const ['followers.broadcast']),
      const NewsScreen(businessId: 'b1'),
    );
    expect(byKey('news-write'), findsOneWidget);
    expect(byKey('day-new'), findsNothing);
  });

  test('an answer that names no picture is not a yes', () {
    expect(DayPicture.read(const {'success': true}), isNull);
  });

  testWidgets('large words on a small phone', (t) async {
    await showPage(
      t,
      _Shop()
        ..ads = [_Shop.row('a1', 'Fish on Friday', const Duration(hours: 1))],
      const NewsScreen(businessId: 'b1'),
      text: 2,
      size: const Size(320, 640),
    );
    expect(t.takeException(), isNull);
    await tapKey(t, 'day-new');
    expect(find.byType(SettingsPage), findsWidgets);
    expect(t.takeException(), isNull);
  });
}
