/// Paying a till's Azaman QR, as the customer at the counter.
///
/// The app's scanner reads `azaman-till:v1:<token>` and opens this sheet. It
/// shows the store, the lines and the total in cedis, and when the QR runs
/// out. Pay asks for the second factor exactly as a cedi store payment does
/// (withSecondFactor, the same prompt), then pays from the cedi wallet
/// (POST /till-pay/:token/pay). A short balance offers Add money.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/shop/shop_till.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/home/money_lock_surface.dart';
import 'package:azaman/widgets/marketplace/store_order_pay.dart'
    show isStoreShortBalance;
import 'package:azaman/widgets/security/second_factor.dart';

typedef TillFactorAsk =
    Future<SecondFactor?> Function({
      required SecondFactorKind kind,
      String? errorText,
    });

/// Opens the sheet for [token]. True when the sale was paid.
/// [ask] replaces the second-factor prompt and [onAddMoney] the way to the
/// deposit screen (tests).
Future<bool> showTillPaySheet(
  BuildContext context,
  String token, {
  TillFactorAsk? ask,
  VoidCallback? onAddMoney,
  DateTime Function()? now,
}) async {
  // The sheet paints its own surface from the live theme.
  final paid = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) =>
        TillPaySheet(token: token, ask: ask, onAddMoney: onAddMoney, now: now),
  );
  return paid == true;
}

class TillPaySheet extends ConsumerStatefulWidget {
  const TillPaySheet({
    super.key,
    required this.token,
    this.ask,
    this.onAddMoney,
    this.now,
  });

  final String token;
  final TillFactorAsk? ask;
  final VoidCallback? onAddMoney;
  final DateTime Function()? now;

  @override
  ConsumerState<TillPaySheet> createState() => _TillPaySheetState();
}

enum _Stage { loading, ready, paying, paid, short, closed }

class _TillPaySheetState extends ConsumerState<TillPaySheet> {
  _Stage _stage = _Stage.loading;
  TillPaySale? _sale;

  /// Plain words when the sale cannot be paid (expired, paid, not found).
  String? _closed;
  String? _error;
  Timer? _tick;

