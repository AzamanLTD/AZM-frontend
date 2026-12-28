// =============================================================================
// AZAMAN — BUSINESS RESULT CARD: Workstream D acceptance suite
//
// Pins the redesigned marketplace discovery card:
//   • the avatar is a SQUIRCLE (rounded square, ~22% radius), flat — no
//     shadow, no glow, no category ring — and the primary category sits
//     on the label as a tag beside the name
//   • the rectangular body opens the business directly through the canonical
//     /business/:bizId route — NO inline accordion/dropdown expansion
//   • tapping the avatar opens the actions panel (follow / bookmark /
//     rate-and-review) wired to the REAL contracts — no fake success
//   • the bookmark control is REMOVED from the card body (it lives in the
//     panel now)
//   • body text never collides with the avatar or its notch
//   • the card never overflows at 320/360/390dp, at 1.4× text scale,
//     in light and dark themes
//   • no guessed secondary-offering icons render (the BusinessProfile DTO
//     has no authoritative offerings field — the gap is documented in the
//     PR, and the card must not invent one)
// =============================================================================

import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/models/business_models.dart';
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/marketplace/business_result_card.dart';
import 'package:azaman/screens/marketplace/leave_review_sheet.dart';
import 'package:hugeicons_pro/hugeicons.dart';

http.Response _json(int status, Map<String, dynamic> body) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

// The fake backend: the REAL endpoints the panel uses, keyed by the
// CANONICAL BusinessProfile.id ('bp-1') — the display 'BIZ-1' code is a
// route parameter for /business/:bizId only and must never reach a
// follow/bookmark/recommendation-feedback contract.
const kCanonicalId = 'bp-1';

class _RecordingClient extends ApiClient {
  final List<String> calls = [];
  bool following = false;
  bool bookmarked = false;
  bool showLess = false;
  bool followCheckFails = false;
  Completer<bool>? confirmFollow;
  bool showLessCheckFails = false;

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    calls.add('GET $endpoint');
    if (endpoint == '/follows/check/$kCanonicalId' && !followCheckFails) {
      return _json(200, {'success': true, 'isFollowing': following});
    }
    if (endpoint == '/recommendation-feedback/check/$kCanonicalId') {
      if (showLessCheckFails) return _json(500, {'success': false});
      return _json(200, {'success': true, 'applied': showLess});
    }
    if (endpoint.startsWith('/bookmarks')) {
      return _json(200, {
        'success': true,
        'total': bookmarked ? 1 : 0,
        'bookmarks': bookmarked
            ? [
                {
                  'businessProfileId': kCanonicalId,
                  'businessName': 'Palm Court Kitchen',
                  'category': 'FOOD_BEVERAGE',
                  'savedAt': '2026-10-25T10:00:00.000Z',
                },
              ]
            : [],
      });
    }
    if (endpoint == '/bookmarks/check/$kCanonicalId') {
      return _json(200, {'success': true, 'bookmarked': bookmarked});
    }
    return _json(404, {'success': false});
  }

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    calls.add('POST $endpoint ${body['businessProfileId'] ?? ''}');
    if (endpoint == '/follows') {
      following = await (confirmFollow?.future ?? Future.value(true));
      return _json(201, {'success': following});
    }
    if (endpoint == '/recommendation-feedback') {
      showLess = true;
      return _json(201, {
        'success': true,
        'state': 'SHOW_LESS',
        'alreadyApplied': false,
        'appliedAt': '2026-10-25T11:00:00.000Z',
      });
    }
    if (endpoint == '/bookmarks') {
      bookmarked = true;
      return _json(201, {
        'success': true,
        'state': 'BOOKMARKED',
        'alreadyBookmarked': false,
        'bookmark': {
          'businessProfileId': kCanonicalId,
          'savedAt': '2026-10-25T12:00:00.000Z',
        },
      });
    }
    return _json(404, {'success': false});
  }

  @override
  Future<http.Response> delete(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    calls.add('DELETE $endpoint');
    if (endpoint == '/follows/$kCanonicalId') {
      following = false;
      return _json(200, {'success': true});
    }
    if (endpoint == '/recommendation-feedback/$kCanonicalId') {
      showLess = false;
      return _json(200, {'success': true, 'state': 'NONE', 'removed': true});
    }
    if (endpoint == '/bookmarks/$kCanonicalId') {
      bookmarked = false;
      return _json(200, {
        'success': true,
        'state': 'NOT_BOOKMARKED',
        'removed': true,
      });
    }
    return _json(404, {'success': false});
  }
}

