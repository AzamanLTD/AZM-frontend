// lib/services/notification_action_dispatcher.dart
// =============================================================================
// AZAMAN — NOTIFICATION ACTION DISPATCHER (2026-10-25, review 4.1)
//
// One canonical, PURE resolver from a notification's actionPayload to a
// route (or null). The Home notification overlay and the notification hub
// both consume it so a given payload always opens the same destination
// regardless of which surface the user tapped it from.
//
// It resolves ONLY verified routes the payload's own fields supply —
// trade/dispute/queue ids, known action names, and the legacy flat-key /
// route fallbacks the backend has historically emitted. It never invents
// an id: an OPEN_TRADE without a tradeId resolves to null, and the caller
// must show a truthful no-action fallback rather than navigating
// somewhere the payload never named.
// =============================================================================

import 'package:azaman/pay_outside/outside_payment_api.dart' show BillKind;
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/services/business_notice_pages.dart';

/// The dispatch outcome for a notification tap.
enum NotificationActionResolution {
  /// The payload resolves to a canonical route — navigate to [route].
  navigable,

  /// The payload exists but names no destination this app supports.
  unsupportedAction,

  /// The payload has no action at all — a purely informational notice.
  informational,

  /// The payload names an action whose ESTABLISHED behaviour (in
  /// `handleNotificationTap`) is imperative — it needs widget state a
  /// pure route string cannot carry (e.g. OPEN_CHAT pushes
  /// FriendChatScreen with friendship fields). The dispatcher stays
  /// pure: it hands the action back to the caller with [actionName]
  /// and [payload], and the caller forwards both to the established
  /// imperative handler. The dispatcher never invents a stand-in route.
  delegated,
}

class NotificationAction {
  final NotificationActionResolution resolution;
  final String? route;

  /// For [NotificationActionResolution.delegated] only: the original
  /// action name and payload the established imperative handler needs.
  final String? actionName;
  final Map<String, dynamic>? payload;

  const NotificationAction._(
    this.resolution,
    this.route, [
    this.actionName,
    this.payload,
  ]);

  const NotificationAction.navigable(String route)
    : this._(NotificationActionResolution.navigable, route);

  const NotificationAction.unsupportedAction()
    : this._(NotificationActionResolution.unsupportedAction, null);

  const NotificationAction.informational()
    : this._(NotificationActionResolution.informational, null);

  const NotificationAction.delegated(
    String actionName,
    Map<String, dynamic>? payload,
  ) : this._(NotificationActionResolution.delegated, null, actionName, payload);
}

abstract final class NotificationActionDispatcher {
  /// Resolves [payload] (an `actionPayload` map) to a navigable action.
  ///
  /// Pure: no context, no navigation, no side effects — safe to unit test
  /// exhaustively and safe for both the overlay and the hub to call.
  ///
  /// Every route it answers with is one the router mounts: a location built
  /// from an id the app would not accept is unsupported, never pushed.
  static NotificationAction resolve(Map<String, dynamic>? payload) {
    final resolved = _resolve(payload);
    final route = resolved.route;
    if (route != null && route != '/' && !isMountedLocation(route)) {
      return const NotificationAction.unsupportedAction();
    }
    return resolved;
  }

  /// A push sent straight to the phone (a chat message, the waiter's buzz)
  /// names what it is about in `type`; every other notification uses
  /// `action`. A type counts as an action only when this app knows it, so an
  /// unknown one still falls back to the payload's allow-listed route.
  static String? _actionOf(Map<String, dynamic> payload) {
    final action = _text(payload['action']);
    if (action != null) return action;
    final type = _text(payload['type']);
    if (type == null) return null;
    if (type == 'PARCEL_UPDATE') return 'OPEN_PARCEL';
    if (type == 'PARCEL_REQUEST_DECLINED') return 'OPEN_TRANSIT_TRIPS';
    return _pushTypes.contains(type) || type.startsWith('TRANSIT_')
        ? type
        : null;
  }

