// The assistant may only offer places that exist in the app's own route table,
// must never repeat what is in an address, and must read a request the way the
// member meant it.
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:azaman/assistant/assistant_actions.dart';
import 'package:azaman/launch/launch_edition.dart' show launchFeatureForPath;
import 'package:azaman/router/app_router.dart' show createAppRouter;

/// A request for every place the assistant knows, and where it must lead.
const _requests = <String, String>{
  'take me home': '/home',
  'open the marketplace': '/business-market',
  'I am hungry': '/business-market?category=FOOD_BEVERAGE',
  'book a table': '/business-market?category=FOOD_BEVERAGE',
  'I need new shoes': '/business-market?category=RETAIL',
  'find a hotel in Kumasi': '/business-market?category=HOSPITALITY',
  'bus to Tamale': '/marketplace/transit',
  'where can I buy petrol?': '/business-market',
  'find a business': '/business/search',
  'my saved restaurants': '/biz/saved',
  'open my cart': '/biz/cart',
  'Where is my order?': '/bookings',
  'where is my food order': '/bookings',
  'my bus ticket': '/bookings?tab=trips',
  'my hotel booking': '/bookings?tab=reservations',
  'show my invoices': '/bookings?tab=bills',
  'loyalty cards': '/loyalty-cards',
  'stores near me': '/nearby',
  'nearby settings': '/nearby/preferences',
  'open my messages': '/friends',
  'post a story': '/story-camera',
  'story highlights': '/story-highlights',
  'who can see my stories?': '/close-friends',
  'open work': '/worker',
  'when is my next shift': '/worker/shifts',
  'can I swap my shift': '/worker/swaps',
  'who are my colleagues': '/worker/team',
  'I need a day off': '/worker/time-off',
  'show my payslip': '/worker/payroll',
  'work feedback': '/worker/feedback',
  'notifications': '/notifications',
  'notification settings': '/notification-preferences',
  'turn on dark mode': '/settings',
  'my profile photo': '/profile',
  'login history': '/account/activity',
  'show transactions': '/transactions',
  'how much did I spend': '/spending-insights',
  'payment records': '/payment-requests',
  'search the app': '/search',
};