class _RouteRecorder extends NavigatorObserver {
  final routes = <String>[];
  @override
  void didPush(Route route, Route? previous) {
    final name = route.settings.name;
    if (name != null) routes.add(name);
    super.didPush(route, previous);
  }
}

BusinessProduct _product(String name) => BusinessProduct(
  id: name.toLowerCase().replaceAll(' ', '-'),
  businessProfileId: 'bp-1',
  name: name,
  slug: name.toLowerCase().replaceAll(' ', '-'),
  priceUsdc: 12,
  totalRevenue: 0,
  imageUrls: const [],
  isActive: true,
  totalOrders: 5,
);

BusinessProfile _business({
  String category = 'FOOD_BEVERAGE',
  List<String> offeredCategories = const [],
}) => BusinessProfile(
  offeredCategories: offeredCategories,
  id: 'bp-1',
  bizId: 'BIZ-1',
  businessName: 'Palm Court Kitchen',
  category: category,
  description: 'Jollof and grilled tilapia, Legon',
  isVerified: true,
  isSuspended: false,
  kybStatus: 'VERIFIED',
  totalEscrows: 4,
  completedEscrows: 4,
  userId: 1,
  totalVolume: 100,
  averageRating: 4.7,
  username: 'palm-court',
  reviewCount: 12,
  products: [_product('Jollof Plate')],
);

GoRouter _router(NavigatorObserver obs, {Widget? home}) => GoRouter(
  initialLocation: '/',
  observers: [obs],
  routes: [
    GoRoute(
      path: '/',
      builder: (c, s) => Scaffold(body: home ?? const SizedBox.shrink()),
    ),
    GoRoute(
      path: '/business/:bizId',
      builder: (c, s) =>
          Scaffold(body: Text('biz-${s.pathParameters['bizId']}')),
    ),
  ],
);

Future<void> _pumpCard(
  WidgetTester tester,
  BusinessProfile business, {
  ApiClient? client,
  double? width,
  double textScale = 1.0,
  Brightness brightness = Brightness.dark,
  NavigatorObserver? observer,
}) async {
  SharedPreferences.setMockInitialValues({});
  final obs = observer ?? _RouteRecorder();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (client != null) apiClientProvider.overrideWithValue(client),
      ],
      child: MaterialApp.router(
        routerConfig: _router(
          obs,
          home: BusinessResultCard(business: business, distanceKm: 2.4),
        ),
        theme: ThemeData(fontFamily: 'Roboto', brightness: brightness),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            size: width != null
                ? Size(width, 800)
                : MediaQuery.of(context).size,
          ),
          child: child!,
        ),
      ),
    ),
  );
  await tester.pump();
}

