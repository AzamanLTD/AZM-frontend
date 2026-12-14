// =============================================================================
// AZAMAN — STORE REWARDS AT CHECKOUT
//
// "Vouchers for this store", shown in the pay sheet of a cedi store order (Eat,
// Shop and Stay store orders) while the Labs flag `store_rewards` is on.
//
// The server decides everything:
//
//   * which vouchers are usable comes from the member's wallet (GET
//     /store-rewards/me/grants), narrowed to this store;
//   * what a voucher would take off comes from the server's quote (GET
//     .../quote?orderId=). The app never works a discount out;
//   * a voucher counts as applied, and the discounted total is shown, only
//     after the server confirmed the apply (POST .../apply) and the order was
//     read back. Removing works the same way (DELETE .../apply);
//   * every apply and every remove sends a FRESH Idempotency-Key: the server
//     treats a key as single-use, even after the voucher was let go;
//   * a refusal is said calmly in plain words. When the server says the price
//     moved, the order is read again and the new total is shown, never a stale
//     one.
//
// Cedi only: every figure here is a cedi amount.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/store_price.dart'
    show cediPesewas, pesewasToGhsString;
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/rewards/rewards_models.dart';
import 'package:azaman/rewards/rewards_repository.dart';
import 'package:azaman/rewards/rewards_text.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/marketplace/store_order_pay.dart';
import 'package:azaman/widgets/rive/az_rive_result.dart';

/// The smallest tap target.
const double _kTarget = 48;

class CheckoutVouchersSection extends ConsumerStatefulWidget {
  const CheckoutVouchersSection({
    super.key,
    required this.payment,
    required this.onPaymentChanged,
    this.showResultMarks = true,
  });

  /// The order being paid, as the server holds it now.
  final StoreOrderPayment payment;

  /// Called with the payment as the server holds it after a confirmed apply or
  /// remove (or after the order was read again).
  final ValueChanged<StoreOrderPayment> onPaymentChanged;

  /// The Rive success and fail marks, shown only after the server answered.
  final bool showResultMarks;

  @override
  ConsumerState<CheckoutVouchersSection> createState() =>
      _CheckoutVouchersSectionState();
}