  static const Set<String> _pushTypes = {
    'FRIEND_CHAT',
    'GROUP_CHAT',
    'TICKET_CHAT',
    'TICKET_MESSAGE',
    'PAYMENT_TRANSFER',
    'MONEY_REQUEST',
    'ORDER_TRACKING',
    'WAITER_PASS_READY',
    'WAITER_CONFIRM_NEEDED',
    'WAITER_BILL_ASKED',
    'COUNTER_PROPOSAL',
    'COUNTER_PROPOSAL_ACCEPTED',
    'TABLE_BOOKED',
    'REVIEW_RECEIVED',
  };

  static String? _text(Object? value) {
    final text = value?.toString().trim();
    // Push data is all strings, so a missing server field arrives as a word.
    return text == null || text.isEmpty || text == 'null' || text == 'undefined'
        ? null
        : text;
  }

  /// The friendship a chat notice names: its own field, else the chat route
  /// the server puts beside it (`/friends/chat/<id>`, or `/friends/<id>` from
  /// older senders).
  static String? _friendshipOf(Map<String, dynamic> payload) {
    final id = _text(payload['friendshipId']);
    if (id != null) return id;
    final match = RegExp(
      r'^/friends/(?:chat/)?([^/?#]+)$',
    ).firstMatch(_text(payload['route']) ?? '');
    final fromRoute = match?.group(1);
    return fromRoute == 'requests' || fromRoute == 'chat' ? null : fromRoute;
  }

  /// The page of the payment that [about] names by `kind` and `billId`, for
  /// the shop. Null when it names none.
  static String? paymentToCheck(Map<String, dynamic>? about) =>
      switch (_bill(about)) {
        (final kind, final id) => AzRoutes.paymentToCheck(kind.wire, id),
        null => null,
      };

  /// Whose notice about a business this is, or null when it is not one.
  static NoticeFor? _noticeFor(Map<String, dynamic> payload, String? action) =>
      switch (payload['side']) {
        'WORKER' => NoticeFor.self,
        'BUSINESS' when action == 'OPEN_WORK' => NoticeFor.staff,
        'BUSINESS' => NoticeFor.owner,
        _ when action == 'VIEW_BUSINESS_ORDER' => NoticeFor.owner,
        _ => null,
      };

  static (BillKind, String)? _bill(Map<String, dynamic>? about) {
    final kind = BillKind.of(_text(about?['kind']));
    final id = _text(about?['billId']);
    return kind == null || id == null || !_idPattern.hasMatch(id)
        ? null
        : (kind, id);
  }

  static NotificationAction _conversation(
    String actionName,
    String idField,
    String? id,
    Map<String, dynamic> payload, {
    required String fallback,
  }) {
    if (id == null) return NotificationAction.navigable(fallback);
    if (!_idPattern.hasMatch(id)) {
      return const NotificationAction.unsupportedAction();
    }
    return NotificationAction.delegated(actionName, {...payload, idField: id});
  }

