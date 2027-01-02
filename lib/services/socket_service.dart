// =============================================================================
// AZAMAN UNIFIED SOCKET SERVICE — V6
//
// One singleton owns one Socket.IO connection, one listener registry, and one
// reconnectable room registry. Providers/screens register callbacks here;
// they never create or destroy their own global socket.
// =============================================================================

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart'
    show AppLifecycleListener, AppLifecycleState, WidgetsBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

import 'package:azaman/config.dart';
import 'package:azaman/providers/hologram_provider.dart';
import 'package:azaman/services/realtime_event_deduper.dart';

final socketServiceProvider = Provider<SocketService>((ref) {
  return SocketService.instance;
});

/// How the app opens its live connection.
///
/// A phone has one way in: a web socket. The library offers "polling" there by
/// name only. It opens a web socket all the same and tells the server it is
/// polling, so the server answers it as polling and the connection never opens:
/// it times out after twenty seconds, waits, and starts again for as long as
/// the app is open, and nothing live ever arrives. Polling is a real second
/// choice in a browser, and only there.
@visibleForTesting
List<String> liveTransports({required bool web}) =>
    web ? const ['websocket', 'polling'] : const ['websocket'];

@visibleForTesting
Map<String, dynamic> liveConnectionOptions(String token) => io.OptionBuilder()
    .setTransports(liveTransports(web: kIsWeb))
    .enableAutoConnect()
    .enableReconnection()
    .enableForceNew()
    .enableForceNewConnection()
    .setReconnectionAttempts(double.infinity)
    .setReconnectionDelay(AppConfig.socketReconnectDelayMs)
    .setAuth({'token': token})
    .build();

/// A foreground socket suppresses an extra phone notification only while
/// renewals are reaching the server. Android can suspend a process before
/// its final lifecycle event leaves the socket.
class ForegroundLease {
  Timer? _renewal;

  void report(bool visible, void Function(String, bool) emit) {
    stop();
    emit('app_on_screen', visible);
    if (!visible) return;
    emit('app_screen_lease', true);
    _renewal = Timer.periodic(const Duration(seconds: 25), (_) {
      emit('app_screen_lease', true);
    });
  }

  void stop() {
    _renewal?.cancel();
    _renewal = null;
  }
}

class SocketService {
  SocketService._internal();
  static final SocketService instance = SocketService._internal();

  final _currentSocket = ValueNotifier<io.Socket?>(null);
  ValueListenable<io.Socket?> get socketChanges => _currentSocket;
  io.Socket? get _socket => _currentSocket.value;
  set _socket(io.Socket? value) => _currentSocket.value = value;
  dynamic _ref;
  bool _connecting = false;
  bool _authBlocked = false;
  final FlutterSecureStorage _storage = const FlutterSecureStorage();
  final RealtimeEventDeduper _bizNotificationDeduper = RealtimeEventDeduper();

  String? _currentUserId;
  final Set<String> _joinedTradeRooms = <String>{};
  final Set<String> _joinedFriendRooms = <String>{};
  final Set<String> _joinedGroupRooms = <String>{};
  final Set<String> _joinedOrderRooms = <String>{};
  final Set<String> _joinedDineInTabRooms = <String>{};

  void Function(double, double, String, String)? _onAzmReward;
  void Function(double, double, String, String)? _onAzmSpend;
  final Set<void Function(Map<String, dynamic>)> _tradeUpdateListeners =
      <void Function(Map<String, dynamic>)>{};
  void Function()? _onMarketUpdate;
  // A support event is a hint to reload the customer's own thread. Never
  // forward message bodies across shop screens.
  final _supportUpdates = StreamController<void>.broadcast();
  Stream<void> get supportUpdates => _supportUpdates.stream;

  /// Somebody wrote in a customer chat of a business this person may answer
  /// for: the customer, or a colleague. Only a hint to look again.
  final _customerChatChanges = StreamController<void>.broadcast();
  final _chatPreviews = StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get chatPreviews => _chatPreviews.stream;
  Stream<void> get customerChatChanges => _customerChatChanges.stream;

  /// What this person may do at a job changed: the business paused them,
  /// brought them back, or gave them another job or other rights.
  final _dutyUpdates =
      StreamController<({String business, String kind})>.broadcast();
  Stream<({String business, String kind})> get dutyUpdates =>
      _dutyUpdates.stream;

  void _dutyUpdate(dynamic data) {
    if (data is! Map) return;
    final business = data['businessProfileId'];
    final kind = data['kind'];
    if (business is String &&
        business.isNotEmpty &&
        kind is String &&
        const {'ROOM', 'STOCK'}.contains(kind)) {
      _dutyUpdates.add((business: business, kind: kind));
    }
  }

  final _workAccessChanges = StreamController<void>.broadcast();
  Stream<void> get workAccessChanges => _workAccessChanges.stream;

  final _storyDeletions = StreamController<String>.broadcast();

  /// The id of each story its author deletes, as it happens.
  Stream<String> get storyDeletions => _storyDeletions.stream;

  final Set<void Function(Map<String, dynamic>)> _newNotificationListeners =
      <void Function(Map<String, dynamic>)>{};
  final Set<void Function(Map<String, dynamic>)>
  _notificationsUpdatedListeners = <void Function(Map<String, dynamic>)>{};
  void Function(Map<String, dynamic>)? _onNewTradeRequest;
  void Function(Map<String, dynamic>)? _onBizNotification;
  void Function(int)? _onBizNotificationsUpdated;
  final Set<void Function(Map<String, dynamic>)> _dineInTabEventListeners =
      <void Function(Map<String, dynamic>)>{};
  final Set<void Function(Map<String, dynamic>)> _tabKitchenListeners =
      <void Function(Map<String, dynamic>)>{};
  // The waiter's floor: kitchen-room events and the waiter's own buzz.
  final Set<void Function(String, Map<String, dynamic>)> _floorListeners =
      <void Function(String, Map<String, dynamic>)>{};
  bool _kitchenJoined = false;