class _CheckoutVouchersSectionState
    extends ConsumerState<CheckoutVouchersSection> {
  String? _openId;
  VoucherQuote? _quote;
  Object? _quoteFailure;
  bool _quoting = false;
  int _quoteSeq = 0;

  bool _busy = false;
  String? _busyId;

  String? _message;
  bool _messageIsRefusal = false;

  /// The discount the server confirmed (or quoted as already applied), by
  /// voucher id. Shown only for a voucher the server lists as applied here.
  final Map<String, String?> _discountOf = {};
  final Set<String> _lookedUp = {};

  String get _orderId => widget.payment.orderId!;

  StoreRewardsRepository get _repo => ref.read(storeRewardsRepositoryProvider);

  bool _usable(Voucher v) =>
      v.isAvailable &&
      v.businessProfileId == widget.payment.businessProfileId &&
      (v.appliedOrderId == null || v.appliedOrderId == _orderId);

  bool _appliedHere(Voucher v) => v.appliedOrderId == _orderId;

  void _mark(bool success) {
    if (!widget.showResultMarks || !mounted) return;
    showAzRiveResult(context, success: success);
  }

  void _say(String text, {bool refusal = false}) {
    if (!mounted) return;
    setState(() {
      _message = text;
      _messageIsRefusal = refusal;
    });
  }

  Future<void> _openQuote(Voucher v) async {
    if (_busy) return;
    AzamanHaptics.nav();
    if (_openId == v.id) {
      setState(() {
        _openId = null;
        _quote = null;
        _quoteFailure = null;
      });
      return;
    }
    final seq = ++_quoteSeq;
    setState(() {
      _openId = v.id;
      _quote = null;
      _quoteFailure = null;
      _quoting = true;
      _message = null;
    });
    try {
      final q = await _repo.quote(v.id, _orderId);
      if (!mounted || seq != _quoteSeq) return;
      setState(() {
        _quote = q;
        _quoting = false;
      });
    } on RewardsFailure catch (f) {
      if (!mounted || seq != _quoteSeq) return;
      setState(() {
        _quoteFailure = f;
        _quoting = false;
      });
      if (rewardsNeedsReread(f)) await _reread();
    }
  }

  /// Reads the order and the wallet again from the server and shows what they
  /// now say. Best effort: a failed read leaves what is on screen.
  Future<void> _reread() async {
    ref.invalidate(rewardsVouchersProvider);
    final fresh = await reloadStoreOrderPayment(ref, widget.payment);
    if (!mounted || fresh == null) return;
    widget.onPaymentChanged(fresh);
  }

  /// The payment after a confirmed change: the order as the server now holds
  /// it, or, if it cannot be read back, the figures in the server's own answer.
  Future<StoreOrderPayment> _paymentAfter({
    String? orderTotalCedi,
    String? escrowFeeCedi,
  }) async {
    final fresh = await reloadStoreOrderPayment(ref, widget.payment);
    if (fresh != null) return fresh;
    String? exact(String? v) {
      final p = cediPesewas(v);
      return p == null ? null : pesewasToGhsString(p);
    }

    return widget.payment.withCedi(
      amountGhs: exact(orderTotalCedi),
      feeGhs: exact(escrowFeeCedi),
    );
  }

  Future<void> _apply(Voucher v) async {
    if (_busy) return;
    AzamanHaptics.confirm();
    setState(() {
      _busy = true;
      _busyId = v.id;
      _message = null;
    });
    // A new key for this tap, never reused for another action.
    final key = newVoucherActionKey();
    try {
      final applied = await _repo.applyToOrder(
        v.id,
        _orderId,
        idempotencyKey: key,
      );
      // The server confirmed. Only now does the order change on screen.
      final next = await _paymentAfter(
        orderTotalCedi: applied.orderTotalCedi,
        escrowFeeCedi: applied.escrowFeeCedi,
      );
      if (!mounted) return;
      _discountOf[v.id] = applied.discountCedi;
      _lookedUp.add(v.id);
      ref.invalidate(rewardsVouchersProvider);
      setState(() {
        _openId = null;
        _quote = null;
        _quoteFailure = null;
        _busy = false;
        _busyId = null;
      });
      widget.onPaymentChanged(next);
      _say(
        'Voucher applied. ${checkoutCedi(applied.discountCedi)} is off your '
        'order.',
      );
      _mark(true);
    } on RewardsFailure catch (f) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _busyId = null;
      });
      await _afterFailure(f, 'apply');
    }
  }

  Future<void> _remove(Voucher v) async {
    if (_busy) return;
    AzamanHaptics.nav();
    setState(() {
      _busy = true;
      _busyId = v.id;
      _message = null;
    });
    final key = newVoucherActionKey();
    try {
      final released = await _repo.releaseFromOrder(v.id, idempotencyKey: key);
      final next = await _paymentAfter(
        orderTotalCedi: released.orderTotalCedi,
        escrowFeeCedi: released.escrowFeeCedi,
      );
      if (!mounted) return;
      _discountOf.remove(v.id);
      _lookedUp.remove(v.id);
      ref.invalidate(rewardsVouchersProvider);
      setState(() {
        _openId = null;
        _quote = null;
        _busy = false;
        _busyId = null;
      });
      widget.onPaymentChanged(next);
      _say('Voucher removed. Your order is back to its full price.');
      _mark(true);
    } on RewardsFailure catch (f) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _busyId = null;
      });
      await _afterFailure(f, 'remove');
    }
  }

  Future<void> _afterFailure(RewardsFailure f, String what) async {
    _say(rewardsCheckoutFailureText(f), refusal: true);
    _mark(false);
    // The answer was a refusal (or lost): the order may not be what the
    // screen last said, so read it and the wallet again.
    if (rewardsNeedsReread(f) || f is RewardsOffline) await _reread();
  }

  /// A voucher already on this order when the sheet opened: ask the server
  /// what it takes off, so the line can say so (never guessed).
  void _lookUpApplied(Voucher v) {
    if (!_lookedUp.add(v.id)) return;
    () async {
      try {
        final q = await _repo.quote(v.id, _orderId);
        if (!mounted) return;
        setState(() => _discountOf[v.id] = q.discountCedi);
      } on RewardsFailure {
        // Unknown stays "—".
      }
    }();
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(rewardsVouchersProvider);
    return async.when(
      loading: () => _frame(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(
            'Looking for your vouchers…',
            key: const ValueKey('checkout-vouchers-loading'),
            style: _style(context, secondary: true),
          ),
        ),
      ),
      error: (e, _) {
        // Not live on the server yet: say nothing here.
        if (e is RewardsNotAvailable) return const SizedBox.shrink();
        return _frame(
          child: Row(
            children: [
              Expanded(
                child: Text(
                  e is RewardsOffline
                      ? 'No connection, so vouchers could not load.'
                      : 'Your vouchers could not load.',
                  key: const ValueKey('checkout-vouchers-error'),
                  style: _style(context, secondary: true),
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: _kTarget,
                  minWidth: _kTarget,
                ),
                child: TextButton(
                  key: const ValueKey('checkout-vouchers-retry'),
                  onPressed: () => ref.invalidate(rewardsVouchersProvider),
                  child: const Text('Try again'),
                ),
              ),
            ],
          ),
        );
      },
      data: (all) {
        final usable = all.where(_usable).toList();
        if (usable.isEmpty) return const SizedBox.shrink();
        final appliedHere = usable.where(_appliedHere).toList();
        for (final v in appliedHere) {
          if (!_discountOf.containsKey(v.id)) _lookUpApplied(v);
        }
        return _frame(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final v in usable) ...[
                _row(context, v, anotherApplied: appliedHere.isNotEmpty),
                if (_openId == v.id && !_appliedHere(v))
                  _quotePanel(context, v),
              ],
              if (_message != null) _messageView(context),
            ],
          ),
        );
      },
    );
  }

  TextStyle _style(
    BuildContext context, {
    bool secondary = false,
    bool strong = false,
  }) {
    final colors = ref.watch(themeProvider).colors;
    return TextStyle(
      color: secondary ? colors.textSecondary : colors.textPrimary,
      fontSize: strong ? 15 : 13.5,
      fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
    );
  }

  Widget _frame({required Widget child}) {
    final colors = ref.watch(themeProvider).colors;
    return Semantics(
      container: true,
      label: 'Vouchers for ${widget.payment.storeName}',
      child: Container(
        key: const ValueKey('checkout-vouchers'),
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
        decoration: ShapeDecoration(
          color: colors.softSurface,
          shape: ContinuousRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  HugeIconsStroke.giftCard,
                  size: 18,
                  color: colors.textSecondary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      'Vouchers for ${widget.payment.storeName}',
                      key: const ValueKey('checkout-vouchers-title'),
                      style: _style(context, strong: true),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            child,
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, Voucher v, {required bool anotherApplied}) {
    final colors = ref.watch(themeProvider).colors;
    final applied = _appliedHere(v);
    final title = v.reward?.title ?? kUnknown;
    final condition = voucherCondition(v.reward);
    final busyHere = _busy && _busyId == v.id;
    final blockedByOther = anotherApplied && !applied;
    final open = _openId == v.id;
    final body = Row(
      children: [
        ExcludeSemantics(
          child: Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              color: colors.accent.withValues(alpha: 0.16),
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            child: Icon(
              HugeIconsStroke.giftCard,
              size: 20,
              color: colors.textPrimary,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: _style(context, strong: true)),
              if (condition != null)
                Text(condition, style: _style(context, secondary: true)),
              Text(validity(v), style: _style(context, secondary: true)),
              if (applied)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    'Applied · ${checkoutCedi(_discountOf[v.id])} off',
                    key: ValueKey('checkout-voucher-applied-${v.id}'),
                    style: TextStyle(
                      color: colors.success,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              if (blockedByOther)
                Text(
                  'Remove the applied voucher to use this one.',
                  style: _style(context, secondary: true),
                ),
            ],
          ),
        ),
        if (applied)
          ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: _kTarget,
              minWidth: _kTarget,
            ),
            child: TextButton(
              key: ValueKey('checkout-voucher-remove-${v.id}'),
              onPressed: _busy ? null : () => _remove(v),
              child: busyHere
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Remove'),
            ),
          )
        else
          Icon(
            open ? HugeIconsStroke.arrowUp01 : HugeIconsStroke.arrowDown01,
            size: 18,
            color: colors.textSecondary,
          ),
      ],
    );
    if (applied) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _kTarget),
          child: body,
        ),
      );
    }
    return Semantics(
      button: true,
      enabled: !blockedByOther && !_busy,
      expanded: open,
      label: '$title. Tap to see what it takes off.',
      child: InkWell(
        key: ValueKey('checkout-voucher-${v.id}'),
        onTap: blockedByOther || _busy ? null : () => _openQuote(v),
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _kTarget),
            child: Opacity(opacity: blockedByOther ? 0.6 : 1, child: body),
          ),
        ),
      ),
    );
  }

  Widget _quotePanel(BuildContext context, Voucher v) {
    final colors = ref.watch(themeProvider).colors;
    final reduce = !AzMotion.of(context).travel;
    Widget child;
    if (_quoting) {
      child = Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Text(
          'Asking Azaman what it takes off…',
          key: const ValueKey('checkout-quote-loading'),
          style: _style(context, secondary: true),
        ),
      );
    } else if (_quoteFailure != null) {
      child = Row(
        children: [
          Expanded(
            child: Text(
              rewardsCheckoutFailureText(_quoteFailure!),
              key: const ValueKey('checkout-quote-error'),
              style: _style(context, secondary: true),
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: _kTarget,
              minWidth: _kTarget,
            ),
            child: TextButton(
              key: const ValueKey('checkout-quote-retry'),
              onPressed: () {
                setState(() => _openId = null);
                _openQuote(v);
              },
              child: const Text('Try again'),
            ),
          ),
        ],
      );
    } else {
      final q = _quote;
      if (q == null) return const SizedBox.shrink();
      final blocked = quoteBlockedText(q);
      Widget line(String label, String value, {bool strong = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Expanded(
              child: Text(label, style: _style(context, secondary: !strong)),
            ),
            Text(value, style: _style(context, strong: strong)),
          ],
        ),
      );
      final discount = q.discountCedi == null
          ? kUnknown
          : '−${checkoutCedi(q.discountCedi)}';
      child = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          line('Order now', checkoutCedi(q.orderTotalCedi)),
          line('Voucher takes off', discount),
          line(
            'Order after voucher',
            checkoutCedi(q.totalAfterCedi),
            strong: true,
          ),
          if (blocked == null && quoteHitsMinimum(q))
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                minimumPayableNote(q),
                key: const ValueKey('checkout-quote-minimum'),
                style: _style(context, secondary: true),
              ),
            ),
          if (blocked != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                blocked,
                key: const ValueKey('checkout-quote-blocked'),
                style: TextStyle(color: colors.warning, fontSize: 13.5),
              ),
            ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: _kTarget,
            child: FilledButton(
              key: ValueKey('checkout-voucher-apply-${v.id}'),
              style: FilledButton.styleFrom(shape: const StadiumBorder()),
              onPressed: (q.applicable == true && !_busy)
                  ? () => _apply(v)
                  : null,
              child: _busy && _busyId == v.id
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Apply voucher'),
            ),
          ),
        ],
      );
    }
    return AnimatedSize(
      duration: reduce ? Duration.zero : const Duration(milliseconds: 180),
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(52, 0, 0, 8),
        child: child,
      ),
    );
  }

  Widget _messageView(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 6),
      child: Semantics(
        liveRegion: true,
        child: Text(
          _message!,
          key: const ValueKey('checkout-vouchers-message'),
          style: TextStyle(
            color: _messageIsRefusal ? colors.warning : colors.success,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
