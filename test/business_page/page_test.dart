// "Your page" on the phone: the real page is shown, a tool changes it, nothing
// reaches a customer before the server confirmed it, and two people never write
// over each other unseen.

import 'package:azaman/business_page/page_data.dart';
import 'package:azaman/business_page/page_preview.dart';
import 'package:azaman/business_page/page_screen.dart';
import 'package:azaman/screens/marketplace/business_profile_screen.dart';
import 'package:azaman/screens/marketplace/storefront_frame.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';

const _lookbook = {
  'version': 1,
  'template': 'lookbook',
  'palette': 'brand',
  'heading': '',
  'selection': <String>[],
  'media': 'portrait',
  'density': 'airy',
  'showDescription': true,
};

class _Shop extends BusinessServer {
  _Shop({super.rights, super.owner, Json? kept, Json? live})
    : kept = kept ?? {'presentation': _lookbook},
      live = live ?? kept ?? {'presentation': _lookbook};

  @override
  String get kind => 'RETAIL';

  @override
  Json get facts => {'id': 'b1', 'bizId': 'BIZ-1', 'isVerified': true};

  Json kept;
  Json? live;
  int saves = 0;
  bool down = false;

  String get version => '2026-12-26T10:00:0$saves.000Z';

  static Json _good(String id, String name) => {
    'id': id,
    'businessProfileId': 'b1',
    'name': name,
    'slug': id,
    'priceUsdc': 6.5,
    'priceGhs': '42.00',
    'imageUrls': const <String>[],
    'isActive': true,
  };

  static final goods = [_good('p1', 'Linen shirt'), _good('p2', 'Straw bag')];

  Json _page(Json look) => {
    'themeId': 't1',
    'publishedAt': '2026-12-20T10:00:00Z',
    'layoutJson': {
      'tiles': [
        {'widgetId': 'hero'},
      ],
      'experience': look,
    },
  };

  @override
  Answer read(String path, Map<String, String> query) {
    if (down) return (503, {'success': false, 'message': 'We are resting.'});
    return switch (path) {
      '/storefront/me/experience' => (
        200,
        {
          'success': true,
          'data': {
            'category': kind,
            'blueprint': kept,
            'draftUpdatedAt': version,
          },
        },
      ),
      '/storefront/me/draft' => (200, {'success': true, 'data': _page(kept)}),
      '/storefront/me/published' => (
        200,
        {'success': true, 'data': live == null ? null : _page(live!)},
      ),
      '/business/BIZ-1' => (
        200,
        {
          'success': true,
          'business': {
            'id': 'b1',
            'bizId': 'BIZ-1',
            'businessName': 'Ours',
            'category': kind,
          },
        },
      ),
      '/business/BIZ-1/menu' => (
        200,
        {'success': true, 'sections': const <Json>[], 'uncategorised': goods},
      ),
      '/storefront/b1/products' => (
        200,
        {
          'success': true,
          'data': {'products': goods},
        },
      ),
      '/business/products/manage' => (
        200,
        {
          'success': true,
          'products': goods,
          'hasMore': false,
          'nextCursor': null,
        },
      ),
      _ => (404, {'success': false, 'message': 'Not here.'}),
    };
  }

  @override
  Answer act(String method, String path, Json body) {
    if (path.endsWith('/publish-safe')) {
      live = kept;
      saves++;
      return (200, {'success': true});
    }
    kept = {...body}..remove('expectedUpdatedAt');
    saves++;
    return (200, {'success': true, 'data': kept, 'draftUpdatedAt': version});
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
          builder: (_) => const BusinessPageScreen(businessId: 'b1'),
        ),
      ),
      child: const Text('Work'),
    ),
  );
}

Future<void> _open(WidgetTester t, _Shop s, {double text = 1}) async {
  await showPage(t, s, const _Opener(), text: text);
  await tapKey(t, 'open');
  await settle(t);
}

Future<void> _back(WidgetTester t) async {
  await t.binding.handlePopRoute();
  await settle(t);
}

/// The drawn page may keep timers of its own for a while.
Future<void> _close(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 30));
}

String _state(WidgetTester t) => t.widget<Text>(byKey('page-state')).data!;

SettingsButton _live(WidgetTester t) =>
    t.widget<SettingsButton>(byKey('page-live'));

BusinessProfileScreen _shown(WidgetTester t) =>
    t.widget<BusinessProfileScreen>(find.byType(BusinessProfileScreen));