  // outside_payment_updated: a bill paid outside Azaman moved on. The payload
  // names the bill and its state, never an amount or an account.
  final _outsidePaymentListeners = <void Function(Map<String, dynamic>)>{};

  // Store orders: shop_order_new (staff, in the store's orders room) and
  // shop_order_updated (staff, and the customer through their user room).
  // Each listener gets the payload and the event name.
  final Set<void Function(Map<String, dynamic>, String)> _shopOrderListeners =
      <void Function(Map<String, dynamic>, String)>{};

  // till_customer_changed: the customer said yes to the till's basket, or
  // "Not mine", on their own phone.
  final _tillCustomerListeners = <void Function(Map<String, dynamic>)>{};

  // till_basket_changed { basket } and till_receipt_changed { orderId, status }:
  // this person's own basket at a till, and a receipt they keep.
  final _tillBasketListeners = <void Function(Map<String, dynamic>)>{};
  final _tillReceiptListeners = <void Function(Map<String, dynamic>)>{};

  final _connections = StreamController<void>.broadcast();
  final _losses = StreamController<void>.broadcast();

  /// The live line is up, for the first time or again: what was said while it
  /// was down has to be read.
  Stream<void> get connections => _connections.stream;

  /// The live line is down: what is on a page may be old.
  Stream<void> get losses => _losses.stream;
  bool _businessOrdersJoined = false;
  String? _businessOrdersWorkplace;
  void Function(Map<String, dynamic>)? _onBusinessOrderDelivered;
  void Function(Map<String, dynamic>)? _onOrderLocation;
  void Function(Map<String, dynamic>)? _onOrderStatus;
  void Function(Map<String, dynamic>)? _onOrderEta;
  final Set<void Function(Map<String, dynamic>, String)> _escrowListeners =
      <void Function(Map<String, dynamic>, String)>{};
  void Function(Map<String, dynamic>)? _onInvoicePaid;
  void Function(Map<String, dynamic>)? _onInvoiceReceived;
  // LAST REVIEW (pending-result cancellation) — deposit settlements are
  // consumed by TWO independent authorities: the deposit surface (its
  // visible result + its per-operation tracking) and the continuation
  // monitor (resolution of stored continuations, which must survive the
  // surface being left). A single callback slot made them mutually
  // exclusive; the established multi-listener pattern (trade updates,
  // escrow events) is the seam both now share.
  final Set<void Function(double, double, String, String)>
  _depositSuccessListeners = <void Function(double, double, String, String)>{};
  void Function(Map<String, dynamic>)? _onWithdrawalProgress;
  void Function(Map<String, dynamic>)? _onWithdrawalSettled;

  void onAzmReward(void Function(double, double, String, String) cb) =>
      _onAzmReward = cb;
  void onAzmSpend(void Function(double, double, String, String) cb) =>
      _onAzmSpend = cb;
  void onTradeUpdate(void Function(Map<String, dynamic>) cb) =>
      _tradeUpdateListeners.add(cb);
  void removeTradeUpdateListener(void Function(Map<String, dynamic>) cb) =>
      _tradeUpdateListeners.remove(cb);
  void onMarketUpdate(void Function() cb) => _onMarketUpdate = cb;
  void onNewNotification(void Function(Map<String, dynamic>) cb) =>
      _newNotificationListeners.add(cb);
  void removeNewNotificationListener(void Function(Map<String, dynamic>) cb) =>
      _newNotificationListeners.remove(cb);
  void onNotificationsUpdated(void Function(Map<String, dynamic>) cb) =>
      _notificationsUpdatedListeners.add(cb);
  void removeNotificationsUpdatedListener(
    void Function(Map<String, dynamic>) cb,
  ) => _notificationsUpdatedListeners.remove(cb);
  void onNewTradeRequest(void Function(Map<String, dynamic>) cb) =>
      _onNewTradeRequest = cb;
  void removeNewTradeRequestListener() => _onNewTradeRequest = null;
  void onBizNotification(void Function(Map<String, dynamic>) cb) =>
      _onBizNotification = cb;
  void removeBizNotificationListener() => _onBizNotification = null;
  void onBizNotificationsUpdated(void Function(int) cb) =>
      _onBizNotificationsUpdated = cb;
  void removeBizNotificationsUpdatedListener() =>
      _onBizNotificationsUpdated = null;
  void onDineInTabEvent(void Function(Map<String, dynamic>) cb) =>
      _dineInTabEventListeners.add(cb);
  void removeDineInTabEventListener(void Function(Map<String, dynamic>) cb) =>
      _dineInTabEventListeners.remove(cb);

  /// tab_kitchen_updated { tabId, lines: [{ tabItemId, kitchenState, ... }] }
  void onTabKitchenUpdated(void Function(Map<String, dynamic>) cb) =>
      _tabKitchenListeners.add(cb);
  void removeTabKitchenUpdatedListener(
    void Function(Map<String, dynamic>) cb,
  ) => _tabKitchenListeners.remove(cb);

  /// The waiter's floor: every event in [floorEvents], with its name.
  void onFloorEvent(void Function(String, Map<String, dynamic>) cb) =>
      _floorListeners.add(cb);
  void removeFloorEventListener(
    void Function(String, Map<String, dynamic>) cb,
  ) => _floorListeners.remove(cb);

