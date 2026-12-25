// The owner's notices: a failed read says so, and a tap opens the page the
// notice is about, by the word the server puts beside it.

import 'package:azaman/screens/marketplace/business_notifications_screen.dart';
import 'package:azaman/services/business_notice_pages.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/notification_action_dispatcher.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/business_page_harness.dart';
import '../support/secure_storage_stub.dart';

Json _notice(String id, [Json more = const {}]) => {
  'id': id,
  'businessProfileId': 'b1',
  'type': 'BUSINESS_UPDATE',
  'title': 'Notice $id',
  'body': 'Something waits for you.',
  'metadata': {'orderId': 'o1', 'opens': 'ORDER'},
  'isRead': false,
  'createdAt': '2026-12-20T10:00:00Z',
  ...more,
};

class _Server extends BusinessServer {
  @override
  String get kind => 'RETAIL';

  List<Json> notices = [_notice('n1'), _notice('n2')];
  bool down = false;

  @override
  Answer read(String path, Map<String, String> query) {
    if (down) return (503, {'success': false, 'message': 'We are resting.'});
    return (
      200,
      {
        'success': true,
        'notifications': notices,
        'hasMore': false,
        'nextCursor': null,
        'unreadCount': notices.length,
      },
    );
  }

  @override
  Answer act(String method, String path, Json body) => (200, {'success': true});
}

Future<void> _show(
  WidgetTester tester,
  _Server server, {
  double text = 1,
  Size size = const Size(390, 844),
}) async {
  stubSecureStorage(token: 'signed-in');
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const BusinessNotificationsScreen(),
      ),
    ],
    errorBuilder: (_, state) => Scaffold(body: Text('at ${state.uri}')),
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        businessServiceProvider.overrideWithValue(
          BusinessService(apiClient: server.client),
        ),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(text)),
          child: child!,
        ),
      ),
    ),
  );
  await settle(tester);
}