  static NotificationAction _resolve(Map<String, dynamic>? payload) {
    if (payload == null) return const NotificationAction.informational();

    // A payment made to a shop directly opens for the people who answer it.
    // Its `route` is for apps that do not know this page.
    if (payload['type'] == 'VERIFY_PHONE') {
      return const NotificationAction.navigable(AzRoutes.verifyPhone);
    }
    if (payload['type'] == 'ADD_RECEIVING_METHOD') {
      return const NotificationAction.navigable(
        '/payment-requests?setup=receiving',
      );
    }
    if (payload['type'] == 'ANNOUNCEMENT') {
      return const NotificationAction.informational();
    }
    if (payload['type'] == 'OUTSIDE_PAYMENT') {
      if (payload['side'] == 'BUSINESS') {
        return NotificationAction.navigable(
          paymentToCheck(payload) ?? '/business/notifications',
        );
      }
      // And for the customer: the shop answered, or gives money back.
      if (payload['side'] == 'PAYER') {
        if (_bill(payload) case (final kind, final id)) {
          return NotificationAction.navigable(
            AzRoutes.payOutside(kind.wire, id),
          );
        }
      }
    }

    final action = _actionOf(payload);

    // About a business, or somebody's work there: `opens` names the page.
    if (_noticeFor(payload, action) case final who?) {
      final page = businessNoticePage(
        payload,
        business:
            _text(payload['businessId']) ?? _text(payload['businessProfileId']),
        who: who,
      );
      if (page != null) return NotificationAction.navigable(page);
    }

    // Seats reserved on the owner's own coach: their business notifications,
    // not their own trips.
    if (action == 'TRANSIT_BOOKING_NEW') {
      return const NotificationAction.navigable('/business/notifications');
    }

    if (action != null && action.startsWith('TRANSIT_')) {
      // A seat held at the station counter is paid from the departures; every
      // other trip notice is about a trip the passenger already has.
      return NotificationAction.navigable(
        action == 'TRANSIT_COUNTER_HOLD'
            ? '/marketplace/transit'
            : '/bookings?tab=trips',
      );
    }

    switch (action) {
      // ── Disputes ─────────────────────────────────────────────────────
      case 'OPEN_DISPUTE':
        final disputeId = payload['disputeId']?.toString();
        if (disputeId != null && disputeId.isNotEmpty) {
          return NotificationAction.navigable('/dispute/$disputeId');
        }
        return const NotificationAction.unsupportedAction();

      // ── Friends & DMs ────────────────────────────────────────────────
      case 'OPEN_FRIEND_REQUEST':
        return NotificationAction.navigable(
          _text(payload['friendshipId']) == null
              ? '/friends'
              : '/friends?show=requests',
        );

      // A direct chat opens itself when the payload says which one, else the
      // chat list. A chat screen needs the friend's name, which no payload
      // carries, so the caller opens it (see [delegated]).
      case 'FRIEND_CHAT':
      case 'OPEN_FRIEND_CHAT':
      case 'OPEN_FRIEND_TRANSFER_REQUEST':
      case 'OPEN_SHARED_BILL_REQUEST':
        return _conversation(
          'OPEN_FRIEND_CHAT',
          'friendshipId',
          _friendshipOf(payload),
          payload,
          fallback: '/friends',
        );

      case 'GROUP_CHAT':
      case 'OPEN_GROUP':
      case 'OPEN_GROUP_PROFILE':
        return _conversation(
          'OPEN_GROUP',
          'groupId',
          _text(payload['groupId']),
          payload,
          fallback: '/messages',
        );

      case 'TICKET_CHAT':
      case 'TICKET_MESSAGE':
      case 'OPEN_TICKET':
        return _conversation(
          'OPEN_TICKET',
          'ticketId',
          _text(payload['ticketId']),
          payload,
          fallback: '/messages',
        );

      // These name a server conversation, which is not a friendship id, so
      // the chat list is the closest true place.
      case 'PAYMENT_TRANSFER':
      case 'MONEY_REQUEST':
        return const NotificationAction.navigable('/messages');

      // The server's payment-request notice names this action and the
      // standalone requests screen, where the member pays or leaves it.
      case 'OPEN_PAYMENT_REQUESTS':
        return const NotificationAction.navigable('/payment-requests');

      // ── Azaman support ────────────────────────────────────────────────
      case 'OPEN_SUPPORT':
        final conversation = _text(payload['conversationId']);
        return NotificationAction.navigable(
          conversation != null && _idPattern.hasMatch(conversation)
              ? '/support/$conversation'
              : '/support',
        );

      // ── Wallet / balance-related ──────────────────────────────────────
      // No dedicated wallet route — the destination is the surface the
      // user is already on (MainWrapper/Home). There is nothing to push.
      // One that names a transaction opens the list that holds it.
      case 'OPEN_WALLET':
        return _text(payload['reference']) == null
            ? const NotificationAction.informational()
            : const NotificationAction.navigable('/transactions');
      case 'WITHDRAWAL_STATUS':
        return const NotificationAction.navigable('/transactions');

      // ── KYC / account status ──────────────────────────────────────────
      case 'KYC_STATUS':
      case 'ACCOUNT_STATUS':
      case 'VIEW_ACCOUNT':
      case 'OPEN_TRADE_ACCOUNTS':
        return const NotificationAction.navigable('/settings');
      case 'OPEN_KYC':
        return const NotificationAction.navigable('/profile');
      // A new sign-in: the activity list is where sign-ins are listed.
      case 'SECURITY_ALERT':
        return const NotificationAction.navigable('/account/activity');
      case 'ACCOUNT_DELETION_REQUESTED':
      case 'ACCOUNT_DELETION_CANCELLED':
      case 'ACCOUNT_DELETION_BLOCKED':
        return const NotificationAction.navigable('/account/delete');

      // ── Savings ────────────────────────────────────────────────────────
      case 'VIEW_SAVINGS':
      case 'OPEN_VAULT':
      case 'VIEW_VAULT':
      case 'VIEW_VAULT_RECEIPT':
        return const NotificationAction.navigable('/savings');

      // ── Marketplace ───────────────────────────────────────────────────
      // OPEN_MARKETPLACE is the stores marketplace: the store itself when
      // the payload names it, else the marketplace (on its category when
      // given). The retired buy-and-sell board's OPEN_AD, OPEN_TRADE,
      // PING_TOPUP and OPEN_QUEUE actions are unsupported: they fall to the
      // default below and never navigate.
      case 'OPEN_MARKETPLACE':
        final storeId = payload['businessProfileId']?.toString();
        if (storeId != null && storeId.isNotEmpty) {
          return NotificationAction.navigable('/storefront/$storeId');
        }
        final category = payload['category']?.toString();
        return NotificationAction.navigable(
          category == null || category.isEmpty
              ? '/business-market'
              : '/business-market?category=${Uri.encodeQueryComponent(category)}',
        );

      // Quotes belong to the buyer. Ignore any supplied path or amount.
      case 'VIEW_SHOP_QUOTE':
        return const NotificationAction.navigable('/my-orders');

      // A new order for the owner's store, from a server that does not say
      // which one: their business notifications. Older servers sent route
      // '/business/orders', which matched /business/:bizId.
      case 'VIEW_BUSINESS_ORDER':
      case 'COUNTER_PROPOSAL_ACCEPTED':
      case 'TABLE_BOOKED':
        return const NotificationAction.navigable('/business/notifications');
      case 'REVIEW_RECEIVED':
        final reviewed = _text(payload['businessProfileId']);
        return NotificationAction.navigable(
          reviewed == null || !_idPattern.hasMatch(reviewed)
              ? '/business/notifications'
              : AzRoutes.businessReviews(
                  reviewed,
                  review: _text(payload['reviewId']),
                ),
        );
      // Somebody's own work, or work they may answer.
      case 'OPEN_WORK':
        return const NotificationAction.navigable(AzRoutes.workerHub);
      case 'BUSINESS_KYB_RESULT':
        return const NotificationAction.navigable('/business-market/dashboard');
      case 'OPEN_AUCTION':
        return const NotificationAction.navigable('/azm-auction');

      // The store offered the customer another time for their booking.
      case 'COUNTER_PROPOSAL':
        return const NotificationAction.navigable('/bookings?tab=reservations');

      // A bill from a store. The customer pays it on the bill's own page; the
      // store hears that it was paid in its business notifications.
      case 'OPEN_INVOICE':
        if ((_text(payload['route']) ?? '').startsWith('/business/')) {
          return const NotificationAction.navigable('/business/notifications');
        }
        final invoiceId = _text(payload['invoiceId']);
        return NotificationAction.navigable(
          invoiceId == null
              ? '/business-market/invoices'
              : '/business-market/invoices/$invoiceId',
        );

      // A till asks whether this is them, or their receipt came or changed.
      case 'OPEN_TILL_BASKET':
        final basketId = _text(payload['basketId']);
        return basketId == null
            ? const NotificationAction.unsupportedAction()
            : NotificationAction.navigable(AzRoutes.tillBasket(basketId));
      case 'OPEN_TILL_RECEIPT':
        final soldId = _text(payload['orderId']);
        return soldId == null
            ? NotificationAction.navigable(AzRoutes.ordersBookingsTab('bills'))
            : NotificationAction.navigable(AzRoutes.tillReceipt(soldId));

      // A bill shared at a table.
      case 'OPEN_SHARED_BILL':
        final tabId = _text(payload['tabId']);
        return tabId == null
            ? const NotificationAction.unsupportedAction()
            : NotificationAction.navigable('/business-market/dine-in/$tabId');

      // The waiter's buzz: dishes on the pass, dishes waiting to be confirmed,
      // or a table that asked for its bill.
      case 'WAITER_PASS_READY':
      case 'WAITER_CONFIRM_NEEDED':
      case 'WAITER_BILL_ASKED':
        return const NotificationAction.navigable('/worker');

      // ── Susu deep-link actions (restored 2026-10-25, review 4.2) ────────
      // Established behaviour (handleNotificationTap, Phase 4 susu sprint):
      // OPEN_SUSU with a susuId → the susu detail route; without → the
      // susu hub. Never an invented id: the hub IS the honest fallback.
      case 'OPEN_SUSU':
        final susuId = _text(payload['susuId'] ?? payload['susuGroupId']);
        return (susuId != null && susuId.isNotEmpty)
            ? NotificationAction.navigable('/susu/$susuId')
            : const NotificationAction.navigable('/susu');

      case 'OPEN_SUSU_CONTRACT':
        final susuId = _text(payload['susuGroupId'] ?? payload['susuId']);
        return NotificationAction.navigable(
          susuId == null ? '/susu' : '/susu/$susuId/contract',
        );
      case 'OPEN_VOUCHES':
        return const NotificationAction.navigable('/susu');

      // OPEN_SUSU_INVITE prefers the LINK-channel token (the public
      // redemption route), then the susuId detail route, then the hub —
      // the exact preference order the established handler uses.
      case 'OPEN_SUSU_INVITE':
        final token = payload['token']?.toString();
        final susuId = payload['susuId']?.toString();
        if (token != null && token.isNotEmpty) {
          return NotificationAction.navigable('/susu/invite/$token');
        }
        if (susuId != null && susuId.isNotEmpty) {
          return NotificationAction.navigable('/susu/$susuId');
        }
        return const NotificationAction.navigable('/susu');

      // OPEN_DEPOSIT_FOR_SUSU pre-fills Add Cash exactly like the
      // established handler: amount + memo 'susu:<id>' trace (Req 12.4).
      case 'OPEN_DEPOSIT_FOR_SUSU':
        final amount = payload['amount']?.toString();
        final susuId = payload['susuId']?.toString();
        final params = <String>[
          if (amount != null && amount.isNotEmpty)
            'amount=${Uri.encodeQueryComponent(amount)}',
          if (susuId != null && susuId.isNotEmpty)
            'memo=${Uri.encodeQueryComponent('susu:$susuId')}',
        ];
        return NotificationAction.navigable(
          params.isEmpty ? '/deposit' : '/deposit?${params.join('&')}',
        );

      // ── Order tracking (restored 4.2) ──────────────────────────────────
      // Established behaviour: only an orderId the payload actually
      // supplies navigates; a missing id is unsupported, never invented.
      case 'OPEN_ORDER':
      case 'ORDER_TRACKING':
        final orderId = payload['orderId']?.toString();
        if (orderId == null || orderId.isEmpty) {
          return const NotificationAction.unsupportedAction();
        }
        final orderRef = payload['orderRef']?.toString();
        return NotificationAction.navigable(
          orderRef == null || orderRef.isEmpty
              ? '/orders/$orderId/tracking'
              : '/orders/$orderId/tracking'
                    '?orderRef=${Uri.encodeQueryComponent(orderRef)}',
        );

      // ── Transit: "You were boarded by ID check" → confirm or report it ──
      // A parcel somebody sent or gets stands above their trips.
      case 'OPEN_PARCEL':
        final parcel = payload['parcelId'];
        if (payload['type'] == 'PARCEL_UPDATE' &&
            parcel is String &&
            _text(parcel) != null &&
            _idPattern.hasMatch(parcel)) {
          return NotificationAction.navigable(
            '/bookings?tab=trips&parcel=$parcel',
          );
        }
        return const NotificationAction.navigable('/bookings?tab=trips');
      case 'OPEN_TRANSIT_TRIPS':
        // A declined request has no waybill and may have no passenger seat.
        if (payload['type'] == 'PARCEL_REQUEST_DECLINED') {
          final history = AzRoutes.ordersBookingsTab('parcels');
          final request = payload['requestId'];
          if (request is String &&
              _text(request) != null &&
              _idPattern.hasMatch(request)) {
            return NotificationAction.navigable('$history&request=$request');
          }
          return NotificationAction.navigable(history);
        }
        return const NotificationAction.navigable('/bookings?tab=trips');

      // ── KYC proof of residency (restored 4.2) ──────────────────────────
      case 'OPEN_PROOF_OF_RESIDENCY':
        return const NotificationAction.navigable('/proof-of-residency');

      // ── Default payload action (restored 4.2) ─────────────────────────
      // The BE's _ensureDeepLink stamps bare/default payloads with
      // { route: '/', action: 'OPEN_HOME' }; the established destination
      // is the home surface ('/').
      case 'OPEN_HOME':
        return const NotificationAction.navigable('/');

      // ── Chat (restored 4.2, imperative) ────────────────────────────────
      // OPEN_CHAT's established behaviour pushes FriendChatScreen with
      // friendship state (conversationId, friendName, friendId) that a
      // pure route cannot carry — and the hub fallback needs the same
      // logic. The dispatcher delegates: the caller forwards the action
      // to the established imperative handler. It never invents a
      // stand-in route for a chat the payload actually identified.
      case 'OPEN_CHAT':
        return NotificationAction.delegated(action!, payload);
      // ── Fallback: legacy payload shapes ──────────────────────────────
      default:
        // An action name this app does not support is reported as such.
        // The caller must NOT navigate somewhere the payload never
        // named — an unknown action's incidental tradeId is not a
        // navigation instruction, so the unsupported check comes BEFORE
        // the legacy flat-key fallback.
        if (action != null && action.isNotEmpty) {
          return const NotificationAction.unsupportedAction();
        }
        // Legacy: some older notifications used a flat disputeId key
        // without an action field. A flat tradeId is ignored: the trade
        // screens are gone.
        final disputeId = payload['disputeId']?.toString();
        if (disputeId != null && disputeId.isNotEmpty) {
          return NotificationAction.navigable('/dispute/$disputeId');
        }
        // Route field as last resort, but ONLY for locations the router
        // mounts: a route string is arbitrary navigation input, so a typo, a
        // retired route or an injected value resolves to unsupportedAction
        // and is never pushed (see [isMountedLocation]).
        final route = _text(payload['route']);
        if (route != null) {
          final location = _currentLocation(route);
          return isMountedLocation(location)
              ? NotificationAction.navigable(location)
              : const NotificationAction.unsupportedAction();
        }
        return const NotificationAction.informational();
    }
  }