  /// Events the waiter's floor listens to: the kitchen room (tickets, the
  /// pass, the hold, who has which table, sold-out dishes) and the waiter's
  /// own buzz (AZM-backend docs/live-events.md).
  static const floorEvents = <String>[
    'kds_new_order',
    'kds_order_updated',
    'kds_pass_ready',
    'kds_hold_changed',
    'menu_item_availability',
    'floor_tab_updated',
    'waiter_pass_ready',
    'waiter_confirm_needed',
    'waiter_estimate_changed',
    'waiter_bill_asked',
    'table_booking_updated',
  ];

  void _dispatchFloor(String event, dynamic data) {
    try {
      final payload = _toMap(data);
      for (final cb in List<void Function(String, Map<String, dynamic>)>.from(
        _floorListeners,
      )) {
        try {
          cb(event, payload);
        } catch (callbackError) {
          debugPrint('[SocketService] $event listener error: $callbackError');
        }
      }
    } catch (e) {
      debugPrint('[SocketService] $event parse error: $e');
    }
  }

  /// Follow the kitchen of the caller's own business (the server picks it).
  /// Kept across reconnects until [leaveBusinessKitchen].
  void joinBusinessKitchen() {
    if (_kitchenJoined) return;
    _kitchenJoined = true;
    final socket = _socket;
    if (socket != null) _emitKitchenRoom(socket, 'join_business_kitchen');
  }

  void leaveBusinessKitchen() {
    if (!_kitchenJoined) return;
    _kitchenJoined = false;
    final socket = _socket;
    if (socket != null) _emitKitchenRoom(socket, 'leave_business_kitchen');
  }

  void _emitKitchenRoom(io.Socket socket, String event) {
    socket.emitWithAck(
      event,
      <String, dynamic>{},
      ack: ([dynamic reply]) {
        if (!AppConfig.enableNetworkLogs) return;
        final ok = reply is Map && reply['ok'] == true;
        if (!ok) debugPrint('[SocketService] $event refused: $reply');
      },
    );
  }

  @visibleForTesting
  int get floorListenerCount => _floorListeners.length;

  @visibleForTesting
  bool get kitchenJoinedForTesting => _kitchenJoined;

  void onOutsidePayment(void Function(Map<String, dynamic>) cb) =>
      _outsidePaymentListeners.add(cb);
  void removeOutsidePaymentListener(void Function(Map<String, dynamic>) cb) =>
      _outsidePaymentListeners.remove(cb);

  void onTillCustomerChanged(void Function(Map<String, dynamic>) cb) =>
      _tillCustomerListeners.add(cb);
  void removeTillCustomerListener(void Function(Map<String, dynamic>) cb) =>
      _tillCustomerListeners.remove(cb);

  void onTillBasketChanged(void Function(Map<String, dynamic>) cb) =>
      _tillBasketListeners.add(cb);
  void removeTillBasketListener(void Function(Map<String, dynamic>) cb) =>
      _tillBasketListeners.remove(cb);

  void onTillReceiptChanged(void Function(Map<String, dynamic>) cb) =>
      _tillReceiptListeners.add(cb);
  void removeTillReceiptListener(void Function(Map<String, dynamic>) cb) =>
      _tillReceiptListeners.remove(cb);

  /// shop_order_new { orderId, orderRef, itemCount, fulfilment, currency,
  /// amount } and shop_order_updated { orderId, orderRef, fulfilment, stage,
  /// stageAt, status }.
  void onShopOrderEvent(void Function(Map<String, dynamic>, String) cb) =>
      _shopOrderListeners.add(cb);
  void removeShopOrderEventListener(
    void Function(Map<String, dynamic>, String) cb,
  ) => _shopOrderListeners.remove(cb);

  void onBusinessOrderDelivered(void Function(Map<String, dynamic>) cb) =>
      _onBusinessOrderDelivered = cb;
  void onOrderLocation(void Function(Map<String, dynamic>) cb) =>
      _onOrderLocation = cb;
  void onOrderStatus(void Function(Map<String, dynamic>) cb) =>
      _onOrderStatus = cb;
  void onOrderEta(void Function(Map<String, dynamic>) cb) => _onOrderEta = cb;
  void onEscrowEvent(void Function(Map<String, dynamic>, String) cb) =>
      _escrowListeners.add(cb);
  void removeEscrowEventListener(
    void Function(Map<String, dynamic>, String) cb,
  ) => _escrowListeners.remove(cb);
  void onInvoicePaid(void Function(Map<String, dynamic>) cb) =>
      _onInvoicePaid = cb;
  void onInvoiceReceived(void Function(Map<String, dynamic>) cb) =>
      _onInvoiceReceived = cb;
  void onDepositSuccess(void Function(double, double, String, String) cb) =>
      _depositSuccessListeners.add(cb);

  /// Release exactly one deposit-settlement listener (the deposit surface
  /// removes ITS handler on dispose; the continuation monitor's listener
  /// must survive that and keep resolving stored continuations).
  void removeDepositSuccessListener(
    void Function(double, double, String, String) cb,
  ) => _depositSuccessListeners.remove(cb);

  /// Test-only introspection of the settlement seam: the deposit
  /// surface's listener and the session-wide monitor's listener are
  /// INDEPENDENT — disposing one must never remove the other.
  @visibleForTesting
  int get depositSuccessListenerCountForTesting =>
      _depositSuccessListeners.length;