const _beforeSignIn = [
  '/',
  '/intro',
  '/welcome',
  '/login',
  '/onboarding',
  '/verify-phone',
  '/force-update',
  '/request/abc',
  '/susu/invite/abc',
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final home = assistantPageFor('/home');

  late List<String> routes;
  setUpAll(() {
    final router = createAppRouter();
    addTearDown(router.dispose);
    routes = router.configuration.routes
        .whereType<GoRoute>()
        .map((r) => r.path)
        .toList();
  });

  /// Every action reachable from a page or from a request.
  Set<AssistantAction> allActions() => {
    for (final route in routes)
      ...assistantPageFor(route.replaceAll(RegExp(r':\w+'), 'x')).actions,
    for (final request in _requests.keys) ?matchAssistantAction(request, home),
  };

  group('actions', () {
    test('lead only to fixed pages in the route table', () {
      final actions = allActions();
      expect(actions, isNotEmpty);
      for (final action in actions) {
        expect(
          routes,
          contains(Uri.parse(action.path).path),
          reason: action.label,
        );
        expect(action.path, isNot(contains(':')));
        expect(action.label.trim(), isNotEmpty);
        expect(action.description.trim(), isNotEmpty);
      }
    });

    test('never offer waiting, destructive or management pages', () {
      const forbidden = {
        '/account/delete',
        '/worker/ewa',
        '/business/register',
        '/business/notifications',
        '/business-market/dashboard',
        '/marketplace/business/checkin',
        '/marketplace/business/trips',
        '/presence/verify',
        '/storefront/staking',
      };
      for (final action in allActions()) {
        final path = Uri.parse(action.path).path;
        expect(forbidden, isNot(contains(path)));
        // The payment records page is the one the launch edition keeps open.
        if (path != '/payment-requests') {
          expect(launchFeatureForPath(path), isNull, reason: path);
        }
      }
    });

    test('cannot be changed by the caller', () {
      expect(home.actions.clear, throwsUnsupportedError);
    });
  });

  group('pages', () {
    test('every route has its own guidance', () {
      // Retired or internal pages use the general one.
      const general = {'/leaderboard', '/azm-auction'};
      for (final route in routes.where((r) => !general.contains(r))) {
        final page = assistantPageFor(
          route.replaceAll(RegExp(r':\w+'), 'private42'),
        );
        expect(page.title, isNot('Azaman'), reason: route);
        expect(page.guidance, isNotEmpty, reason: route);
        expect(
          '${page.title} ${page.guidance} '
          '${page.actions.map((a) => a.path).join(' ')}',
          isNot(contains('private42')),
          reason: route,
        );
      }
    });

    test('all five verticals are covered', () {
      const pages = {
        '/business-market?category=FOOD_BEVERAGE': 'Eat',
        '/business-market?category=RETAIL': 'Shop',
        '/business-market?category=HOSPITALITY': 'Stay',
        '/business-market?category=LOGISTICS': 'Ride',
        '/marketplace/transit': 'Ride',
        '/business-market?category=FUEL': 'Fuel',
      };
      pages.forEach((path, title) {
        expect(assistantPageFor(path).title, title, reason: path);
      });
      final work = assistantPageFor('/worker').guidance;
      for (final vertical in ['Eat', 'Shop', 'Stay', 'Ride', 'Fuel']) {
        expect(work, contains(vertical));
      }
    });

    test('literal routes are not mistaken for a business', () {
      expect(assistantPageFor('/business/search').title, 'Find a business');
      expect(assistantPageFor('/business/b1').title, 'Store');
      expect(assistantPageFor('/business/b1/products').title, 'Products');
      expect(
        assistantPageFor('/marketplace/transit/my-trips').title,
        'Your trips',
      );
      expect(
        assistantPageFor('/marketplace/transit/t1/seats').title,
        'Choose a seat',
      );
    });

    test('do not offer the page the member is already on', () {
      for (final path in [
        '/worker/shifts',
        '/bookings?tab=trips',
        '/friends',
        '/settings',
        '/loyalty-cards',
      ]) {
        expect(
          assistantPageFor(path).actions.map((a) => a.path),
          isNot(contains(path)),
        );
      }
      expect(assistantPageFor('/settings/').title, 'Settings');
    });

    test('foreign and broken addresses get the general page', () {
      for (final path in [
        'https://example.com/settings',
        '//example.com/settings',
        'javascript:alert(1)',
        'azaman://settings',
        '/no-such-page',
        'http://[broken',
      ]) {
        expect(assistantPageFor(path).title, 'Azaman', reason: path);
      }
      expect(assistantPageFor('/bookings?tab=%FF').title, 'Orders & bookings');
      expect(assistantPageFor('/business/%FF').title, 'Store');
    });
  });

  group('requests', () {
    test('open the place the member asked for', () {
      _requests.forEach((request, path) {
        expect(
          matchAssistantAction(request, home)?.path,
          path,
          reason: request,
        );
      });
    });

    test('ignore case, spacing and punctuation', () {
      expect(
        matchAssistantAction('  CLOSE   Friends!! ', home)?.path,
        '/close-friends',
      );
    });

    test('fuel and the marketplace keep their own words', () {
      expect(matchAssistantAction('petrol', home)?.label, 'Fuel stations');
      expect(matchAssistantAction('marketplace', home)?.label, 'Marketplace');
    });

    test('the page settles a word with more than one meaning', () {
      String? bookingsFrom(String path) =>
          matchAssistantAction('my bookings', assistantPageFor(path))?.path;
      expect(bookingsFrom('/home'), '/bookings');
      expect(bookingsFrom('/marketplace/transit'), '/bookings?tab=trips');
      expect(
        bookingsFrom('/business-market?category=HOSPITALITY'),
        '/bookings?tab=reservations',
      );
    });

    test('whole words only, and common words only on their own', () {
      for (final request in [
        'workshop',
        'how does this work',
        'can you help me understand this',
        'how do I stay safe',
      ]) {
        expect(matchAssistantAction(request, home), isNull, reason: request);
      }
    });

    test('nothing is offered for money moves, deletion or secrets', () {
      for (final request in [
        '',
        '   ',
        '???',
        'send 50 cedis to Ama',
        'withdraw my balance',
        'delete my account',
        'my pin is 1234',
        'my password is hunter2',
      ]) {
        expect(matchAssistantAction(request, home), isNull, reason: request);
      }
    });

    test('addresses and typed paths are not followed', () {
      for (final request in [
        'open https://example.com/settings',
        'azaman://settings',
        'www.example.com orders',
        'javascript:settings',
        '/settings',
        'go to /worker/payroll',
      ]) {
        expect(matchAssistantAction(request, home), isNull, reason: request);
      }
      expect(matchAssistantAction('settings ' * 100, home), isNull);
    });

    test('nothing is offered before sign-in is finished', () {
      for (final path in _beforeSignIn) {
        final page = assistantPageFor(path);
        expect(page.actions, isEmpty, reason: path);
        expect(matchAssistantAction('settings', page), isNull, reason: path);
      }
    });
  });
}