  /// Where the app now shows what an address the server still sends names.
  static String _currentLocation(String route) => switch (route) {
    '/my-bookings' => '/bookings',
    '/business/orders' ||
    '/business/bookings' ||
    '/business/reservations' => '/business/notifications',
    '/friends/requests' => '/friends?show=requests',
    '/settings/delete-account' => '/account/delete',
    '/wallet' => '/transactions',
    _ => route,
  };

  /// The route a tapped push, banner or cold-start notification should open
  /// for [action], or null when there is nothing to open.
  ///
  /// The in-app bell resolves every notification through [resolve], but the
  /// push path only knew a short list of action names, so a tap on a payment
  /// request, a bill, a store order or a transit notice opened nothing. This
  /// asks the same resolver, so a notification opens the same place from the
  /// bell and from the lock screen. The home route is left out: the app is
  /// already there once it has opened.
  static String? routeForAction(String action, Map<String, dynamic>? payload) {
    final resolved = resolve(<String, dynamic>{...?payload, 'action': action});
    if (resolved.resolution != NotificationActionResolution.navigable) {
      return null;
    }
    final route = resolved.route;
    if (route == null || route == '/') return null;
    return route;
  }

  /// An id as it may appear in a path the app builds or accepts.
  static final RegExp _idPattern = RegExp(r'^[A-Za-z0-9_-]{1,200}$');