  /// The single dispatch path for a deposit settlement — used by the live
  /// `deposit_success` socket event and by the test seam below, so widget
  /// regressions exercise the exact production listener fan-out.
  void _dispatchDepositSuccess(
    double amountGhs,
    double amountUsdc,
    String provider,
    String reference,
  ) {
    for (final cb in List<void Function(double, double, String, String)>.from(
      _depositSuccessListeners,
    )) {
      try {
        cb(amountGhs, amountUsdc, provider, reference);
      } catch (callbackError) {
        debugPrint(
          '[SocketService] deposit_success listener error: $callbackError',
        );
      }
    }
  }

  /// Test-only seam: deliver a deposit settlement through the REAL
  /// listener fan-out without a live connection. No production call site
  /// touches this.
  @visibleForTesting
  void emitDepositSuccessForTesting(
    double amountGhs,
    double amountUsdc,
    String provider,
    String reference,
  ) => _dispatchDepositSuccess(amountGhs, amountUsdc, provider, reference);
  void onWithdrawalProgress(void Function(Map<String, dynamic>) cb) =>
      _onWithdrawalProgress = cb;
  void onWithdrawalSettled(void Function(Map<String, dynamic>) cb) =>
      _onWithdrawalSettled = cb;

  /// r42 withdrawal progress sheet: release the singleton withdrawal
  /// callbacks when the sheet closes, so a disposed sheet stops receiving
  /// events and a later sheet can subscribe cleanly.
  void removeWithdrawalListeners() {
    _onWithdrawalProgress = null;
    _onWithdrawalSettled = null;
  }

  void removeOrderLocationListener(void Function(Map<String, dynamic>) cb) {
    if (_onOrderLocation == cb) _onOrderLocation = null;
  }

  void removeOrderStatusListener(void Function(Map<String, dynamic>) cb) {
    if (_onOrderStatus == cb) _onOrderStatus = null;
  }

  void removeOrderEtaListener(void Function(Map<String, dynamic>) cb) {
    if (_onOrderEta == cb) _onOrderEta = null;
  }

  void removeInvoicePaidListener(void Function(Map<String, dynamic>) cb) {
    if (_onInvoicePaid == cb) _onInvoicePaid = null;
  }

  void removeInvoiceReceivedListener(void Function(Map<String, dynamic>) cb) {
    if (_onInvoiceReceived == cb) _onInvoiceReceived = null;
  }

  @visibleForTesting
  bool get hasNewTradeRequestListener => _onNewTradeRequest != null;

  @visibleForTesting
  bool get hasBizNotificationListener => _onBizNotification != null;

  @visibleForTesting
  bool get hasBizNotificationsUpdatedListener =>
      _onBizNotificationsUpdated != null;

  @visibleForTesting
  int get dineInTabListenerCount => _dineInTabEventListeners.length;

  @visibleForTesting
  int get tabKitchenListenerCount => _tabKitchenListeners.length;

  @visibleForTesting
  int get shopOrderListenerCount => _shopOrderListeners.length;

  @visibleForTesting
  bool get businessOrdersJoinedForTesting => _businessOrdersJoined;

  @visibleForTesting
  String? get businessOrdersWorkplaceForTesting => _businessOrdersWorkplace;

  @visibleForTesting
  Set<String> get joinedDineInTabRoomsForTesting =>
      Set.unmodifiable(_joinedDineInTabRooms);

  @visibleForTesting
  void dispatchTestEvent(String event, dynamic data) {
    switch (event) {
      case 'duty_handover_changed':
        _dutyUpdate(data);
        break;
      case 'new_trade_request':
        _safeMapCallback(_onNewTradeRequest, data, event);
        break;
      case 'biz_notification':
        _handleBizNotification(data);
        break;
      case 'biz_notifications_updated':
        try {
          _onBizNotificationsUpdated?.call(_toInt(_toMap(data)['unreadCount']));
        } catch (e) {
          debugPrint('[SocketService] $event parse error: $e');
        }
        break;
      case 'dine_in_tab_opened':
      case 'dine_in_item_added':
      case 'dine_in_tab_finalized':
      case 'dine_in_tab_paid':
        _dispatchMapListeners(_dineInTabEventListeners, data, event);
        break;
      case 'tab_kitchen_updated':
        _dispatchMapListeners(_tabKitchenListeners, data, event);
        break;
      case 'till_customer_changed':
        _dispatchMapListeners(_tillCustomerListeners, data, event);
        break;
      case 'till_basket_changed':
        _dispatchMapListeners(_tillBasketListeners, data, event);
        break;
      case 'till_receipt_changed':
        _dispatchMapListeners(_tillReceiptListeners, data, event);
        break;
      case 'kds_new_order':
      case 'kds_order_updated':
      case 'kds_pass_ready':
      case 'kds_hold_changed':
      case 'menu_item_availability':
      case 'floor_tab_updated':
      case 'waiter_pass_ready':
      case 'waiter_confirm_needed':
      case 'waiter_estimate_changed':
      case 'waiter_bill_asked':
      case 'table_booking_updated':
        _dispatchFloor(event, data);
      case 'shop_order_new':
      case 'shop_order_updated':
        _dispatchShopOrder(data, event);
        break;
      default:
        throw ArgumentError.value(event, 'event', 'Unsupported test event');
    }
  }

  static String get _resolvedHost {
    var host = AppConfig.socketUrl;
    try {
      if (!kIsWeb && Platform.isAndroid) {
        host = host.replaceFirst('localhost', '10.0.2.2');
      }
    } catch (_) {}
    return host;
  }

  AppLifecycleListener? _screen;
  bool _onScreen = false;
  final _foreground = ForegroundLease();

