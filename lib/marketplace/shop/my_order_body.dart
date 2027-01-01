// lib/marketplace/shop/my_order_body.dart
// =============================================================================
// THE LOWER HALF OF A CUSTOMER'S ORDER: what they can do now, where it is,
// what was bought, where it goes. Paying the shop stands first while it is
// owed; "Something is wrong" and cancelling stand last.
// =============================================================================

import 'package:intl/intl.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_kit/business_api.dart' show cedis;
import 'package:azaman/business_kit/picture_row.dart';
import 'package:azaman/business_kit/step_kit.dart' show say;
import 'package:azaman/marketplace/shop/my_problem_steps.dart';
import 'package:azaman/marketplace/shop/shop_fulfilment.dart';
import 'package:azaman/marketplace/shop/shop_order_parts.dart';
import 'package:azaman/pay_outside/outside_payment_api.dart' show BillKind;
import 'package:azaman/pay_outside/pay_shop_button.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class MyOrderBody extends ConsumerStatefulWidget {
  const MyOrderBody({
    super.key,
    required this.order,
    required this.tone,
    required this.onMessage,
  });
  final VoidCallback onMessage;
  final ShopOrderView order;
  final AzTwoTone tone;

  @override
  ConsumerState<MyOrderBody> createState() => _MyOrderBodyState();
}

class _MyOrderBodyState extends ConsumerState<MyOrderBody> {
  bool _busy = false;
  ShopOrderView get _o => widget.order;

  void _readAgain() {
    if (mounted) ref.invalidate(myShopOrderProvider(_o.id));
  }

