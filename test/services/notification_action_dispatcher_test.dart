// test/services/notification_action_dispatcher_test.dart
// =============================================================================
// AZAMAN — NOTIFICATION ACTION DISPATCHER TESTS
//
// The dispatcher is the single canonical resolver from a notification
// actionPayload to a route. These tests pin the two invariants it exists
// to hold:
//   1. Determinism — the same payload resolves to the same route from
//      any surface (overlay, hub) because resolution is pure.
//   2. Honesty — it never invents a destination. An unknown action, or a route string outside the
//      mounted allowlist resolves to unsupportedAction/informational,
//      never to a navigation the payload never named.
// =============================================================================

import 'package:azaman/router/app_router.dart' show createAppRouter;
import 'package:azaman/services/business_notice_pages.dart';
import 'package:azaman/services/notification_action_dispatcher.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  test(
    'phone tasks distinguish contact verification from receiving details',
    () {
      String? route(String type) => NotificationActionDispatcher.resolve({
        'type': type,
        'route': '/send',
      }).route;
      expect(route('VERIFY_PHONE'), '/verify-phone');
      expect(
        route('ADD_RECEIVING_METHOD'),
        '/payment-requests?setup=receiving',
      );
      expect(route('ANNOUNCEMENT'), isNull);
    },
  );

  group('no payload', () {
    test('null payload is informational', () {
      expect(
        NotificationActionDispatcher.resolve(null).resolution,
        NotificationActionResolution.informational,
      );
    });

    test('empty payload is informational', () {
      expect(
        NotificationActionDispatcher.resolve({}).resolution,
        NotificationActionResolution.informational,
      );
    });

    test('payload with only unrelated keys is informational', () {
      expect(
        NotificationActionDispatcher.resolve({'title': 'hey'}).resolution,
        NotificationActionResolution.informational,
      );
    });
  });

  // The buy-and-sell board and its trade screens were removed (owner
  // decision, 17 Dec 2026). Its old push actions must resolve to
  // unsupported and never to a route.
  group('retired trade, queue and ad actions', () {
    for (final payload in <Map<String, dynamic>>[
      {'action': 'OPEN_TRADE', 'tradeId': 'TRD-42'},
      {'action': 'OPEN_TRADE'},
      {'action': 'PING_TOPUP', 'tradeId': 77},
      {'action': 'OPEN_QUEUE', 'queueId': 'Q-1', 'queuePosition': 3},
      {'action': 'OPEN_QUEUE'},
      {'action': 'OPEN_AD'},
    ]) {
      test('${payload['action']} is unsupported and has no route', () {
        final a = NotificationActionDispatcher.resolve(payload);
        expect(a.resolution, NotificationActionResolution.unsupportedAction);
        expect(a.route, isNull);
      });
    }
  });

  group('a till', () {
    String? to(Map<String, dynamic> payload) =>
        NotificationActionDispatcher.resolve(payload).route;

    test('the basket it asks about, and the receipt it leaves', () {
      expect(
        to({'action': 'OPEN_TILL_BASKET', 'basketId': 'k1'}),
        '/till-basket/k1',
      );
      expect(
        to({'action': 'OPEN_TILL_RECEIPT', 'orderId': 's1'}),
        '/till-receipt/s1',
      );
    });

    test('a question about no basket goes nowhere', () {
      expect(to({'action': 'OPEN_TILL_BASKET'}), isNull);
    });
  });

  group('disputes', () {
    test('OPEN_DISPUTE with disputeId navigates', () {
      final a = NotificationActionDispatcher.resolve({
        'action': 'OPEN_DISPUTE',
        'disputeId': 'DSP-9',
      });
      expect(a.resolution, NotificationActionResolution.navigable);
      expect(a.route, '/dispute/DSP-9');
    });

    test('OPEN_DISPUTE without disputeId is unsupported', () {
      final a = NotificationActionDispatcher.resolve({
        'action': 'OPEN_DISPUTE',
      });
      expect(a.resolution, NotificationActionResolution.unsupportedAction);
    });
  });

  group('friends & dm', () {
    for (final action in [
      'OPEN_FRIEND_REQUEST',
      'OPEN_FRIEND_CHAT',
      'OPEN_FRIEND_TRANSFER_REQUEST',
    ]) {
      test('$action navigates to /friends', () {
        final a = NotificationActionDispatcher.resolve({'action': action});
        expect(a.resolution, NotificationActionResolution.navigable);
        expect(a.route, '/friends');
      });
    }
  });

  group('account surfaces', () {
    test('OPEN_WALLET is informational — no dedicated route to push', () {
      final a = NotificationActionDispatcher.resolve({'action': 'OPEN_WALLET'});
      expect(a.resolution, NotificationActionResolution.informational);
      expect(a.route, isNull);
    });

    for (final action in ['KYC_STATUS', 'ACCOUNT_STATUS']) {
      test('$action navigates to settings', () {
        final a = NotificationActionDispatcher.resolve({'action': action});
        expect(a.route, '/settings');
      });
    }

    test('VIEW_SAVINGS navigates to savings', () {
      final a = NotificationActionDispatcher.resolve({
        'action': 'VIEW_SAVINGS',
      });
      expect(a.route, '/savings');
    });

    test(
      'fuel notices target the right business or the signed-in driver only',
      () {
        const staff = {
          'action': 'OPEN_WORK',
          'side': 'BUSINESS',
          'opens': 'FUEL_REQUESTS',
          'businessId': 'b1',
          'route': '/worker',
        };
        expect(
          NotificationActionDispatcher.resolve(staff).route,
          '/business-fuel?business=b1',
        );
        expect(
          NotificationActionDispatcher.resolve({
            ...staff,
            'businessId': 'fake&business=b2',
          }).route,
          '/worker',
        );
        expect(
          NotificationActionDispatcher.resolve({
            ...staff,
            'side': 'WORKER',
          }).route,
          '/worker',
        );
        expect(
          NotificationActionDispatcher.resolve({
            'action': 'OPEN_MARKETPLACE',
            'category': 'FUEL',
            'route': '/business-market',
          }).route,
          '/business-market?category=FUEL',
        );
      },
    );
    // OPEN_MARKETPLACE is the stores marketplace.
    test(
      'OPEN_MARKETPLACE opens the stores marketplace, a store, or a category',
      () {
        expect(
          NotificationActionDispatcher.resolve({
            'action': 'OPEN_MARKETPLACE',
          }).route,
          '/business-market',
        );
        expect(
          NotificationActionDispatcher.resolve({
            'action': 'OPEN_MARKETPLACE',
            'businessProfileId': 'bp-1',
          }).route,
          '/storefront/bp-1',
        );
        expect(
          NotificationActionDispatcher.resolve({
            'action': 'OPEN_MARKETPLACE',
            'category': 'FOOD_BEVERAGE',
          }).route,
          '/business-market?category=FOOD_BEVERAGE',
        );
      },
    );

    test("VIEW_BUSINESS_ORDER opens the owner's business notifications", () {
      final a = NotificationActionDispatcher.resolve({
        'action': 'VIEW_BUSINESS_ORDER',
        'route': '/business/orders',
      });
      expect(a.route, '/business/notifications');
    });
  });

  group('unknown actions', () {
    test('an unsupported action name is unsupportedAction', () {
      final a = NotificationActionDispatcher.resolve({
        'action': 'DEPLOY_ROBOT',
      });
      expect(a.resolution, NotificationActionResolution.unsupportedAction);
    });

    test('an unknown action with an incidental tradeId does NOT navigate', () {
      // An id the payload carries is not a navigation instruction unless
      // the action names it — the unsupported check must precede the
      // legacy flat-key fallback.
      final a = NotificationActionDispatcher.resolve({
        'action': 'SOME_NEW_ACTION',
        'tradeId': 'TRD-1',
      });
      expect(a.resolution, NotificationActionResolution.unsupportedAction);
      expect(a.route, isNull);
    });
  });

  group('legacy flat-key payloads', () {
    test('flat tradeId without action opens nothing (trade screens gone)', () {
      final a = NotificationActionDispatcher.resolve({'tradeId': 'TRD-5'});
      expect(a.resolution, NotificationActionResolution.informational);
      expect(a.route, isNull);
    });

    test('flat disputeId without action navigates to the dispute', () {
      final a = NotificationActionDispatcher.resolve({'disputeId': 'DSP-2'});
      expect(a.route, '/dispute/DSP-2');
    });

    test('a flat tradeId never beats the disputeId in legacy payloads', () {
      final a = NotificationActionDispatcher.resolve({
        'tradeId': 'TRD-1',
        'disputeId': 'DSP-1',
      });
      expect(a.route, '/dispute/DSP-1');
    });
  });

  group('payment requests and bills', () {
    test('the server\'s payment-request notice opens the requests screen', () {
      final a = NotificationActionDispatcher.resolve({
        'route': '/payment-requests',
        'action': 'OPEN_PAYMENT_REQUESTS',
        'requestId': 'r1',
      });
      expect(a.resolution, NotificationActionResolution.navigable);
      expect(a.route, '/payment-requests');
    });

    test('a bill notice with the bills route opens the bills hub', () {
      final a = NotificationActionDispatcher.resolve({'route': '/bills'});
      expect(a.resolution, NotificationActionResolution.navigable);
      expect(a.route, '/bills');
    });
  });

  group('route allowlist', () {
    test('a known top-level route navigates', () {
      final a = NotificationActionDispatcher.resolve({'route': '/savings'});
      expect(a.resolution, NotificationActionResolution.navigable);
      expect(a.route, '/savings');
    });

    test(
      'a subpath of a known root navigates (deep payload, mounted route)',
      () {
        final a = NotificationActionDispatcher.resolve({
          'route': '/business/BIZ-123',
        });
        expect(a.resolution, NotificationActionResolution.navigable);
        expect(a.route, '/business/BIZ-123');
      },
    );

    test('query strings are stripped before the allowlist check', () {
      final a = NotificationActionDispatcher.resolve({
        'route': '/savings?tab=goals',
      });
      expect(a.resolution, NotificationActionResolution.navigable);
      expect(a.route, '/savings?tab=goals');
    });

    test('bare /marketplace (the retired board) never navigates, but its '
        'real sub-paths do', () {
      for (final bad in ['/marketplace', '/marketplace/', '/marketplace?x=1']) {
        final a = NotificationActionDispatcher.resolve({'route': bad});
        expect(
          a.resolution,
          NotificationActionResolution.unsupportedAction,
          reason: bad,
        );
      }
      final transit = NotificationActionDispatcher.resolve({
        'route': '/marketplace/transit',
      });
      expect(transit.resolution, NotificationActionResolution.navigable);
    });

    test('trailing slash normalises to the known route', () {
      final a = NotificationActionDispatcher.resolve({'route': '/savings/'});
      expect(a.resolution, NotificationActionResolution.navigable);
    });

    test('an unmounted route string is rejected as unsupported', () {
      final a = NotificationActionDispatcher.resolve({
        'route': '/admin/payouts',
      });
      expect(a.resolution, NotificationActionResolution.unsupportedAction);
      expect(a.route, isNull);
    });

    test('an injected external-looking path never navigates', () {
      for (final bad in ['//evil.example', '/\\evil', '/not-mounted']) {
        final a = NotificationActionDispatcher.resolve({'route': bad});
        expect(
          a.resolution,
          NotificationActionResolution.unsupportedAction,
          reason: '$bad must not resolve',
        );
      }
    });
  });

  group('determinism', () {
    test('the same payload resolves identically on repeated calls', () {
      const payload = {'action': 'OPEN_DISPUTE', 'disputeId': 'DSP-9'};
      final first = NotificationActionDispatcher.resolve(payload);
      final second = NotificationActionDispatcher.resolve(payload);
      expect(first.resolution, second.resolution);
      expect(first.route, second.route);
    });

    test('resolution never mutates the payload map', () {
      final payload = {'action': 'OPEN_DISPUTE', 'disputeId': 'DSP-1'};
      final before = Map<String, dynamic>.from(payload);
      NotificationActionDispatcher.resolve(payload);
      expect(payload, before);
    });
  });
  group('restored action parity (review 4.2 matrix)', () {
    const rows = [
      // name, payload, resolution, route / delegated action
      _ParityRow(
        'OPEN_SUSU',
        {'susuId': 'sus-1'},
        NotificationActionResolution.navigable,
        '/susu/sus-1',
      ),
      _ParityRow(
        'OPEN_SUSU',
        {},
        NotificationActionResolution.navigable,
        '/susu',
      ),
      _ParityRow(
        'OPEN_SUSU',
        {'susuId': ''},
        NotificationActionResolution.navigable,
        '/susu',
      ),
      _ParityRow(
        'OPEN_SUSU_INVITE',
        {'token': 'tok-9'},
        NotificationActionResolution.navigable,
        '/susu/invite/tok-9',
      ),
      _ParityRow(
        'OPEN_SUSU_INVITE',
        {'susuId': 'sus-2'},
        NotificationActionResolution.navigable,
        '/susu/sus-2',
      ),
      _ParityRow(
        'OPEN_SUSU_INVITE',
        {'token': 't', 'susuId': 'sus-3'},
        NotificationActionResolution.navigable,
        '/susu/invite/t',
      ),
      _ParityRow(
        'OPEN_SUSU_INVITE',
        {},
        NotificationActionResolution.navigable,
        '/susu',
      ),
      _ParityRow(
        'OPEN_DEPOSIT_FOR_SUSU',
        {'amount': '50', 'susuId': 'sus-4'},
        NotificationActionResolution.navigable,
        '/deposit?amount=50&memo=susu%3Asus-4',
      ),
      _ParityRow(
        'OPEN_DEPOSIT_FOR_SUSU',
        {'susuId': 'sus-5'},
        NotificationActionResolution.navigable,
        '/deposit?memo=susu%3Asus-5',
      ),
      _ParityRow(
        'OPEN_DEPOSIT_FOR_SUSU',
        {},
        NotificationActionResolution.navigable,
        '/deposit',
      ),
      _ParityRow(
        'OPEN_ORDER',
        {'orderId': 'ord-1'},
        NotificationActionResolution.navigable,
        '/orders/ord-1/tracking',
      ),
      _ParityRow(
        'OPEN_ORDER',
        {'orderId': 'ord-2', 'orderRef': 'REF 77'},
        NotificationActionResolution.navigable,
        '/orders/ord-2/tracking?orderRef=REF+77',
      ),
      _ParityRow(
        'OPEN_ORDER',
        {},
        NotificationActionResolution.unsupportedAction,
        null,
      ),
      _ParityRow(
        'OPEN_ORDER',
        {'orderId': ''},
        NotificationActionResolution.unsupportedAction,
        null,
      ),
      _ParityRow(
        'OPEN_PROOF_OF_RESIDENCY',
        {},
        NotificationActionResolution.navigable,
        '/proof-of-residency',
      ),
      _ParityRow('OPEN_HOME', {}, NotificationActionResolution.navigable, '/'),
      // OPEN_CHAT keeps its ESTABLISHED imperative behaviour: delegated.
      _ParityRow(
        'OPEN_CHAT',
        {'conversationId': 'c1'},
        NotificationActionResolution.delegated,
        'OPEN_CHAT',
      ),
      _ParityRow(
        'OPEN_CHAT',
        {},
        NotificationActionResolution.delegated,
        'OPEN_CHAT',
      ),
    ];

    for (final r in rows) {
      test(
        '${r.action} with ${r.payload.isEmpty ? 'no fields' : r.payload} → '
        '${r.expected.name}${r.expectedOutcome != null ? ' (${r.expectedOutcome})' : ''}',
        () {
          final action = NotificationActionDispatcher.resolve({
            'action': r.action,
            ...r.payload,
          });
          expect(
            action.resolution,
            r.expected,
            reason: '${r.action} must keep its restored resolution',
          );
          if (r.expected == NotificationActionResolution.navigable) {
            expect(action.route, r.expectedOutcome);
          } else if (r.expected == NotificationActionResolution.delegated) {
            expect(action.actionName, r.expectedOutcome);
            expect(
              action.route,
              isNull,
              reason: 'a delegated action never invents a stand-in route',
            );
          } else {
            expect(action.route, isNull);
            expect(action.actionName, isNull);
          }
        },
      );
    }

    test('the delegated OPEN_CHAT payload passes through untouched', () {
      final payload = {
        'action': 'OPEN_CHAT',
        'conversationId': 'c-42',
        'friendName': 'Ama',
        'friendId': 'u-7',
      };
      final action = NotificationActionDispatcher.resolve(payload);
      expect(action.resolution, NotificationActionResolution.delegated);
      expect(action.actionName, 'OPEN_CHAT');
      expect(action.payload, equals(payload));
      expect(
        payload['action'],
        'OPEN_CHAT',
        reason: 'resolution never mutates the payload map',
      );
    });
  });

  // Every payload below is written as the server sends it (backend services,
  // controllers and workers, 23 Dec 2026). Push data is all strings.
  group('what the server really sends', () {
    const routes = <String, (Map<String, dynamic>, String)>{
      'friend request': (
        {
          'route': '/friends/requests',
          'action': 'OPEN_FRIEND_REQUEST',
          'friendshipId': 'f1',
          'requesterId': '7',
        },
        '/friends?show=requests',
      ),
      'order handed over': (
        {'route': '/my-orders', 'orderId': 'o1'},
        '/my-orders',
      ),
      'order expired, customer': (
        {'type': 'ORDER_EXPIRED', 'orderId': 'o1', 'route': '/my-orders'},
        '/my-orders',
      ),
      'order expired, store': (
        {'type': 'ORDER_EXPIRED', 'orderId': 'o1', 'route': '/business/orders'},
        '/business/notifications',
      ),
      'order tracking': (
        {'type': 'ORDER_TRACKING', 'orderId': 'o1', 'status': 'OUT'},
        '/orders/o1/tracking',
      ),
      'booking released, customer': (
        {
          'type': 'BOOKING_RELEASED',
          'bookingId': 'b1',
          'reason': 'UNPAID_TIMEOUT',
          'route': '/my-bookings',
        },
        '/bookings',
      ),
      'booking released, hotel': (
        {'type': 'BOOKING_RELEASED', 'route': '/business/reservations'},
        '/business/notifications',
      ),
      'seat released, operator': (
        {'type': 'BOOKING_RELEASED', 'route': '/business/bookings'},
        '/business/notifications',
      ),
      'reservation answered': (
        {'route': '/bookings?tab=reservations', 'reservationId': 'r1'},
        '/bookings?tab=reservations',
      ),
      'store offers another time': (
        {
          'action': 'COUNTER_PROPOSAL',
          'type': 'COUNTER_PROPOSAL',
          'reservationId': 'r1',
        },
        '/bookings?tab=reservations',
      ),
      'other time accepted': (
        {'action': 'COUNTER_PROPOSAL_ACCEPTED', 'reservationId': 'r1'},
        '/business/notifications',
      ),
      'table booked': (
        {'type': 'TABLE_BOOKED', 'bookingId': 'b1', 'businessProfileId': 'p1'},
        '/business/notifications',
      ),
      'paid stay': (
        {'route': '/marketplace/business/checkin', 'reservationId': 'r1'},
        '/marketplace/business/checkin',
      ),
      'coach seats, passenger: confirmed': (
        {
          'route': '/bookings?tab=trips',
          'action': 'OPEN_TRANSIT_TRIPS',
          'type': 'TRANSIT_BOOKING_CONFIRMED',
          'bookingId': 'b1',
          'bookingRef': 'TRN-1',
          'tripId': 't1',
        },
        '/bookings?tab=trips',
      ),
      'coach seats, passenger: ending': (
        {
          'route': '/bookings?tab=trips',
          'action': 'OPEN_TRANSIT_TRIPS',
          'type': 'TRANSIT_RESERVATION_ENDING',
          'bookingId': 'b1',
          'bookingRef': 'TRN-1',
          'tripId': 't1',
        },
        '/bookings?tab=trips',
      ),
      'coach seats, passenger: released': (
        {
          'route': '/bookings?tab=trips',
          'action': 'OPEN_TRANSIT_TRIPS',
          'type': 'BOOKING_RELEASED',
          'bookingId': 'b1',
          'bookingRef': 'TRN-1',
          'tripId': 't1',
        },
        '/bookings?tab=trips',
      ),
      'coach seats reserved, operator': (
        {
          'route': '/business/notifications',
          'action': 'VIEW_BUSINESS_ORDER',
          'type': 'TRANSIT_BOOKING_NEW',
          'bookingId': 'b1',
          'bookingRef': 'TRN-1',
          'tripId': 't1',
        },
        '/business/notifications',
      ),
      'coach seats reserved, operator, type only': (
        {'type': 'TRANSIT_BOOKING_NEW', 'bookingId': 'b1'},
        '/business/notifications',
      ),
      'coach boarding': (
        {
          'route': '/marketplace/transit/my-trips',
          'action': 'TRANSIT_TRIP_BOARDING',
          'type': 'TRANSIT_TRIP_BOARDING',
          'bookingId': 'b1',
          'tripId': 't1',
        },
        '/bookings?tab=trips',
      ),
      'coach changed': (
        {'action': 'TRANSIT_TRIP_REASSIGNED', 'bookingId': 'b1'},
        '/bookings?tab=trips',
      ),
      'seat held at the counter': (
        {'route': '/marketplace/transit', 'action': 'TRANSIT_COUNTER_HOLD'},
        '/marketplace/transit',
      ),
      'bill from a store': (
        {'action': 'OPEN_INVOICE', 'invoiceId': 'i1', 'route': '/bills/i1'},
        '/business-market/invoices/i1',
      ),
      'bill paid, store': (
        {
          'action': 'OPEN_INVOICE',
          'invoiceId': 'i1',
          'route': '/business/invoices/i1',
        },
        '/business/notifications',
      ),
      'shared table bill': (
        {
          'route': '/business-market/dine-in/t1',
          'action': 'OPEN_SHARED_BILL',
          'tabId': 't1',
          'paymentId': 'p1',
        },
        '/business-market/dine-in/t1',
      ),
      "waiter's buzz": (
        {'type': 'WAITER_PASS_READY', 'tabId': 't1', 'orderId': 'o1'},
        '/worker',
      ),
      'waiter must confirm': (
        {'type': 'WAITER_CONFIRM_NEEDED', 'tabId': 't1', 'orderId': 'o1'},
        '/worker',
      ),
      'a table asks for its bill': (
        {'type': 'WAITER_BILL_ASKED', 'tabId': 't1'},
        '/worker',
      ),
      'payment record': ({'route': '/payment-requests'}, '/payment-requests'),
      'deposit confirmed': (
        {'action': 'OPEN_WALLET', 'reference': 'dep-1'},
        '/transactions',
      ),
      'withdrawal': (
        {'action': 'WITHDRAWAL_STATUS', 'withdrawalId': '4'},
        '/transactions',
      ),
      'identity check': (
        {'route': '/profile', 'action': 'OPEN_KYC'},
        '/profile',
      ),
      'new sign-in': (
        {'action': 'SECURITY_ALERT', 'ip': '10.0.0.1'},
        '/account/activity',
      ),
      'account deletion': (
        {
          'route': '/settings/delete-account',
          'action': 'ACCOUNT_DELETION_BLOCKED',
        },
        '/account/delete',
      ),
      'an answer from Azaman support': (
        {
          'action': 'OPEN_SUPPORT',
          'route': '/support/c1',
          'conversationId': 'c1',
        },
        '/support/c1',
      ),
      'an answer from Azaman support that names no conversation': (
        {'action': 'OPEN_SUPPORT', 'conversationId': '../send'},
        '/support',
      ),
      'susu contract': (
        {'action': 'OPEN_SUSU_CONTRACT', 'susuGroupId': 's1'},
        '/susu/s1/contract',
      ),
      'susu by its group id': (
        {'action': 'OPEN_SUSU', 'susuGroupId': 's1'},
        '/susu/s1',
      ),
      'transfer in an older conversation': (
        {'type': 'PAYMENT_TRANSFER', 'conversationId': '9', 'route': '/chat/9'},
        '/messages',
      ),
    };
    routes.forEach((name, row) {
      test('$name opens ${row.$2}', () {
        final a = NotificationActionDispatcher.resolve(row.$1);
        expect(a.resolution, NotificationActionResolution.navigable);
        expect(a.route, row.$2);
      });
    });

    const chats = <String, (Map<String, dynamic>, String, String, String)>{
      'friend message': (
        {
          'type': 'FRIEND_CHAT',
          'friendshipId': 'f1',
          'route': '/friends/chat/f1',
          'click_action': 'FLUTTER_NOTIFICATION_CLICK',
        },
        'OPEN_FRIEND_CHAT',
        'friendshipId',
        'f1',
      ),
      'friend message, only the route names the chat': (
        {'type': 'FRIEND_CHAT', 'route': '/friends/f2'},
        'OPEN_FRIEND_CHAT',
        'friendshipId',
        'f2',
      ),
      'request accepted': (
        {
          'route': '/friends/chat/f1',
          'action': 'OPEN_FRIEND_CHAT',
          'friendshipId': 'f1',
        },
        'OPEN_FRIEND_CHAT',
        'friendshipId',
        'f1',
      ),
      'asked to pay a shared bill': (
        {
          'route': '/friends/chat/f3',
          'action': 'OPEN_SHARED_BILL_REQUEST',
          'payRequestId': 'x',
        },
        'OPEN_FRIEND_CHAT',
        'friendshipId',
        'f3',
      ),
      'group message': (
        {'type': 'GROUP_CHAT', 'groupId': 'g1', 'route': '/group/g1'},
        'OPEN_GROUP',
        'groupId',
        'g1',
      ),
      'added to a group': (
        {'action': 'OPEN_GROUP', 'groupId': 'g1'},
        'OPEN_GROUP',
        'groupId',
        'g1',
      ),
      'ticket message': (
        {'type': 'TICKET_CHAT', 'ticketId': 't1'},
        'OPEN_TICKET',
        'ticketId',
        't1',
      ),
    };
    chats.forEach((name, row) {
      test('$name opens that chat', () {
        final a = NotificationActionDispatcher.resolve(row.$1);
        expect(a.resolution, NotificationActionResolution.delegated);
        expect(a.actionName, row.$2);
        expect(a.payload![row.$3], row.$4);
      });
    });

    test('a chat id that is not an id opens no chat', () {
      for (final bad in ['../admin', 'a b', 'x/y', 'https://evil.example']) {
        expect(
          NotificationActionDispatcher.resolve({
            'type': 'FRIEND_CHAT',
            'friendshipId': bad,
          }).resolution,
          NotificationActionResolution.unsupportedAction,
          reason: bad,
        );
      }
    });

    test('an id that is not an id never becomes a route', () {
      for (final bad in ['../../send', 'a/b', 'a#b', 'a%2Fb']) {
        final a = NotificationActionDispatcher.resolve({
          'action': 'OPEN_DISPUTE',
          'disputeId': bad,
        });
        expect(a.route, isNull, reason: bad);
      }
    });

    test('a path under a known word is refused when no page is there', () {
      for (final bad in [
        '/chat/9',
        '/friends/x/y',
        '/bills/abc',
        '/storefront',
        '/settings/secret',
        '/savings#x',
        'https://azaman.me/savings',
      ]) {
        final a = NotificationActionDispatcher.resolve({'route': bad});
        expect(a.route, isNull, reason: bad);
      }
    });

    test('every location on the list is a page the router mounts', () {
      final router = createAppRouter();
      addTearDown(router.dispose);
      final mounted = <String>{};
      void collect(List<RouteBase> routes, String parent) {
        for (final route in routes.whereType<GoRoute>()) {
          final path = route.path.startsWith('/')
              ? route.path
              : '$parent/${route.path}';
          mounted.add(path.replaceAll(RegExp(r':\w+'), ':id'));
          collect(route.routes, path);
        }
      }

      collect(router.configuration.routes, '');
      expect(
        NotificationActionDispatcher.mountedPatterns.where(
          (p) => !mounted.contains(p),
        ),
        isEmpty,
      );
    });
  });

  group('a payment made to a shop directly', () {
    // As the server sends it (services/outsidePayments/people.js).
    const toShop = {
      'route': '/business/notifications',
      'type': 'OUTSIDE_PAYMENT',
      'side': 'BUSINESS',
      'businessId': 'biz-1',
      'kind': 'TABLE_SHARE',
      'billId': 'part-1',
      'state': 'WAITING',
    };

    test('opens that payment for the shop', () {
      expect(
        NotificationActionDispatcher.resolve(toShop).route,
        '/payments-to-check/table_share/part-1',
      );
    });

    test('opens the business notifications when it names no payment', () {
      for (final wrong in [
        {'kind': 'LOAN'},
        {'billId': null},
        {'billId': '../send'},
      ]) {
        expect(
          NotificationActionDispatcher.resolve({...toShop, ...wrong}).route,
          '/business/notifications',
          reason: '$wrong',
        );
      }
    });

    test('opens the payment itself for the person who paid', () {
      final toPayer = {
        ...toShop,
        'side': 'PAYER',
        'action': 'OPEN_TRANSIT_TRIPS',
      }..remove('route');
      expect(
        NotificationActionDispatcher.resolve(toPayer).route,
        '/pay-outside/table_share/part-1',
      );
      expect(
        NotificationActionDispatcher.resolve({...toPayer, 'kind': '?'}).route,
        '/bookings?tab=trips',
        reason: 'one it cannot name opens what it did before',
      );
    });
  });

  group('a booking request waiting for the business', () {
    const about = {
      'action': 'NEW_RESERVATION',
      'side': 'BUSINESS',
      'opens': 'RESERVATION',
      'businessId': 'biz-1',
      'reservationId': 'res-1',
    };

    test('opens the page where it is answered', () {
      expect(
        NotificationActionDispatcher.resolve(about).route,
        '/business-request?business=biz-1&request=res-1',
      );
    });

    test('opens for the business that is reading when the notice names none, '
        'and never a page of nothing without a request', () {
      String? page(Map<String, dynamic> about, String? business) =>
          businessNoticePage(about, business: business, who: NoticeFor.owner);
      final unnamed = {...about}..remove('businessId');
      expect(
        page(unnamed, 'b2'),
        '/business-request?business=b2&request=res-1',
      );
      expect(page(unnamed, null), '/business-market/dashboard');
      expect(
        page(const {'opens': 'RESERVATION', 'reservationId': '../bills'}, 'b2'),
        '/business-market/dashboard',
      );
    });
  });

  group('routeForAction (a tapped push opens what the bell would)', () {
    test('a payment request opens the requests screen', () {
      expect(
        NotificationActionDispatcher.routeForAction(
          'OPEN_PAYMENT_REQUESTS',
          const {},
        ),
        '/payment-requests',
      );
    });

    test(
      'a Shop quote opens the protected buyer orders tab from push and bell',
      () {
        const data = {'action': 'VIEW_SHOP_QUOTE', 'route': '/my-orders'};
        expect(
          NotificationActionDispatcher.routeForAction('VIEW_SHOP_QUOTE', const {
            'route': '/send',
          }),
          '/my-orders',
        );
        expect(NotificationActionDispatcher.resolve(data).route, '/my-orders');
        expect(
          NotificationActionDispatcher.routeForAction('VIEW_SHOP_QUOTE', data),
          '/my-orders',
        );
      },
    );

    test('a store order notice opens the business notifications', () {
      expect(
        NotificationActionDispatcher.routeForAction(
          'VIEW_BUSINESS_ORDER',
          const {'orderId': 'o1'},
        ),
        '/business/notifications',
      );
    });

    test(
      'parcel declines open protected request history from the bell and push',
      () {
        const data = {
          'action': 'OPEN_TRANSIT_TRIPS',
          'type': 'PARCEL_REQUEST_DECLINED',
          'route': '/marketplace/transit/my-trips',
        };
        expect(
          NotificationActionDispatcher.resolve(data).route,
          '/bookings?tab=parcels',
        );
        expect(
          NotificationActionDispatcher.routeForAction(
            'OPEN_TRANSIT_TRIPS',
            data,
          ),
          '/bookings?tab=parcels',
        );
      },
    );

    test('a declined request opens its own record from the bell and push', () {
      final longest = List.filled(200, 'a').join();
      for (final id in ['req_1-test', longest]) {
        final payload = {
          'type': 'PARCEL_REQUEST_DECLINED',
          'requestId': id,
          'parcelId': 'unrelated',
          'route': '/marketplace/transit/my-trips',
        };
        final expected = '/bookings?tab=parcels&request=$id';
        expect(NotificationActionDispatcher.resolve(payload).route, expected);
        expect(
          NotificationActionDispatcher.routeForAction(
            'OPEN_TRANSIT_TRIPS',
            payload,
          ),
          expected,
        );
      }
    });

    test('invalid decline ids fall back to protected parcel history', () {
      for (final bad in [
        null,
        123,
        '',
        'null',
        'undefined',
        ' abc ',
        '../other',
        'x&tab=stays',
        '%2F',
        List.filled(201, 'a').join(),
      ]) {
        final payload = {
          'type': 'PARCEL_REQUEST_DECLINED',
          'requestId': bad,
          'parcelId': 'unrelated',
        };
        expect(
          NotificationActionDispatcher.resolve(payload).route,
          '/bookings?tab=parcels',
        );
        expect(
          NotificationActionDispatcher.routeForAction(
            'OPEN_TRANSIT_TRIPS',
            payload,
          ),
          '/bookings?tab=parcels',
        );
      }
    });

    test('other transit notices never use a request id as a destination', () {
      const payload = {
        'type': 'PARCEL_UPDATE',
        'requestId': 'req_1',
        'parcelId': 'p_03',
      };
      expect(
        NotificationActionDispatcher.resolve(payload).route,
        '/bookings?tab=trips&parcel=p_03',
      );
      expect(
        NotificationActionDispatcher.routeForAction(
          'OPEN_TRANSIT_TRIPS',
          payload,
        ),
        '/bookings?tab=trips',
      );
    });

    test('type-only parcel pushes use the same destinations as the bell', () {
      String? route(String type, [Object? id]) =>
          NotificationActionDispatcher.resolve({
            'type': type,
            'parcelId': id,
            'route': '/marketplace/transit/my-trips',
          }).route;
      expect(route('PARCEL_REQUEST_DECLINED'), '/bookings?tab=parcels');
      expect(route('PARCEL_UPDATE', 'p_03'), '/bookings?tab=trips&parcel=p_03');
      for (final bad in [null, 'undefined', 'null', 'a&b', 123]) {
        expect(route('PARCEL_UPDATE', bad), '/bookings?tab=trips');
      }
    });

    test('a transit notice opens the trips tab', () {
      expect(
        NotificationActionDispatcher.routeForAction('OPEN_TRANSIT_TRIPS', null),
        '/bookings?tab=trips',
      );
    });

    test('only station notices open the departure inspection queue', () {
      const notice = {
        'side': 'BUSINESS',
        'businessId': 'b1',
        'tripId': 't1',
        'opens': 'TRIP',
        'parcelQueue': '1',
      };
      for (final action in ['OPEN_WORK', 'VIEW_BUSINESS_ORDER']) {
        expect(
          NotificationActionDispatcher.resolve({
            ...notice,
            'action': action,
          }).route,
          '/business-trips?business=b1&trip=t1&parcelQueue=1',
        );
      }
      expect(
        NotificationActionDispatcher.resolve({
          ...notice,
          'action': 'OPEN_WORK',
          'tripId': 'bad&trip=another',
        }).route,
        '/worker',
      );
      expect(
        NotificationActionDispatcher.resolve({
          ...notice,
          'action': 'OPEN_WORK',
          'side': 'WORKER',
        }).route,
        '/worker',
      );
    });

    test('a trip opens for whoever runs it, and a parcel for its people', () {
      expect(
        NotificationActionDispatcher.routeForAction(
          'TRANSIT_SEATS_RESERVED',
          const {
            'opens': 'TRIP',
            'side': 'BUSINESS',
            'businessId': 'b1',
            'tripId': 't1',
          },
        ),
        '/business-trips?business=b1&trip=t1',
      );
      expect(
        NotificationActionDispatcher.routeForAction(
          'TRANSIT_TRIP_MOVED',
          const {'opens': 'TRIP', 'side': 'WORKER', 'tripId': 't1'},
        ),
        '/worker',
      );
      expect(
        NotificationActionDispatcher.routeForAction('OPEN_PARCEL', const {
          'parcelId': 'p1',
        }),
        '/bookings?tab=trips',
      );
    });

    test('an action the app does not know opens nothing', () {
      expect(
        NotificationActionDispatcher.routeForAction('SOMETHING_NEW', const {}),
        isNull,
      );
    });

    test('an action that needs an id it was not given opens nothing', () {
      expect(
        NotificationActionDispatcher.routeForAction('OPEN_TRADE', const {}),
        isNull,
      );
    });

    test('home is left alone: the app is already there', () {
      expect(
        NotificationActionDispatcher.routeForAction('OPEN_HOME', const {}),
        isNull,
      );
    });

    test('a route in the payload cannot override an unknown action', () {
      expect(
        NotificationActionDispatcher.routeForAction('SOMETHING_NEW', const {
          'route': '/bills',
        }),
        isNull,
      );
    });
  });
}

class _ParityRow {
  final String action;
  final Map<String, dynamic> payload;
  final NotificationActionResolution expected;
  final String? expectedOutcome;
  const _ParityRow(
    this.action,
    this.payload,
    this.expected,
    this.expectedOutcome,
  );
}