void main() {
  testWidgets('a failed read says so and can be tried again', (tester) async {
    final server = _Server()..down = true;
    await _show(tester, server);
    expect(find.text('Your notices did not come'), findsOneWidget);
    expect(find.text('No notices yet'), findsNothing);
    server.down = false;
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(find.text('Notice n1'), findsOneWidget);
  });

  testWidgets('nothing yet says what comes', (tester) async {
    await _show(tester, _Server()..notices = []);
    expect(find.text('No notices yet'), findsOneWidget);
  });

  testWidgets('a tap opens the order and marks the notice read once', (
    tester,
  ) async {
    final server = _Server();
    await _show(tester, server);
    await tester.tap(find.text('Notice n1'));
    await settle(tester);
    expect(find.text('at /business-orders?business=b1&order=o1'), findsOne);
    expect(
      [for (final s in server.said) s.path],
      ['/business/notifications/read/n1'],
    );
  });

  testWidgets('a refusal to mark all read is said', (tester) async {
    final server = _Server();
    await _show(tester, server);
    server.refuse = (503, 'DOWN', 'We are resting.');
    await tester.tap(find.bySemanticsLabel('Mark all read').first);
    await settle(tester);
    expect(server.said, hasLength(1));
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('a small phone with large text holds it', (tester) async {
    await _show(tester, _Server(), text: 1.6, size: const Size(320, 700));
    expect(tester.takeException(), isNull);
  });

  group('the page a notice opens', () {
    const ids = {
      'orderId': 'o1',
      'reviewId': 'r1',
      'reservationId': 's1',
      'tripId': 't1',
      'bookingId': 'k1',
      'requestId': 'q1',
      'swapId': 'w1',
      'taskId': 'a1',
      'customerId': '9',
      'vehicleId': 'v1',
      'invoiceId': 'i1',
    };

    for (final (word, owner, staff, self) in const [
      (
        'ORDER',
        '/business-orders?business=b1&order=o1',
        '/business-orders?business=b1&order=o1',
        null,
      ),
      (
        'REVIEW',
        '/business-reviews?business=b1&review=r1',
        '/business-reviews?business=b1&review=r1',
        null,
      ),
      (
        'VEHICLE',
        '/business-vehicles?business=b1',
        '/business-vehicles?business=b1',
        null,
      ),
      (
        'INVOICE',
        '/business-invoices?business=b1&invoice=i1',
        '/business-invoices?business=b1&invoice=i1',
        null,
      ),
      (
        'TRIP',
        '/business-trips?business=b1&trip=t1',
        '/business-trips?business=b1&trip=t1',
        '/worker',
      ),
      (
        'PERSON',
        '/business-people?business=b1',
        '/business-people?business=b1',
        '/worker',
      ),
      (
        'TIME_OFF',
        '/business-people?business=b1',
        '/business-people?business=b1',
        '/worker/time-off',
      ),
      (
        'SWAP',
        '/business-shifts?business=b1',
        '/business-shifts?business=b1',
        '/worker/swaps',
      ),
      (
        'RESERVATION',
        '/business-request?business=b1&request=s1',
        '/business-request?business=b1&request=s1',
        null,
      ),
      ('TABLE_BOOKING', '/business-service?business=b1', '/worker', null),
      ('ROOM_TASK', '/business-rooms?business=b1', '/worker', '/worker'),
      (
        'CUSTOMER_CHAT',
        '/business-chats?business=b1&customer=9',
        '/business-chats?business=b1&customer=9',
        null,
      ),
    ]) {
      test(word, () {
        String? at(NoticeFor who, String action, String side) {
          final about = {...ids, 'opens': word};
          final page = businessNoticePage(about, business: 'b1', who: who);
          // The bell and a push open the same page, and it is a real one.
          final pushed = NotificationActionDispatcher.resolve({
            ...about,
            'action': action,
            'side': side,
            'businessId': 'b1',
            'route': '/worker',
          });
          expect(pushed.route, page);
          return page;
        }

        expect(at(NoticeFor.owner, 'VIEW_BUSINESS_ORDER', 'BUSINESS'), owner);
        expect(at(NoticeFor.staff, 'OPEN_WORK', 'BUSINESS'), staff);
        if (self != null) {
          expect(at(NoticeFor.self, 'OPEN_WORK', 'WORKER'), self);
        }
      });
    }

    test('a word nobody knows opens nothing from the list', () {
      expect(
        ownerNoticePage('BUSINESS_UPDATE', {'opens': 'MOON'}, business: 'b1'),
        isNull,
      );
      expect(
        ownerNoticePage('KYB_STATUS_CHANGED', null, business: 'b1'),
        '/business-market/dashboard',
      );
    });

    test('older rows are read by their kind', () {
      expect(
        ownerNoticePage('NEW_ORDER', {'orderId': 'o1'}, business: 'b1'),
        '/business-orders?business=b1&order=o1',
      );
      expect(
        ownerNoticePage('TRANSIT_BOOKING_NEW', {'tripId': 't'}, business: 'b1'),
        '/business-trips?business=b1&trip=t',
      );
      expect(
        ownerNoticePage('DINE_IN_TAB_OPENED', {'tabId': 't'}, business: 'b1'),
        '/business-service?business=b1',
      );
    });

    test(
      'work without a word opens Work; a review without a shop, the list',
      () {
        expect(
          NotificationActionDispatcher.resolve({'action': 'OPEN_WORK'}).route,
          '/worker',
        );
        expect(
          NotificationActionDispatcher.resolve({
            'action': 'REVIEW_RECEIVED',
            'reviewId': 'r1',
            'businessProfileId': 'b1',
          }).route,
          '/business-reviews?business=b1&review=r1',
        );
        expect(
          NotificationActionDispatcher.resolve({
            'action': 'REVIEW_RECEIVED',
          }).route,
          '/business/notifications',
        );
      },
    );
  });
}