  Future<void> _do(Future<void> Function() act, String done) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await act();
      if (mounted) {
        AzamanHaptics.confirm();
        say(context, done);
      }
    } catch (e) {
      if (mounted) {
        AzamanHaptics.warn();
        say(context, plainError(e), problem: true);
      }
    }
    if (!mounted) return;
    _readAgain();
    setState(() => _busy = false);
  }

  Future<void> _withdraw(ShopOrderView order, ShopProblem problem) async {
    final member = ref.read(authProvider).user?.id;
    bool current() =>
        mounted &&
        ref.read(authProvider).user?.id == member &&
        !ref.read(authProvider).sessionUnconfirmed &&
        _o.id == order.id &&
        _o.storeId == order.storeId &&
        _o.openProblem?.id == problem.id;
    await _do(() async {
      const changed = FormatException(
        'Open the order to check its latest request.',
      );
      if (!current()) throw changed;
      final api = ref.read(shopFulfilmentApiProvider);
      final latest = await api.myOrder(order.id);
      if (!current() ||
          latest.id != order.id ||
          latest.storeId != order.storeId ||
          latest.orderRef != order.orderRef ||
          latest.openProblem?.id != problem.id) {
        throw changed;
      }
      await api.takeBackProblem(latest, problem.id);
      if (!current()) throw changed;
    }, 'Taken back.');
  }

  // A saved address can be edited in place. Compare the actual order
  // snapshots, including the delivery contact, not just their address IDs.
  // A label or a default flag does not change the trip.
  Record _deliveryRoute(ShopOrderView order) {
    final to = order.deliveryAddress;
    return (
      order.branch?.id,
      order.branch?.address,
      to?.id,
      to?.line1,
      to?.area,
      to?.city,
      to?.landmark,
      to?.phone,
    );
  }

  Future<void> _answerFee(DeliveryFee fee, bool accept) async {
    final original = _o;
    final userId = ref.read(authProvider).user?.id;
    bool current() =>
        mounted &&
        _o.id == original.id &&
        ref.read(authProvider).user?.id == userId;
    bool matches(ShopOrderView order) =>
        order.id == original.id &&
        order.storeId == original.storeId &&
        order.orderRef == original.orderRef &&
        _deliveryRoute(order) == _deliveryRoute(original) &&
        order.courier == original.courier &&
        order.canReviewDeliveryFee &&
        fee.pending &&
        order.deliveryFee?.version == fee.version &&
        order.deliveryFee?.amount == fee.amount &&
        order.deliveryFee?.courier == fee.courier &&
        order.deliveryFee?.expires == fee.expires;

    final destination = original.deliveryAddress?.oneLine ?? '';
    final route = destination.isEmpty ? '' : ' to $destination';
    final detail = accept
        ? fee.amount == '0.00'
              ? 'There is no rider fee to pay.'
              : 'Pay the rider separately on delivery. Accepting does not send money.'
        : 'The shop must agree a new fee with you before dispatch. This does not cancel your order.';
    final yes = await AzamanConfirmSheet.show(
      context,
      title: accept ? 'Accept delivery fee?' : 'Decline delivery fee?',
      message: '${fee.service}$route · ${cedis(fee.amount)}. $detail',
      confirmLabel: accept ? 'Accept fee' : 'Decline fee',
      cancelLabel: 'Go back',
      confirmKey: const ValueKey('delivery-fee-confirm'),
    );
    if (yes != true || !current()) return;
    await _do(() async {
      const changed = FormatException(
        'This offer changed or expired. Check the latest fee.',
      );
      if (!matches(_o)) throw changed;
      // A replacement quote can arrive while the phone is offline.
      // Read directly so refreshing the provider does not dismiss this
      // view mid-decision. The server still compares the quote at write.
      final api = ref.read(shopFulfilmentApiProvider);
      final latest = await api.myOrder(original.id);
      if (!current() || !matches(_o) || !matches(latest)) throw changed;
      await api.answerFee(original.id, fee, accept);
    }, accept ? 'Delivery fee accepted.' : 'Delivery fee declined.');
  }

  Widget _feeReview(
    DeliveryFee fee,
    bool reviewable,
    AzTwoTone tone,
    SettingsLook look,
  ) => SettingsCard(
    tone: tone,
    children: [
      SettingsRow(
        look: look,
        icon: HugeIconsStroke.deliveryTruck01,
        title: 'Delivery · ${cedis(fee.amount)}',
        subtitle: [
          '${fee.service} · ${fee.pending && !reviewable ? 'Unavailable' : fee.label}',
          if (reviewable)
            "Review by ${DateFormat('d MMM, HH:mm', 'en_US').format(fee.expires.toUtc())} GMT",
          'Separate from the shop receipt.',
        ].join('\n'),
      ),
      if (reviewable)
        for (final accept in [true, false])
          SettingsRow(
            look: look,
            icon: accept
                ? HugeIconsStroke.checkmarkCircle02
                : HugeIconsStroke.cancelCircle,
            key: ValueKey(
              accept ? 'delivery-fee-accept' : 'delivery-fee-decline',
            ),
            title: accept ? 'Accept delivery fee' : 'Decline delivery fee',
            onTap: _busy ? null : () => _answerFee(fee, accept),
          ),
    ],
  );

  Future<void> _cancel() async {
    final yes = await AzamanConfirmSheet.show(
      context,
      title: 'Cancel this order?',
      message: 'The shop has not started on it, so nothing is owed.',
      confirmLabel: 'Cancel the order',
      cancelLabel: 'Keep it',
      destructive: true,
      confirmKey: const ValueKey('my-order-cancel-yes'),
    );
    if (yes != true || !mounted) return;
    await _do(
      () => ref.read(shopFulfilmentApiProvider).cancelMine(_o.id),
      'Your order is cancelled.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final o = _o;
    final tone = widget.tone;
    final look = SettingsLook.of(tone);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (o.isDelivery && o.deliveryFee != null && !o.isCancelled) ...[
            _feeReview(
              o.deliveryFee!,
              ref.watch(deliveryFeeReviewProvider(o)),
              tone,
              look,
            ),
            const SizedBox(height: 12),
          ],
          if (o.paysShop)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: PayShopButton(
                key: const ValueKey('my-order-pay'),
                kind: BillKind.order,
                id: o.id,
                label: o.proofToCheck ? 'See your payment' : 'Pay the shop',
                colors: tone.page,
                onBack: _readAgain,
              ),
            ),
          for (final p in o.problems) ...[
            _Problem(
              problem: p,
              tone: tone,
              look: look,
              onTakeBack: !p.open || _busy ? null : () => _withdraw(o, p),
            ),
            const SizedBox(height: 12),
          ],
          if (!o.isCancelled) ...[
            _Steps(order: o, tone: tone),
            const SizedBox(height: 12),
          ],
          _Bought(order: o, tone: tone, look: look),
          const SizedBox(height: 12),
          _where(tone, look),
          ..._last(tone, look),
        ],
      ),
    );
  }

  Widget _where(AzTwoTone tone, SettingsLook look) {
    final to = _o.deliveryAddress;
    final branch = _o.branch;
    return SettingsCard(
      tone: tone,
      children: [
        if (to != null)
          SettingsRow(
            look: look,
            icon: HugeIconsStroke.location01,
            title: to.oneLine,
            subtitle: to.landmark,
          ),
        if (branch != null)
          SettingsRow(
            key: const ValueKey('my-order-branch'),
            look: look,
            icon: HugeIconsStroke.store01,
            title: branch.label,
            subtitle: _o.isDelivery ? 'Sends your order' : branch.address,
          )
        else if (to == null)
          SettingsRow(
            look: look,
            icon: HugeIconsStroke.store01,
            title: _o.isDelivery
                ? 'Delivery address unavailable'
                : 'You collect it at the shop',
          ),
        if (_o.customerNotes case final note?)
          SettingsRow(
            look: look,
            icon: HugeIconsStroke.note01,
            title: note,
            subtitle: 'What you asked for',
          ),
      ],
    );
  }

  List<Widget> _last(AzTwoTone tone, SettingsLook look) {
    final rows = [
      if (_o.moneyReturns)
        SettingsRow(
          key: const ValueKey('my-order-money-back'),
          look: look,
          icon: HugeIconsStroke.money01,
          title: 'Your money back',
          onTap: () async {
            await context.push(AzRoutes.payOutside('ORDER', _o.id));
            _readAgain();
          },
        ),
      if (_o.storeId != null &&
          _o.storeName != null &&
          _o.supportReference != null)
        SettingsRow(
          key: const ValueKey('my-order-message'),
          look: look,
          icon: HugeIconsStroke.message01,
          title: 'Message the store',
          subtitle: 'Ask about ${_o.orderRef}',
          onTap: _busy ? null : widget.onMessage,
        ),
      if (_o.mayAskShop)
        SettingsRow(
          key: const ValueKey('my-order-problem'),
          look: look,
          icon: HugeIconsStroke.alert02,
          title: 'Something is wrong',
          subtitle: 'Ask for another one, or your money back',
          onTap: _busy
              ? null
              : () => pushWithHorizontalTransition<void>(
                  context,
                  MyProblemSteps(order: _o),
                ),
        ),
      if (_o.mayCancel)
        SettingsRow(
          key: const ValueKey('my-order-cancel'),
          look: look,
          icon: HugeIconsStroke.cancelCircle,
          title: 'Cancel this order',
          danger: true,
          onTap: _busy ? null : _cancel,
        ),
    ];
    return rows.isEmpty
        ? const []
        : [
            const SizedBox(height: 12),
            SettingsCard(tone: tone, children: rows),
          ];
  }
}