  /// Tells the server whether the app is in front of the person. While it is,
  /// the app shows what comes in itself and the phone does not ring; once it is
  /// put away, every alert goes to the phone, also while this line still lives.
  void _tellScreen(bool onScreen) {
    _onScreen = onScreen;
    final socket = _socket;
    if (socket == null || !socket.connected) {
      _foreground.stop();
      return;
    }
    _foreground.report(onScreen, (event, value) {
      if (identical(_socket, socket) && socket.connected) {
        socket.emit(event, value);
      }
    });
  }

  void _followScreen() {
    if (_screen != null) return;
    final now = WidgetsBinding.instance.lifecycleState;
    _onScreen = now == AppLifecycleState.resumed;
    _screen = AppLifecycleListener(
      onStateChange: (state) {
        final onScreen = onScreenIn(state);
        if (onScreen != null && onScreen != _onScreen) _tellScreen(onScreen);
      },
    );
  }

  /// Null for a moment that changes nothing: a call sheet or the phone's own
  /// notification shade drawn over the app.
  @visibleForTesting
  static bool? onScreenIn(AppLifecycleState state) => switch (state) {
    AppLifecycleState.resumed => true,
    AppLifecycleState.inactive => null,
    AppLifecycleState.hidden ||
    AppLifecycleState.paused ||
    AppLifecycleState.detached => false,
  };

  void init(WidgetRef ref) {
    _ref = ref;
    _connect();
  }

  /// The sign-in the open connection was made with.
  String? _socketToken;

  /// Makes sure the signed-in person has a live connection, and leaves a good
  /// one alone. Dropping it would also drop the open chats and every listener,
  /// so it is only made again for a new sign-in or after a refusal.
  Future<void> keepConnected(Ref ref) async {
    _ref = ref;
    if (_socket == null && !_authBlocked) return _connect();
    final generation = _connectionGeneration;
    final token = await _storage.read(key: 'auth_token');
    if (generation != _connectionGeneration) return;
    if (_authBlocked || token != _socketToken) await forceReconnect();
  }

  int _connectionGeneration = 0;

  Future<void> _connect() async {
    if (AppConfig.demoMode || _socket != null || _connecting || _authBlocked) {
      return;
    }
    _connecting = true;
    final generation = ++_connectionGeneration;

    try {
      final token = await _storage.read(key: 'auth_token');
      if (generation != _connectionGeneration) return;
      if (token == null || token.isEmpty) {
        _connecting = false;
        return;
      }

      final socket = io.io(_resolvedHost, liveConnectionOptions(token));

      _socket = socket;
      _socketToken = token;
      _attachListeners(socket);
      _connecting = false;
    } catch (e) {
      if (generation != _connectionGeneration) return;
      _connecting = false;
      _socket = null;
      debugPrint('[SocketService] connection setup failed: $e');
    }
  }