/// The avatar's FULL ACTION PANEL opens on press-and-hold now — the
/// plain tap belongs to the persistent liquid dial (Workstream A PR-A).
Future<void> _holdForPanel(WidgetTester tester) async {
  final gesture = await tester.startGesture(
    tester.getCenter(find.byKey(const ValueKey('business-avatar-BIZ-1'))),
  );
  await tester.pump(kLongPressTimeout + const Duration(milliseconds: 1));
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('business result card — Workstream D', () {
    testWidgets('the avatar is a squircle (rounded square, ~22% radius), '
        'larger than the old 56dp circle, with no circle clip', (tester) async {
      await _pumpCard(tester, _business());

      final avatar = find.byKey(const ValueKey('business-avatar-BIZ-1'));
      expect(avatar, findsOneWidget);
      final rect = tester.getRect(avatar);
      expect(rect.width, closeTo(rect.height, 0.5), reason: 'square box');
      expect(rect.width, greaterThan(56), reason: 'a bit bigger than before');

      final clip = tester.widget<ClipRRect>(
        find.byKey(const ValueKey('business-avatar-shape-BIZ-1')),
      );
      final radius = (clip.borderRadius as BorderRadius).topLeft.x;
      expect(
        radius / kBusinessAvatarDiameter,
        closeTo(0.22, 0.02),
        reason: 'squircle corner, not a circle',
      );
      expect(
        find.descendant(of: avatar, matching: find.byType(ClipOval)),
        findsNothing,
        reason: 'the circular profile is gone',
      );
      // No category ring: the avatar's only possible ring is the story
      // ring, and this fixture has no active story.
      expect(
        find.byKey(const ValueKey('business-story-ring-BIZ-1')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('business-avatar-badge-BIZ-1')),
        findsNothing,
        reason: 'the category moved from the avatar badge to the label',
      );
    });

    testWidgets('the card is flat: no BoxShadow, no elevation, no '
        'category glow anywhere in it', (tester) async {
      await _pumpCard(tester, _business());

      final card = find.byType(BusinessResultCard);
      for (final box in tester.widgetList<DecoratedBox>(
        find.descendant(of: card, matching: find.byType(DecoratedBox)),
      )) {
        final deco = box.decoration;
        if (deco is BoxDecoration) {
          expect(deco.boxShadow, anyOf(isNull, isEmpty));
          expect(deco.gradient, isNull, reason: 'no category glow tint');
        }
      }
      for (final c in tester.widgetList<Container>(
        find.descendant(of: card, matching: find.byType(Container)),
      )) {
        final deco = c.decoration;
        if (deco is BoxDecoration) {
          expect(deco.boxShadow, anyOf(isNull, isEmpty));
        }
      }
      expect(
        find.descendant(of: card, matching: find.byType(PhysicalShape)),
        findsNothing,
        reason: 'no elevation shadow under the card',
      );
      expect(
        find.descendant(of: card, matching: find.byType(PhysicalModel)),
        findsNothing,
      );
    });

    testWidgets('the primary category is an icon-only mark right after the '
        'name, inside the card body, with a screen-reader label', (
      tester,
    ) async {
      await _pumpCard(tester, _business());

      final tag = find.byKey(const ValueKey('business-category-tag-BIZ-1'));
      expect(tag, findsOneWidget);
      // Icon only: no category word, no pill background.
      expect(
        find.descendant(of: tag, matching: find.byType(Text)),
        findsNothing,
      );
      expect(find.text('Restaurants'), findsNothing);
      expect(
        find.descendant(of: tag, matching: find.byType(Container)),
        findsNothing,
      );
      expect(
        find.descendant(
          of: tag,
          matching: find.byIcon(HugeIconsStroke.restaurant01),
        ),
        findsOneWidget,
      );
      final semantics = tester.widget<Semantics>(
        find.descendant(of: tag, matching: find.byType(Semantics)).first,
      );
      expect(semantics.properties.label, 'Category: Restaurants');
      // About the name's cap height.
      expect(tester.getSize(tag).height, inInclusiveRange(11, 15));
      // Inside the label (the tappable card body), not on the avatar.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('business-card-body-BIZ-1')),
          matching: tag,
        ),
        findsOneWidget,
      );
      // Right after the name, on the same line.
      final name = tester.getRect(find.text('Palm Court Kitchen'));
      final tagRect = tester.getRect(tag);
      expect(tagRect.left, greaterThanOrEqualTo(name.right));
      expect(tagRect.left - name.right, lessThan(8));
      expect((tagRect.center.dy - name.center.dy).abs(), lessThan(3));
    });

    testWidgets('no "Open" status line and no green dot on the card, even '
        'when real operating hours are known', (tester) async {
      await _pumpCard(
        tester,
        const BusinessProfile(
          id: 'bp-1',
          bizId: 'BIZ-1',
          businessName: 'Palm Court Kitchen',
          category: 'FOOD_BEVERAGE',
          isVerified: true,
          isSuspended: false,
          kybStatus: 'VERIFIED',
          totalEscrows: 0,
          completedEscrows: 0,
          userId: 1,
          totalVolume: 0,
          averageRating: 0,
          username: 'palm-court',
          locations: [
            BusinessLocation(
              id: 'loc-1',
              businessProfileId: 'bp-1',
              label: 'Main',
              address: 'Legon',
              latitude: 5.65,
              longitude: -0.18,
              galleryUrls: [],
              isPrimary: true,
              isActive: true,
              operatingHours: {
                'mon': '0:00-23:59',
                'tue': '0:00-23:59',
                'wed': '0:00-23:59',
                'thu': '0:00-23:59',
                'fri': '0:00-23:59',
                'sat': '0:00-23:59',
                'sun': '0:00-23:59',
              },
            ),
          ],
        ),
      );
      for (final word in ['Open', 'Closed', 'Closing soon']) {
        expect(find.text(word), findsNothing);
      }
      final card = find.byType(BusinessResultCard);
      for (final c in tester.widgetList<Container>(
        find.descendant(of: card, matching: find.byType(Container)),
      )) {
        final deco = c.decoration;
        if (deco is BoxDecoration && deco.shape == BoxShape.circle) {
          expect(
            deco.color,
            isNot(Colors.green),
            reason: 'no green status dot',
          );
        }
      }
    });

    testWidgets('no band or frame around the logo: the card is a plain '
        'rounded rectangle and the logo sits directly on it', (tester) async {
      await _pumpCard(tester, _business());
      final card = find.byType(BusinessResultCard);
      expect(
        find.descendant(of: card, matching: find.byType(ClipPath)),
        findsNothing,
        reason: 'no cut-out around the avatar',
      );
      final surface = find.byKey(const ValueKey('business-card-surface-BIZ-1'));
      expect(tester.widget(surface), isA<ClipRRect>());
      final cardRect = tester.getRect(surface);
      final logo = tester.getRect(
        find.byKey(const ValueKey('business-avatar-shape-BIZ-1')),
      );
      expect(cardRect.contains(logo.topLeft), isTrue);
      expect(cardRect.contains(logo.bottomRight), isTrue);
      // No ring at all without an active story.
      expect(
        find.byKey(const ValueKey('business-story-ring-BIZ-1')),
        findsNothing,
      );
    });

    testWidgets('tapping the body navigates to the canonical business '
        'route — the card never expands into an accordion', (tester) async {
      final recorder = _RouteRecorder();
      await _pumpCard(tester, _business(), observer: recorder);

      await tester.tap(find.byKey(const ValueKey('business-card-body-BIZ-1')));
      await tester.pumpAndSettle();

      expect(
        recorder.routes.any((r) => r.startsWith('/business/')),
        isTrue,
        reason: 'the body pushes the canonical business route',
      );
      // The routed screen receives the real bizId through the path
      // parameter — the canonical /business/:bizId contract end to end.
      expect(find.text('biz-BIZ-1'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('business-card-expanded-BIZ-1')),
        findsNothing,
        reason: 'no inline accordion/dropdown state exists',
      );
    });

    testWidgets('holding the avatar opens the actions panel with '
        'follow, bookmark and rate-and-review', (tester) async {
      final client = _RecordingClient();
      await _pumpCard(tester, _business(), client: client);

      await _holdForPanel(tester);

      expect(
        find.byKey(const ValueKey('business-action-follow')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('business-action-bookmark')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('business-action-review')),
        findsOneWidget,
      );

      // The follow row checked the REAL contract on open.
      expect(client.calls, contains('GET /follows/check/$kCanonicalId'));
    });

    testWidgets('a pending or refused follow keeps the original action', (
      tester,
    ) async {
      final client = _RecordingClient()..confirmFollow = Completer<bool>();
      await _pumpCard(tester, _business(), client: client);
      await _holdForPanel(tester);
      await tester.tap(find.byKey(const ValueKey('business-action-follow')));
      await tester.pump();
      expect(find.text('Follow'), findsOneWidget);
      expect(find.text('Unfollow'), findsNothing);
      client.confirmFollow!.complete(false);
      await tester.pumpAndSettle();
      expect(find.text('Follow'), findsOneWidget);
      expect(find.text('Unfollow'), findsNothing);
      expect(
        client.calls.where((path) => path.startsWith('POST /follows')),
        hasLength(1),
      );
    });

    testWidgets('the panel follow action posts the real follow and the '
        'row reflects the new state', (tester) async {
      final client = _RecordingClient()..following = false;
      await _pumpCard(tester, _business(), client: client);

      await _holdForPanel(tester);

      await tester.tap(find.byKey(const ValueKey('business-action-follow')));
      await tester.pumpAndSettle();

      expect(
        client.calls,
        contains('POST /follows $kCanonicalId'),
        reason:
            'follow goes through POST /follows keyed by the '
            'canonical BusinessProfile.id — the display BIZ- code '
            '404s against findUnique({ where: { id } })',
      );
      expect(
        find.text('Unfollow'),
        findsOneWidget,
        reason: 'the row reflects the real toggled state',
      );
    });

    testWidgets('the panel bookmark action toggles the real saved set', (
      tester,
    ) async {
      final client = _RecordingClient();
      await _pumpCard(tester, _business(), client: client);

      await _holdForPanel(tester);

      expect(
        find.text('Bookmark'),
        findsOneWidget,
        reason: 'the business starts unsaved',
      );
      await tester.tap(find.byKey(const ValueKey('business-action-bookmark')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      // The durable seam: the toggle rode POST /bookmarks with the
      // canonical id, and the row reflects the server-confirmed state.
      expect(
        client.calls,
        contains('POST /bookmarks $kCanonicalId'),
        reason:
            'the bookmark toggle rode the durable server '
            'contract keyed by the canonical id',
      );
      expect(
        find.text('Remove bookmark'),
        findsOneWidget,
        reason: 'the row reflects the server-confirmed bookmark',
      );
    });

    testWidgets('the panel show-less row appears only after the real '
        'check succeeds and apply rides the contract', (tester) async {
      final client = _RecordingClient();
      await _pumpCard(tester, _business(), client: client);

      await _holdForPanel(tester);

      // The check ran on open; the row is honest absence before it.
      expect(
        client.calls,
        contains('GET /recommendation-feedback/check/$kCanonicalId'),
      );
      expect(
        find.byKey(const ValueKey('business-action-show-less')),
        findsOneWidget,
      );
      expect(find.text('Show less like this'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('business-action-show-less')));
      await tester.pumpAndSettle();

      expect(
        client.calls,
        contains('POST /recommendation-feedback $kCanonicalId'),
        reason: 'apply rides the real contract with the canonical id',
      );
      expect(
        find.text('Undo "show less like this"'),
        findsOneWidget,
        reason: 'the row reflects the durable SHOW_LESS state',
      );

      // Undo restores NONE — idempotent removal, canonical id again.
      await tester.tap(find.byKey(const ValueKey('business-action-show-less')));
      await tester.pumpAndSettle();
      expect(
        client.calls,
        contains('DELETE /recommendation-feedback/$kCanonicalId'),
      );
      expect(find.text('Show less like this'), findsOneWidget);
    });

    testWidgets('a failed show-less check renders NO row (honest '
        'absence)', (tester) async {
      final client = _RecordingClient()..showLessCheckFails = true;
      await _pumpCard(tester, _business(), client: client);

      await _holdForPanel(tester);

      expect(
        client.calls,
        contains('GET /recommendation-feedback/check/$kCanonicalId'),
      );
      expect(
        find.byKey(const ValueKey('business-action-show-less')),
        findsNothing,
        reason:
            'a failed check must never offer an affordance '
            'whose state is unknown',
      );
    });

    testWidgets('the avatar bookmark badge reflects the AUTHORITATIVE '
        'server bookmark state, not the device wishlist', (tester) async {
      final client = _RecordingClient()..bookmarked = true;
      await _pumpCard(tester, _business(), client: client);

      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('business-avatar-bookmark-BIZ-1')),
        findsOneWidget,
        reason: 'the badge is drawn from the hydrated server list',
      );
    });

    testWidgets('SEPARATION: an avatar tap NEVER navigates to the '
        'business route, and a body tap NEVER opens the action panel', (
      tester,
    ) async {
      final recorder = _RouteRecorder();
      await _pumpCard(
        tester,
        _business(),
        observer: recorder,
        client: _RecordingClient(),
      );

      // Avatar tap: panel opens, and the body route callback is NOT fired.
      await _holdForPanel(tester);
      expect(
        recorder.routes.where((r) => r.startsWith('/business/')),
        isEmpty,
        reason:
            'the avatar opens the action panel; it must never '
            'navigate to the business route as well',
      );

      // Close the panel, then body tap: route fires, no panel appears.
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('business-card-body-BIZ-1')));
      await tester.pumpAndSettle();
      expect(
        recorder.routes.any((r) => r.startsWith('/business/')),
        isTrue,
        reason: 'the body navigates',
      );
      expect(
        find.byKey(const ValueKey('business-action-follow')),
        findsNothing,
        reason: 'the body tap must not have opened the action panel',
      );
    });

    testWidgets('the panel review action opens the REAL LeaveReviewSheet '
        'with this business', (tester) async {
      await _pumpCard(tester, _business(), client: _RecordingClient());

      await _holdForPanel(tester);
      await tester.tap(find.byKey(const ValueKey('business-action-review')));
      await tester.pumpAndSettle();

      expect(
        find.byType(LeaveReviewSheet),
        findsOneWidget,
        reason: 'review routes to the real review sheet — no stub',
      );
    });

    testWidgets('no bookmark control renders on the card body itself', (
      tester,
    ) async {
      await _pumpCard(tester, _business());

      final body = find.byKey(const ValueKey('business-card-body-BIZ-1'));
      expect(
        find.descendant(
          of: body,
          matching: find.byIcon(HugeIconsSolid.bookmark01),
        ),
        findsNothing,
        reason: 'bookmark moved into the avatar action panel',
      );
      expect(
        find.descendant(
          of: body,
          matching: find.byIcon(HugeIconsStroke.bookmark01),
        ),
        findsNothing,
      );
    });

    testWidgets('body text never collides with the avatar or its notch', (
      tester,
    ) async {
      await _pumpCard(tester, _business());

      final avatar = tester.getRect(
        find.byKey(const ValueKey('business-avatar-BIZ-1')),
      );
      final name = tester.getRect(find.text('Palm Court Kitchen'));

      expect(
        name.left >= avatar.right - 1,
        isTrue,
        reason: 'the name row starts clear of the avatar',
      );
    });

    testWidgets('no guessed secondary-offering icons render when the DTO '
        'carries no offerings field', (tester) async {
      await _pumpCard(tester, _business(category: 'HOSPITALITY'));

      // A hotel with NO authoritative food data must NOT render a
      // restaurant icon beside its name.
      expect(find.byIcon(HugeIconsStroke.restaurant01), findsNothing);
      expect(find.byIcon(HugeIconsStroke.restaurant01), findsNothing);
    });

    testWidgets('the category tag names the PRIMARY category only, and '
        'the screen-reader label still says it', (tester) async {
      await _pumpCard(tester, _business(category: 'HOSPITALITY'));

      // Icon only: the category word is never printed on the card.
      expect(find.text('Hotels'), findsNothing);
      expect(find.text('Restaurants'), findsNothing);

      final semantics = find.bySemanticsLabel(RegExp('Hotels'));
      expect(semantics, findsWidgets);
    });

    testWidgets('the category tag icon is accurate for the category', (
      tester,
    ) async {
      await _pumpCard(tester, _business(category: 'HOSPITALITY'));
      // Scoped to the TAG: the avatar placeholder legitimately renders the
      // same category icon, so the tag key is the precise target.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('business-category-tag-BIZ-1')),
          matching: find.byIcon(HugeIconsStroke.hotel01),
        ),
        findsOneWidget,
      );

      // And no additional-offering icon renders when none are declared.
      expect(find.byIcon(HugeIconsStroke.restaurant01), findsNothing);
    });

    testWidgets('Workstream D: offering icons render ONLY from declared '
        'offeredCategories data', (tester) async {
      await _pumpCard(
        tester,
        _business(
          category: 'HOSPITALITY',
          offeredCategories: const ['FOOD_BEVERAGE'],
        ),
      );

      // Declared offering → the chip icon renders (declared, not inferred:
      // the fixture's primary is HOSPITALITY, so a restaurant icon can only
      // come from offeredCategories).
      expect(find.byIcon(HugeIconsStroke.restaurant01), findsOneWidget);
      // The PRIMARY category icon renders in the name tag (plus the
      // avatar placeholder's copy), not as an offering chip: exactly two,
      // both owned by the primary HOSPITALITY identity.
      expect(find.byIcon(HugeIconsStroke.hotel01), findsNWidgets(2));
    });

    testWidgets('Workstream D REGRESSION: a LEGACY payload repeating the '
        'primary category in offeredCategories never renders it twice', (
      tester,
    ) async {
      await _pumpCard(
        tester,
        _business(
          category: 'HOSPITALITY',
          // Malformed/legacy shape: the primary (HOSPITALITY) repeats
          // inside the additional-offerings list alongside a genuine
          // additional offering. The backend now rejects this shape, but
          // the card must still defend against records written before
          // the contract tightened (additive defense, not trust).
          offeredCategories: const [
            'HOSPITALITY',
            'FOOD_BEVERAGE',
            'HOSPITALITY',
          ],
        ),
      );

      // The PRIMARY category renders exactly twice: once in the name tag
      // + once in the placeholder copy — NEVER as an offering chip.
      expect(find.byIcon(HugeIconsStroke.hotel01), findsNWidgets(2));
      // The genuine additional offering still renders its chip.
      expect(find.byIcon(HugeIconsStroke.restaurant01), findsOneWidget);
      // The semantics utterance mirrors the visual: primary spoken once,
      // the additional offering listed — no 'Hospitality' in the
      // also-offers section.
      final semantics = find.bySemanticsLabel(
        RegExp('also offers.*Restaurant'),
      );
      expect(semantics, findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('also offers.*Hospitality')),
        findsNothing,
      );
    });

    testWidgets('Workstream D: an EMPTY offeredCategories list renders no '
        'chips and no fake icons', (tester) async {
      await _pumpCard(
        tester,
        _business(category: 'HOSPITALITY', offeredCategories: const []),
      );

      // Nothing inferred: no restaurant chip for a hotel with no declared
      // food offering, no generic fallback chip for an empty list.
      expect(find.byIcon(HugeIconsStroke.restaurant01), findsNothing);
      expect(find.byIcon(HugeIconsStroke.dashboardSquare01), findsNothing);
    });

    testWidgets('Workstream D: offering chips cap at 3 with a +N counter', (
      tester,
    ) async {
      await _pumpCard(
        tester,
        _business(
          category: 'RETAIL',
          offeredCategories: const [
            'FOOD_BEVERAGE',
            'LOGISTICS',
            'EDUCATION',
            'TECHNOLOGY',
          ],
        ),
      );

      expect(find.byIcon(HugeIconsStroke.restaurant01), findsOneWidget);
      expect(find.byIcon(HugeIconsStroke.bus01), findsOneWidget);
      expect(find.byIcon(HugeIconsStroke.mortarboard01), findsOneWidget);
      // The 4th offering is counted, not drawn.
      expect(find.byIcon(HugeIconsStroke.laptop), findsNothing);
      expect(find.text('+1'), findsOneWidget);
    });

    testWidgets('Workstream D: the card announces offerings in ONE '
        'semantics utterance (also offers …)', (tester) async {
      await _pumpCard(
        tester,
        _business(
          category: 'HOSPITALITY',
          offeredCategories: const ['FOOD_BEVERAGE', 'LOGISTICS'],
        ),
      );

      // The body's single semantics node carries name + primary category +
      // declared offerings in one coherent utterance (the chips themselves
      // are visual-only; the body excludes descendant semantics).
      expect(
        find.bySemanticsLabel(
          'Open Palm Court Kitchen, Hotels, also offers Restaurants, Transit',
        ),
        findsOneWidget,
      );
    });

    for (final width in const [320.0, 360.0, 390.0]) {
      testWidgets('no overflow at ${width}dp (dark, 1.0× text)', (
        tester,
      ) async {
        await _pumpCard(tester, _business(), width: width);
        expect(
          tester.takeException(),
          isNull,
          reason: 'the card lays out cleanly at $width dp',
        );
        expect(
          find.byKey(const ValueKey('business-card-body-BIZ-1')),
          findsOneWidget,
        );
      });

      testWidgets('no overflow at ${width}dp (light, 1.4× text)', (
        tester,
      ) async {
        await _pumpCard(
          tester,
          _business(),
          width: width,
          textScale: 1.4,
          brightness: Brightness.light,
        );
        expect(
          tester.takeException(),
          isNull,
          reason: 'large text stays clean at $width dp',
        );
        expect(
          find.byKey(const ValueKey('business-card-body-BIZ-1')),
          findsOneWidget,
        );
      });
    }
  });
}
