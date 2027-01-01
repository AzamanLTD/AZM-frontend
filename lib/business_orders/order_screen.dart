// lib/business_orders/order_screen.dart
// =============================================================================
// ONE ORDER, FOR THE SHOP: what to pack, for whom, where it goes and whether it
// is paid. The next step is the one big button. What waits for an answer stands
// above it; taking a step back and cancelling stand below.
//
// Opened by an owner and by anybody at the shop who may see orders. Without
// the right to work them the page only shows.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:azaman/business_kit/business_api.dart'
    show cedis, fromPesewas, pesewasOf;
import 'package:azaman/business_kit/picture_row.dart';
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_orders/branch_page.dart';
import 'package:azaman/business_orders/cancel_steps.dart';
import 'package:azaman/business_orders/order_words.dart';
import 'package:azaman/business_orders/problem_steps.dart';
import 'package:azaman/business_payments/shop_payments_api.dart';
import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:azaman/marketplace/shop/shop_fulfilment.dart';
import 'package:azaman/marketplace/shop/shop_order_parts.dart';
import 'package:azaman/marketplace/shop/shop_staff_orders_screen.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class OrderScreen extends ConsumerStatefulWidget {
  const OrderScreen({
    super.key,
    required this.orderId,
    this.workplaceId,
    this.canWork,
    this.scanner,
    this.call = launchUrl,
  });

  final String orderId;

  /// The shop (BusinessProfile.id). Null: the person's own default one.
  final String? workplaceId;

  /// Whether this person may work orders; null asks the server.
  final bool? canWork;
  final Future<String?> Function(BuildContext)? scanner;
  final Future<bool> Function(Uri) call;

  @override
  ConsumerState<OrderScreen> createState() => _OrderScreenState();
}

class _OrderScreenState extends ConsumerState<OrderScreen> {
  bool _busy = false;
  bool _past = false;
  final _fee = TextEditingController();

  @override
  void dispose() {
    _fee.dispose();
    super.dispose();
  }

  Future<void> _offer(ShopOrderView order) async {
    final text = _fee.text.trim();
    final value = RegExp(r'^\d{1,6}(?:\.\d{1,2})?$').hasMatch(text)
        ? pesewasOf(twoPlaces(text))
        : null;
    if (value == null) {
      say(
        context,
        'Enter a fee in cedis, or 0 for free delivery.',
        problem: true,
      );
      return;
    }
    final amount = fromPesewas(value);
    final yes = await AzamanConfirmSheet.show(
      context,
      title: 'Send delivery fee?',
      message:
          '${order.courierLabel} · ${cedis(amount)}. The customer must approve before dispatch. This is separate from the shop receipt.',
      confirmLabel: 'Send fee',
      cancelLabel: 'Go back',
      confirmKey: const ValueKey('offer-fee-confirm'),
    );
    if (yes != true || !mounted || _busy) return;
    await _do(() async {
      await _api.offerFee(order, amount);
      if (mounted) _fee.clear();
    }, 'Delivery fee sent for approval.');
  }

  String? get _shop => widget.workplaceId;
  ShopFulfilmentApi get _api => ref.read(staffShopApiProvider(_shop));