/// What the customer said and what the shop answered.
class _Problem extends StatelessWidget {
  const _Problem({
    required this.problem,
    required this.tone,
    required this.look,
    required this.onTakeBack,
  });
  final ShopProblem problem;
  final AzTwoTone tone;
  final SettingsLook look;
  final VoidCallback? onTakeBack;

  @override
  Widget build(BuildContext context) {
    final p = problem;
    final note = p.answerNote;
    return SettingsCard(
      tone: tone,
      children: [
        SettingsRow(
          key: ValueKey('my-problem-${p.id}'),
          look: look,
          icon: HugeIconsStroke.alert02,
          title: p.what.words,
          subtitle: [
            if (p.lines.isNotEmpty) p.lines.map((l) => l.words).join(', '),
            ?p.note,
            p.wantsMoney ? 'You want your money back' : 'You want another one',
          ].join('\n'),
        ),
        SettingsRow(
          key: ValueKey('my-problem-answer-${p.id}'),
          look: look,
          icon: p.open ? HugeIconsStroke.clock01 : HugeIconsStroke.store01,
          title: switch (p.status) {
            'OPEN' => 'The shop has to answer',
            'EXCHANGE' => 'You get another one',
            'MONEY_BACK' =>
              p.amountGhs == null
                  ? 'You get money back'
                  : 'You get ${cedis(p.amountGhs)} back',
            'REFUSED' => 'The shop does not agree',
            _ => 'You took this back',
          },
          subtitle: note,
        ),
        if (p.open)
          SettingsRow(
            key: const ValueKey('my-problem-take-back'),
            look: look,
            icon: HugeIconsStroke.cancel01,
            title: 'It is fine now',
            onTap: onTakeBack,
          ),
      ],
    );
  }
}

