// =============================================================================
// CART SCREEN — Phase 12 (Marketplace Cart)
//
// Full cart view with quantity controls, item removal, special instructions,
// order summary, and checkout flow.
//
// Checkout creates the order with a held payment (escrow) and then asks the
// buyer to pay it from the wallet (store_order_pay.dart): the store's own
// total and fee, the second factor, and the money held until the buyer gets
// the order. A store that switched held payment off takes payment directly,
// and the order says so. An order created but not paid stays payable from My
// orders for 24 hours. ("Purchase confirmed!" used to show for an order no
// one could pay.)
//
// Nothing opens on top of the basket while an order is placed. The page itself
// goes from review, to sending, to the server's answer (order_surface.dart),
// as Uber Eats, Bolt Food and Chowdeck go from the basket to the order: the
// "pay the store directly" note sits beside the button, a refusal and its
// reason stay on the page, and an answer that never came is said to be
// unknown. Only the PIN or password step is a sheet of its own.
//
// Reference: Bolt Food / Uber Eats cart screen — clean, fast, minimal friction.
// =============================================================================

import 'package:azaman/widgets/pull_down_dismissible_surface.dart';
import 'dart:async';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/marketplace/shop/product_question_screen.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/widgets/az_paid_drop.dart';
import 'package:azaman/widgets/seal/az_seal.dart';
import 'package:azaman/widgets/money/native_amount_display.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/providers/saved_carts_provider.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/marketplace/store_order_amount.dart';
import 'package:azaman/marketplace/store_price.dart' show cediPesewas;
import 'package:azaman/storefront/models/store_presentation.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/storefront/core/checkout_failure_message.dart';
import 'package:azaman/storefront/services/storefront_service.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/marketplace/order_surface.dart';
import 'package:azaman/widgets/marketplace/store_order_pay.dart';
import 'package:azaman/widgets/marketplace/testing_tag.dart';
import 'package:azaman/widgets/security/second_factor.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/contextual_nav_band.dart'
    show AppShellBus, appShellBus;
import 'package:azaman/router/top_route_observer.dart' show topRouteObserver;
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/marketplace/shop/basket_parts.dart';
import 'package:azaman/marketplace/shop/basket_price.dart';
import 'package:azaman/marketplace/shop/shop_fulfilment.dart'
    show storeFulfilmentOptionsProvider;
import 'package:azaman/marketplace/shop/shop_fulfilment_picker.dart';
import 'package:azaman/marketplace/shop/shop_order_screen.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:go_router/go_router.dart';
import 'package:azaman/widgets/az_fit_text.dart';

enum _OrderOutcome { paid, saved, shortBalance, direct, payUnknown }

/// Where the order is, once it has left the basket.
enum _OrderStep {
  /// Sent; no answer yet.
  sending,

  /// The order exists and its numbers are on the page, waiting for the buyer.
  approve,

  /// The buyer approved; the second factor or the server is still to answer.
  paying,

  /// The server has the order ([_OrderProgress.outcome] says what became of
  /// the payment).
  placed,

  /// An order exists, but its price could not be matched to the review.
  checkPrice,

  /// The server answered that the order was not taken.
  refused,

  /// No answer came: the order may or may not exist.
  unknown;

  bool get waiting => this == sending || this == paying;
}

/// What the page shows instead of the basket while an order is placed.
class _OrderProgress {
  const _OrderProgress({
    required this.step,
    required this.basket,
    this.title,
    this.message,
    this.outcome,
    this.orderRef,
    this.orderId,
    this.total,
    this.fee,
    this.receipt,
    this.payment,
    this.notice,
    this.round = 0,
    this.payShop = false,
    this.awaitingShop = false,
  });

  final _OrderStep step;

  /// The basket as it was sent: the cart itself is cleared once the server
  /// has the order.
  final CartState basket;
  final String? title;
  final String? message;
  final _OrderOutcome? outcome;
  final String? orderRef;
  final String? orderId;

  /// The server's own total, once it sent one.
  final String? total;
  final String? fee;
  final String? receipt;
  final StoreOrderPayment? payment;
  final String? notice;

  /// The customer pays the shop themselves: the way there is on this page.
  final bool payShop;
  final bool awaitingShop;

  /// Counts the times a payment was put to the buyer (its price can move).
  final int round;
}

final _storeReplies = StreamProvider.autoDispose<void>(
  (ref) => ref.watch(shopReplyEventsProvider),
);

class CartScreen extends ConsumerStatefulWidget {
  /// Called after a successful checkout. Typically navigates back to the marketplace.
  final VoidCallback? onCheckoutComplete;

  /// Replaces the second-factor sheet (tests).
  final Future<SecondFactor?> Function({
    required SecondFactorKind kind,
    String? errorText,
  })?
  secondFactorPrompt;

  final bool external;
  final bool fromFloatingBag;
  const CartScreen.external({
    super.key,
    this.onCheckoutComplete,
    this.fromFloatingBag = false,
  }) : external = true,
       secondFactorPrompt = null;

  const CartScreen({
    super.key,
    this.onCheckoutComplete,
    this.secondFactorPrompt,
    this.fromFloatingBag = false,
  }) : external = false;