  void _attachListeners(io.Socket socket) {
    _followScreen();
    socket.onConnect((_) {
      if (!identical(_socket, socket)) return;
      _authBlocked = false;
      _tellScreen(_onScreen);
      if (AppConfig.enableNetworkLogs) {
        debugPrint('[SocketService] connected id=${socket.id}');
      }
      _restoreRooms(socket);
      _connections.add(null);
    });

    socket.onDisconnect((reason) {
      if (!identical(_socket, socket)) return;
      _foreground.stop();
      _losses.add(null);
      if (AppConfig.enableNetworkLogs) {
        debugPrint('[SocketService] disconnected: $reason');
      }
    });

    socket.onConnectError((err) {
      final message = err.toString();
      if (AppConfig.enableNetworkLogs) {
        debugPrint('[SocketService] connect error: $message');
      }
      if (_isAuthError(message)) {
        _authBlocked = true;
        socket.io.disconnect();
      }
    });

    socket.on('balance_update', (_) {
      if (_ref != null) unawaited(refreshCanonicalBalance(_ref));
    });

    socket.on('rate_update', (data) {
      try {
        final rate = _toDouble(_toMap(data)['rate']);
        if (rate > 0) _read(oracleRateProvider.notifier).state = rate;
      } catch (e) {
        debugPrint('[SocketService] rate_update parse error: $e');
      }
    });

    socket.on('deposit_success', (data) {
      try {
        final raw = _toMap(data);
        _dispatchDepositSuccess(
          _toDouble(raw['amountGhs']),
          _toDouble(raw['amountUsdc']),
          raw['provider']?.toString() ?? 'MOBILE_MONEY',
          raw['reference']?.toString() ?? '',
        );
        if (_ref != null) unawaited(refreshCanonicalBalance(_ref));
      } catch (e) {
        debugPrint('[SocketService] deposit_success parse error: $e');
      }
    });

    socket.on(
      'withdrawal_progress',
      (data) =>
          _safeMapCallback(_onWithdrawalProgress, data, 'withdrawal_progress'),
    );
    socket.on('withdrawal_settled', (data) {
      _safeMapCallback(_onWithdrawalSettled, data, 'withdrawal_settled');
      if (_ref != null) unawaited(refreshCanonicalBalance(_ref));
    });

    socket.on('azm_reward', (data) => _handleAzmEvent(data, true));
    socket.on('azm_spend', (data) => _handleAzmEvent(data, false));

    socket.on(
      'trade_update',
      (data) =>
          _dispatchMapListeners(_tradeUpdateListeners, data, 'trade_update'),
    );
    socket.on('biz_new_message', (_) => _supportUpdates.add(null));
    socket.on('customer_chat_changed', (_) => _customerChatChanges.add(null));
    socket.on('chat_preview', (data) {
      if (identical(socket, _socket) && data is Map<String, dynamic>) {
        _chatPreviews.add(data);
      }
    });
    socket.on('duty_handover_changed', _dutyUpdate);
    socket.on('work_access_changed', (_) => _workAccessChanges.add(null));
    socket.on('story_deleted', (data) {
      if (data is Map && data['storyId'] != null) {
        _storyDeletions.add('${data['storyId']}');
      }
    });
    socket.on('market_update', (_) => _safeVoidCallback(_onMarketUpdate));
    socket.on(
      'new_notification',
      (data) => _dispatchMapListeners(
        _newNotificationListeners,
        data,
        'new_notification',
      ),
    );
    socket.on(
      'notifications_updated',
      (data) => _dispatchMapListeners(
        _notificationsUpdatedListeners,
        data,
        'notifications_updated',
      ),
    );
    socket.on(
      'new_trade_request',
      (data) => _safeMapCallback(_onNewTradeRequest, data, 'new_trade_request'),
    );
    socket.on('biz_notification', (data) => _handleBizNotification(data));
    socket.on('biz_notifications_updated', (data) {
      try {
        _onBizNotificationsUpdated?.call(_toInt(_toMap(data)['unreadCount']));
      } catch (e) {
        debugPrint('[SocketService] biz_notifications_updated parse error: $e');
      }
    });
    socket.on(
      'dine_in_tab_opened',
      (data) => _dispatchMapListeners(
        _dineInTabEventListeners,
        data,
        'dine_in_tab_opened',
      ),
    );
    socket.on(
      'dine_in_item_added',
      (data) => _dispatchMapListeners(
        _dineInTabEventListeners,
        data,
        'dine_in_item_added',
      ),
    );
    socket.on(
      'tab_kitchen_updated',
      (data) => _dispatchMapListeners(
        _tabKitchenListeners,
        data,
        'tab_kitchen_updated',
      ),
    );
    for (final event in floorEvents) {
      socket.on(event, (data) => _dispatchFloor(event, data));
    }
    socket.on(
      'outside_payment_updated',
      (data) => _dispatchMapListeners(
        _outsidePaymentListeners,
        data,
        'outside_payment_updated',
      ),
    );
    socket.on(
      'till_customer_changed',
      (data) => _dispatchMapListeners(
        _tillCustomerListeners,
        data,
        'till_customer_changed',
      ),
    );
    socket.on(
      'till_basket_changed',
      (data) => _dispatchMapListeners(
        _tillBasketListeners,
        data,
        'till_basket_changed',
      ),
    );
    socket.on(
      'till_receipt_changed',
      (data) => _dispatchMapListeners(
        _tillReceiptListeners,
        data,
        'till_receipt_changed',
      ),
    );
    socket.on(
      'shop_order_new',
      (data) => _dispatchShopOrder(data, 'shop_order_new'),
    );
    socket.on(
      'shop_order_updated',
      (data) => _dispatchShopOrder(data, 'shop_order_updated'),
    );
    socket.on(
      'dine_in_tab_finalized',
      (data) => _dispatchMapListeners(
        _dineInTabEventListeners,
        data,
        'dine_in_tab_finalized',
      ),
    );
    socket.on(
      'dine_in_tab_paid',
      (data) => _dispatchMapListeners(
        _dineInTabEventListeners,
        data,
        'dine_in_tab_paid',
      ),
    );
    socket.on(
      'business_order_delivered',
      (data) => _safeMapCallback(
        _onBusinessOrderDelivered,
        data,
        'business_order_delivered',
      ),
    );

    socket.on(
      'order:location',
      (data) => _safeMapCallback(_onOrderLocation, data, 'order:location'),
    );
    socket.on(
      'order:status',
      (data) => _safeMapCallback(_onOrderStatus, data, 'order:status'),
    );
    socket.on(
      'order:eta',
      (data) => _safeMapCallback(_onOrderEta, data, 'order:eta'),
    );

    for (final event in const [
      'escrow_funded',
      'escrow_settled',
      'escrow_pending_settlement',
      'escrow_disputed',
      'escrow_resolved',
      'escrow_terms_updated',
      'escrow_refunded',
    ]) {
      socket.on(event, (data) => _dispatchEscrow(data, event));
    }
    socket.on(
      'invoice_paid',
      (data) => _safeMapCallback(_onInvoicePaid, data, 'invoice_paid'),
    );
    socket.on(
      'invoice_received',
      (data) => _safeMapCallback(_onInvoiceReceived, data, 'invoice_received'),
    );
  }

  void _handleBizNotification(dynamic data) {
    try {
      final raw = _toMap(data);
      final notificationId = raw['notificationId']?.toString();
      if (!_bizNotificationDeduper.accept(notificationId)) return;
      _onBizNotification?.call(raw);
    } catch (e) {
      debugPrint('[SocketService] biz_notification error: $e');
    }
  }

  void _handleAzmEvent(dynamic data, bool reward) {
    try {
      final raw = _toMap(data);
      final amount = _toDouble(raw[reward ? 'awarded' : 'spent']);
      final source = raw['source']?.toString() ?? '';
      final reason = raw['reason']?.toString() ?? '';
      if (_ref != null) unawaited(refreshCanonicalBalance(_ref));
      final canonicalBalance = _ref != null
          ? _read(balanceDataProvider).azmBalance
          : 0.0;
      if (reward) {
        _onAzmReward?.call(canonicalBalance, amount, source, reason);
      } else {
        _onAzmSpend?.call(canonicalBalance, amount, source, reason);
      }
    } catch (e) {
      debugPrint('[SocketService] AZM event parse error: $e');
    }
  }