  /// The closed list of locations a notification may open, written as the
  /// router writes them (`:id` is one id). New routes join it by name, in
  /// review; a test holds every entry to the router's own table.
  static const List<String> mountedPatterns = [
    '/account/activity',
    '/account/delete',
    '/azm-auction',
    '/bills',
    '/bills/add',
    '/bills/pay/:id',
    '/bills/request',
    '/bills/request/:id',
    '/biz/cart',
    '/biz/saved',
    '/bookings',
    '/business/notifications',
    '/business/register',
    '/business/search',
    '/business/:id',
    '/business/:id/products',
    '/business-market',
    '/business-market/dashboard',
    '/business-market/dine-in/:id',
    '/business-market/invoices',
    '/business-market/invoices/:id',
    '/business-market/mix',
    '/business-market/orders',
    '/business-market/:id/hotel-booking',
    '/business-market/:id/stories',
    '/business-market/:id/transit',
    '/card-transfer',
    '/close-friends',
    '/convert',
    '/deposit',
    '/discover/storefronts',
    '/dispute/:id',
    '/friends',
    '/leaderboard', // retired: the router redirects it to Home
    '/loyalty-cards',
    '/marketplace/booking/checkin-qr/:id',
    '/marketplace/business/checkin',
    '/marketplace/business/trips',
    '/marketplace/transit',
    '/marketplace/transit/boarding/:id',
    '/marketplace/transit/my-trips',
    '/marketplace/transit/:id/seats',
    '/messages',
    '/my-orders',
    '/notification-preferences',
    '/notifications',
    '/orders/:id/tracking',
    '/pay-outside/:id/:id',
    '/shopping-code',
    '/till-basket/:id',
    '/till-receipt/:id',
    '/payment-requests',
    AzRoutes.verifyPhone,
    '/business-people',
    '/business-shifts',
    '/business-sales',
    '/business-wages',
    '/business-guests',
    '/business-visitors',
    '/business-money',
    '/business-stock',
    '/business-fuel',
    '/business-invoices',
    '/business-chats',
    '/business-vehicles',
    '/business-trips',
    '/business-rooms',
    '/business-request',
    '/business-goods',
    '/business-place',
    '/business-service',
    '/business-orders',
    '/business-reviews',
    '/business-news',
    '/payments-to-check',
    '/payments-to-check/:id/:id',
    '/profile',
    '/profile/edit',
    '/proof-of-residency',
    '/receive',
    '/referral',
    '/request/:id',
    '/ride/:id',
    '/round-up',
    '/savings',
    '/search',
    '/send',
    '/settings',
    '/spending-insights',
    '/stays/:id',
    '/storefront/:id',
    '/storefront/staking',
    '/story-analytics/:id',
    '/support',
    '/support/:id',
    '/susu',
    '/susu/invite/:id',
    '/susu/:id',
    '/susu/:id/contract',
    '/transactions',
    '/vault/:id/yield',
    '/withdraw',
    '/worker',
    '/worker/ewa',
    '/worker/feedback',
    '/worker/payroll',
    '/worker/shifts',
    '/worker/swaps',
    '/worker/team',
    '/worker/time-off',
  ];

  static final List<List<String>> _patternSegments = [
    for (final pattern in mountedPatterns) pattern.split('/'),
  ];

  /// True when [location] is one the router mounts: a plain in-app path that
  /// matches one of [mountedPatterns], with an optional query. Anything with a
  /// host, a scheme, a backslash, a fragment or an escaped character in its
  /// path is refused.
  static bool isMountedLocation(String location) {
    if (!location.startsWith('/') || location.startsWith('//')) return false;
    if (location.contains(r'\') || location.contains('#')) return false;
    final q = location.indexOf('?');
    var path = q < 0 ? location : location.substring(0, q);
    if (path.length > 1 && path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    final segments = path.split('/');
    return _patternSegments.any((pattern) {
      if (pattern.length != segments.length) return false;
      for (var i = 0; i < pattern.length; i++) {
        final matches = pattern[i] == ':id'
            ? _idPattern.hasMatch(segments[i])
            : pattern[i] == segments[i];
        if (!matches) return false;
      }
      return true;
    });
  }
}