  DateTime _now() => (widget.now ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _load();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _stage == _Stage.ready) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final sale = await ref
          .read(shopTillApiProvider)
          .tillPaySale(widget.token);
      if (!mounted) return;
      setState(() {
        _sale = sale;
        switch (sale.status) {
          case 'WAITING':
            _stage = _Stage.ready;
          case 'PAID':
            _stage = _Stage.closed;
            _closed = 'This sale is already paid.';
          case 'CANCELLED':
            _stage = _Stage.closed;
            _closed = 'The cashier cancelled this sale.';
          default:
            _stage = _Stage.closed;
            _closed = 'This QR has expired. Ask the cashier for a new one.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _stage = _Stage.closed;
        _closed = e is ApiException && e.statusCode == 404
            ? 'This till QR was not found. Ask the cashier to show it again.'
            : tillRefusal(e, fallback: 'The sale could not be loaded.');
      });
    }
  }

  Future<void> _pay() async {
    final sale = _sale;
    if (sale == null) return;
    final total = cediLabel(sale.amountGhs);
    setState(() {
      _stage = _Stage.paying;
      _error = null;
    });
    var short = false;
    try {
      final paid = await withSecondFactor<bool>(
        context,
        initial: secondFactorKindFor(ref.read(authProvider).user),
        title: 'Pay $total',
        actionLabel: 'Pay $total',
        detail: 'To ${sale.storeName}, from your cedi wallet.',
        ask: widget.ask,
        attempt: (factor) async {
          final wire = factor.toWire();
          try {
            await ref
                .read(shopTillApiProvider)
                .payTillSale(
                  widget.token,
                  totpToken: wire['totpToken'],
                  password: wire['password'],
                );
            return true;
          } catch (e) {
            if (isStoreShortBalance(e)) {
              short = true;
              return false;
            }
            rethrow;
          }
        },
      );
      if (!mounted) return;
      if (short) {
        AzamanHaptics.warn();
        setState(() => _stage = _Stage.short);
      } else if (paid == true) {
        AzamanHaptics.success();
        setState(() => _stage = _Stage.paid);
      } else {
        setState(() => _stage = _Stage.ready);
      }
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      final code = e is ApiException ? e.code : null;
      setState(() {
        if (code == 'TILL_SALE_EXPIRED' ||
            code == 'TILL_SALE_ALREADY_PAID' ||
            code == 'TILL_SALE_CANCELLED') {
          _stage = _Stage.closed;
          _closed = tillRefusal(e);
        } else {
          _stage = _Stage.ready;
          _error = code == 'POS_INSUFFICIENT_STOCK'
              ? 'The store has run out of an item on this sale. Ask the cashier.'
              : tillRefusal(e, fallback: 'The payment did not go through.');
        }
      });
    }
  }

  void _addMoney() {
    final go = widget.onAddMoney;
    final router = GoRouter.maybeOf(context);
    Navigator.of(context).pop(false);
    if (go != null) {
      go();
    } else {
      router?.push('/deposit');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final ink = colors.textPrimary;
    final soft = colors.textSecondary;
    final sale = _sale;

    Widget button(String label, Key key, VoidCallback? onTap) => SizedBox(
      width: double.infinity,
      height: 52,
      child: FilledButton(
        key: key,
        onPressed: onTap,
        style: FilledButton.styleFrom(
          backgroundColor: ink,
          foregroundColor: colors.surface,
          disabledBackgroundColor: ink.withValues(alpha: 0.3),
          shape: const StadiumBorder(),
        ),
        child: Text(label),
      ),
    );

    Widget row(String label, String value, {Key? key, bool strong = false}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  label,
                  style: (strong ? AzText.title : AzText.body).copyWith(
                    color: strong ? ink : soft,
                  ),
                ),
              ),
              Text(
                value,
                key: key,
                style: (strong ? AzText.title : AzText.body).copyWith(
                  color: ink,
                ),
              ),
            ],
          ),
        );

    final List<Widget> children;
    if (_stage == _Stage.loading) {
      children = const [
        Padding(
          padding: EdgeInsets.all(32),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    } else if (_stage == _Stage.closed) {
      children = [
        Icon(HugeIconsStroke.cancel01, size: 44, color: ink),
        const SizedBox(height: 10),
        Text(
          _closed ?? 'This sale cannot be paid.',
          key: const ValueKey('till-pay-closed'),
          textAlign: TextAlign.center,
          style: AzText.title.copyWith(color: ink),
        ),
        const SizedBox(height: 20),
        button('Close', const ValueKey('till-pay-close'), () {
          Navigator.of(context).pop(false);
        }),
      ];
    } else if (_stage == _Stage.paid) {
      children = [
        Icon(HugeIconsStroke.checkmarkCircle02, size: 56, color: ink),
        const SizedBox(height: 10),
        Text(
          'Paid',
          key: const ValueKey('till-pay-paid'),
          textAlign: TextAlign.center,
          style: AzText.titleXl.copyWith(color: ink),
        ),
        const SizedBox(height: 4),
        Text(
          '${cediLabel(sale!.amountGhs)} to ${sale.storeName}',
          textAlign: TextAlign.center,
          style: AzText.body.copyWith(color: soft),
        ),
        const SizedBox(height: 4),
        Text(
          'Show this screen to the cashier if they ask.',
          textAlign: TextAlign.center,
          style: AzText.bodyS.copyWith(color: soft),
        ),
        const SizedBox(height: 20),
        button('Done', const ValueKey('till-pay-done'), () {
          Navigator.of(context).pop(true);
        }),
      ];
    } else {
      final left = sale!.expiresAt?.difference(_now());
      children = [
        Text(
          'Pay ${sale.storeName}',
          key: const ValueKey('till-pay-store'),
          style: AzText.titleL.copyWith(color: ink),
        ),
        const SizedBox(height: 2),
        Text(
          left == null
              ? sale.orderRef
              : left.isNegative
              ? '${sale.orderRef} · expired'
              : '${sale.orderRef} · expires in ${tillCountdown(left)}',
          key: const ValueKey('till-pay-expiry'),
          style: AzText.bodyS.copyWith(color: colors.textTertiary),
        ),
        const SizedBox(height: 14),
        for (final l in sale.lines)
          row('${l.quantity} × ${l.name}', cediLabel(l.lineTotalGhs)),
        Divider(color: colors.divider, height: 18),
        if (sale.taxGhs != null && sale.taxGhs != '0.00')
          row('Tax', cediLabel(sale.taxGhs)),
        row(
          'Total',
          cediLabel(sale.amountGhs),
          key: const ValueKey('till-pay-total'),
          strong: true,
        ),
        const SizedBox(height: 8),
        Text(
          'Paid from your cedi wallet.',
          style: AzText.bodyS.copyWith(color: soft),
        ),
        if (_stage == _Stage.short) ...[
          const SizedBox(height: 12),
          Text(
            'Not enough in your cedi wallet for this sale.',
            key: const ValueKey('till-pay-short'),
            style: AzText.body.copyWith(color: colors.danger),
          ),
          const SizedBox(height: 12),
          button('Add money', const ValueKey('till-pay-add-money'), _addMoney),
          const SizedBox(height: 4),
          Center(
            child: TextButton(
              onPressed: _pay,
              style: TextButton.styleFrom(foregroundColor: ink),
              child: const Text('Try again'),
            ),
          ),
        ] else ...[
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(
              _error!,
              key: const ValueKey('till-pay-error'),
              style: AzText.bodyS.copyWith(color: colors.danger),
            ),
          ],
          const SizedBox(height: 16),
          MoneyLockGate(
            compact: true,
            message: 'Unlock to pay',
            child: button(
              _stage == _Stage.paying
                  ? 'Paying…'
                  : 'Pay ${cediLabel(sale.amountGhs)}',
              const ValueKey('till-pay-confirm'),
              _stage == _Stage.paying ? null : _pay,
            ),
          ),
          const SizedBox(height: 4),
          Center(
            child: TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              style: TextButton.styleFrom(foregroundColor: soft),
              child: const Text('Not now'),
            ),
          ),
        ],
      ];
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment:
                _stage == _Stage.ready ||
                    _stage == _Stage.paying ||
                    _stage == _Stage.short
                ? CrossAxisAlignment.stretch
                : CrossAxisAlignment.center,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 18),
                  decoration: BoxDecoration(
                    color: colors.divider,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}