  Future<void> _do(Future<void> Function() act, [String? done]) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await act();
      if (mounted) {
        AzamanHaptics.confirm();
        if (done != null) say(context, done);
      }
    } catch (e) {
      if (mounted) {
        AzamanHaptics.warn();
        say(context, plainError(e), problem: true);
      }
    }
    if (!mounted) return;
    await _readAgain();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _readAgain() async {
    readOrdersAgain(ref, _shop);
    try {
      await ref.read(staffShopOrderProvider((_shop, widget.orderId)).future);
    } catch (_) {
      // The page says it, or keeps what it had.
    }
  }

  void _open(Widget page) => pushWithHorizontalTransition<void>(context, page);

  Future<void> _handOver(ShopOrderView o) async {
    final store = _shop;
    final owner = pickupWorker(ref.read(authProvider));
    final done = await showShopHandoverSheet(
      context,
      ref,
      o,
      workplaceId: store,
      detail: true,
      canWork: () =>
          mounted &&
          _shop == store &&
          widget.orderId == o.id &&
          (store != null || widget.canWork == true),
      scanner: widget.scanner,
    );
    if (!mounted ||
        _shop != store ||
        widget.orderId != o.id ||
        pickupWorker(ref.read(authProvider)) != owner) {
      return;
    }
    if (done != null) say(context, 'Handed over.');
    await _readAgain();
  }

  void _branch() =>
      _open(ChooseBranchPage(shop: _shop!, orderId: widget.orderId));

  @override
  Widget build(BuildContext context) {
    final read = ref.watch(staffShopOrderProvider((_shop, widget.orderId)));
    final hands = _shop == null
        ? null
        : ref.watch(handsProvider(_shop!)).valueOrNull;
    final canWork = hands?.can('orders.manage') ?? (widget.canWork ?? false);
    final o = read.valueOrNull;
    if (o == null) {
      return SettingsPage(
        title: 'Order',
        lower: (context, tone, look) => Padding(
          padding: const EdgeInsets.only(top: 16),
          child: read.hasError && !read.isLoading
              ? SettingsProblem(
                  tone: tone,
                  text: plainError(read.error),
                  onRetry: _readAgain,
                )
              : const Padding(
                  padding: EdgeInsets.symmetric(vertical: 60),
                  child: Center(child: AzTurning(size: 26)),
                ),
        ),
      );
    }
    final mayGiveBack = hands?.can('orders.refund') ?? false;
    // Whether this person answers payments is the server's to say.
    final checks =
        o.proofToCheck &&
        _shop != null &&
        ref.watch(shopPaymentCountsProvider(_shop!)).valueOrNull != null;
    return SettingsPage(
      title: o.customerName ?? 'Order',
      onRefresh: _readAgain,
      upper: (context, tone, look) => _Head(order: o, tone: tone, look: look),
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          if (o.openProblem case final p?)
            _Gap(
              canWork
                  ? SettingsReminder(
                      key: const ValueKey('order-problem'),
                      look: look,
                      icon: HugeIconsStroke.alert02,
                      title: p.what.words,
                      subtitle: '${p.wish}. Tap to answer.',
                      onTap: () => _open(
                        AnswerProblemSteps(
                          shop: _shop,
                          order: o,
                          problem: p,
                          mayGiveBack: mayGiveBack,
                        ),
                      ),
                    )
                  : _ProblemCard(problem: p, tone: tone, look: look),
            ),
          if (checks)
            _Gap(
              SettingsReminder(
                key: const ValueKey('order-check-payment'),
                look: look,
                icon: HugeIconsStroke.invoice01,
                title: 'Check the payment',
                subtitle: 'The customer says they paid.',
                onTap: () async {
                  await context.push(AzRoutes.paymentToCheck('ORDER', o.id));
                  if (mounted) await _readAgain();
                },
              ),
            ),
          if (canWork && o.pickupLocked && !o.handedOver)
            _Gap(SettingsNote(pickupLockedHint, look: look)),
          if (canWork) ?_next(o, look),
          if (canWork && o.needsCourier) ...[
            _where(o, tone, look, canWork),
            const SizedBox(height: 14),
          ],
          _Items(order: o, tone: tone, look: look),
          if (o.staffCustomerNotes case final note?) ...[
            const SizedBox(height: 14),
            SettingsCard(
              tone: tone,
              children: [
                SettingsRow(
                  key: const ValueKey('order-note'),
                  look: look,
                  icon: HugeIconsStroke.note01,
                  title: note,
                  subtitle: 'The customer wrote this',
                ),
              ],
            ),
          ],
          if (!canWork || !o.needsCourier) ...[
            const SizedBox(height: 14),
            _where(o, tone, look, canWork),
          ],
          for (final p in o.problems)
            if (!p.open) ...[
              const SizedBox(height: 14),
              _ProblemCard(
                problem: p,
                tone: tone,
                look: look,
                onGoods: canWork && p.agreed && !p.goodsBooked
                    ? () => _open(
                        BookGoodsSteps(shop: _shop, order: o, problem: p),
                      )
                    : null,
              ),
            ],
          ..._more(o, tone, look, canWork),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  /// The one thing to do now.
  Widget? _next(ShopOrderView o, SettingsLook look) {
    final (String, String, VoidCallback)? next = o.branchNeeded && _shop != null
        ? ('order-branch', 'Choose the branch', _branch)
        : o.needsCourier ||
              (o.waitingForFee &&
                  (o.nextStage == null || o.nextStage == 'OUT_FOR_DELIVERY'))
        ? null
        : o.nextStage != null
        ? (
            'order-next',
            shopActionWord(o.nextStage!),
            () => _do(
              () => _api.moveStage(
                o.id,
                o.nextStage!,
                reviewedFee: o.deliveryFee,
                expectedCourier: o.courier,
              ),
            ),
          )
        : o.canRelease
        ? ('order-handover', 'Hand over', () => _handOver(o))
        : null;
    if (next == null) return null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: SizedBox(
        height: 58,
        child: SettingsButton(
          key: ValueKey(next.$1),
          look: look,
          solid: true,
          busy: _busy,
          label: next.$2,
          onTap: next.$3,
        ),
      ),
    );
  }

  Widget _where(
    ShopOrderView o,
    AzTwoTone tone,
    SettingsLook look,
    bool canWork,
  ) {
    final to = o.staffCanSeeDestination ? o.deliveryAddress : null;
    final phone = to?.phone;
    return SettingsCard(
      tone: tone,
      children: [
        if (o.isDelivery && o.courier != null)
          SettingsRow(
            key: const ValueKey('order-courier-current'),
            look: look,
            icon: HugeIconsStroke.deliveryTruck01,
            title: o.courier!.name ?? 'Store rider',
            subtitle: o.needsCourier
                ? 'This service is unavailable. Choose another before sending.'
                : o.stage == 'OUT_FOR_DELIVERY' || o.handedOver
                ? 'Delivery service'
                : 'Selected for delivery. Arrange collection separately.',
          ),
        if (o.isDelivery && o.deliveryFee != null)
          SettingsRow(
            look: look,
            icon: HugeIconsStroke.deliveryTruck01,
            title: 'Delivery · ${cedis(o.deliveryFee!.amount)}',
            subtitle: '${o.deliveryFee!.service} · ${o.deliveryFee!.label}',
          ),
        if (canWork &&
            o.canOfferDeliveryFee &&
            o.courier != null &&
            o.deliveryFee?.approved != true) ...[
          Padding(
            padding: const EdgeInsets.all(14),
            child: StepField(
              key: const ValueKey('offer-fee-amount'),
              tone: tone,
              look: look,
              controller: _fee,
              label: 'Fee payable to rider (GH₵)',
              keyboard: const TextInputType.numberWithOptions(decimal: true),
              onChanged: () {},
            ),
          ),
          SettingsRow(
            look: look,
            key: const ValueKey('offer-fee'),
            icon: HugeIconsStroke.deliveryTruck01,
            title: o.deliveryFee == null
                ? 'Propose delivery fee'
                : 'Send revised fee',
            subtitle: 'Enter 0 for free delivery. No money moves here.',
            onTap: _busy ? null : () => _offer(o),
          ),
        ],
        if (o.isDelivery && canWork && o.canHandOver && !o.handedOver)
          for (final choice in o.courierOptions.where((c) => c != o.courier))
            SettingsRow(
              key: ValueKey(
                'order-courier-${choice.kind}-${choice.name ?? ''}',
              ),
              look: look,
              icon: HugeIconsStroke.deliveryTruck01,
              title: choice.name == null
                  ? 'Use a store rider'
                  : 'Use ${choice.name}',
              subtitle: 'Save this choice without booking a rider',
              onTap: _busy
                  ? null
                  : () => _do(() async {
                      await _api.chooseCourier(o, choice);
                      if (mounted) _fee.clear();
                    }, 'Delivery choice saved.'),
            ),
        if (o.staffCanSeeDestination)
          SettingsRow(
            key: const ValueKey('order-address'),
            look: look,
            icon: HugeIconsStroke.location01,
            title: to?.oneLine ?? 'No address was given',
            subtitle: [?to?.landmark, ?o.deliveryNotes].join('\n').ifSaid,
          ),
        if (phone != null)
          SettingsRow(
            key: const ValueKey('order-call'),
            look: look,
            icon: HugeIconsStroke.call,
            title: 'Call the customer',
            subtitle: phone,
            onTap: () => widget.call(Uri(scheme: 'tel', path: phone)),
          ),
        if (o.branch case final b?)
          SettingsRow(
            key: const ValueKey('order-at'),
            look: look,
            icon: HugeIconsStroke.store01,
            title: b.label,
            subtitle: o.isDelivery ? 'Packs and sends it' : 'Collected here',
          )
        else if (!o.isDelivery)
          SettingsRow(
            look: look,
            icon: HugeIconsStroke.store01,
            title: 'The customer collects it',
          ),
      ],
    );
  }

  List<Widget> _more(
    ShopOrderView o,
    AzTwoTone tone,
    SettingsLook look,
    bool canWork,
  ) {
    final early = o.canRelease && (o.nextStage != null || o.branchNeeded);
    final rows = [
      if (canWork && o.canStepBack && o.stage != null)
        SettingsRow(
          key: const ValueKey('order-back'),
          look: look,
          icon: HugeIconsStroke.arrowTurnBackward,
          title: 'Take back “${shopStageWord(o.stage)}”',
          subtitle: 'If it was a wrong tap',
          onTap: _busy
              ? null
              : () => _do(
                  () => _api.stepBack(o.id, from: o.stage!),
                  'Taken back.',
                ),
        ),
      if (canWork && early)
        SettingsRow(
          key: const ValueKey('order-handover-now'),
          look: look,
          icon: HugeIconsStroke.qrCode,
          title: 'Hand it over now',
          subtitle: 'With the customer’s code',
          onTap: _busy ? null : () => _handOver(o),
        ),
      if (canWork &&
          (o.canHandOver || (o.awaitingShop && o.nextStage == 'ACCEPTED')))
        SettingsRow(
          key: const ValueKey('order-cancel'),
          look: look,
          icon: HugeIconsStroke.cancelCircle,
          title: 'Cancel this order',
          danger: true,
          onTap: _busy
              ? null
              : () => _open(CancelOrdersSteps(shop: _shop, orders: [o])),
        ),
      if (o.history.isNotEmpty)
        SettingsRow(
          key: const ValueKey('order-past'),
          look: look,
          icon: HugeIconsStroke.clock01,
          title: 'What happened',
          trailing: Icon(
            _past ? HugeIconsStroke.arrowUp01 : HugeIconsStroke.arrowDown01,
            size: 16,
            color: look.quietInk,
          ),
          onTap: () => setState(() => _past = !_past),
        ),
      if (_past)
        for (final e in o.history.reversed)
          SettingsRow(
            look: look,
            icon: eventIcon(e.step),
            title: eventWords(e),
            subtitle: [
              ?whenWords(e.at),
              ?e.by,
              if (e.courier case final c?) c.name ?? 'Store rider',
            ].join(' · ').ifSaid,
          ),
    ];
    return rows.isEmpty
        ? const []
        : [
            const SizedBox(height: 14),
            SettingsCard(tone: tone, children: rows),
          ];
  }
}