void main() {
  group('the settings', () {
    test('what the phone does not know goes back untouched', () {
      final look = PageLook('RETAIL', {
        'presentation': {..._lookbook}
          ..['heading'] = 'Hello'
          ..['later'] = 7,
        'motionTempo': 'calm',
      });
      final next = look.wearing('drop').inColour('plum');
      final now = next.wire['presentation'] as Json;
      expect(next.wire['motionTempo'], 'calm');
      expect(now['later'], 7);
      expect(now['heading'], 'Hello');
      expect(now['template'], 'drop');
      expect(now['media'], 'square');
      expect(now['palette'], 'plum');
      // A part that is gone is named as gone, or the server would keep it.
      expect(next.wire.containsKey('components'), isTrue);
      expect(next.wire['components'], isNull);
    });

    test('a page made of parts knows which ready page it is', () {
      const bare = PageLook('RETAIL', {});
      final fashion = bare.from(pageBuilds['RETAIL']!.first);
      expect(fashion.madeFrom, 'fashion');
      expect(fashion.madeOnWeb, isFalse);
      expect(fashion.design, isNotNull);
      final own = fashion.withPart('cards', 'rows');
      expect(own.madeFrom, isNull);
      expect(own.design, isNotNull);
    });

    test('every ready page and every colour is one the app can draw', () {
      for (final MapEntry(key: kind, value: all) in pageLayouts.entries) {
        for (final l in all) {
          final look = PageLook(kind, const {}).wearing(l.key);
          expect(look.design, isNotNull, reason: '$kind ${l.key}');
          for (final c in pagePalettes.keys) {
            expect(look.inColour(c).design, isNotNull, reason: '${l.key} $c');
          }
        }
      }
      for (final MapEntry(key: kind, value: all) in pageBuilds.entries) {
        for (final b in all) {
          final look = PageLook(kind, const {}).from(b);
          for (final MapEntry(key: part, value: (_, choices))
              in pageParts.entries) {
            for (final c in choices.keys) {
              expect(
                look.withPart(part, c).design,
                isNotNull,
                reason: '$kind ${b.key} $part $c',
              );
            }
          }
        }
      }
    });
  });

  testWidgets('the real page is shown, and nothing to put live', (t) async {
    await _open(t, _Shop());
    expect(_state(t), 'This is what customers see.');
    expect(_live(t).onTap, isNull);
    expect(_shown(t).asPreview, isTrue);
    expect(_shown(t).publishedDesign!.template, 'lookbook');
    await _close(t);
  });

  testWidgets('a new look is seen by the owner first, then put live', (
    t,
  ) async {
    final shop = _Shop();
    await _open(t, shop);
    StorefrontFrame frame() =>
        t.widget<StorefrontFrame>(find.byType(StorefrontFrame));
    final cover = frame().headerBackground;
    expect(cover, isNotNull);
    expect(frame().namesStore, isTrue);
    await tapKey(t, 'page-look-drop');
    expect(_shown(t).publishedDesign!.template, 'drop');
    expect(frame().headerBackground, isNotNull);
    expect(frame().headerBackground, isNot(cover));
    expect(frame().namesStore, isTrue);
    expect(_state(t), 'Only you see this. It is not kept yet.');
    expect(shop.said, isEmpty);

    await tapKey(t, 'page-live');
    expect(shop.said, isEmpty);
    await tapKey(t, 'page-live-yes');
    expect(shop.said.map((s) => '${s.method} ${s.path}'), [
      'PUT /storefront/me/experience',
      'POST /storefront/me/publish-safe',
    ]);
    expect(
      shop.said.first.body['expectedUpdatedAt'],
      '2026-12-26T10:00:00.000Z',
    );
    expect(
      shop.said.last.body['expectedUpdatedAt'],
      '2026-12-26T10:00:01.000Z',
    );
    expect(_state(t), 'This is what customers see.');
    expect(_live(t).onTap, isNull);
    await _close(t);
  });

  testWidgets('leaving with changes keeps them for later', (t) async {
    final shop = _Shop();
    await _open(t, shop);
    await tapKey(t, 'page-tool-colour');
    await tapKey(t, 'page-colour-plum');
    await _back(t);
    await tapKey(t, 'page-keep');
    expect(find.byType(BusinessPageScreen), findsNothing);
    expect(shop.said.single.path, '/storefront/me/experience');
    expect((shop.kept['presentation'] as Json)['palette'], 'plum');

    await tapKey(t, 'open');
    await settle(t);
    expect(_state(t), 'Kept for later. Customers still see the old look.');
    expect(_live(t).onTap, isNotNull);
    await _close(t);
  });

  testWidgets('or throws them away, and says nothing to the server', (t) async {
    final shop = _Shop();
    await _open(t, shop);
    await tapKey(t, 'page-look-drop');
    await _back(t);
    await tapKey(t, 'page-throw');
    expect(find.byType(BusinessPageScreen), findsNothing);
    expect(shop.said, isEmpty);
    await _close(t);
  });

  testWidgets('somebody else changed it: nothing goes live, the newest opens', (
    t,
  ) async {
    final shop = _Shop();
    await _open(t, shop);
    await tapKey(t, 'page-look-drop');
    shop
      ..refuse = (409, 'DRAFT_CHANGED', 'The draft changed.')
      ..kept = {
        'presentation': {..._lookbook, 'template': 'aisles'},
      }
      ..saves = 5;
    await tapKey(t, 'page-live');
    await tapKey(t, 'page-live-yes');
    expect(find.text('Somebody else changed this page'), findsOneWidget);
    expect(shop.said, hasLength(1));
    await tapKey(t, 'page-newest');
    expect(_shown(t).publishedDesign!.template, 'aisles');
    expect(_live(t).onTap, isNotNull);
    await _close(t);
  });

  testWidgets('a page made on the computer is not put away unasked', (t) async {
    final made = const PageLook(
      'RETAIL',
      {},
    ).from(pageBuilds['RETAIL']!.first).withPart('cards', 'rows');
    final shop = _Shop(kept: made.all);
    await _open(t, shop);
    await tapKey(t, 'page-look-drop');
    expect(find.text('Change to a ready page?'), findsOneWidget);
    await t.tap(find.text('Keep my page'));
    await settle(t);
    expect(_state(t), 'This is what customers see.');
    await tapKey(t, 'page-look-drop');
    await tapKey(t, 'page-replace');
    expect(_shown(t).publishedDesign!.template, 'drop');
    await _close(t);
  });

  testWidgets('words and what stands first come back from their questions', (
    t,
  ) async {
    await _open(t, _Shop());
    await tapKey(t, 'page-tool-words');
    await tapKey(t, 'page-words');
    await t.enterText(
      find.descendant(
        of: byKey('page-heading'),
        matching: find.byType(EditableText),
      ),
      '  New   in  ',
    );
    await tapKey(t, 'page-heading-done');
    expect(_shown(t).publishedDesign!.heading, 'New in');

    await tapKey(t, 'page-tool-first');
    await tapKey(t, 'page-first');
    await tapKey(t, 'page-first-p2');
    await tapKey(t, 'page-first-p1');
    await tapKey(t, 'page-first-done');
    expect(_shown(t).publishedDesign!.selection, ['p2', 'p1']);
    await _close(t);
  });

  testWidgets('a tap fills the screen, back brings the tools', (t) async {
    await _open(t, _Shop());
    final small = t.getSize(find.byType(PageGlass)).width;
    await t.tapAt(t.getCenter(find.byType(PageGlass)));
    await settle(t);
    expect(t.getSize(find.byType(PageGlass)).width, greaterThan(small));
    expect(find.byType(BusinessPageScreen), findsOneWidget);
    await _back(t);
    expect(t.getSize(find.byType(PageGlass)).width, small);
    expect(find.byType(BusinessPageScreen), findsOneWidget);
    await _close(t);
  });

  testWidgets('who does not look after the page is told so', (t) async {
    await _open(t, _Shop(owner: false, rights: const ['orders.view']));
    expect(find.textContaining('Ask the owner'), findsOneWidget);
    expect(find.byType(PageGlass), findsNothing);
    await _close(t);
  });

  testWidgets('a server at rest gives a way to try again', (t) async {
    final shop = _Shop()..down = true;
    await _open(t, shop);
    expect(find.byType(PageGlass), findsNothing);
    shop.down = false;
    await t.tap(find.text('Try again'));
    await settle(t);
    expect(find.byType(PageGlass), findsOneWidget);
    await _close(t);
  });

  for (final text in [1.3, 2.0]) {
    testWidgets('fits with words $text times as large', (t) async {
      await _open(t, _Shop(), text: text);
      for (final tool in ['colour', 'words', 'pictures', 'first', 'look']) {
        await tapKey(t, 'page-tool-$tool');
        expect(t.takeException(), isNull, reason: tool);
      }
      await _close(t);
    });
  }
}