  void _restoreRooms(io.Socket socket) {
    if (_currentUserId != null) {
      socket.emit('join_user_room', {'userId': _currentUserId});
      socket.emit('join_balance_room', _currentUserId);
    }
    for (final id in _joinedTradeRooms) {
      socket.emit('join_trade', id);
    }
    for (final id in _joinedFriendRooms) {
      socket.emit('join_friend_chat', {
        'friendshipId': id,
        'userId': _currentUserId,
      });
    }
    for (final id in _joinedGroupRooms) {
      socket.emit('join_group', {'groupId': id, 'userId': _currentUserId});
    }
    for (final id in _joinedOrderRooms) {
      socket.emit('join_order', {'orderId': id});
    }
    // Rooms do not survive a reconnect: rejoin every open table bill.
    for (final id in _joinedDineInTabRooms) {
      _emitTabRoom(socket, 'join_dinein_tab', id);
    }
    if (_kitchenJoined) _emitKitchenRoom(socket, 'join_business_kitchen');
    if (_businessOrdersJoined) _emitOrdersRoom(socket, 'join_business_orders');
  }

  void joinTradeRoom(String tradeId) {
    final id = tradeId.replaceAll('#', '');
    if (!_joinedTradeRooms.add(id)) return;
    _socket?.emit('join_trade', id);
  }

  void leaveTradeRoom(String tradeId) =>
      _joinedTradeRooms.remove(tradeId.replaceAll('#', ''));
  void joinFriendRoom(String friendshipId, String userId) {
    if (!_joinedFriendRooms.add(friendshipId)) return;
    _socket?.emit('join_friend_chat', {
      'friendshipId': friendshipId,
      'userId': userId,
    });
  }

  void leaveFriendRoom(String friendshipId, String userId) {
    _socket?.emit('leave_friend_chat', {
      'friendshipId': friendshipId,
      'userId': userId,
    });
    _joinedFriendRooms.remove(friendshipId);
  }

  void joinGroupRoom(String groupId, String userId) {
    if (!_joinedGroupRooms.add(groupId)) return;
    _socket?.emit('join_group', {'groupId': groupId, 'userId': userId});
  }

  void leaveGroupRoom(String groupId, String userId) {
    _socket?.emit('leave_group', {'groupId': groupId, 'userId': userId});
    _joinedGroupRooms.remove(groupId);
  }

  void joinOrderRoom(String orderId) {
    if (!_joinedOrderRooms.add(orderId)) return;
    _socket?.emit('join_order', {'orderId': orderId});
  }

  void leaveOrderRoom(String orderId) {
    _socket?.emit('leave_order', {'orderId': orderId});
    _joinedOrderRooms.remove(orderId);
  }

  /// Live kitchen updates for a table bill while its screen is open.
  void joinDineInTabRoom(String tabId) {
    if (!_joinedDineInTabRooms.add(tabId)) return;
    final socket = _socket;
    if (socket != null) _emitTabRoom(socket, 'join_dinein_tab', tabId);
  }

  void leaveDineInTabRoom(String tabId) {
    if (!_joinedDineInTabRooms.remove(tabId)) return;
    final socket = _socket;
    if (socket != null) _emitTabRoom(socket, 'leave_dinein_tab', tabId);
  }

  /// The store's orders room, while the staff orders screen is open. The
  /// server picks the room from the signed-in person's own business and
  /// their orders rights; a refused join leaves the screen on its refresh.
  /// [workplaceId] names the store (BusinessProfile.id) for a person with
  /// more than one. Null leaves the choice to the server.
  void joinBusinessOrdersRoom({String? workplaceId}) {
    if (_businessOrdersJoined && _businessOrdersWorkplace == workplaceId) {
      return;
    }
    if (_businessOrdersJoined) leaveBusinessOrdersRoom();
    _businessOrdersJoined = true;
    _businessOrdersWorkplace = workplaceId;
    final socket = _socket;
    if (socket != null) _emitOrdersRoom(socket, 'join_business_orders');
  }

  void leaveBusinessOrdersRoom() {
    if (!_businessOrdersJoined) return;
    _businessOrdersJoined = false;
    final socket = _socket;
    if (socket != null) _emitOrdersRoom(socket, 'leave_business_orders');
    _businessOrdersWorkplace = null;
  }

  void _emitOrdersRoom(io.Socket socket, String event) {
    final store = _businessOrdersWorkplace;
    socket.emitWithAck(
      event,
      <String, dynamic>{if (store != null) 'businessProfileId': store},
      ack: ([dynamic reply]) {
        // A server that ignores the named store answers with the person's
        // default store's room. Leave it: the open screen has its own refresh,
        // and must not follow another store.
        if (event == 'join_business_orders' &&
            store != null &&
            _businessOrdersJoined &&
            _businessOrdersWorkplace == store &&
            reply is Map &&
            reply['ok'] == true &&
            !(reply['rooms'] is List &&
                (reply['rooms'] as List).contains('biz_${store}_orders'))) {
          _emitOrdersRoom(socket, 'leave_business_orders');
        }
        if (!AppConfig.enableNetworkLogs) return;
        final ok = reply is Map && reply['ok'] == true;
        if (!ok) debugPrint('[SocketService] $event refused: $reply');
      },
    );
  }

  void _dispatchShopOrder(dynamic data, String event) {
    try {
      final payload = _toMap(data);
      for (final cb in List<void Function(Map<String, dynamic>, String)>.from(
        _shopOrderListeners,
      )) {
        try {
          cb(payload, event);
        } catch (e) {
          debugPrint('[SocketService] $event listener error: $e');
        }
      }
    } catch (e) {
      debugPrint('[SocketService] $event parse error: $e');
    }
  }