  @override
  ConsumerState<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends ConsumerState<CartScreen> {
  /// Takes a line off the tray (local only: nothing was sent) and offers to
  /// put it back.
  void _removeWithUndo(CartState cart, CartItem item) {
    AzamanHaptics.nav();
    final index = cart.items.indexWhere((i) => i.lineKey == item.lineKey);
    final notifier = ref.read(cartProvider.notifier);
    notifier.removeLine(item.lineKey);
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text('Removed ${item.name}'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () {
            final back = notifier.restoreLine(
              item,
              index < 0 ? 0 : index,
              businessProfileId: cart.businessProfileId,
              businessName: cart.businessName,
              experiencePreset: cart.experiencePreset,
            );
            final store = cart.businessProfileId;
            if (back && store != null && cart.isTesting) {
              notifier.markTestingStore(store, true);
            }
          },
        ),
      ),
    );
  }

  // r42: one key per LOGICAL cart checkout. A timestamp minted per attempt
  // would let a retry after a lost response place the order TWICE — the
  // key is armed once per logical checkout, reused across retries, and
  // retired on any answered non-409 outcome (a fresh checkout after a
  // definitive failure mints a new key).
  // r42: stable logical-action id — the durable registry key survives
  // widget/app recreation, so a checkout retry after a lost response
  // converges on the same server-side order instead of creating two.
  static const _checkoutActionId = 'storefront.cart.checkout';
  // r42 OPERATION-INSTANCE MODEL: the ref is this cart flow's retry handle
  // — a re-tap after a lost response retries the SAME durable instance
  // (same key) when the cart is unchanged; a materially different cart
  // begins a genuinely new instance, leaving the old one recoverable.
  final _checkoutRef = FinancialOperationRef();
  // A store that switched held payment off: its direct order is its own
  // logical action (a different request), never a retry of the held one.
  final _directCheckoutRef = FinancialOperationRef();
  // The same cart paid in USDC because cedi payment is not switched on yet:
  // a different request, so its own key.
  final _usdcCheckoutRef = FinancialOperationRef();
  final _usdcDirectCheckoutRef = FinancialOperationRef();

  final _deliveryAddressCtrl = TextEditingController();
  final _orderNotesCtrl = TextEditingController();
  bool _isPlacingOrder = false;

  /// Null while the page is the basket.
  _OrderProgress? _progress;

  /// The store whose "pay the store directly" note is open beside the button.
  String? _directReviewStore;

  /// The buyer's answer to the payment on the page.
  Completer<StoreOrderPayment?>? _payAnswer;
  StoreOrderPayment? _livePayment;

  // Pickup or delivery: the store's own switches decide which are offered; a
  // delivery goes to a saved address.
  String? _addressId;

  /// The branch, when the shop has several to choose from.
  String? _branchId;

  // What the server says the basket costs (basket_price.dart).
  /// The code somebody typed, used or refused.
  String? _code;

  // Never carry a negotiated price to another person, store or set of
  // lines. An ordinary checkout is always a separate, explicit choice.
  ({BasketAsk ask, CartOffer offer})? _selection;
  bool _reviewingCart = false;

  /// The last answer, and the shop it is of: what is on the page while a
  /// changed basket is asked about again.
  (String, BasketPrice)? _counted;

  /// The button was pressed while the basket was still being counted.
  bool _waitsForCount = false;

  /// The question for this basket. Null when there is none to ask: nobody is
  /// signed in, or it is not paid in cedis.
  BasketAsk? _askFor(CartState cart) {
    final shop = cart.businessProfileId;
    if (shop == null || !cart.paysInCedi || !ref.read(basketOwnerProvider)) {
      return null;
    }
    final owner = ref.read(authProvider).user?.id;
    final items = basketLines(cart);
    final selected = _selection;
    return (
      shop: shop,
      owner: owner,
      items: items,
      code: _code,
      selected:
          selected != null &&
              selected.ask.shop == shop &&
              selected.ask.owner == owner &&
              selected.ask.items == items &&
              _code == null
          ? selected.offer
          : null,
    );
  }

  Future<void> _askStore(CartState cart, BasketAsk ask, String total) async {
    if (_reviewingCart ||
        cart.isCheckingOut ||
        _isPlacingOrder ||
        _askFor(ref.read(cartProvider)) != ask ||
        _priceOf(cart)?.total != total) {
      return;
    }
    _reviewingCart = true;
    setState(() => _directReviewStore = null);
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => ProductQuestionScreen.cart(
            name: cart.businessName ?? 'Store',
            cart: (
              ask: ask,
              total: total,
              summary: cart.items
                  .map((i) => '${i.quantity} × ${i.name}')
                  .join(', '),
            ),
          ),
        ),
      );
    } finally {
      _reviewingCart = false;
      if (mounted && _askFor(ref.read(cartProvider)) == ask) {
        ref.invalidate(basketPriceProvider(ask));
      }
    }
  }

  /// The server's answer for the basket as it is now, or null.
  BasketPrice? _priceOf(CartState cart) {
    final ask = _askFor(cart);
    if (ask == null) return null;
    final read = ref.read(basketPriceProvider(ask));
    return read.hasError || read.isLoading ? null : read.valueOrNull;
  }

  /// The basket is being counted again and the last count had an offer: the
  /// app's own sum would show the price without it.
  bool _countingOffer(CartState cart) {
    final ask = _askFor(cart);
    return ask != null &&
        ref.read(basketPriceProvider(ask)).isLoading &&
        _counted?.$1 == cart.businessProfileId &&
        (_counted!.$2.hasOffer || !_counted!.$2.canOrder);
  }

  /// Waits for the count when the button was faster. Goes on only when the
  /// total is the one that was on the page.
  Future<void> _checkoutOnceCounted(BasketAsk ask, String? receipt) async {
    if (_waitsForCount) return;
    final cart = ref.read(cartProvider);
    final shown = _countingOffer(cart) ? null : _displayTotal(cart);
    setState(() => _waitsForCount = true);
    BasketPrice? price;
    try {
      price = await ref.read(basketPriceProvider(ask).future);
    } catch (_) {
      // The page says that it was not counted.
    }
    if (!mounted) return;
    setState(() => _waitsForCount = false);
    if (ask != _askFor(ref.read(cartProvider)) || _reviewingCart) return;
    final now = AzMoney.ghsExact(price?.total);
    if (price == null || !price.canOrder) return;
    if (now == shown) {
      _checkout(receipt);
    } else {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('The total is $now. Tap again to order.')),
        );
    }
  }

  late final AppLifecycleListener _services;

  @override
  void initState() {
    super.initState();
    _services = AppLifecycleListener(
      onResume: () {
        final id = ref.read(cartProvider).businessProfileId;
        if (id != null) ref.invalidate(storeFulfilmentOptionsProvider(id));
      },
    );
  }

  @override
  void dispose() {
    _services.dispose();
    _answerPayment(false);
    _deliveryAddressCtrl.dispose();
    _orderNotesCtrl.dispose();
    super.dispose();
  }

  static bool _escrowNotOffered(Object e) {
    final status = e is ApiException
        ? e.statusCode
        : (e is StorefrontApiException ? e.statusCode : null);
    final message = e is ApiException
        ? e.message
        : (e is StorefrontApiException ? e.message : '');
    return status == 403 &&
        (_isTestingRefusal(e) ||
            RegExp('escrow', caseSensitive: false).hasMatch(message));
  }

  /// The store is one of Azaman's own testing businesses: it takes orders and
  /// no money (403 TESTING_BUSINESS_NO_MONEY, nothing written).
  static bool _isTestingRefusal(Object e) =>
      (e is ApiException
          ? e.code
          : (e is StorefrontApiException ? e.code : null)) ==
      'TESTING_BUSINESS_NO_MONEY';

  /// The admin has not switched cedi payment on (503
  /// NATIVE_GHS_PURCHASE_DISABLED): nothing was written.
  static bool _cediPaymentOff(Object e) {
    final status = e is ApiException
        ? e.statusCode
        : (e is StorefrontApiException ? e.statusCode : null);
    final code = e is ApiException
        ? e.code
        : (e is StorefrontApiException ? e.code : null);
    return status == 503 && code == 'NATIVE_GHS_PURCHASE_DISABLED';
  }

  static String? _plainRefusal(Object e) {
    final code = e is ApiException
        ? e.code
        : (e is StorefrontApiException ? e.code : null);
    final message = e is ApiException
        ? e.message
        : (e is StorefrontApiException ? e.message : null);
    if (message == null || message.trim().isEmpty) return null;
    if (e is ApiException &&
        e.code != null &&
        StorefrontService.leftNoOrder(e)) {
      return message;
    }
    return switch (code) {
      'NATIVE_GHS_PURCHASE_DISABLED' => message,
      'STORE_CLOSED' => message,
      'TESTING_BUSINESS_NO_MONEY' => message,
      _ => null,
    };
  }

  String? _displayTotal(CartState cart) {
    if (_askFor(cart)?.selected case final offer?) {
      if (!offer.expiresAt.isAfter(DateTime.now()) ||
          _priceOf(cart)?.cartOffer?.accepted != true) {
        return null;
      }
    }
    return widget.external && cart.checkoutCurrency != 'GHS'
        ? null
        : switch (_priceOf(cart)) {
            null => _countingOffer(cart) ? null : cart.totalLabel,
            final price => AzMoney.ghsExact(price.total),
          };
  }

  /// The payment the server set up, shown on this page; completes with what
  /// the buyer decides.
  Future<StoreOrderPayment?> _reviewPayment(
    StoreOrderPayment payment,
    String? notice,
  ) {
    final before = _progress;
    if (!mounted || before == null) return Future.value();
    final answer = Completer<StoreOrderPayment?>();
    _payAnswer = answer;
    _livePayment = payment;
    setState(
      () => _progress = _OrderProgress(
        step: _OrderStep.approve,
        basket: before.basket,
        payment: payment,
        notice: notice,
        round: before.round + 1,
      ),
    );
    return answer.future;
  }

  void _answerPayment(bool pay) {
    final answer = _payAnswer;
    if (answer == null) return;
    _payAnswer = null;
    final before = _progress;
    if (pay && mounted && before != null) {
      setState(
        () => _progress = _OrderProgress(
          step: _OrderStep.paying,
          basket: before.basket,
          round: before.round,
        ),
      );
    }
    answer.complete(pay ? _livePayment : null);
  }

  /// Back: out of the note, "Not now" on the payment, and back to the basket
  /// after an order that was not placed. While the server has not answered,
  /// the page stays, so nobody leaves without knowing.
  void _onBackBlocked() {
    switch (_progress?.step) {
      case null:
        setState(() => _directReviewStore = null);
      case _OrderStep.approve:
        _answerPayment(false);
      case _OrderStep.sending || _OrderStep.paying:
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text('Wait for the answer. It only takes a moment.'),
            ),
          );
      case _OrderStep.refused || _OrderStep.unknown:
        _backToBasket();
      case _OrderStep.placed || _OrderStep.checkPrice:
        break;
    }
  }

  void _backToBasket() => setState(() => _progress = null);

  StoreSections? _design(CartState cart) {
    final id = cart.businessProfileId;
    if (id == null || cart.isEmpty) return null;
    final data = ref.watch(storefrontExperienceProvider(id)).valueOrNull;
    return StoreSections.read(data?['sections']);
  }

  /// The checkout button. An order paid to the store directly first shows its
  /// note beside the button that sends it; so does an order at one of Azaman's
  /// own testing stores, which takes no payment at all.
  void _checkout(String? receipt) {
    final ask = _askFor(ref.read(cartProvider));
    if (ask != null && ref.read(basketPriceProvider(ask)).isLoading) {
      _checkoutOnceCounted(ask, receipt);
      return;
    }
    if (!widget.external &&
        !ref.read(cartProvider).isTesting &&
        ask?.selected == null) {
      _placeOrder(receipt);
      return;
    }
    if (!_readyToSend()) return;
    AzamanHaptics.nav();
    setState(
      () => _directReviewStore = ref.read(cartProvider).businessProfileId,
    );
  }

  bool _serviceAvailable(CartState cart) {
    final id = cart.businessProfileId;
    if (id == null) return false;
    final state = ref.read(storeFulfilmentOptionsProvider(id));
    if (state.isLoading) return false;
    final options = state.asData?.value;
    if (options == null) return false;
    return cart.fulfilment == 'DELIVERY' ? options.delivery : options.pickup;
  }

  /// Whether the basket can be sent; says what is missing when it cannot.
  bool _readyToSend() {
    final cart = ref.read(cartProvider);
    if (cart.isEmpty || cart.businessProfileId == null) return false;
    if (!_serviceAvailable(cart)) return false;
    if (widget.external && cart.checkoutCurrency != 'GHS') return false;
    if (cart.fulfilment == 'DELIVERY' && _addressId == null) {
      AzamanHaptics.warn();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Choose where to deliver.')));
      return false;
    }
    if (_asksBranch(cart) && _branchFor(cart) == null) {
      AzamanHaptics.warn();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Choose a branch.')));
      return false;
    }
    return true;
  }

  bool _asksBranch(CartState cart) =>
      ref
          .read(storeFulfilmentOptionsProvider(cart.businessProfileId ?? ''))
          .valueOrNull
          ?.askBranch ??
      false;

  /// The branch chosen, while the shop still has it.
  String? _branchFor(CartState cart) => ref
      .read(storeFulfilmentOptionsProvider(cart.businessProfileId ?? ''))
      .valueOrNull
      ?.branches
      .where((b) => b.id == _branchId)
      .firstOrNull
      ?.id;

  Future<void> _placeOrder(String? receipt, {bool direct = false}) async {
    if (_isPlacingOrder || !_readyToSend()) return;
    final cart = ref.read(cartProvider);
    final fulfilment = cart.fulfilment;
    final ask = _askFor(cart);
    if (ask != null && ref.read(basketPriceProvider(ask)).isLoading) {
      return _checkoutOnceCounted(ask, receipt);
    }
    final notifier = ref.read(cartProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    // What the customer sees and agrees to. A change since then is refused
    // by the server, with the new total.
    final price = _priceOf(cart);
    if (price != null && !price.canOrder) return;
    if (ask?.selected != null &&
        (_displayTotal(cart) == null || !(direct || widget.external))) {
      return;
    }
    final branch = _asksBranch(cart) ? _branchFor(cart) : null;
    final snapshot = notifier.beginCheckout();
    if (snapshot == null) return;
    AzamanHaptics.confirm();
    // The keyboard would cover the answer.
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _isPlacingOrder = true;
      _directReviewStore = null;
      _progress = _OrderProgress(step: _OrderStep.sending, basket: cart);
    });

    try {
      final service = ref.read(storefrontServiceProvider);

      final combinedNotes = [
        if (_orderNotesCtrl.text.trim().isNotEmpty)
          'Order notes: ${_orderNotesCtrl.text.trim()}',
      ].join(' | ');

      // Switching back to pickup hides the directions but keeps the draft.
      // Only the delivery order may send it to the store.
      final combinedDelivery = fulfilment == 'DELIVERY'
          ? _deliveryAddressCtrl.text.trim()
          : '';

      final itemsJson = cart.toCheckoutItems();
      // A dish's automatic menu hint must not contradict the final choice.
      // Keep the customer's kitchen request, even if it has the same text.
      if (fulfilment == 'PICKUP' && cart.experiencePreset == 'DINING_JOURNEY') {
        for (final (index, item) in cart.items.indexed) {
          if (item.request == null && item.notes == 'Delivery') {
            itemsJson[index].remove('notes');
          }
        }
      }
      // Cedis whenever every line has a cedi price (the server prices every
      // line again and refuses one it cannot price in cedis).
      var currency = cart.checkoutCurrency;
      if (currency == null) return;
      Future<Map<String, dynamic>> checkoutIn(String mode) {
        final agreed = {
          if (currency == 'GHS') ...{
            'expectedTotalGhs': ?price?.total,
            'cartOfferId': ?ask?.selected?.id,
            if (price?.code case (:final code, applied: true, message: _))
              'promotionCode': code,
          },
          'locationId': ?branch,
        };
        final send = agreed.isEmpty
            ? service.checkoutCart
            : ({
                required String businessProfileId,
                required List<Map<String, dynamic>> items,
                String? customerNotes,
                String? deliveryNotes,
                String? operationType,
                FinancialOperationRef? ref,
                String paymentMode = 'DIRECT',
                String? currency,
                String? fulfilment,
                String? addressId,
              }) => service.checkoutAgreedCart(
                agreed: agreed,
                businessProfileId: businessProfileId,
                items: items,
                customerNotes: customerNotes,
                deliveryNotes: deliveryNotes,
                operationType: operationType,
                ref: ref,
                paymentMode: paymentMode,
                currency: currency,
                fulfilment: fulfilment,
                addressId: addressId,
              );
        return send(
          currency: currency,
          businessProfileId: cart.businessProfileId!,
          items: itemsJson,
          customerNotes: combinedNotes.isNotEmpty ? combinedNotes : null,
          deliveryNotes: combinedDelivery.isNotEmpty ? combinedDelivery : null,
          operationType: mode == 'ESCROW'
              ? _checkoutActionId
              : '$_checkoutActionId.direct',
          ref: currency == 'USDC' && cart.checkoutCurrency == 'GHS'
              ? (mode == 'ESCROW' ? _usdcCheckoutRef : _usdcDirectCheckoutRef)
              : (mode == 'ESCROW' ? _checkoutRef : _directCheckoutRef),
          paymentMode: mode,
          fulfilment: fulfilment,
          addressId: fulfilment == 'DELIVERY' ? _addressId : null,
        );
      }

      // Cedi payment not switched on yet: a cart that also has a USDC price
      // on every line is paid in USDC, as before (the pay sheet shows the
      // USDC amount before anything moves). A cedi-only cart is told why.
      Future<Map<String, dynamic>> checkout(String mode) async {
        try {
          return await checkoutIn(mode);
        } catch (e) {
          if (ask?.selected != null ||
              currency != 'GHS' ||
              !_cediPaymentOff(e) ||
              cart.subtotalUsdc == null) {
            rethrow;
          }
          if (!mounted || !notifier.ownsCheckout(snapshot)) rethrow;
          currency = 'USDC';
          return checkoutIn(mode);
        }
      }

      Map<String, dynamic> result;
      try {
        result = widget.external
            ? await checkoutIn('DIRECT')
            : await checkout(direct ? 'DIRECT' : 'ESCROW');
      } catch (e) {
        if (direct || widget.external || !_escrowNotOffered(e)) rethrow;
        // Nothing was written. The basket comes back with the note beside
        // the button, and the person decides.
        final owned = notifier.ownsCheckout(snapshot);
        notifier.finishCheckout(snapshot);
        if (owned && _isTestingRefusal(e)) {
          notifier.markTestingStore(cart.businessProfileId!, true);
        }
        if (mounted) {
          setState(() {
            _progress = null;
            if (owned) _directReviewStore = cart.businessProfileId;
          });
        }
        return;
      }

      final storeName = cart.businessName;

      // A receipt and its price are separate facts. The checkout boundary
      // returns the order on creation and replay. Do not round a fractional
      // pesewa or substitute the basket's own price when the answer is sparse.
      final orderData = result['order'] as Map<String, dynamic>?;
      final reviewed = price?.total;
      final checkDiscount =
          currency == 'GHS' &&
          price != null &&
          (price.hasOffer || price.code?.applied == true);
      final matchesShop =
          (orderData?['businessProfileId'] == null ||
              orderData?['businessProfileId'] == cart.businessProfileId) &&
          (orderData?['customerId'] == null ||
              orderData?['customerId'].toString() == ask?.owner);
      final actual = StoreOrderAmount.fromParts(
        currency: orderData?['currency'],
        amountGhs: orderData?['amountGhs']?.toString(),
      )?.ghs;
      final checkPrice =
          checkDiscount &&
          (!matchesShop ||
              actual == null ||
              actual != reviewed ||
              (ask?.selected != null &&
                  orderData?['paymentMode'] != null &&
                  orderData?['paymentMode'] != 'DIRECT'));

      // Once the service confirms an order id and reference, retire only
      // that submitted snapshot. Offering another checkout here could create
      // a second order even when the price still needs attention.
      if (!notifier.finishCheckout(snapshot, confirmed: true)) {
        if (mounted) setState(() => _progress = null);
        if (mounted && identical(ref.read(cartProvider.notifier), notifier)) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Order saved. Check My orders before ordering again. Your changed basket was kept.',
              ),
            ),
          );
        }
        return;
      }
      if (!mounted) {
        if (messenger.mounted) {
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                checkPrice
                    ? 'Check the discount in My orders before paying. Do not order again.'
                    : 'Order saved. Check My orders for payment and status.',
              ),
            ),
          );
        }
        return;
      }

      if (checkPrice) {
        AzamanHaptics.warn();
        setState(
          () => _progress = _OrderProgress(
            step: _OrderStep.checkPrice,
            basket: cart,
            title: 'Check the order total',
            message:
                'We could not confirm your discount. Check the saved order before paying. Do not order again.',
            orderId: matchesShop ? (orderData?['id'] as String?) : null,
            orderRef: matchesShop ? (orderData?['orderRef'] as String?) : null,
            total: AzMoney.ghsExact(reviewed),
          ),
        );
        return;
      }
      final totalLabel = orderData == null
          ? null
          : StoreOrderAmount.labelFor(orderData, (_) => '—');
      final awaitingShop = orderData?['awaitingShop'] == true;
      final paidDirectly = direct || widget.external || awaitingShop;
      var outcome = paidDirectly ? _OrderOutcome.direct : _OrderOutcome.saved;
      String? payRefusal;
      if (!paidDirectly && orderData != null && mounted) {
        final payment = StoreOrderPayment.fromOrder(
          orderData,
          storeName: storeName,
        );
        if (payment != null) {
          try {
            final paid = await payStoreOrder(
              context,
              ref,
              payment,
              ask: widget.secondFactorPrompt,
              review: _reviewPayment,
            );
            outcome = switch (paid) {
              StorePayResult.paid => _OrderOutcome.paid,
              StorePayResult.shortBalance => _OrderOutcome.shortBalance,
              StorePayResult.notPaid => _OrderOutcome.saved,
            };
          } catch (e) {
            // The order exists either way: this is about its payment only. A
            // plain refusal took nothing; no answer means nobody knows yet.
            switch (StorefrontService.classifyStorefrontFailure(e)) {
              case StorefrontFailureClass.definitivePreEconomic:
                payRefusal = e is ApiException ? e.message.trim() : null;
              case StorefrontFailureClass.rateLimited:
                payRefusal = 'Too many attempts. Wait a moment.';
              case StorefrontFailureClass.authenticationRequired:
                payRefusal = 'Please sign in again to pay.';
              case StorefrontFailureClass.domainConflict ||
                  StorefrontFailureClass.ambiguousOrUnknown:
                outcome = _OrderOutcome.payUnknown;
            }
          }
        }
      }

      if (mounted && identical(ref.read(cartProvider.notifier), notifier)) {
        if (outcome == _OrderOutcome.paid) AzamanHaptics.confirm();
        // What was paid is what the buyer approved, the fee included.
        final paid = outcome == _OrderOutcome.paid ? _livePayment : null;
        setState(
          () => _progress = _OrderProgress(
            step: _OrderStep.placed,
            basket: cart,
            outcome: outcome,
            message: payRefusal,
            orderRef: orderData?['orderRef'] as String?,
            orderId: (orderData?['id'])?.toString(),
            awaitingShop: awaitingShop,
            payShop:
                !awaitingShop &&
                paidDirectly &&
                !cart.isTesting &&
                orderData?['id'] != null,
            total: paid == null
                ? totalLabel
                : paid.inCedi
                ? paid.totalLabel
                : '${paid.totalLabel} USDC',
            fee: paid?.feeLabel,
            receipt: receipt ?? 'classic',
          ),
        );
        widget.onCheckoutComplete?.call();
      }
    } catch (e) {
      if (mounted && identical(ref.read(cartProvider.notifier), notifier)) {
        AzamanHaptics.warn();
        // Deep-dive step 2: the failure is classified by its ECONOMIC
        // meaning, not collapsed into one generic "Order failed" — a
        // definitive validation failure is actionable, an unconfirmed
        // outcome must never be worded as "the order definitely failed",
        // and an identity-bearing retry stays armed with the same key.
        final failure = StorefrontService.classifyStorefrontFailure(e);
        if (e is ApiException &&
            const {
              'PICKUP_UNAVAILABLE',
              'DELIVERY_UNAVAILABLE',
            }.contains(e.code)) {
          ref.invalidate(
            storeFulfilmentOptionsProvider(cart.businessProfileId!),
          );
        }
        // Refusals the server says plainly were made before anything was
        // written: cedi payment not switched on, the shop closed today.
        final plain = _plainRefusal(e);
        final (step, title) = switch (failure) {
          StorefrontFailureClass.definitivePreEconomic => (
            _OrderStep.refused,
            e is ApiException && e.code == 'TOTAL_CHANGED'
                ? 'The total has changed'
                : 'Your order was not placed',
          ),
          StorefrontFailureClass.authenticationRequired => (
            _OrderStep.refused,
            'Sign in again',
          ),
          StorefrontFailureClass.rateLimited => (
            _OrderStep.refused,
            'Wait a moment',
          ),
          StorefrontFailureClass.domainConflict => (
            _OrderStep.unknown,
            'Check your orders first',
          ),
          StorefrontFailureClass.ambiguousOrUnknown =>
            plain != null
                ? (_OrderStep.refused, 'Your order was not placed')
                : (_OrderStep.unknown, 'No answer yet'),
        };
        setState(
          () => _progress = _OrderProgress(
            step: step,
            basket: cart,
            title: title,
            message: plain ?? storefrontFailureMessage(failure, e),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isPlacingOrder = false;
          // Still waiting here means the order is no longer this page's to
          // answer for (the account changed): back to the basket.
          if (_progress?.step.waiting ?? false) _progress = null;
        });
      }
      notifier.finishCheckout(snapshot);
    }
  }

  // A store order: its steps and pickup code are one tap away.
  void _track(String id) {
    final navigator = Navigator.of(context);
    navigator.pop(); // the cart
    navigator.push(
      MaterialPageRoute<void>(builder: (_) => ShopOrderScreen(orderId: id)),
    );
  }

  void _leaveTo(String route) {
    final router = GoRouter.maybeOf(context);
    Navigator.of(context).pop(); // the cart
    router?.push(route);
  }

  void _openMyOrders() => _leaveTo(AzRoutes.ordersBookingsTab('orders'));

  bool _browsing = false;

  void _browseMarketplace() {
    if (!mounted ||
        _browsing ||
        ModalRoute.isCurrentOf(context) != true ||
        _progress != null ||
        !ref.read(cartProvider).isEmpty) {
      return;
    }
    final router = GoRouter.maybeOf(context);
    final navigator = Navigator.of(context);
    _browsing = true;
    if (!navigator.canPop()) {
      // A direct cart link has no store to return to.
      router?.go(AzRoutes.businessMarketHome);
      return;
    }
    // A floating bag is a Navigator overlay, while /biz/cart has a router
    // match of its own. Remove only this visit, never the previous store.
    final matches = router?.routerDelegate.currentConfiguration.matches;
    final page = ModalRoute.of(context)?.settings is Page;
    final below = matches?.reversed.skip(page ? 1 : 0).firstOrNull?.route;
    navigator.pop();
    if (router == null) return;
    if (topRouteObserver.topRouteIsRouterPage && below is GoRoute) {
      if (below.path == AzRoutes.businessMarketHome) return;
      if (below.path == AzRoutes.shell && appShellBus.engaged) {
        if (appShellBus.activeTab != AppShellBus.marketplaceTab) {
          appShellBus.requestTab(AppShellBus.marketplaceTab);
        }
        return;
      }
    }
    router.push<void>(AzRoutes.businessMarketHome);
  }

  /// The upper tone while an order is placed: what is happening, or the
  /// server's answer.
  Widget _buildProgress(AzTwoTone tone, _OrderProgress p) {
    final colors = tone.upper;
    final store = p.basket.businessName ?? 'the store';
    final count = p.basket.itemCount;
    final from = '$count ${count == 1 ? "item" : "items"} from $store';
    switch (p.step) {
      case _OrderStep.sending:
        return OrderSurfaceHeadline(
          key: const ValueKey('order-step-sending'),
          tone: tone,
          mark: OrderWaitingMark(color: colors.textPrimary),
          title: 'Sending your order',
          detail: from,
          body: 'It is not placed until you see it here.',
        );
      case _OrderStep.approve:
        return OrderSurfaceHeadline(
          key: const ValueKey('order-step-approve'),
          tone: tone,
          mark: OrderStateMark(
            icon: HugeIconsStroke.wallet01,
            color: colors.textPrimary,
          ),
          title: 'Check and pay',
          body: 'Your order is saved. Nothing is paid until you approve it.',
        );
      case _OrderStep.paying:
        return OrderSurfaceHeadline(
          key: const ValueKey('order-step-paying'),
          tone: tone,
          mark: OrderWaitingMark(color: colors.textPrimary),
          title: 'Confirming your payment',
          detail: from,
          body: 'It is not paid until you see it here.',
        );
      case _OrderStep.refused || _OrderStep.unknown || _OrderStep.checkPrice:
        final unknown = p.step != _OrderStep.refused;
        return OrderSurfaceHeadline(
          key: ValueKey('order-step-${p.step.name}'),
          tone: tone,
          mark: OrderStateMark(
            icon: unknown
                ? HugeIconsStroke.helpCircle
                : HugeIconsStroke.cancel01,
            color: unknown ? colors.warning : colors.danger,
          ),
          title: p.title ?? '',
          body: p.message ?? '',
        );
      case _OrderStep.placed:
        return _buildOutcome(tone, p, store, from);
    }
  }

  Widget _buildOutcome(
    AzTwoTone tone,
    _OrderProgress p,
    String store,
    String from,
  ) {
    final colors = tone.upper;
    final outcome = p.outcome!;
    final (title, body, icon, tint) = switch (outcome) {
      _OrderOutcome.paid => (
        'Paid · held for you',
        '$store is paid when you tap Got it, or 3 days after handing your order over if you report no problem.',
        HugeIconsSolid.checkmarkCircle02,
        colors.success,
      ),
      _OrderOutcome.saved => (
        'Order saved, not paid',
        [
          if (p.message?.isNotEmpty ?? false) p.message!,
          'Pay it from My orders before the countdown ends, or it is cancelled.',
        ].join(' '),
        HugeIconsStroke.clock01,
        colors.warning,
      ),
      _OrderOutcome.shortBalance => (
        'Not enough in your wallet',
        'Your order is saved. Add money, then pay it from My orders before the countdown ends.',
        HugeIconsStroke.wallet01,
        colors.warning,
      ),
      _OrderOutcome.direct => (
        'Order sent',
        p.basket.isTesting
            ? '$store is a testing store. Nothing was charged and there is nothing to pay.'
            : p.awaitingShop
            ? 'Wait for $store to accept your order before paying. Track it in My orders.'
            : p.payShop
            ? 'Your order is unpaid. Pay $store now, then send a picture of the payment.'
            : 'Your order is unpaid. $store takes the payment itself.',
        HugeIconsSolid.checkmarkCircle02,
        colors.success,
      ),
      _OrderOutcome.payUnknown => (
        'Payment not confirmed',
        'Your order is saved, but no answer came about the payment. It may have gone through. Check My orders before paying again.',
        HugeIconsStroke.helpCircle,
        colors.warning,
      ),
    };
    // Only a payment the server confirmed lands with the Seal and its drop.
    // The Seal's amount follows the money lock; its colour is the app's brand
    // variant (the cart does not carry the store's own accent).
    return OrderSurfaceHeadline(
      key: ValueKey('order-outcome-${outcome.name}'),
      tone: tone,
      mark: AzPaidDrop(
        key: ValueKey('order-paid-drop-${outcome.name}'),
        play: outcome == _OrderOutcome.paid,
        child: outcome == _OrderOutcome.paid
            ? AzSeal(
                key: const ValueKey('order-paid-seal'),
                state: AzSealState.confirmed,
                accent: azSealAccent(
                  variant: ref.watch(themeProvider).cardVariant,
                ),
                amountText: azSealAmountText(
                  canViewMoney: ref.watch(moneyAccessProvider).canViewMoney,
                  formatted: p.total,
                ),
                size: 96,
              )
            : OrderStateMark(icon: icon, color: tint),
      ),
      title: title,
      detail: from,
      body: body,
    );
  }

  /// The lower tone while an order is placed: the payment to approve, or the
  /// order as it was sent.
  Widget _buildProgressLower(AzTwoTone tone, _OrderProgress p) {
    final payment = p.payment;
    if (p.step == _OrderStep.approve && payment != null) {
      final colors = ref.watch(themeProvider).colors;
      return Container(
        margin: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 10),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(20),
        ),
        child: StoreOrderPaySummary(
          key: ValueKey('order-pay-round-${p.round}'),
          payment: payment,
          notice: p.notice,
          onPaymentChanged: (next) => _livePayment = next,
          onDecision: _answerPayment,
        ),
      );
    }
    return OrderSurfaceLines(
      tone: tone,
      basket: p.basket,
      total: p.step == _OrderStep.placed || p.step == _OrderStep.checkPrice
          ? p.total
          : _displayTotal(p.basket),
      fee: p.fee,
      totalWord: p.step == _OrderStep.checkPrice
          ? 'You reviewed'
          : p.outcome == _OrderOutcome.paid
          ? 'Paid'
          : 'Total',
      hideUsdc: widget.external,
      orderRef: p.orderRef,
      style: p.receipt,
    );
  }

  /// What can be done with the answer. Nothing while there is none.
  Widget? _buildProgressBar(AzTwoTone tone, _OrderProgress p) {
    final outcome = p.outcome;
    final buttons = switch (p.step) {
      _OrderStep.sending ||
      _OrderStep.approve ||
      _OrderStep.paying => const <Widget>[],
      _OrderStep.refused => [
        _surfaceButton(
          tone,
          key: 'order-back-to-basket',
          label: 'Back to your basket',
          onPressed: _backToBasket,
        ),
      ],
      _OrderStep.checkPrice => [
        _surfaceButton(
          tone,
          key: 'order-check-price',
          label: p.orderId == null ? 'Check My orders' : 'Check order',
          onPressed: () {
            final id = p.orderId;
            if (id == null) {
              _openMyOrders();
            } else {
              _track(id);
            }
          },
        ),
      ],
      _OrderStep.unknown => [
        _surfaceButton(
          tone,
          key: 'order-check-orders',
          label: 'Check My orders',
          onPressed: _openMyOrders,
        ),
        _surfaceButton(
          tone,
          key: 'order-back-to-basket',
          label: 'Back to your basket',
          onPressed: _backToBasket,
          quiet: true,
        ),
      ],
      _OrderStep.placed when outcome == _OrderOutcome.shortBalance => [
        // Launch edition: no Add money while wallet tools wait.
        if (!launchFeatureLockedOn(context, LaunchFeature.walletTools))
          _surfaceButton(
            tone,
            key: 'order-outcome-add-money',
            label: 'Add money',
            onPressed: () => _leaveTo('/deposit'),
          ),
        _surfaceButton(
          tone,
          key: 'order-outcome-my-orders',
          label: 'My orders',
          onPressed: _openMyOrders,
          quiet: true,
        ),
      ],
      _OrderStep.placed => [
        if (p.payShop)
          _surfaceButton(
            tone,
            key: 'order-pay-shop',
            label: 'Pay the shop',
            onPressed: () => _leaveTo(AzRoutes.payOutside('ORDER', p.orderId!)),
          ),
        _surfaceButton(
          tone,
          quiet: p.payShop,
          key: 'order-outcome-view',
          label: switch (outcome) {
            _OrderOutcome.saved => 'Pay from My orders',
            _OrderOutcome.payUnknown => 'Check My orders',
            _ => p.orderId != null ? 'Track order' : 'View order',
          },
          onPressed: () {
            final id = p.orderId;
            if (id != null &&
                outcome != _OrderOutcome.saved &&
                outcome != _OrderOutcome.payUnknown) {
              _track(id);
            } else {
              _openMyOrders();
            }
          },
        ),
      ],
    };
    if (buttons.isEmpty) return null;
    return ColoredBox(
      color: tone.lowerFill,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, children: buttons),
        ),
      ),
    );
  }

  Widget _surfaceButton(
    AzTwoTone tone, {
    required String key,
    required String label,
    required VoidCallback onPressed,
    bool quiet = false,
  }) {
    final ink = tone.lowerInk;
    final text = Text(
      label,
      style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
    );
    return SizedBox(
      width: double.infinity,
      child: quiet
          ? TextButton(
              key: ValueKey(key),
              onPressed: onPressed,
              style: TextButton.styleFrom(
                foregroundColor: ink,
                minimumSize: const Size(0, 48),
              ),
              child: text,
            )
          : FilledButton(
              key: ValueKey(key),
              onPressed: onPressed,
              style: FilledButton.styleFrom(
                backgroundColor: ink,
                foregroundColor: tone.lowerFill,
                minimumSize: const Size(0, 56),
                shape: const StadiumBorder(),
              ),
              child: text,
            ),
    );
  }

  /// Sets the basket aside for later (it comes back from the store's page or
  /// from here once the cart is empty) and leaves the cart.
  void _keepForLater() {
    final name = ref.read(cartProvider).businessName;
    if (!saveCartForLater(ref)) return;
    AzamanHaptics.confirm();
    final messenger = ScaffoldMessenger.of(context);
    Navigator.pop(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            name == null
                ? 'Kept for later.'
                : 'Your $name basket is kept for later.',
          ),
          duration: const Duration(milliseconds: 1800),
        ),
      );
  }

  void _confirmClearCart() {
    AzamanHaptics.nav();
    final colors = ref.read(themeProvider).colors;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear cart?'),
        content: const Text('This will remove all items from your cart.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              ref.read(cartProvider.notifier).clearCart();
              Navigator.pop(ctx);
              Navigator.pop(context);
            },
            style: TextButton.styleFrom(foregroundColor: colors.danger),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartProvider);
    final colors = ref.watch(themeProvider.select((t) => t.colors));
    final forms = _design(cart)?.forms;
    ref.watch(basketOwnerProvider);
    ref.listen(authProvider.select((a) => a.user?.id), (_, _) {
      _selection = null;
      _counted = null;
      _directReviewStore = null;
      _code = null;
    });
    final ask = _progress == null && !cart.isEmpty ? _askFor(cart) : null;
    if (_progress == null && _selection != null && ask?.selected == null) {
      _selection = null;
      _directReviewStore = null;
    }
    if (ask != null) {
      if (ask.owner != null) {
        ref.listen(_storeReplies, (previous, next) {
          if (next is AsyncData<void> &&
              !_reviewingCart &&
              !_isPlacingOrder &&
              _askFor(ref.read(cartProvider)) == ask) {
            ref.invalidate(basketPriceProvider(ask));
            if (_directReviewStore != null) {
              setState(() => _directReviewStore = null);
            }
          }
        });
      }
      ref.watch(basketPriceProvider(ask));
      if (_priceOf(cart) case final price?) _counted = (ask.shop, price);
    }
    final presentation = _CartPresentation.fromPreset(
      cart.experiencePreset,
      delivery: cart.fulfilment == 'DELIVERY',
    );
    final motion = MotionTokens.accessibleDuration(
      context,
      MotionTokens.standard,
    );

    // Two-tone, like the rest of the app: the store and the total on the
    // mode's panel, the lines and details on the card-colour tone.
    AzamanColors lowerColors(AzTwoTone tone) =>
        tone.lower.copyWith(surface: tone.lowerCard, divider: tone.lowerTrack);

    final progress = _progress;
    if (progress != null) {
      return _guardBack(
        leaves:
            progress.step == _OrderStep.placed ||
            progress.step == _OrderStep.checkPrice,
        child: Scaffold(
          backgroundColor: colors.background,
          body: AzTwoToneFrame(
            title: 'Your order',
            titleKey: const ValueKey('cart-title'),
            showBack: true,
            onBack: () => Navigator.maybePop(context),
            upper: (context, tone) => _buildProgress(tone, progress),
            lower: (context, tone) => _buildProgressLower(tone, progress),
          ),
          bottomNavigationBar: _buildProgressBar(
            AzTwoTone.of(ref.watch(themeProvider)),
            progress,
          ),
        ),
      );
    }

    // The note belongs to one store's basket; another basket starts plain.
    final reviewing =
        !cart.isEmpty &&
        _directReviewStore != null &&
        _directReviewStore == cart.businessProfileId;
    return _guardBack(
      leaves: !reviewing,
      child: Scaffold(
        backgroundColor: colors.background,
        body: AzTwoToneFrame(
          title: presentation.title,
          titleKey: const ValueKey('cart-title'),
          showBack: true,
          onBack: () => Navigator.maybePop(context),
          actions: [
            if (!cart.isEmpty)
              AzFrameIconButton(
                key: const Key('cart-clear'),
                icon: HugeIconsStroke.delete01,
                label: 'Clear ${presentation.itemWord.toLowerCase()}',
                onTap: _confirmClearCart,
              ),
          ],
          upper: (context, tone) => cart.isEmpty
              ? const SizedBox(height: 8)
              : _buildUpper(tone, cart, presentation, motion),
          lower: (context, tone) => cart.isEmpty
              ? _buildEmptyState(tone, lowerColors(tone), presentation)
              : _buildCartList(
                  lowerColors(tone),
                  cart,
                  presentation,
                  forms?['basket'],
                ),
        ),
        bottomNavigationBar: cart.isEmpty
            ? null
            : _buildCheckoutBar(
                AzTwoTone.of(ref.watch(themeProvider)),
                cart,
                presentation,
                forms,
                reviewing: reviewing,
              ),
      ),
    );
  }

  Widget _guardBack({required bool leaves, required Widget child}) =>
      PopScope<Object?>(
        canPop: leaves,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _onBackBlocked();
        },
        child: widget.fromFloatingBag
            ? PullDownDismissibleSurface(
                canDismiss: () => leaves && Navigator.of(context).canPop(),
                onDismissRejected: () {
                  if (!leaves) _onBackBlocked();
                },
                onDismiss: () => Navigator.maybePop(context),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    child,
                    if (leaves)
                      Positioned(
                        top: MediaQuery.paddingOf(context).top + 3,
                        left: 0,
                        right: 0,
                        child: IgnorePointer(
                          child: Center(
                            child: Container(
                              key: const ValueKey('bag-dismiss-handle'),
                              width: 36,
                              height: 4,
                              decoration: BoxDecoration(
                                color: AzTwoTone.of(
                                  ref.watch(themeProvider),
                                ).upper.textPrimary.withValues(alpha: .28),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              )
            : child,
      );

  /// The upper tone: which store this is, the total, and keeping the
  /// basket for later.
  Widget _buildUpper(
    AzTwoTone tone,
    CartState cart,
    _CartPresentation presentation,
    Duration motion,
  ) {
    final ink = tone.upper.textPrimary;
    final soft = tone.upper.textSecondary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (cart.businessName != null)
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: ShapeDecoration(
                    color: tone.chipFill,
                    shape: ContinuousRectangleBorder(
                      borderRadius: BorderRadius.circular(22),
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Icon(presentation.icon, size: 19, color: ink),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      NameWithTestingTag(
                        isTesting: cart.isTesting,
                        ink: ink,
                        name: Text(
                          cart.businessName!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                            color: ink,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        cart.isTesting
                            ? 'A testing store: no real payment is taken'
                            : presentation.merchantHint,
                        style: TextStyle(fontSize: 12, color: soft),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          const SizedBox(height: 18),
          Text(
            'Total',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: soft,
            ),
          ),
          const SizedBox(height: 2),
          AnimatedSwitcher(
            duration: motion,
            child: AzFitText(
              _displayTotal(cart) ?? (_countingOffer(cart) ? 'Counting…' : '—'),
              largeLines: 1,
              key: ValueKey('cart-upper-total:${_displayTotal(cart)}'),
              style: AzText.display.copyWith(color: ink, fontSize: 32),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '${cart.itemCount} ${cart.itemCount == 1 ? "item" : "items"}',
            style: TextStyle(fontSize: 13, color: soft),
          ),
          const SizedBox(height: 14),
          Semantics(
            button: true,
            label: 'Save this ${presentation.itemWord.toLowerCase()} for later',
            excludeSemantics: true,
            child: ScaleTap(
              key: const Key('cart-keep-for-later'),
              onTap: _keepForLater,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 9,
                ),
                decoration: ShapeDecoration(
                  color: tone.chipFill,
                  shape: const StadiumBorder(),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(HugeIconsStroke.bookmark01, size: 16, color: ink),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Save for later',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: ink,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(
    AzTwoTone tone,
    AzamanColors colors,
    _CartPresentation presentation,
  ) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                color: colors.accent.withValues(alpha: 0.10),
                shape: BoxShape.circle,
              ),
              child: Icon(presentation.icon, size: 42, color: colors.accent),
            ),
            const SizedBox(height: 20),
            Text(
              presentation.emptyTitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              presentation.emptyBody,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                height: 1.45,
                color: colors.textTertiary,
              ),
            ),
            if (GoRouter.maybeOf(context) != null ||
                Navigator.canPop(context)) ...[
              const SizedBox(height: 20),
              _surfaceButton(
                tone,
                key: 'cart-browse-marketplace',
                label: 'Browse marketplace',
                onPressed: _browseMarketplace,
              ),
            ],
            _SavedBaskets(colors: colors),
          ],
        ),
      ),
    );
  }

  List<Widget> _cartActions(
    AzamanColors colors,
    CartState cart,
    BasketAsk ask,
  ) {
    final price = _priceOf(cart);
    final current = price?.total;
    final selected = ask.selected;
    final offered = price?.cartOffer;
    final busy = _isPlacingOrder || cart.isCheckingOut || _waitsForCount;
    final style = TextButton.styleFrom(
      minimumSize: const Size(48, 48),
      foregroundColor: colors.textPrimary,
      textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
    );
    if (selected != null) {
      final checking = ref.read(basketPriceProvider(ask)).isLoading;
      return [
        Text(
          checking
              ? 'Checking the store’s price…'
              : _displayTotal(cart) == null
              ? 'This offer could not be confirmed. Check again or return to regular pricing.'
              : 'Store offer applied · ${_displayTotal(cart)}. Pay the store directly.',
          style: TextStyle(color: colors.textPrimary),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            key: const ValueKey('cart-offer-clear'),
            style: style,
            onPressed: busy
                ? null
                : () => setState(() {
                    _selection = null;
                    _directReviewStore = null;
                  }),
            child: const Text('Use regular pricing'),
          ),
        ),
      ];
    }
    return [
      if (price?.quantityDeal case final deal?)
        Text(
          'Buy ${deal.minQuantity} or more for ${deal.percent}% off.',
          style: TextStyle(color: colors.textSecondary),
        ),
      if (ask.code != null)
        Text(
          'Remove the promotion code to ask for a different cart price.',
          style: TextStyle(color: colors.textSecondary),
        ),
      if (current != null && price?.canOrder == true && ask.code == null) ...[
        if (offered != null &&
            !offered.accepted &&
            (cediPesewas(offered.total) ?? 0) <
                (cediPesewas(current) ?? 0)) ...[
          Text(
            'The store offered ${AzMoney.ghsExact(offered.total)} for this cart. '
            'Valid until ${MaterialLocalizations.of(context).formatShortDate(offered.expiresAt)}, ${TimeOfDay.fromDateTime(offered.expiresAt).format(context)}. '
            'Pay the store directly. Other offers won’t apply.',
            style: TextStyle(color: colors.textPrimary),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const ValueKey('cart-offer-accept'),
              style: style,
              onPressed: busy
                  ? null
                  : () {
                      if (_askFor(ref.read(cartProvider)) != ask ||
                          _priceOf(cart)?.cartOffer != offered ||
                          !offered.expiresAt.isAfter(DateTime.now())) {
                        ref.invalidate(basketPriceProvider(ask));
                        return;
                      }
                      setState(() {
                        _selection = (ask: ask, offer: offered);
                        _directReviewStore = null;
                      });
                    },
              child: const Text('Use this offer'),
            ),
          ),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey('cart-question'),
            style: style,
            onPressed: busy ? null : () => _askStore(cart, ask, current),
            icon: const Icon(HugeIconsStroke.message01, size: 18),
            label: const Text('Chat about this cart'),
          ),
        ),
      ],
    ];
  }

  Widget _buildCartList(
    AzamanColors colors,
    CartState cart,
    _CartPresentation presentation,
    String? basket,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, item) in cart.items.indexed)
            _CartTile(
              price: _lineAt(cart, i),
              onTake: (n) {
                ref
                    .read(cartProvider.notifier)
                    .updateLineQuantity(item.lineKey, n);
              },
              basket: basket,
              external: widget.external,
              item: item,
              colors: colors,
              onIncrement: !cart.canIncrease(item)
                  ? null
                  : () {
                      AzamanHaptics.toggle();
                      ref
                          .read(cartProvider.notifier)
                          .incrementLine(item.lineKey);
                    },
              onDecrement: () {
                AzamanHaptics.toggle();
                ref.read(cartProvider.notifier).decrementLine(item.lineKey);
              },
              onRemove: () => _removeWithUndo(cart, item),
            ),
          if (_askFor(cart) case final ask?) ..._cartActions(colors, cart, ask),
          const SizedBox(height: 16),
          _SectionHeader(title: presentation.detailsTitle, colors: colors),
          const SizedBox(height: 8),
          if (cart.businessProfileId != null) ...[
            ShopFulfilmentPicker(
              businessProfileId: cart.businessProfileId!,
              colors: colors,
              fulfilment: cart.fulfilment,
              addressId: _addressId,
              onFulfilment: (mode) {
                if (!mounted) return;
                ref
                    .read(cartProvider.notifier)
                    .chooseFulfilment(cart.businessProfileId!, mode);
              },
              onAddress: (id) => setState(() => _addressId = id),
            ),
            const SizedBox(height: 12),
            if (ref
                    .watch(
                      storeFulfilmentOptionsProvider(cart.businessProfileId!),
                    )
                    .valueOrNull
                case final options? when options.askBranch) ...[
              BasketBranches(
                branches: options.branches,
                chosen: _branchFor(cart),
                delivery: cart.fulfilment == 'DELIVERY',
                colors: colors,
                onBranch: (id) => setState(() => _branchId = id),
              ),
              const SizedBox(height: 12),
            ],
          ],
          if (cart.fulfilment == 'DELIVERY' && _serviceAvailable(cart)) ...[
            Container(
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: colors.divider.withValues(alpha: 0.55),
                ),
              ),
              child: TextField(
                key: const ValueKey('cart-directions'),
                controller: _deliveryAddressCtrl,
                maxLines: 2,
                decoration: InputDecoration(
                  hintText: 'Directions for the rider (optional)',
                  hintStyle: TextStyle(
                    color: colors.textTertiary,
                    fontSize: 14,
                  ),
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.all(14),
                  prefixIcon: Padding(
                    padding: const EdgeInsets.only(
                      left: 12,
                      top: 12,
                      bottom: 12,
                    ),
                    child: Icon(
                      HugeIconsStroke.location01,
                      size: 20,
                      color: colors.accent,
                    ),
                  ),
                ),
                style: TextStyle(color: colors.textPrimary, fontSize: 14),
              ),
            ),
            const SizedBox(height: 12),
          ],
          Container(
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.divider.withValues(alpha: 0.55)),
            ),
            child: TextField(
              controller: _orderNotesCtrl,
              maxLines: 2,
              decoration: InputDecoration(
                hintText: presentation.notesHint,
                hintStyle: TextStyle(color: colors.textTertiary, fontSize: 14),
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: const EdgeInsets.all(14),
                prefixIcon: Padding(
                  padding: const EdgeInsets.only(left: 12, top: 12, bottom: 12),
                  child: Icon(
                    HugeIconsStroke.pencilEdit01,
                    size: 20,
                    color: colors.accent,
                  ),
                ),
              ),
              style: TextStyle(color: colors.textPrimary, fontSize: 14),
            ),
          ),
          const SizedBox(height: 20),
          _SectionHeader(title: presentation.summaryTitle, colors: colors),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colors.divider.withValues(alpha: 0.55)),
            ),
            child: Column(
              children: [
                _SummaryRow(
                  label: 'Subtotal',
                  value: widget.external && !cart.paysInCedi
                      ? '—'
                      : AzMoney.ghsExact(_priceOf(cart)?.subtotal) ??
                            (_priceOf(cart)?.canOrder == false
                                ? '—'
                                : cart.totalLabel ?? '—'),
                  colors: colors,
                ),
                const SizedBox(height: 8),
                _SummaryRow(
                  label: 'Items',
                  value:
                      '${cart.itemCount} ${cart.itemCount == 1 ? "item" : "items"}',
                  colors: colors,
                ),
                if (_priceOf(cart) case final counted?
                    when counted.cartOffer?.accepted == true &&
                        counted.offers.isEmpty) ...[
                  const SizedBox(height: 8),
                  _SummaryRow(
                    key: const ValueKey('cart-private-discount'),
                    label: 'Store offer',
                    value: switch (AzMoney.ghsExact(counted.off)) {
                      null => '—',
                      final off => '− $off',
                    },
                    colors: colors,
                  ),
                ],
                for (final offer
                    in _priceOf(cart)?.offers ?? const <BasketOffer>[]) ...[
                  const SizedBox(height: 8),
                  _SummaryRow(
                    key: const ValueKey('cart-offer'),
                    label: offer.name,
                    value: switch (AzMoney.ghsExact(offer.off)) {
                      null => '—',
                      final off => '− $off',
                    },
                    colors: colors,
                  ),
                ],
                if (_askFor(cart) case final ask?
                    when ask.selected == null) ...[
                  const SizedBox(height: 4),
                  BasketCodeField(
                    key: ValueKey('basket-code-of-${ask.shop}'),
                    colors: colors,
                    code: _code,
                    answer: _priceOf(cart)?.code,
                    asking: ref.read(basketPriceProvider(ask)).isLoading,
                    onCode: (code) => setState(() {
                      _code = code;
                      _directReviewStore = null;
                    }),
                  ),
                ],
                const SizedBox(height: 10),
                Divider(color: colors.divider, height: 1),
                const SizedBox(height: 10),
                AnimatedSwitcher(
                  duration: MotionTokens.accessibleDuration(
                    context,
                    MotionTokens.microInteraction,
                  ),
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(scale: animation, child: child),
                  ),
                  child: _SummaryRow(
                    key: ValueKey(_displayTotal(cart)),
                    label: 'Total',
                    value: _displayTotal(cart) ?? '—',
                    colors: colors,
                    isBold: true,
                  ),
                ),
                if (_askFor(cart) case final ask?
                    when ref.read(basketPriceProvider(ask)).hasError &&
                        !ref.read(basketPriceProvider(ask)).isLoading)
                  _NotCounted(
                    colors: colors,
                    onRetry: () => ref.invalidate(basketPriceProvider(ask)),
                  ),
                if (_priceOf(cart)?.canOrder == false)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Change or take out what is marked above. Then you see '
                      'the total.',
                      key: const ValueKey('cart-put-right'),
                      style: TextStyle(fontSize: 13, color: colors.danger),
                    ),
                  ),
                if (widget.external && cart.checkoutCurrency != 'GHS')
                  const Text(
                    'Every item needs a confirmed cedi price before you can order.',
                  )
                else if (cart.checkoutCurrency == 'USDC')
                  // A USDC cart: a live labelled cedi estimate gives the payer
                  // cedi context. Absent (never a guess) when the rate is not
                  // usable.
                  Align(
                    alignment: Alignment.centerLeft,
                    child: AmountEntryEquivalent(
                      amountUsdc: cart.subtotal,
                      railNote: 'payable in USDC',
                    ),
                  )
                else if (cart.checkoutCurrency == null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Some items are priced only in cedis and others only in USDC. '
                      'Order them separately.',
                      key: const ValueKey('cart-mixed-currency'),
                      style: TextStyle(fontSize: 12.5, color: colors.danger),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  BasketLine? _lineAt(CartState cart, int i) {
    final counting = _countingOffer(cart);
    final lines = (counting ? _counted!.$2 : _priceOf(cart))?.lines;
    if (lines == null || lines.length != cart.items.length) return null;
    return counting ? lines[i].uncounted : lines[i];
  }

  /// The "pay the store directly" note, beside the button that sends the
  /// order. The basket stays in view and can still be changed.
  Widget _buildDirectReview(AzTwoTone tone, CartState cart, String? receipt) {
    final ink = tone.lowerInk;
    // With large text on a small phone the note scrolls; the buttons stay.
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.45,
      ),
      child: Column(
        key: const ValueKey('cart-direct-review'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              child: Semantics(
                liveRegion: true,
                container: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      cart.isTesting
                          ? 'Send a test order?'
                          : widget.external
                          ? 'Send unpaid order?'
                          : 'Pay the store directly?',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: ink,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      cart.isTesting
                          ? '${cart.businessName ?? 'This store'} belongs to Azaman and is for testing. Nothing is charged and nothing will be delivered.'
                          : widget.external
                          ? 'When the order is ready for payment, pay ${cart.businessName ?? 'the shop'} by mobile money or bank and send proof.'
                          : '${cart.businessName ?? 'This store'} does not take payment in Azaman. '
                                'You can still send the order and pay them when you collect it.',
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.4,
                        color: tone.lowerSecondaryInk,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              TextButton(
                key: const ValueKey('cart-direct-cancel'),
                onPressed: () => setState(() => _directReviewStore = null),
                style: TextButton.styleFrom(
                  foregroundColor: ink,
                  minimumSize: const Size(72, 56),
                ),
                child: const Text('Not now'),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  key: const ValueKey('cart-send-direct'),
                  onPressed:
                      _displayTotal(cart) == null || !_serviceAvailable(cart)
                      ? null
                      : () => _placeOrder(receipt, direct: true),
                  style: FilledButton.styleFrom(
                    backgroundColor: ink,
                    foregroundColor: tone.lowerFill,
                    minimumSize: const Size(0, 56),
                    shape: const StadiumBorder(),
                  ),
                  child: const Text(
                    'Send order',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCheckoutBar(
    AzTwoTone tone,
    CartState cart,
    _CartPresentation presentation,
    Map<String, String>? forms, {
    required bool reviewing,
  }) {
    if (cart.businessProfileId case final id?) {
      ref.watch(storeFulfilmentOptionsProvider(id));
    }
    final duration = MotionTokens.accessibleDuration(
      context,
      MotionTokens.control,
    );
    // The bar sits on the lower tone; the button is drawn in that tone's ink.
    final ink = tone.lowerInk;
    final mode = forms?['checkout'];
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        margin: mode == 'panel' ? const EdgeInsets.all(10) : null,
        decoration: BoxDecoration(
          color: tone.lowerFill,
          borderRadius: mode == 'panel' ? BorderRadius.circular(24) : null,
          border: mode == 'ledger'
              ? Border(top: BorderSide(color: ink))
              : mode == 'panel'
              ? Border.all(color: ink)
              : null,
        ),
        child: reviewing
            ? _buildDirectReview(tone, cart, forms?['receipt'])
            : SizedBox(
                width: double.infinity,
                height: 56,
                child: FilledButton.icon(
                  key: const ValueKey('cart-checkout'),
                  onPressed:
                      _isPlacingOrder ||
                          cart.isCheckingOut ||
                          !_serviceAvailable(cart) ||
                          _waitsForCount ||
                          _displayTotal(cart) == null
                      ? null
                      : () => _checkout(forms?['receipt']),
                  style: FilledButton.styleFrom(
                    backgroundColor: ink,
                    foregroundColor: tone.lowerFill,
                    disabledBackgroundColor: ink.withValues(alpha: 0.28),
                    disabledForegroundColor: tone.lowerFill.withValues(
                      alpha: 0.8,
                    ),
                    shape: mode == 'ledger'
                        ? RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(6),
                          )
                        : const StadiumBorder(),
                  ),
                  icon: AnimatedSwitcher(
                    duration: duration,
                    child: _isPlacingOrder || _waitsForCount
                        ? SizedBox(
                            key: const ValueKey('loading'),
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: tone.lowerFill,
                            ),
                          )
                        : Icon(
                            presentation.checkoutIcon,
                            key: const ValueKey('icon'),
                            size: 19,
                          ),
                  ),
                  label: AnimatedSwitcher(
                    duration: duration,
                    switchInCurve: MotionTokens.enter,
                    switchOutCurve: MotionTokens.exit,
                    child: _isPlacingOrder
                        ? const Text(
                            'Sending…',
                            key: ValueKey('sending'),
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          )
                        : AzFitText(
                            largeLines: 1,
                            widget.fromFloatingBag && widget.external
                                ? 'Proceed to checkout'
                                : _displayTotal(cart) == null
                                ? presentation.checkoutLabel
                                : '${presentation.checkoutLabel} · ${_displayTotal(cart)}',
                            key: ValueKey(
                              '${presentation.checkoutLabel}:${_displayTotal(cart)}',
                            ),
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                  ),
                ),
              ),
      ),
    );
  }
}

class _CartPresentation {
  final String title;
  final String itemWord;
  final String merchantHint;
  final String detailsTitle;
  final String summaryTitle;
  final String notesHint;
  final String checkoutLabel;
  final String emptyTitle;
  final String emptyBody;
  final String successTitle;
  final IconData icon;
  final IconData checkoutIcon;

  const _CartPresentation({
    required this.title,
    required this.itemWord,
    required this.merchantHint,
    required this.detailsTitle,
    required this.summaryTitle,
    required this.notesHint,
    required this.checkoutLabel,
    required this.emptyTitle,
    required this.emptyBody,
    required this.successTitle,
    required this.icon,
    required this.checkoutIcon,
  });

  static _CartPresentation fromPreset(String? preset, {bool delivery = false}) {
    switch (preset) {
      case 'DINING_JOURNEY':
        return _CartPresentation(
          title: 'Your order tray',
          itemWord: 'Tray',
          merchantHint: delivery
              ? 'Delivery order · ready to send to the kitchen'
              : 'Pickup order · ready to send to the kitchen',
          detailsTitle: 'Pickup or delivery',
          summaryTitle: 'Tray summary',
          notesHint: 'Kitchen notes, allergies, preferences…',
          checkoutLabel: 'Send order',
          emptyTitle: 'Your tray is waiting',
          emptyBody:
              'Pick a dish from the menu and it will land here before you send the order.',
          successTitle: 'Order sent!',
          icon: HugeIconsStroke.menuRestaurant,
          checkoutIcon: HugeIconsStroke.restaurant01,
        );
      case 'SHOP_FLOOR':
        return const _CartPresentation(
          title: 'Your bag',
          itemWord: 'Bag',
          merchantHint: 'Items selected from this store',
          detailsTitle: 'Pickup or delivery',
          summaryTitle: 'Bag summary',
          notesHint: 'Delivery notes or preferences…',
          checkoutLabel: 'Checkout',
          emptyTitle: 'Your bag is empty',
          emptyBody: 'Explore the store and add something worth taking home.',
          successTitle: 'Purchase confirmed!',
          icon: HugeIconsStroke.shoppingBag01,
          checkoutIcon: HugeIconsStroke.lockKey,
        );
      default:
        return const _CartPresentation(
          title: 'Your cart',
          itemWord: 'Cart',
          merchantHint: 'Your selected items',
          detailsTitle: 'Pickup or delivery',
          summaryTitle: 'Order summary',
          notesHint: 'Order notes, preferences…',
          checkoutLabel: 'Place order',
          emptyTitle: 'Your cart is empty',
          emptyBody: 'Browse the marketplace and add items to get started.',
          successTitle: 'Order placed!',
          icon: HugeIconsStroke.shoppingBag01,
          checkoutIcon: HugeIconsStroke.arrowRight02,
        );
    }
  }
}

class _CartTile extends StatelessWidget {
  final CartItem item;
  final AzamanColors colors;
  final VoidCallback? onIncrement;
  final VoidCallback onDecrement;
  final VoidCallback onRemove;

  final bool external;
  final String? basket;

  /// What the server says of this line.
  final BasketLine? price;
  final ValueChanged<int> onTake;
  const _CartTile({
    this.price,
    required this.onTake,
    this.basket,
    required this.external,
    required this.item,
    required this.colors,
    required this.onIncrement,
    required this.onDecrement,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return Dismissible(
      key: Key(item.lineKey),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => onRemove(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        decoration: BoxDecoration(
          color: colors.danger.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Icon(HugeIconsStroke.delete01, color: colors.danger, size: 24),
      ),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: basket == 'tray'
              ? Color.alphaBlend(
                  colors.textPrimary.withValues(alpha: .06),
                  colors.surface,
                )
              : basket == 'ruled'
              ? null
              : colors.surface,
          borderRadius: basket == 'ruled'
              ? null
              : BorderRadius.circular(basket == 'tray' ? 28 : 14),
          border: basket == 'ruled'
              ? Border(bottom: BorderSide(color: colors.divider))
              : Border.all(color: colors.divider.withValues(alpha: 0.45)),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(11),
              child: item.imageUrl != null
                  ? AzamanNetworkImage(
                      imageUrl: item.imageUrl!,
                      width: 60,
                      height: 60,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) => _placeholderImage(),
                    )
                  : _placeholderImage(),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  if (price case final price?)
                    BasketUnitPrice(
                      line: price,
                      was: item.unitPriceGhs,
                      colors: colors,
                    )
                  else
                    Text(
                      item.unitPriceGhs != null
                          ? '${AzMoney.ghsExact(item.unitPriceGhs)} each'
                          : !external && item.unitPrice != null
                          ? '${AzMoney.amount(item.unitPrice!)} USDC each'
                          : 'Price unavailable',
                      style: TextStyle(
                        fontSize: 13,
                        color: colors.textTertiary,
                      ),
                    ),
                  if (item.variants.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      item.variants.entries
                          .map((entry) => '${entry.key}: ${entry.value}')
                          .join(' • '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  if (item.request != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      item.request!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.textTertiary,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          color: colors.background,
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(color: colors.divider, width: 0.5),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              key: Key('cart-dec-${item.lineKey}'),
                              tooltip: item.quantity <= 1
                                  ? 'Remove ${item.name}'
                                  : 'One fewer ${item.name}',
                              onPressed: onDecrement,
                              icon: Icon(
                                HugeIconsStroke.minusSign,
                                size: 18,
                                color: colors.textSecondary,
                              ),
                              constraints: const BoxConstraints(
                                minWidth: 48,
                                minHeight: 48,
                              ),
                            ),
                            AnimatedSwitcher(
                              duration: MotionTokens.microInteraction,
                              transitionBuilder: (child, animation) =>
                                  ScaleTransition(
                                    scale: animation,
                                    child: child,
                                  ),
                              child: Text(
                                '${item.quantity}',
                                key: ValueKey(item.quantity),
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                  color: colors.textPrimary,
                                ),
                              ),
                            ),
                            IconButton(
                              key: Key('cart-inc-${item.lineKey}'),
                              tooltip: 'One more ${item.name}',
                              onPressed: onIncrement,
                              icon: Icon(
                                HugeIconsStroke.plusSign,
                                size: 18,
                                color: onIncrement == null
                                    ? colors.divider
                                    : colors.accent,
                              ),
                              constraints: const BoxConstraints(
                                minWidth: 48,
                                minHeight: 48,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        key: Key('cart-line-total-${item.lineKey}'),
                        price != null
                            ? AzMoney.ghsExact(price!.line) ?? '—'
                            : item.lineTotalGhs != null
                            ? AzMoney.ghsExact(item.lineTotalGhs)!
                            : !external && item.lineTotal != null
                            ? '${AzMoney.amount(item.lineTotal!)} USDC'
                            : '—',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                      IconButton(
                        key: Key('cart-remove-${item.lineKey}'),
                        tooltip: 'Remove ${item.name}',
                        onPressed: onRemove,
                        icon: Icon(
                          HugeIconsStroke.delete01,
                          size: 20,
                          color: colors.danger,
                        ),
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                      ),
                    ],
                  ),
                  if (price case final price? when price.problem != null)
                    BasketLineProblem(
                      key: Key('cart-problem-${item.lineKey}'),
                      line: price,
                      colors: colors,
                      onTake: onTake,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _placeholderImage() {
    return Container(
      width: 60,
      height: 60,
      color: colors.background,
      child: Icon(
        HugeIconsStroke.shoppingBag01,
        size: 24,
        color: colors.textTertiary,
      ),
    );
  }
}

/// Baskets kept for later, shown when the cart is empty. A tap brings one
/// back as the cart.
class _SavedBaskets extends ConsumerWidget {
  const _SavedBaskets({required this.colors});

  final AzamanColors colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final baskets = ref.watch(savedBasketsProvider);
    if (baskets.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Kept for later',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          for (final basket in baskets.take(4))
            _SavedBasketTile(basket: basket, colors: colors),
        ],
      ),
    );
  }
}

class _SavedBasketTile extends ConsumerWidget {
  const _SavedBasketTile({required this.basket, required this.colors});

  final SavedBasket basket;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = basket.cart;
    final count = cart.items.fold<int>(0, (n, i) => n + i.quantity);
    final name = cart.businessName ?? 'A store';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        child: ScaleTap(
          key: Key('cart-saved-${basket.businessProfileId}'),
          onTap: () {
            if (restoreSavedBasket(ref, basket.businessProfileId)) {
              AzamanHaptics.confirm();
            }
          },
          // Opaque, so the whole tile takes the tap, as the ripple did.
          child: ColoredBox(
            color: Colors.transparent,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Icon(
                    HugeIconsStroke.bookmark01,
                    size: 18,
                    color: colors.textSecondary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        NameWithTestingTag(
                          isTesting: cart.isTesting,
                          ink: colors.textPrimary,
                          name: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                        Text(
                          '$count ${count == 1 ? 'item' : 'items'}',
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.textTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    'Bring back',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: colors.accent,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Remove $name basket',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      HugeIconsStroke.cancel01,
                      size: 16,
                      color: colors.textTertiary,
                    ),
                    onPressed: () {
                      AzamanHaptics.selection();
                      ref
                          .read(savedBasketsProvider.notifier)
                          .discard(basket.businessProfileId);
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The basket could not be counted: the total on the page is without offers.
class _NotCounted extends StatelessWidget {
  const _NotCounted({required this.colors, required this.onRetry});

  final AzamanColors colors;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Wrap(
    key: const ValueKey('cart-not-counted'),
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text(
        'We could not check offers and what is left.',
        style: TextStyle(fontSize: 13, color: colors.textSecondary),
      ),
      TextButton(
        onPressed: onRetry,
        style: TextButton.styleFrom(
          foregroundColor: colors.textPrimary,
          minimumSize: const Size(48, 48),
        ),
        child: const Text('Try again'),
      ),
    ],
  );
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final AzamanColors colors;

  const _SectionHeader({required this.title, required this.colors});

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.bold,
        color: colors.textPrimary,
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  final String label;
  final String value;
  final AzamanColors colors;
  final bool isBold;

  const _SummaryRow({
    super.key,
    required this.label,
    required this.value,
    required this.colors,
    this.isBold = false,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(
            label,
            style: TextStyle(
              fontSize: isBold ? 16 : 14,
              fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
              color: isBold ? colors.textPrimary : colors.textSecondary,
            ),
          ),
        ),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontSize: isBold ? 18 : 14,
              fontWeight: isBold ? FontWeight.bold : FontWeight.w600,
              color: isBold ? colors.accent : colors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}