class _Bought extends StatelessWidget {
  const _Bought({required this.order, required this.tone, required this.look});
  final ShopOrderView order;
  final AzTwoTone tone;
  final SettingsLook look;

  @override
  Widget build(BuildContext context) {
    final o = order;
    final off = o.discountGhs;
    return SettingsCard(
      tone: tone,
      dividers: false,
      children: [
        for (final l in o.lines)
          MergeSemantics(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 16, 8),
              child: Row(
                children: [
                  ExcludeSemantics(
                    child: OnePicture(
                      url: l.imageUrl,
                      look: look,
                      side: 52,
                      icon: HugeIconsStroke.package,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l.quantity == 1
                              ? l.name
                              : '${l.quantity} × ${l.name}',
                          style: AzText.body.copyWith(
                            color: look.ink,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (l.choicesLine case final chosen?)
                          Text(
                            chosen,
                            style: AzText.bodyS.copyWith(color: look.quietInk),
                          ),
                        // One line costs what the order costs.
                        if (o.lines.length > 1 && l.totalGhs != null)
                          Text(
                            cedis(l.totalGhs),
                            style: AzText.bodyS.copyWith(color: look.quietInk),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
          child: Wrap(
            spacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                o.moneyLabel ?? '—',
                style: AzText.titleL.copyWith(color: look.ink),
              ),
              Text(
                switch (o) {
                  _ when o.paid => 'Paid',
                  _ when o.proofToCheck => 'The shop checks your payment',
                  _ when o.isCancelled => 'Nothing to pay',
                  _ when o.awaitingShop => 'Waiting for the shop',
                  _ => 'Not paid yet',
                },
                key: const ValueKey('my-order-payment'),
                style: AzText.bodyS.copyWith(
                  color: o.paid ? look.good : look.quietInk,
                ),
              ),
              if (off != null && off != '0.00')
                Text(
                  '${cedis(off)} off',
                  style: AzText.bodyS.copyWith(color: look.quietInk),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Steps extends StatelessWidget {
  const _Steps({required this.order, required this.tone});
  final ShopOrderView order;
  final AzTwoTone tone;

  @override
  Widget build(BuildContext context) {
    final steps = order.steps.isEmpty
        ? const [ShopStep('PLACED', true)]
        : order.steps;
    return Container(
      key: const ValueKey('shop-order-steps'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      decoration: ShapeDecoration(
        color: tone.lowerCard,
        shape: settingsShape(26),
      ),
      child: Column(
        children: [
          for (final (i, step) in steps.indexed)
            _StepRow(
              step: step,
              last: i == steps.length - 1,
              current:
                  step.done && (i == steps.length - 1 || !steps[i + 1].done),
              tone: tone,
            ),
        ],
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.step,
    required this.last,
    required this.current,
    required this.tone,
  });
  final ShopStep step;
  final bool last;
  final bool current;
  final AzTwoTone tone;

  @override
  Widget build(BuildContext context) {
    final ink = tone.lowerInk;
    final soft = tone.lowerSecondaryInk;
    final track = tone.lowerTrack;
    return Semantics(
      label: '${shopStageWord(step.stage)}, ${step.done ? 'done' : 'not yet'}',
      excludeSemantics: true,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 22,
              child: Column(
                children: [
                  Container(
                    width: 14,
                    height: 14,
                    margin: const EdgeInsets.only(top: 3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: step.done ? ink : Colors.transparent,
                      border: Border.all(
                        color: step.done ? ink : track,
                        width: 2,
                      ),
                    ),
                  ),
                  if (!last)
                    Expanded(
                      child: Container(
                        width: 2,
                        margin: const EdgeInsets.symmetric(vertical: 2),
                        color: step.done ? ink : track,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Text(
                  shopStageWord(step.stage),
                  style: AzText.body.copyWith(
                    color: step.done ? ink : soft,
                    fontWeight: current ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
