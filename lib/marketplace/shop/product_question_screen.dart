import 'dart:async';
import 'dart:convert';

import 'basket_price.dart';
import 'chat_fulfilment.dart';
import 'my_problem_steps.dart';
import 'shop_fulfilment.dart';
import 'shop_order_screen.dart';

import 'package:azaman/business_chats/business_unread.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/config.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/safety/safety_service.dart'
    show kCannotContactCode, kCannotContactMessage;
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:uuid/uuid.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/direct_history.dart';
import 'package:azaman/widgets/chat/conversation_cues.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/widgets/az_loading.dart';

final shopReplyEventsProvider = Provider<Stream<void>>(
  (ref) => ref.watch(socketServiceProvider).supportUpdates,
);

// Only expose the customer projection to this screen. Staff conversations
// and membership information never pass through this boundary.
final shopTextHistoryProvider = Provider((ref) {
  final history = ref.watch(directHistoryProvider);
  return (
    read: history.restoreCustomerTexts,
    save: history.saveCustomerTexts,
    forget: history.forgetCustomerTexts,
  );
});

typedef CartQuestion = ({BasketAsk ask, String total, String summary});

class ProductQuestionScreen extends ConsumerStatefulWidget {
  const ProductQuestionScreen({
    super.key,
    required this.business,
    required this.product,
  }) : cart = null,
       businessId = null,
       name = null,
       orderId = null,
       feeReviewDraft = null,
       tripId = null,
       tripLabel = null,
       canReply = true;
  const ProductQuestionScreen.support({
    super.key,
    required String this.businessId,
    required String this.name,
    required this.canReply,
    this.orderId,
    this.feeReviewDraft,
  }) : cart = null,
       business = null,
       tripId = null,
       tripLabel = null,
       product = null;

  /// A passenger asks a coach operator about a trip. The first message names
  /// the trip to the operator; what follows is the ordinary conversation.
  const ProductQuestionScreen.trip({
    super.key,
    required String this.businessId,
    required String this.name,
    required String this.tripId,
    required String this.tripLabel,
  }) : cart = null,
       business = null,
       product = null,
       orderId = null,
       feeReviewDraft = null,
       canReply = true;

  /// The first question shares a reviewed copy of the lines. Later replies
  /// use the same store conversation without starting another negotiation.
  const ProductQuestionScreen.cart({
    super.key,
    required String this.name,
    required CartQuestion this.cart,
  }) : businessId = null,
       orderId = null,
       feeReviewDraft = null,
       tripId = null,
       tripLabel = null,
       canReply = true,
       business = null,
       product = null;
  final CartQuestion? cart;
  final String? businessId, name;
  final String? orderId;
  // Only the order page supplies this. It takes back any unsent words
  // when the customer follows a current fee review.
  final String? feeReviewDraft;

  /// The trip asked about, and how the passenger sees it named.
  final String? tripId, tripLabel;
  final bool canReply;
  final BusinessProfile? business;
  final BusinessProduct? product;
  @override
  ConsumerState<ProductQuestionScreen> createState() => _Questions();
}

typedef _CartOrder = ({String id, String reference, String store});
typedef _Message = ({
  String id,
  String text,
  bool mine,
  DateTime at,
  _CartOrder? order,
});

// Only an explicit, scoped relationship from the private conversation API
// can link a message to a purchase. Text that resembles a receipt is inert.
_CartOrder? _cartOrder(dynamic value) {
  if (value case {
    'orderId': String id,
    'orderRef': String reference,
    'businessProfileId': String store,
  }) {
    if (RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(id) &&
        RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{1,63}$').hasMatch(reference)) {
      return (id: id, reference: reference, store: store);
    }
  }
  return null;
}

_Message _read(dynamic json) {
  if (json
      case {
        'id': String id,
        'text': String text,
        'createdAt': String date,
        'senderType': String role,
      }
      when id.isNotEmpty &&
          text.trim().isNotEmpty &&
          (role == 'business' || role == 'user')) {
    return (
      id: id,
      text: text,
      mine: role == 'user',
      order: role == 'user' ? _cartOrder(json['cartOrder']) : null,
      at: DateTime.parse(date).toLocal(),
    );
  }
  throw const FormatException();
}