class _Gap extends StatelessWidget {
  const _Gap(this.child);
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.only(bottom: 14), child: child);
}

/// Where it stands, the money and when it was made.
class _Head extends StatelessWidget {
  const _Head({required this.order, required this.tone, required this.look});
  final ShopOrderView order;
  final AzTwoTone tone;
  final SettingsLook look;

  @override
  Widget build(BuildContext context) {
    final o = order;
    final ink = tone.upper.textPrimary;
    final soft = tone.upper.textSecondary;
    final cancelled = o.cancelled;
    return SizedBox(
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            o.isCancelled ? 'Cancelled' : stageForShop(o),
            key: const ValueKey('order-stage'),
            style: AzText.display.copyWith(color: ink, fontSize: 30),
          ),
          if (cancelled != null)
            Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 4),
              child: Text(
                [
                  switch (cancelled.by) {
                    'CUSTOMER' => 'By the customer',
                    'SHOP' => 'By the shop',
                    _ => 'By Azaman',
                  },
                  ?cancelled.reason,
                ].join(': '),
                key: const ValueKey('order-cancelled'),
                style: AzText.body.copyWith(color: ink),
              ),
            ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                o.moneyLabel ?? '—',
                key: const ValueKey('order-money'),
                style: AzText.title.copyWith(color: ink),
              ),
              Text(
                o.paymentWord,
                key: const ValueKey('order-payment'),
                style: AzText.title.copyWith(
                  color: o.paid ? look.upperGood : soft,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            [?whenWords(o.createdAt), o.orderRef].join(' · '),
            style: AzText.bodyS.copyWith(color: soft),
          ),
        ],
      ),
    );
  }
}