  /// The tab room events take an ack ({ ok, rooms } or { ok: false, code }).
  /// A refused join leaves the screen on its periodic refresh.
  void _emitTabRoom(io.Socket socket, String event, String tabId) {
    socket.emitWithAck(
      event,
      {'tabId': tabId},
      ack: ([dynamic reply]) {
        if (!AppConfig.enableNetworkLogs) return;
        final ok = reply is Map && reply['ok'] == true;
        if (!ok) debugPrint('[SocketService] $event refused: $reply');
      },
    );
  }

  void joinUserRoom(String userId) {
    _currentUserId = userId;
    _socket?.emit('join_user_room', {'userId': userId});
    _socket?.emit('join_balance_room', userId);
  }

  void leaveRoom(String roomId) =>
      _socket?.emit('leave_room', {'roomId': roomId});

  void emit(String event, dynamic data) {
    final socket = _socket;
    if (socket == null || !socket.connected) {
      if (AppConfig.enableNetworkLogs) {
        debugPrint('[SocketService] emit skipped: $event');
      }
      return;
    }
    socket.emit(event, data);
  }

  Future<void> forceReconnect() async {
    _foreground.stop();
    final socket = _socket;
    if (socket != null) {
      socket.offAny();
      socket.disconnect();
      socket.dispose();
    }
    _socket = null;
    _connecting = false;
    _authBlocked = false;
    await _connect();
  }

  void disconnect() {
    _foreground.stop();
    _screen?.dispose();
    _screen = null;
    _connectionGeneration++;
    _socket?.disconnect();
    _socket?.dispose();
    _socket = null;
    _ref = null;
    _connecting = false;
    _authBlocked = false;
    _socketToken = null;
    _currentUserId = null;
    _joinedTradeRooms.clear();
    _joinedFriendRooms.clear();
    _joinedGroupRooms.clear();
    _joinedOrderRooms.clear();
    _joinedDineInTabRooms.clear();
    _kitchenJoined = false;
    _bizNotificationDeduper.clear();
    _clearCallbacks();
  }

  void _clearCallbacks() {
    _onAzmReward = null;
    _onAzmSpend = null;
    _tradeUpdateListeners.clear();
    _onMarketUpdate = null;
    _newNotificationListeners.clear();
    _notificationsUpdatedListeners.clear();
    _onNewTradeRequest = null;
    _onBizNotification = null;
    _onBizNotificationsUpdated = null;
    _dineInTabEventListeners.clear();
    _outsidePaymentListeners.clear();
    _tabKitchenListeners.clear();
    _floorListeners.clear();
    _onBusinessOrderDelivered = null;
    _onOrderLocation = null;
    _onOrderStatus = null;
    _onOrderEta = null;
    _escrowListeners.clear();
    _onInvoicePaid = null;
    _onInvoiceReceived = null;
    _depositSuccessListeners.clear();
    _onWithdrawalProgress = null;
    _onWithdrawalSettled = null;
  }

  bool get isConnected => _socket?.connected ?? false;
  io.Socket? get rawSocket => _socket;

  /// Test-only seam (PR #165 review finding 3): lets widget tests inject a
  /// fake socket so listener-lifecycle regressions are assertable without
  /// a live connection. No production call site touches this.
  @visibleForTesting
  set rawSocketForTesting(io.Socket? socket) => _socket = socket;
  io.Socket? get socket => _socket;
  String? get userId => _currentUserId;
  int get userIdInt => int.tryParse(_currentUserId ?? '0') ?? 0;

  bool _isAuthError(String value) {
    final lower = value.toLowerCase();
    return lower.contains('authentication failed') ||
        lower.contains('token expired') ||
        lower.contains('token superseded') ||
        lower.contains('banned') ||
        lower.contains('no longer exists');
  }

  Map<String, dynamic> _toMap(dynamic data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    throw const FormatException('Expected map payload');
  }

  dynamic _read(dynamic provider) => _ref.read(provider);

  void _dispatchEscrow(dynamic data, String event) {
    try {
      final payload = _toMap(data);
      for (final cb in List<void Function(Map<String, dynamic>, String)>.from(
        _escrowListeners,
      )) {
        try {
          cb(payload, event);
        } catch (callbackError) {
          debugPrint('[SocketService] $event listener error: $callbackError');
        }
      }
    } catch (e) {
      debugPrint('[SocketService] $event error: $e');
    }
  }

  void _dispatchMapListeners(
    Set<void Function(Map<String, dynamic>)> listeners,
    dynamic data,
    String event,
  ) {
    try {
      final payload = _toMap(data);
      for (final cb in List<void Function(Map<String, dynamic>)>.from(
        listeners,
      )) {
        try {
          cb(payload);
        } catch (callbackError) {
          debugPrint('[SocketService] $event listener error: $callbackError');
        }
      }
    } catch (e) {
      debugPrint('[SocketService] $event parse error: $e');
    }
  }

  void _safeMapCallback(
    void Function(Map<String, dynamic>)? cb,
    dynamic data,
    String event,
  ) {
    try {
      cb?.call(_toMap(data));
    } catch (e) {
      debugPrint('[SocketService] $event error: $e');
    }
  }

  void _safeVoidCallback(void Function()? cb) {
    try {
      cb?.call();
    } catch (e) {
      debugPrint('[SocketService] callback error: $e');
    }
  }

  static double _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? 0.0;
  }

  static int _toInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }
}