class _Questions extends ConsumerState<ProductQuestionScreen>
    with WidgetsBindingObserver, ConversationCues<ProductQuestionScreen> {
  @override
  String get cueThread => 'business:$_businessId';
  String? _uncertainDraft;
  final _draft = TextEditingController();
  final _scroll = ScrollController();
  final _viewport = GlobalKey();
  final _incoming = <String, GlobalKey>{};
  bool _checkingFrame = false;
  bool _expired = false;
  bool _onTop = false;
  bool get _active => mounted && !_expired;
  // Two routes can show the same business. Only the one in front owns
  // notification suppression, even while the previous one is popping.
  static Object? _owner;
  final _routeToken = Object();
  List<_Message>? _history;
  // Saved words never drive the composer, read marks, order actions or cues.
  List<_Message>? _saved;
  int _diskEpoch = 0;
  String? get _account => ref.read(authProvider).user?.id;

  bool _readingOlder = false;
  bool _hasOlder = false;

  Future<void> _olderSaved() async {
    final saved = _saved;
    if (!_active ||
        saved == null ||
        !_hasOlder ||
        _readingOlder ||
        !_scroll.hasClients ||
        _scroll.position.extentAfter > 240) {
      return;
    }
    _readingOlder = true;
    try {
      await _restoreText(before: saved.first.id);
    } finally {
      _readingOlder = false;
    }
  }

  Future<void> _restoreText({String? before}) async {
    final owner = _account;
    if (owner == null ||
        owner.isEmpty ||
        _isTrip ||
        widget.orderId != null ||
        widget.cart != null ||
        !widget.canReply) {
      return;
    }
    final shop = _businessId;
    final epoch = _diskEpoch;
    final rows = await ref
        .read(shopTextHistoryProvider)
        .read(owner, shop, before: before);
    if (!_active ||
        _account != owner ||
        _businessId != shop ||
        epoch != _diskEpoch ||
        _history != null ||
        (before != null && _saved?.first.id != before)) {
      return;
    }
    _hasOlder = rows.length == DirectHistory.pageSize;
    if (rows.isEmpty) return;
    setState(() {
      _saved = [
        for (final m in rows)
          (
            id: m.id,
            text: m.text,
            mine: m.mine,
            at: m.at.toLocal(),
            order: null,
          ),
        ...?_saved,
      ];
    });
  }

  void _rememberText(Iterable<_Message> messages, {bool append = false}) {
    _diskEpoch++;
    _saved = null;
    final owner = _account;
    if (owner == null ||
        owner.isEmpty ||
        _isTrip ||
        widget.orderId != null ||
        widget.cart != null ||
        !widget.canReply) {
      return;
    }
    unawaited(
      ref.read(shopTextHistoryProvider).save(owner, _businessId, [
        for (final m in messages)
          if (m.order == null) (id: m.id, text: m.text, mine: m.mine, at: m.at),
      ], append: append),
    );
  }

  StreamSubscription<void>? _updates;
  bool _busy = false;
  bool _check = false;
  String? _error;

  /// The trip was named to the operator, so messages go to the conversation.
  bool _tripNamed = false;
  bool _orderNamed = false;
  bool _checkingHelp = false;
  bool _cartNamed = false;
  bool get _sharing => widget.cart != null && !_cartNamed;
  String? _cartText;
  String? _cartKey;

  bool _current(CartQuestion question) {
    final cart = ref.read(cartProvider);
    return !cart.isCheckingOut &&
        question.ask.owner == ref.read(authProvider).user?.id &&
        question.ask.shop == cart.businessProfileId &&
        question.ask.items == basketLines(cart);
  }

  // A question is plain conversation. Its reference never authorizes an
  // order action. Only this customer's order read supplies context.
  ShopOrderView? _matchingOrder(AsyncValue<ShopOrderView>? state) {
    final order = state?.asData?.value;
    if (state?.isLoading == true ||
        order == null ||
        order.id != widget.orderId ||
        order.storeId != _businessId ||
        order.supportReference == null) {
      return null;
    }
    return order;
  }

  String _progress(ShopOrderView order) {
    if (order.isCancelled) return 'Cancelled';
    if (order.openProblem != null) return 'Waiting for the shop’s answer';
    return switch (order.status) {
      'REFUNDED' => 'Refunded',
      'EXPIRED' => 'Expired',
      'COMPLETED' => 'Completed',
      _ when order.awaitingShop => 'Waiting for store',
      _ when ref.watch(deliveryFeeReviewProvider(order)) =>
        'Review delivery fee',
      _
          when order.isDelivery &&
              order.stage != 'OUT_FOR_DELIVERY' &&
              !order.handedOver &&
              (order.deliveryFee?.status == 'EXPIRED' ||
                  (order.deliveryFee?.status == 'PENDING' &&
                      order.deliveryFee?.pending == false)) =>
        'Delivery fee expired',
      _
          when order.stage != null ||
              order.status == 'AWAITING_PAYMENT' ||
              order.status == 'PAID' =>
        shopStageWord(order.stage),
      _ => '—',
    };
  }

  String _prefix(ShopOrderView? order) =>
      order == null || _orderNamed ? '' : 'Order ${order.orderRef}: ';

  // Neither an order reference typed in chat nor an earlier read entitles
  // someone to report a problem. Check the purchase again before opening it.
  Future<void> _reportProblem(ShopOrderView reviewed) async {
    if (!_active || _busy || _checkingHelp || _stopped != null) return;
    final user = ref.read(authProvider).user?.id;
    if (user == null || ref.read(authProvider).sessionUnconfirmed) return;
    final provider = myShopOrderProvider(reviewed.id);
    setState(() => _checkingHelp = true);
    try {
      final fresh = await ref.refresh(provider.future);
      if (!mounted ||
          !_active ||
          !_onTop ||
          _history == null ||
          _stopped != null ||
          ref.read(authProvider).user?.id != user ||
          ref.read(authProvider).sessionUnconfirmed) {
        return;
      }
      if (!identical(_matchingOrder(ref.read(provider)), fresh) ||
          !sameProblemPurchase(reviewed, fresh)) {
        if (fresh.openProblem == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            azMessage('Check the latest order before reporting a problem.'),
          );
        }
        return;
      }
      FocusScope.of(context).unfocus();
      await pushWithHorizontalTransition<void>(
        context,
        MyProblemSteps(order: fresh),
      );
      if (_active && identical(ref.read(provider).asData?.value, fresh)) {
        ref.invalidate(provider);
      }
    } catch (_) {
      // A refused or failed read replaces the summary with its refresh hint.
      if (mounted && _active && _onTop) {
        ScaffoldMessenger.of(context).showSnackBar(
          azMessage('Could not check this order. Refresh to try again.'),
        );
      }
    } finally {
      if (_active) setState(() => _checkingHelp = false);
    }
  }

  void _reload() {
    if (widget.orderId case final id?) {
      ref.invalidate(myShopOrderProvider(id));
    }
    _request();
  }

  /// Why the server takes no message here. It stands in for the composer.
  String? _stopped;

  bool get _isTrip => widget.tripId != null;
  bool get _namesTrip => _isTrip && !_tripNamed;

  String get _businessId =>
      widget.cart?.ask.shop ?? widget.businessId ?? widget.business!.id;

  // Include in-flight acknowledgements to prevent duplicates during a fling.
  final _seen = <String>{};

  void _release() {
    if (_owner == _routeToken) {
      _owner = null;
      OpenBusinessChat.id = null;
    }
  }

  void _updateVisibility() {
    final state = WidgetsBinding.instance.lifecycleState;
    if (!_active ||
        !_onTop ||
        (state != null && state != AppLifecycleState.resumed)) {
      _release();
      return;
    }
    _owner = _routeToken;
    OpenBusinessChat.id = _businessId;
    _checkVisible();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _onTop = ModalRoute.isCurrentOf(context) ?? true;
    _updateVisibility();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    _updateVisibility();
    if (_active && state == AppLifecycleState.resumed && !_busy && !_check) {
      _reload();
    }
  }

  void _checkVisible() {
    if (!_active ||
        _history == null ||
        _owner != _routeToken ||
        _checkingFrame ||
        AppConfig.demoMode) {
      return;
    }
    _checkingFrame = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkingFrame = false;
      if (!_active ||
          _history == null ||
          _owner != _routeToken ||
          ModalRoute.of(context)?.isCurrent == false) {
        return;
      }
      final viewport = _viewport.currentContext?.findRenderObject();
      if (viewport is! RenderBox || !viewport.hasSize) return;
      final bounds = viewport.localToGlobal(Offset.zero) & viewport.size;
      final visible = <String>[];
      for (final entry in _incoming.entries) {
        if (_seen.contains(entry.key)) continue;
        final row = entry.value.currentContext?.findRenderObject();
        if (row is! RenderBox || !row.attached || !row.hasSize) continue;
        final intersection = (row.localToGlobal(Offset.zero) & row.size)
            .intersect(bounds);
        if (intersection.height >= 16 && intersection.width > 0) {
          visible.add(entry.key);
        }
      }
      if (visible.isNotEmpty) unawaited(_markSeen(visible));
    });
  }

  /// A background refresh or a cached row outside the viewport is not a read.
  Future<void> _markSeen(List<String> ids) async {
    _seen.addAll(ids);
    try {
      final response = await ref.read(apiClientProvider).post(
        '/direct-messages/my-thread/read',
        {'businessId': _businessId, 'messageIds': ids},
      );
      if (jsonDecode(response.body)['success'] != true) {
        throw const FormatException();
      }
      if (_active) ref.invalidate(businessUnreadProvider);
    } catch (_) {
      // Told again with the next look.
      if (_active) _seen.removeAll(ids);
    }
  }

  /// The page of the business, over this chat: Back returns here.
  void _openBusiness() =>
      context.push('/business/${Uri.encodeComponent(_businessId)}');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _draft.text = widget.feeReviewDraft ?? '';
    _scroll.addListener(_checkVisible);
    _scroll.addListener(_olderSaved);
    ref.listenManual(authProvider.select((auth) => auth.user?.id), (_, _) {
      if (!_active) return;
      // The route and any unsent text belong to the account that opened it.
      _expired = true;
      _saved = null;
      _uncertainDraft = null;
      _release();
      _updates?.cancel();
      _draft.clear();
      setState(() => _history = null);
    });
    if (!AppConfig.demoMode) {
      unawaited(_restoreText());
      _updates = ref.read(shopReplyEventsProvider).listen((_) {
        if (!_active || _check) return;
        if (_busy) {
          queueCueRefresh(live: _owner == _routeToken);
        } else {
          _request(live: true);
        }
      });
    }
    _request();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _release();
    _updates?.cancel();
    _draft.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _request({bool send = false, bool live = false}) async {
    if (!_active) return;
    final window = cueWindow;
    if (AppConfig.demoMode) {
      setState(() {
        _history = [];
        _error =
            'Preview only. Drafts stay here and are not sent to '
            '${_isTrip ? 'an operator' : 'a shop'}.';
      });
      return;
    }
    final draft = _draft.text.trim();
    if (_busy || (send && (draft.isEmpty || _history == null || _check))) {
      return;
    }
    final question = _sharing ? widget.cart : null;
    if (send && question != null) {
      if (!_current(question)) {
        setState(
          () => _stopped = 'Your cart changed. Open it to review the items.',
        );
        return;
      }
      if (_cartText != draft) {
        _cartText = draft;
        _cartKey = const Uuid().v4();
      }
    }
    var text = draft;
    if (send && widget.orderId != null) {
      final order = _matchingOrder(
        ref.read(myShopOrderProvider(widget.orderId!)),
      );
      if (order == null) return;
      text = '${_prefix(order)}$draft';
      if (text.length > 1000) return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final attempt = send ? beginSendCue() : null;
    String? confirmedId;
    try {
      final api = ref.read(apiClientProvider);
      final id = _businessId;
      final response = send
          ? await api.post(
              question != null
                  ? '/direct-messages/cart-question'
                  : _namesTrip
                  ? '/direct-messages/trip-question'
                  : widget.product == null
                  ? '/direct-messages/my-thread'
                  : '/direct-messages/product-question',
              {
                'businessId': id,
                if (question != null) ...{
                  'items': jsonDecode(question.ask.items),
                  'expectedTotalGhs': question.total,
                  'localId': _cartKey,
                },
                if (_namesTrip) 'tripId': widget.tripId,
                if (widget.product != null) 'productId': widget.product!.id,
                'text': text,
              },
            )
          : await api.get(
              '/direct-messages/my-thread?businessId=${Uri.encodeQueryComponent(id)}',
            );
      if (!_active) return;
      if (response.statusCode != 200) {
        throw ApiException(
          message: 'Request failed',
          statusCode: response.statusCode,
        );
      }
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (body['success'] != true) throw const FormatException();
      if (send) {
        final message = _read(body['message']);
        if (!message.mine) throw const FormatException();
        final fresh = !_history!.any((m) => m.id == message.id);
        final confirmed =
            message.text == text ||
            (question != null &&
                message.text.startsWith('About my cart (') &&
                message.text.endsWith('\n$text')) ||
            ((_namesTrip || widget.product != null) &&
                message.text.endsWith(': $text'));
        confirmedId = '';
        if (fresh &&
            confirmed &&
            draft != _uncertainDraft &&
            _owner == _routeToken) {
          confirmedId = message.id;
        }
        _uncertainDraft = null;
        _tripNamed = true;
        _orderNamed = true;
        if (question != null) _cartNamed = true;
        if (fresh) {
          _history = [..._history!, message];
          _rememberText([message], append: true);
        }
        _draft.clear();
        if (_scroll.hasClients) _scroll.jumpTo(0);
      } else {
        _history = (body['messages'] as List).map(_read).toList();
        _rememberText(_history!);
        cueHistory(
          window,
          _history!.map((m) => (id: m.id, mine: m.mine, at: m.at)),
          live: live && _owner == _routeToken,
        );
        final current = _history!
            .where((m) => !m.mine)
            .map((m) => m.id)
            .toSet();
        _seen.retainAll(current);
        _incoming.removeWhere((id, _) => !current.contains(id));
        if (_check) {
          _error = 'Check the latest messages before sending your draft again.';
        }
        _check = false;
        _checkVisible();
      }
    } catch (e) {
      if (!_active) return;
      final code = e is ApiException ? e.statusCode : 0;
      if (code == 401 ||
          code == 403 ||
          e is ApiException && e.code == kCannotContactCode ||
          (!send || widget.orderId != null) && (code == 404 || code == 410)) {
        _diskEpoch++;
        _saved = null;
        final owner = _account;
        if (owner != null && owner.isNotEmpty) {
          unawaited(
            ref.read(shopTextHistoryProvider).forget(owner, _businessId),
          );
        }
        _history = null;
      }
      if (send && (code < 400 || code >= 500 || code == 408)) {
        _check = true;
        _uncertainDraft = draft;
      }
      final refusal = _refusal(e, send: send);
      _error = switch (code) {
        _ when refusal != null => _stopped == null ? refusal : null,
        403 => 'You cannot ask this shop a question from this account.',
        404 => 'This shop or item is no longer available.',
        409 => 'An older conversation with this shop cannot be continued here.',
        _ =>
          _check
              ? 'Delivery unknown. Refresh to check before sending again.'
              : send
              ? 'Question not sent. Your draft is here.'
              : 'Could not load messages. Tap refresh to try again.',
      };
    } finally {
      finishSendCue(window, attempt, confirmedId);
      if (_active) {
        setState(() {
          _busy = false;
        });
        final queued = takeCueRefresh();
        if (queued != null && !_check) unawaited(_request(live: queued));
      }
    }
  }

  /// The words for a refusal that names its reason, or null. One that no
  /// other message can get past is kept in [_stopped].
  String? _refusal(Object e, {required bool send}) {
    if (e is! ApiException) return null;
    if (e.code == kCannotContactCode) {
      return _stopped = _isTrip
          ? 'You cannot contact this operator.'
          : kCannotContactMessage;
    }
    if (send && widget.orderId != null && e.code == 'NO_THREAD') {
      return 'This order chat could not be opened. Refresh to retry with your draft.';
    }
    if (_sharing && send) {
      if (e.statusCode == 409 || e.code == 'TOTAL_CHANGED') {
        return _stopped =
            'Your cart needs a fresh price. Go back to review it.';
      }
      if (e.statusCode == 404) {
        return _stopped = 'This store cannot take cart questions right now.';
      }
    }
    if (!_isTrip) return null;
    switch (e.code) {
      case 'TRIP_CLOSED':
        // Nobody can ask about it any more, but a conversation already open
        // with this operator goes on.
        _tripNamed = _history?.isNotEmpty ?? false;
        if (!_tripNamed) _stopped = e.message;
        return e.message;
      case 'TRIP_NOT_FOUND' || 'OWN_BUSINESS' || 'SUPPORT_THREAD_AMBIGUOUS':
        return _stopped = e.message;
      case null || 'NOT_FOUND' when e.statusCode == 404 && send:
        // A server that does not have this yet.
        return _stopped =
            'Messages to operators are not available yet. Your question was '
            'not sent.';
    }
    return e.statusCode == 403 || e.statusCode == 404
        ? 'You cannot message this operator right now.'
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final c = ref.watch(themeProvider).colors;
    if (_expired) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(
          child: Text('Account changed. Reopen your conversations.'),
        ),
      );
    }
    final history = _history ?? _saved;
    final canOpenPurchase =
        _stopped == null &&
        ref.watch(
          authProvider.select((a) => a.user != null && !a.sessionUnconfirmed),
        );
    final orderState = widget.orderId == null
        ? null
        : ref.watch(myShopOrderProvider(widget.orderId!));
    final order = _matchingOrder(orderState);
    final review =
        order != null &&
        widget.feeReviewDraft != null &&
        order.openProblem == null &&
        !order.isCancelled &&
        !order.awaitingShop &&
        ref.watch(deliveryFeeReviewProvider(order)) &&
        _stopped == null &&
        !_expired;

    final canReport =
        order != null &&
        order.mayAskShop &&
        !AppConfig.demoMode &&
        widget.canReply &&
        _stopped == null &&
        history != null &&
        ref.watch(
          authProvider.select((a) => a.user != null && !a.sessionUnconfirmed),
        );

    final shop = widget.name ?? widget.business!.businessName;
    final compact =
        MediaQuery.sizeOf(context).height -
            MediaQuery.viewInsetsOf(context).bottom <
        380;
    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        foregroundColor: c.textPrimary,
        titleSpacing: 0,
        // The name leads to the business (owner, 26 Dec 2026).
        title: Semantics(
          button: true,
          hint: 'Opens the page of this business',
          child: InkWell(
            key: const ValueKey('business-chat-heading'),
            onTap: _openBusiness,
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      shop,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    HugeIconsStroke.arrowRight01,
                    size: 20,
                    color: c.textSecondary,
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh messages',
            onPressed: _busy || _checkingHelp ? null : _reload,
            icon: const Icon(HugeIconsStroke.refresh01),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            if (orderState != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: review
                          ? TextButton.icon(
                              key: const ValueKey('question-review-delivery'),
                              style: TextButton.styleFrom(
                                minimumSize: const Size(48, 48),
                                alignment: Alignment.centerLeft,
                                foregroundColor: c.textPrimary,
                              ),
                              onPressed:
                                  _busy ||
                                      _checkingHelp ||
                                      _uncertainDraft != null
                                  ? null
                                  : () {
                                      if (ref.read(
                                        deliveryFeeReviewProvider(order),
                                      )) {
                                        Navigator.of(context).pop(_draft.text);
                                      }
                                    },
                              icon: const Icon(HugeIconsStroke.arrowLeft01),
                              label: Text(
                                '${order.orderRef} · Review delivery fee',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            )
                          : Text(
                              order == null
                                  ? orderState.isLoading
                                        ? 'Checking order…'
                                        : 'Order unavailable. Refresh to check again.'
                                  : '${order.orderRef} · ${_progress(order)}${_orderNamed || compact ? '' : '\nWe’ll include your order reference automatically.'}',
                              style: TextStyle(color: c.textPrimary),
                              maxLines: compact ? 1 : 3,
                              overflow: TextOverflow.ellipsis,
                            ),
                    ),
                    if (canReport)
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: MediaQuery.sizeOf(context).width * 0.44,
                        ),
                        child: TextButton(
                          key: const ValueKey('question-report-problem'),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(48, 48),
                            backgroundColor: c.textPrimary.withValues(
                              alpha: 0.07,
                            ),
                            textStyle: Theme.of(context).textTheme.labelLarge
                                ?.copyWith(fontWeight: FontWeight.w600),
                            foregroundColor: c.textPrimary,
                          ),
                          onPressed: _busy || _checkingHelp
                              ? null
                              : () => _reportProblem(order),
                          child: const Text(
                            'Report issue',
                            textAlign: TextAlign.center,
                            semanticsLabel: 'Report a problem with this order',
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            if (widget.cart case final question?)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 12, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _sharing
                            ? 'Share with first message · ${AzMoney.ghsExact(question.total) ?? '—'}\n${question.summary}'
                            : 'Cart shared. Review offers in your cart.',
                        maxLines: compact ? 1 : 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: c.textPrimary),
                      ),
                    ),
                    TextButton(
                      key: const Key('question-return-cart'),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        foregroundColor: c.textPrimary,
                      ),
                      onPressed: () => Navigator.maybePop(context),
                      child: const Text('Cart'),
                    ),
                  ],
                ),
              ),
            if (_saved == null &&
                orderState == null &&
                widget.cart == null &&
                !_isTrip &&
                widget.canReply &&
                _stopped == null &&
                !compact &&
                MediaQuery.viewInsetsOf(context).bottom == 0)
              ChatFulfilment(businessId: _businessId),
            if (_isTrip)
              Padding(
                padding: EdgeInsets.fromLTRB(18, 0, 18, compact ? 4 : 16),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'About ${widget.tripLabel}',
                    maxLines: compact ? 1 : 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: c.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                ),
              ),
            if (widget.product != null)
              Padding(
                padding: EdgeInsets.fromLTRB(18, 0, 18, compact ? 4 : 16),
                child: Row(
                  children: [
                    if (!compact) ...[
                      AzamanNetworkImage(
                        imageUrl: widget.product!.primaryImage,
                        width: 52,
                        height: 52,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (!compact)
                            Text(
                              'Asking about',
                              style: TextStyle(
                                color: c.textSecondary,
                                fontSize: 13,
                              ),
                            ),
                          Text(
                            widget.product!.name,
                            maxLines: compact ? 1 : 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: c.textPrimary,
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(28),
                  ),
                ),
                child: history == null
                    ? (_busy ? const AzLoadingRows() : const SizedBox.shrink())
                    : history.isEmpty
                    ? ListView(
                        padding: const EdgeInsets.all(22),
                        children: [
                          Text(
                            'Start a conversation',
                            style: TextStyle(
                              color: c.textPrimary,
                              fontWeight: FontWeight.bold,
                              fontSize: 20,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _isTrip
                                ? 'The operator reads your question with the trip you ask about. Replies appear here.'
                                : widget.product == null
                                ? 'No messages yet.'
                                : 'Questions and replies for all your items from this shop appear here.',
                            style: TextStyle(color: c.textSecondary),
                          ),
                          if (_draft.text.isEmpty)
                            for (final prompt in [
                              if (_sharing) ...[
                                'Could you offer a discount on this cart?',
                                'Are all these items available?',
                              ] else if (orderState != null) ...[
                                'Can you update me on my order?',
                                'I need help with this order.',
                              ] else if (_isTrip) ...[
                                'Where do I board?',
                                'How much luggage can I bring?',
                              ] else ...[
                                'Is this available for pickup?',
                                'What options are in stock?',
                              ],
                            ])
                              Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton(
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(0, 48),
                                    foregroundColor: c.textPrimary,
                                  ),
                                  onPressed: _busy
                                      ? null
                                      : () {
                                          _draft.value = TextEditingValue(
                                            text: prompt,
                                            selection: TextSelection.collapsed(
                                              offset: prompt.length,
                                            ),
                                          );
                                          setState(() {});
                                        },
                                  child: Text(prompt),
                                ),
                              ),
                        ],
                      )
                    : ListView.builder(
                        key: _viewport,
                        controller: _scroll,
                        reverse: true,
                        padding: const EdgeInsets.all(16),
                        itemCount: history.length,
                        itemBuilder: (context, index) {
                          final m = history[history.length - index - 1];
                          final date = MaterialLocalizations.of(context);
                          return Align(
                            key: ValueKey(m.id),
                            alignment: m.mine
                                ? Alignment.centerRight
                                : Alignment.centerLeft,
                            child: FractionallySizedBox(
                              key: m.mine || m.id.isEmpty
                                  ? null
                                  : _incoming.putIfAbsent(m.id, GlobalKey.new),
                              widthFactor: .88,
                              child: Container(
                                margin: const EdgeInsets.only(top: 10),
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: m.mine
                                      ? Color.alphaBlend(
                                          c.accent.withValues(alpha: .12),
                                          c.surface,
                                        )
                                      : c.background,
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      m.mine ? 'You' : shop,
                                      style: TextStyle(
                                        color: c.textPrimary,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      m.text,
                                      style: TextStyle(
                                        color: c.textPrimary,
                                        fontSize: 16,
                                      ),
                                    ),
                                    if (m.order case final purchase?
                                        when canOpenPurchase &&
                                            purchase.store == _businessId)
                                      TextButton(
                                        key: ValueKey('cart-order-${m.id}'),
                                        style: TextButton.styleFrom(
                                          minimumSize: const Size(48, 48),
                                          foregroundColor: c.textPrimary,
                                        ),
                                        onPressed: () {
                                          final auth = ref.read(authProvider);
                                          if (!_active ||
                                              !_onTop ||
                                              auth.user == null ||
                                              auth.sessionUnconfirmed ||
                                              purchase.store != _businessId ||
                                              _history?.contains(m) != true) {
                                            return;
                                          }
                                          FocusScope.of(context).unfocus();
                                          unawaited(
                                            pushWithHorizontalTransition<void>(
                                              context,
                                              ShopOrderScreen(
                                                orderId: purchase.id,
                                                expectedPurchase: (
                                                  store: purchase.store,
                                                  reference: purchase.reference,
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                        child: Text(
                                          'View order ${purchase.reference}',
                                        ),
                                      ),
                                    const SizedBox(height: 6),
                                    Text(
                                      '${date.formatShortDate(m.at)}  ${TimeOfDay.fromDateTime(m.at).format(context)}',
                                      style: TextStyle(
                                        color: c.textSecondary,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ),
            ColoredBox(
              color: c.surface,
              child: Column(
                children: [
                  if (_error != null)
                    Semantics(
                      liveRegion: true,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Text(
                          _error!,
                          style: TextStyle(color: c.textPrimary),
                        ),
                      ),
                    ),
                  if (_busy && history != null) const LinearProgressIndicator(),
                  if (_stopped != null)
                    Semantics(
                      liveRegion: true,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          _stopped!,
                          style: TextStyle(color: c.textPrimary),
                        ),
                      ),
                    )
                  else if (!widget.canReply)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('Replies are unavailable for this business.'),
                    )
                  else if (_history == null && _saved != null)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('Saved on this phone · Reconnect to reply'),
                    )
                  else if (_history != null)
                    Padding(
                      padding: const EdgeInsets.all(10),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _draft,
                              readOnly: _busy,
                              maxLength: 1000 - _prefix(order).length,
                              minLines: 1,
                              maxLines: compact ? 1 : 4,
                              onChanged: (_) => setState(() {}),
                              style: TextStyle(color: c.textPrimary),
                              decoration: InputDecoration(
                                counterText: '',
                                hintText: order != null
                                    ? 'Ask about your order'
                                    : _sharing
                                    ? 'Ask about this cart'
                                    : _namesTrip
                                    ? 'Ask about this trip'
                                    : widget.product == null
                                    ? 'Reply to $shop'
                                    : 'Ask about this item',
                                filled: true,
                                fillColor: c.background,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(24),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton.filled(
                            tooltip:
                                widget.product == null &&
                                    !_namesTrip &&
                                    !_sharing
                                ? 'Send reply'
                                : 'Send question',
                            style: IconButton.styleFrom(
                              minimumSize: const Size.square(48),
                              backgroundColor: c.accent,
                              foregroundColor:
                                  ThemeData.estimateBrightnessForColor(
                                        c.accent,
                                      ) ==
                                      Brightness.dark
                                  ? Colors.white
                                  : Colors.black,
                            ),
                            onPressed:
                                AppConfig.demoMode ||
                                    _busy ||
                                    _check ||
                                    (orderState != null && order == null) ||
                                    (order != null &&
                                        _prefix(order).length +
                                                _draft.text.trim().length >
                                            1000) ||
                                    _draft.text.trim().isEmpty
                                ? null
                                : () => _request(send: true),
                            icon: const Icon(HugeIconsStroke.sent),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