class _Items extends StatelessWidget {
  const _Items({required this.order, required this.tone, required this.look});
  final ShopOrderView order;
  final AzTwoTone tone;
  final SettingsLook look;

  @override
  Widget build(BuildContext context) => SettingsCard(
    tone: tone,
    dividers: false,
    children: [
      for (final l in order.lines)
        MergeSemantics(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 9, 16, 9),
            child: Row(
              children: [
                ExcludeSemantics(
                  child: OnePicture(
                    url: l.imageUrl,
                    look: look,
                    side: 60,
                    icon: HugeIconsStroke.package,
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l.name,
                        style: TextStyle(
                          color: look.ink,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (l.choicesLine case final chosen?)
                        Text(
                          chosen,
                          style: TextStyle(
                            color: look.ink,
                            fontSize: 14,
                            height: 1.35,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  '× ${l.quantity}',
                  style: TextStyle(
                    color: look.ink,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ),
      if (order.discountGhs case final off? when off != '0.00')
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Text(
            '${cedis(off)} was taken off by an offer',
            style: TextStyle(color: look.quietInk, fontSize: 13),
          ),
        ),
    ],
  );
}

/// A request and how it was answered.
class _ProblemCard extends StatelessWidget {
  const _ProblemCard({
    required this.problem,
    required this.tone,
    required this.look,
    this.onGoods,
  });
  final ShopProblem problem;
  final AzTwoTone tone;
  final SettingsLook look;

  /// Writes down what came back and what was handed out; null once done.
  final VoidCallback? onGoods;

  @override
  Widget build(BuildContext context) {
    final p = problem;
    return SettingsCard(
      tone: tone,
      children: [
        SettingsRow(
          key: ValueKey('order-problem-${p.id}'),
          look: look,
          icon: HugeIconsStroke.alert02,
          title: p.what.words,
          subtitle: [
            p.lines.map((l) => l.words).join(', '),
            ?p.note,
            p.wish,
          ].where((s) => s.isNotEmpty).join('\n'),
        ),
        if (p.answer case final answer?)
          SettingsRow(
            look: look,
            icon: HugeIconsStroke.tick02,
            title: answer,
            subtitle: [
              ?p.answerNote,
              if (p.back.isNotEmpty)
                'Back on the shelf: ${p.back.map((l) => l.words).join(', ')}',
              if (p.given.isNotEmpty)
                'Handed out: ${p.given.map((l) => l.words).join(', ')}',
            ].join('\n').ifSaid,
          ),
        if (onGoods != null)
          SettingsRow(
            key: const ValueKey('order-goods'),
            look: look,
            icon: HugeIconsStroke.package,
            title: 'Did the goods come back?',
            subtitle: 'Your stock is counted from what you say.',
            onTap: onGoods,
          ),
      ],
    );
  }
}
