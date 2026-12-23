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
// Reference: Bolt Food / Uber Eats cart screen — clean, fast, minimal friction.
// =============================================================================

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
import 'package:azaman/storefront/models/store_presentation.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/storefront/core/checkout_failure_message.dart';
import 'package:azaman/storefront/services/storefront_service.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/marketplace/store_order_pay.dart';
import 'package:azaman/widgets/security/second_factor.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/marketplace/shop/shop_fulfilment_picker.dart';
import 'package:azaman/marketplace/shop/shop_order_screen.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:go_router/go_router.dart';

enum _OrderOutcome { paid, saved, shortBalance, direct }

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
  const CartScreen.external({super.key, this.onCheckoutComplete})
    : external = true,
      secondFactorPrompt = null;

  const CartScreen({
    super.key,
    this.onCheckoutComplete,
    this.secondFactorPrompt,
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
          onPressed: () => notifier.restoreLine(
            item,
            index < 0 ? 0 : index,
            businessProfileId: cart.businessProfileId,
            businessName: cart.businessName,
            experiencePreset: cart.experiencePreset,
          ),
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

  // Pickup or delivery (not for a table order): the store's own switches
  // decide which are offered; a delivery goes to a saved address.
  String _fulfilment = 'PICKUP';
  String? _addressId;

  static bool _choosesFulfilment(String? preset) => preset != 'DINING_JOURNEY';

  /// A restaurant tray the member started in Delivery mode. The menu's
  /// Delivery / Pickup / At a table switch is written to each line as a note,
  /// so the tray reads it back and asks for an address only when it is a
  /// delivery.
  static bool _isEatDelivery(CartState cart) =>
      cart.experiencePreset == 'DINING_JOURNEY' &&
      cart.items.any((i) => i.notes == 'Delivery');

  @override
  void dispose() {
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
        RegExp('escrow', caseSensitive: false).hasMatch(message);
  }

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
    return switch (code) {
      'NATIVE_GHS_PURCHASE_DISABLED' => message,
      'STORE_CLOSED' => message,
      _ => null,
    };
  }

  String? _displayTotal(CartState cart) =>
      widget.external && cart.checkoutCurrency != 'GHS'
      ? null
      : cart.totalLabel;

  Future<bool> _confirmDirectOrder(String? storeName) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          widget.external ? 'Send unpaid order?' : 'Pay the store directly?',
        ),
        content: Text(
          widget.external
              ? 'Wait for the store to accept the order and confirm the total before paying outside Azaman. Keep your receipt.'
              : '${storeName ?? 'This store'} does not take payment in Azaman. '
                    'You can still send the order and pay them when you collect it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('cart-send-direct'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Send order'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  StoreSections? _design(CartState cart) {
    final id = cart.businessProfileId;
    if (id == null || cart.isEmpty) return null;
    final data = ref.watch(storefrontExperienceProvider(id)).valueOrNull;
    return StoreSections.read(data?['sections']);
  }

  Future<void> _placeOrder(String? receipt) async {
    final cart = ref.read(cartProvider);
    if (cart.isEmpty || cart.businessProfileId == null) return;
    if (widget.external && cart.checkoutCurrency != 'GHS') return;
    final colors = ref.read(themeProvider).colors;
    final choosing = _choosesFulfilment(cart.experiencePreset);
    if (choosing && _fulfilment == 'DELIVERY' && _addressId == null) {
      AzamanHaptics.warn();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Choose where to deliver.')));
      return;
    }

    if (_isEatDelivery(cart) && _deliveryAddressCtrl.text.trim().isEmpty) {
      AzamanHaptics.warn();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add where the food should go.')),
      );
      return;
    }

    if (_isPlacingOrder) return;
    final notifier = ref.read(cartProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    final snapshot = notifier.beginCheckout();
    if (snapshot == null) return;
    AzamanHaptics.confirm();
    setState(() => _isPlacingOrder = true);

    try {
      final service = ref.read(storefrontServiceProvider);

      final combinedNotes = [
        if (_orderNotesCtrl.text.trim().isNotEmpty)
          'Order notes: ${_orderNotesCtrl.text.trim()}',
      ].join(' | ');

      final combinedDelivery = [
        if (_deliveryAddressCtrl.text.trim().isNotEmpty)
          _deliveryAddressCtrl.text.trim(),
      ].join(' | ');

      final itemsJson = cart.toCheckoutItems();
      // Cedis whenever every line has a cedi price (the server prices every
      // line again and refuses one it cannot price in cedis).
      var currency = cart.checkoutCurrency;
      if (currency == null) return;
      Future<Map<String, dynamic>> checkoutIn(
        String mode,
      ) => service.checkoutCart(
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
        fulfilment: choosing ? _fulfilment : null,
        addressId: choosing && _fulfilment == 'DELIVERY' ? _addressId : null,
      );
      // Cedi payment not switched on yet: a cart that also has a USDC price
      // on every line is paid in USDC, as before (the pay sheet shows the
      // USDC amount before anything moves). A cedi-only cart is told why.
      Future<Map<String, dynamic>> checkout(String mode) async {
        try {
          return await checkoutIn(mode);
        } catch (e) {
          if (currency != 'GHS' ||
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
      var direct = widget.external;
      if (widget.external) {
        if (!await _confirmDirectOrder(cart.businessName) || !mounted) return;
        if (!notifier.ownsCheckout(snapshot)) return;
        result = await checkoutIn('DIRECT');
      } else {
        try {
          result = await checkout('ESCROW');
        } catch (e) {
          if (!_escrowNotOffered(e)) rethrow;
          if (!mounted || !notifier.ownsCheckout(snapshot)) return;
          if (!await _confirmDirectOrder(cart.businessName) ||
              !mounted ||
              !notifier.ownsCheckout(snapshot)) {
            return;
          }
          direct = true;
          result = await checkout('DIRECT');
        }
      }

      final itemCount = cart.items.length;
      final storeName = cart.businessName;

      // The order exists now (paid or not): the cart's job is done. An
      // unpaid order is paid from My orders.
      if (!notifier.finishCheckout(snapshot, confirmed: true)) {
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
            const SnackBar(
              content: Text(
                'Order saved. Check My orders for payment and status.',
              ),
            ),
          );
        }
        return;
      }

      // The service returns the backend's UNWRAPPED data map
      // ({order: {...}, idempotent?}).
      final orderData = result['order'] as Map<String, dynamic>?;
      final totalLabel = orderData == null
          ? null
          : StoreOrderAmount.labelFor(orderData, (_) => '—');
      var outcome = direct ? _OrderOutcome.direct : _OrderOutcome.saved;
      if (!direct && orderData != null && mounted) {
        final payment = StoreOrderPayment.fromOrder(
          orderData,
          storeName: storeName,
        );
        if (payment != null) {
          final paid = await payStoreOrder(
            context,
            ref,
            payment,
            ask: widget.secondFactorPrompt,
          );
          outcome = switch (paid) {
            StorePayResult.paid => _OrderOutcome.paid,
            StorePayResult.shortBalance => _OrderOutcome.shortBalance,
            StorePayResult.notPaid => _OrderOutcome.saved,
          };
        }
      }

      if (mounted && identical(ref.read(cartProvider.notifier), notifier)) {
        if (outcome == _OrderOutcome.paid) AzamanHaptics.confirm();
        _showOrderConfirmation(
          itemCount,
          storeName,
          orderRef: orderData?['orderRef'] as String?,
          orderId: choosing ? (orderData?['id'])?.toString() : null,
          outcome: outcome,
          colors: colors,
          totalLabel: totalLabel,
          receipt: receipt,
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
        // Refusals the server says plainly were made before anything was
        // written: cedi payment not switched on, the shop closed today.
        final plain = _plainRefusal(e);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(plain ?? storefrontFailureMessage(failure, e)),
            backgroundColor: failure.isUnconfirmed
                ? colors.warning
                : colors.danger,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isPlacingOrder = false);
      notifier.finishCheckout(snapshot);
    }
  }

  void _showOrderConfirmation(
    int itemCount,
    String? businessName, {
    String? orderRef,
    String? orderId,
    required _OrderOutcome outcome,
    required AzamanColors colors,
    String? totalLabel,
    String? receipt,
  }) {
    // The Seal's amount follows the money lock; its colour is the app's
    // brand variant (the cart does not carry the store's own accent).
    final sealAmount = azSealAmountText(
      canViewMoney: ref.read(moneyAccessProvider).canViewMoney,
      formatted: totalLabel,
    );
    final sealAccent = azSealAccent(
      variant: ref.read(themeProvider).cardVariant,
    );
    final store = businessName ?? 'the store';
    final (title, body, icon, tint) = switch (outcome) {
      _OrderOutcome.paid => (
        'Paid · held for you',
        '$store is paid when you tap Got it, or 3 days after handing your order over if you report no problem.',
        HugeIconsSolid.checkmarkCircle02,
        colors.success,
      ),
      _OrderOutcome.saved => (
        'Order saved, not paid',
        'Pay it from My orders before the countdown ends, or it is cancelled.',
        Icons.schedule_rounded,
        colors.warning,
      ),
      _OrderOutcome.shortBalance => (
        'Not enough in your wallet',
        'Your order is saved. Add money, then pay it from My orders before the countdown ends.',
        Icons.account_balance_wallet_outlined,
        colors.warning,
      ),
      _OrderOutcome.direct => (
        'Order sent',
        widget.external
            ? 'Your order is unpaid. Wait for $store to confirm the total before paying outside Azaman. Keep your receipt.'
            : '$store takes payment directly. Pay them when you collect your order.',
        HugeIconsSolid.checkmarkCircle02,
        colors.success,
      ),
    };
    final router = GoRouter.maybeOf(context);
    final navigator = Navigator.of(context);
    // A store order: its steps and pickup code are one tap away.
    void track(String id) {
      navigator.pop(); // the cart
      navigator.push(
        MaterialPageRoute<void>(builder: (_) => ShopOrderScreen(orderId: id)),
      );
    }

    void leaveTo(String route) {
      Navigator.of(context).pop(); // the cart
      if (router != null) {
        router.push(route);
      }
    }

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        key: ValueKey('order-outcome-${outcome.name}'),
        scrollable: receipt != null && receipt != 'classic',
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(
            receipt == 'ticket'
                ? 4
                : receipt == 'note'
                ? 32
                : 20,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (receipt == 'note')
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                  'Thank you from $store',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'DMSerifDisplay',
                    fontSize: 22,
                  ),
                ),
              ),
            if (receipt == 'ticket') ...[
              Text(store, style: const TextStyle(fontWeight: FontWeight.w800)),
              const Divider(height: 24),
            ],
            // Only a payment the server confirmed lands with the paid drop.
            AzPaidDrop(
              key: ValueKey('order-paid-drop-${outcome.name}'),
              play: outcome == _OrderOutcome.paid,
              child: outcome == _OrderOutcome.paid
                  ? AzSeal(
                      key: const ValueKey('order-paid-seal'),
                      state: AzSealState.confirmed,
                      accent: sealAccent,
                      amountText: sealAmount,
                      size: 88,
                    )
                  : Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: tint.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(icon, color: tint, size: 36),
                    ),
            ),
            if (receipt == 'ticket') const Divider(height: 24),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              '$itemCount ${itemCount == 1 ? "item" : "items"} from $store',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: colors.textSecondary),
            ),
            const SizedBox(height: 8),
            Text(
              body,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: colors.textSecondary),
            ),
            if (orderRef != null) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: colors.softSurface,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  orderRef,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
            ],
          ],
        ),
        actions: [
          // Launch edition: no Add money while wallet tools wait.
          if (outcome == _OrderOutcome.shortBalance &&
              !launchFeatureLockedOn(ctx, LaunchFeature.walletTools))
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const ValueKey('order-outcome-add-money'),
                onPressed: () {
                  Navigator.pop(ctx);
                  leaveTo('/deposit');
                },
                child: const Text('Add money'),
              ),
            ),
          SizedBox(
            width: double.infinity,
            child: outcome == _OrderOutcome.shortBalance
                ? TextButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      leaveTo(AzRoutes.ordersBookingsTab('orders'));
                    },
                    child: const Text('My orders'),
                  )
                : FilledButton(
                    key: const ValueKey('order-outcome-view'),
                    onPressed: () {
                      Navigator.pop(ctx);
                      if (orderId != null && outcome != _OrderOutcome.saved) {
                        track(orderId);
                      } else {
                        leaveTo(AzRoutes.ordersBookingsTab('orders'));
                      }
                    },
                    child: Text(
                      outcome == _OrderOutcome.saved
                          ? 'Pay from My orders'
                          : orderId != null
                          ? 'Track order'
                          : 'View order',
                    ),
                  ),
          ),
        ],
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
    final presentation = _CartPresentation.fromPreset(
      cart.experiencePreset,
      eatDelivery: _isEatDelivery(cart),
    );
    final motion = MotionTokens.accessibleDuration(
      context,
      MotionTokens.standard,
    );

    // Two-tone, like the rest of the app: the store and the total on the
    // mode's panel, the lines and details on the card-colour tone.
    AzamanColors lowerColors(AzTwoTone tone) =>
        tone.lower.copyWith(surface: tone.lowerCard, divider: tone.lowerTrack);

    return Scaffold(
      backgroundColor: colors.background,
      body: AzTwoToneFrame(
        title: presentation.title,
        titleKey: const ValueKey('cart-title'),
        showBack: true,
        onBack: () => Navigator.pop(context),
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
            ? _buildEmptyState(lowerColors(tone), presentation)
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
            ),
    );
  }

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
                      Text(
                        cart.businessName!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                          color: ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        presentation.merchantHint,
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
            child: Text(
              _displayTotal(cart) ?? '—',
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
                    Text(
                      'Save for later',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: ink,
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

  Widget _buildEmptyState(AzamanColors colors, _CartPresentation presentation) {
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
            _SavedBaskets(colors: colors),
          ],
        ),
      ),
    );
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
          ...cart.items.map(
            (item) => _CartTile(
              basket: basket,
              external: widget.external,
              item: item,
              colors: colors,
              onIncrement: () {
                AzamanHaptics.toggle();
                ref.read(cartProvider.notifier).incrementLine(item.lineKey);
              },
              onDecrement: () {
                AzamanHaptics.toggle();
                ref.read(cartProvider.notifier).decrementLine(item.lineKey);
              },
              onRemove: () => _removeWithUndo(cart, item),
            ),
          ),
          const SizedBox(height: 16),
          _SectionHeader(title: presentation.detailsTitle, colors: colors),
          const SizedBox(height: 8),
          if (_choosesFulfilment(cart.experiencePreset) &&
              cart.businessProfileId != null) ...[
            ShopFulfilmentPicker(
              businessProfileId: cart.businessProfileId!,
              colors: colors,
              fulfilment: _fulfilment,
              addressId: _addressId,
              onFulfilment: (f) => setState(() => _fulfilment = f),
              onAddress: (id) => setState(() => _addressId = id),
            ),
            const SizedBox(height: 12),
          ],
          if (_isEatDelivery(cart) ||
              (_choosesFulfilment(cart.experiencePreset) &&
                  _fulfilment == 'DELIVERY')) ...[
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
                  hintText: _choosesFulfilment(cart.experiencePreset)
                      ? 'Directions for the rider (optional)'
                      : 'Delivery address',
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
                  value: _displayTotal(cart) ?? '—',
                  colors: colors,
                ),
                const SizedBox(height: 8),
                _SummaryRow(
                  label: 'Items',
                  value:
                      '${cart.itemCount} ${cart.itemCount == 1 ? "item" : "items"}',
                  colors: colors,
                ),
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

  Widget _buildCheckoutBar(
    AzTwoTone tone,
    CartState cart,
    _CartPresentation presentation,
    Map<String, String>? forms,
  ) {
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
        child: SizedBox(
          width: double.infinity,
          height: 56,
          child: FilledButton.icon(
            key: const ValueKey('cart-checkout'),
            onPressed:
                _isPlacingOrder ||
                    cart.isCheckingOut ||
                    _displayTotal(cart) == null
                ? null
                : () => _placeOrder(forms?['receipt']),
            style: FilledButton.styleFrom(
              backgroundColor: ink,
              foregroundColor: tone.lowerFill,
              disabledBackgroundColor: ink.withValues(alpha: 0.28),
              disabledForegroundColor: tone.lowerFill.withValues(alpha: 0.8),
              shape: mode == 'ledger'
                  ? RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    )
                  : const StadiumBorder(),
            ),
            icon: AnimatedSwitcher(
              duration: duration,
              child: _isPlacingOrder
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
                  : Text(
                      _displayTotal(cart) == null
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

  static _CartPresentation fromPreset(
    String? preset, {
    bool eatDelivery = false,
  }) {
    switch (preset) {
      case 'DINING_JOURNEY':
        return _CartPresentation(
          title: 'Your order tray',
          itemWord: 'Tray',
          merchantHint: eatDelivery
              ? 'Delivery order · ready to send to the kitchen'
              : 'Pickup order · ready to send to the kitchen',
          detailsTitle: eatDelivery
              ? 'Where should it arrive?'
              : 'Anything for the kitchen?',
          summaryTitle: 'Tray summary',
          notesHint: 'Kitchen notes, allergies, preferences…',
          checkoutLabel: 'Send order',
          emptyTitle: 'Your tray is waiting',
          emptyBody:
              'Pick a dish from the menu and it will land here before you send the order.',
          successTitle: 'Order sent!',
          icon: Icons.restaurant_menu_outlined,
          checkoutIcon: Icons.restaurant_rounded,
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
          icon: Icons.shopping_bag_outlined,
          checkoutIcon: Icons.lock_rounded,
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
          checkoutIcon: Icons.arrow_forward_rounded,
        );
    }
  }
}

class _CartTile extends StatelessWidget {
  final CartItem item;
  final AzamanColors colors;
  final VoidCallback onIncrement;
  final VoidCallback onDecrement;
  final VoidCallback onRemove;

  final bool external;
  final String? basket;
  const _CartTile({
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
              child: item.image_url != null
                  ? AzamanNetworkImage(
                      imageUrl: item.image_url!,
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
                  Text(
                    item.unitPriceGhs != null
                        ? '${AzMoney.ghsExact(item.unitPriceGhs)} each'
                        : !external && item.unitPrice != null
                        ? '${AzMoney.amount(item.unitPrice!)} USDC each'
                        : 'Price unavailable',
                    style: TextStyle(fontSize: 13, color: colors.textTertiary),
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
                  if (item.notes != null && item.notes!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      item.notes!,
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
                                color: colors.accent,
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
                        item.lineTotalGhs != null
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
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary,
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
        Text(
          label,
          style: TextStyle(
            fontSize: isBold ? 16 : 14,
            fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
            color: isBold ? colors.textPrimary : colors.textSecondary,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: isBold ? 18 : 14,
            fontWeight: isBold ? FontWeight.bold : FontWeight.w600,
            color: isBold ? colors.accent : colors.textPrimary,
          ),
        ),
      ],
    );
  }
}
