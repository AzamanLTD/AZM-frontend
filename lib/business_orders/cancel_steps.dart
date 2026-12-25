// lib/business_orders/cancel_steps.dart
// =============================================================================
// CANCELLING, one order or several: why, then what it means. The customer reads
// the reason. When one of them is paid, the person proves who they are first,
// and the page after says what now has to go back.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_kit/business_api.dart' show cedis;
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/marketplace/shop/shop_fulfilment.dart';
import 'package:azaman/marketplace/shop/shop_order_parts.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';

const _whys = ['We do not have it', 'We are closed', 'The customer asked us'];

class CancelOrdersSteps extends ConsumerStatefulWidget {
  const CancelOrdersSteps({
    super.key,
    required this.shop,
    required this.orders,
  });

  final String? shop;
  final List<ShopOrderView> orders;

  @override
  ConsumerState<CancelOrdersSteps> createState() => _CancelOrdersStepsState();
}

class _CancelOrdersStepsState extends ConsumerState<CancelOrdersSteps> {
  final _why = TextEditingController();
  bool _busy = false;
  String? _error;

  /// What the server did, once it answered.
  List<ShopCancelResult>? _done;

  bool get _one => widget.orders.length == 1;
  bool get _paid => widget.orders.any((o) => o.paid);
  String get _reason => _why.text.trim();

  @override
  void dispose() {
    _why.dispose();
    super.dispose();
  }

  Future<void> _cancel() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    if (_paid) {
      final sure = await askIfItIsYou(
        context,
        title: 'Confirm it is you',
        reason: _one
            ? 'This order is paid. The money has to go back.'
            : 'Some of these are paid. The money has to go back.',
      );
      if (!mounted) return;
      if (!sure) return setState(() => _busy = false);
    }
    List<ShopCancelResult>? done;
    String? error;
    try {
      done = await ref.read(staffShopApiProvider(widget.shop)).cancelOrders([
        for (final o in widget.orders) o.id,
      ], reason: _reason);
    } catch (e) {
      error = plainError(e);
    }
    if (!mounted) return;
    readOrdersAgain(ref, widget.shop);
    if (done == null || (_one && done.any((r) => !r.done))) {
      AzamanHaptics.warn();
      return setState(() {
        _busy = false;
        _error = error ?? done?.first.problem;
      });
    }
    AzamanHaptics.confirm();
    // Nothing more to say or do: back to where the person was.
    if (done.every((r) => r.done && r.owedGhs == null && !r.paymentToCheck)) {
      say(
        context,
        _one ? 'Cancelled.' : '${done.length} orders are cancelled.',
      );
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _busy = false;
      _done = done;
    });
  }

  String _who(ShopCancelResult r) {
    for (final o in widget.orders) {
      if (o.id == r.orderId) return o.customerName ?? o.orderRef;
    }
    return r.orderRef ?? 'An order';
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: SettingsPage(
      title: _one
          ? 'Cancel the order'
          : 'Cancel ${widget.orders.length} orders',
      lower: (context, tone, look) {
        final done = _done;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: done == null
              ? [
                  StepQuestion(
                    'Why do you cancel?',
                    look: look,
                    under: _one
                        ? 'The customer reads this.'
                        : 'Every customer reads this.',
                    error: _error,
                    errorKey: const ValueKey('cancel-error'),
                  ),
                  StepChips(
                    tone: tone,
                    all: _whys,
                    keyName: 'cancel-why',
                    chosen: (w) => _reason == w,
                    onTap: (w) => setState(() {
                      _why.text = w;
                      _error = null;
                    }),
                  ),
                  const SizedBox(height: 12),
                  StepField(
                    key: const ValueKey('cancel-reason'),
                    tone: tone,
                    look: look,
                    controller: _why,
                    label: 'Or say it yourself',
                    lines: 3,
                    onChanged: () => setState(() => _error = null),
                  ),
                  if (_paid)
                    SettingsNote(
                      _one
                          ? 'It is paid, so you have to give the money back.'
                          : 'Some are paid, so you have to give that money back.',
                      look: look,
                    ),
                  StepButtons(
                    nextKey: const ValueKey('cancel-do'),
                    look: look,
                    label: _one
                        ? 'Cancel the order'
                        : 'Cancel ${widget.orders.length} orders',
                    busy: _busy,
                    onNext: _reason.isEmpty || _reason.length > 300
                        ? null
                        : _cancel,
                  ),
                ]
              : [
                  StepQuestion(
                    done.every((r) => r.done)
                        ? _one
                              ? 'It is cancelled'
                              : 'They are cancelled'
                        : '${done.where((r) => r.done).length} of '
                              '${done.length} are cancelled',
                    look: look,
                    under: 'This still needs you.',
                  ),
                  SettingsCard(
                    tone: tone,
                    children: [
                      for (final r in done)
                        if (!r.done)
                          SettingsRow(
                            key: ValueKey('cancel-not-${r.orderId}'),
                            look: look,
                            icon: HugeIconsStroke.alert02,
                            title: '${_who(r)} was not cancelled',
                            subtitle: r.problem,
                            danger: true,
                          )
                        else if (r.owedGhs != null)
                          SettingsRow(
                            key: ValueKey('cancel-owed-${r.orderId}'),
                            look: look,
                            icon: HugeIconsStroke.money01,
                            title:
                                'Give ${cedis(r.owedGhs)} back to ${_who(r)}',
                            subtitle:
                                'Send it yourself, then write down that you did.',
                            onTap: () => context.push(
                              AzRoutes.paymentToCheck('ORDER', r.orderId),
                            ),
                          )
                        else if (r.paymentToCheck)
                          SettingsRow(
                            key: ValueKey('cancel-check-${r.orderId}'),
                            look: look,
                            icon: HugeIconsStroke.invoice01,
                            title: '${_who(r)} says they paid',
                            subtitle: 'Check it. If it arrived, it goes back.',
                            onTap: () => context.push(
                              AzRoutes.paymentToCheck('ORDER', r.orderId),
                            ),
                          ),
                    ],
                  ),
                  StepButtons(
                    nextKey: const ValueKey('cancel-close'),
                    look: look,
                    label: 'Close',
                    onNext: () => Navigator.of(context).pop(true),
                  ),
                ],
        );
      },
    ),
  );
}
