// =============================================================================
// INVOICE
//
// The bill a business sent, drawn as the thing it is: a folded sheet of paper
// on the shop's own colour. An unpaid one ends in a slip to tear off. In the
// launch edition, and for every bill in cedis, the slip says how to pay the
// business directly; where Azaman can take the payment it holds the slider.
//
// The PAID and VOID stamps, and the torn edge where the slip was, follow the
// status the server sent and nothing else.
//
// Full: the slip tears away and the stamp comes down. Lite: the stamp comes
// down. Still: both are simply so.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/services/second_factor_gate.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/utils/edition_money.dart';
import 'package:azaman/widgets/money/native_amount_display.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/leave_review_sheet.dart';
import 'package:azaman/screens/marketplace/receipt_screen.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/services/az_sound.dart';
import 'package:azaman/utils/biometric_gate.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/theme/nav_band_clearance.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/az_logo_mark.dart';
import 'package:azaman/widgets/az_pull_to_refresh.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/paper/az_paper.dart';
import 'package:azaman/widgets/paper/az_paper_stamp.dart';
import 'package:azaman/widgets/receipt/az_receipt_card.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/slide_to_confirm.dart';
import 'package:azaman/widgets/skeleton_loader.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/az_leave_guard.dart';

class InvoiceDetailScreen extends ConsumerStatefulWidget {
  final String invoiceId;

  /// Test seam: defaults to the real service; tests inject a subclass
  /// returning DTO-shaped fixtures. Production call sites are unchanged.
  final BusinessService? service;
  const InvoiceDetailScreen({super.key, required this.invoiceId, this.service});

  @override
  ConsumerState<InvoiceDetailScreen> createState() =>
      _InvoiceDetailScreenState();
}

class _InvoiceDetailScreenState extends ConsumerState<InvoiceDetailScreen> {
  late final _service = widget.service ?? BusinessService();
  final _slideKey = GlobalKey<SlideToConfirmState>();
  final _tipCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();

  BusinessInvoice? _invoice;
  bool _loading = true;
  bool _coverFee = false;
  bool _paying = false;
  bool _tipOpen = false;
  bool _noteOpen = false;
  bool _copied = false;

  /// True once the bill was seen turning from unpaid to paid on this page, so
  /// the tear and the sound belong to that moment and not to every visit.
  bool _justPaid = false;

  /// The effect level of the last build, for what happens between builds.
  AzTier _tier = AzTier.still;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tipCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _show(BusinessInvoice next) {
    if (_invoice?.status == InvoiceStatus.sent &&
        next.status == InvoiceStatus.paid) {
      _justPaid = true;
      if (_tier == AzTier.full) AzSound.rip();
    }
    _invoice = next;
    _error = null;
  }

  Future<void> _load() async {
    try {
      final invoice = await _service.getInvoice(widget.invoiceId);
      if (!mounted) return;
      setState(() {
        _show(invoice);
        _coverFee = invoice.customerCoveredFee;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = plainError(e);
        _loading = false;
      });
    }
  }

  double get _tip => double.tryParse(_tipCtrl.text.trim()) ?? 0;

  double get _totalToPay {
    final inv = _invoice;
    if (inv == null) return 0;
    final fee = _coverFee ? inv.feeUsdc : 0;
    return inv.billTotalUsdc + _tip + fee;
  }

  Future<void> _pay() async {
    final inv = _invoice;
    if (inv == null) return;
    await AzamanBiometricGate.run(
      context,
      () async {
        setState(() => _paying = true);
        try {
          final updated = await _service.payInvoice(
            invoiceId: inv.id,
            tipUsdc: _tip,
            customerNote: _noteCtrl.text.trim().isEmpty
                ? null
                : _noteCtrl.text.trim(),
            customerCoveredFee: _coverFee,
          );
          if (!mounted) return;
          AzamanHaptics.commit();
          AzSound.success();
          setState(() {
            _show(updated);
            _paying = false;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Invoice paid. Thank you!'),
              behavior: SnackBarBehavior.floating,
            ),
          );
          Future.delayed(const Duration(milliseconds: 600), () {
            if (!mounted) return;
            if (updated.id != inv.id ||
                updated.status != InvoiceStatus.paid ||
                updated.businessProfileId != inv.businessProfileId ||
                ModalRoute.of(context)?.isCurrent != true) {
              return;
            }
            LeaveReviewSheet.forBusiness(
              context,
              inv.businessProfileId,
              inv.businessName ?? 'your purchase',
              purchase: ReviewPurchase.invoice(inv.id, inv.invoiceRef),
            );
          });
        } catch (e) {
          if (!mounted) return;
          setState(() => _paying = false);
          _slideKey.currentState?.reset();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(moneyOutFailureText(e, action: 'payment')),
              backgroundColor: ref.read(themeProvider).colors.danger,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      },
      reason: 'Authenticate to pay invoice',
      onCancelled: () => _slideKey.currentState?.reset(),
    );
  }

  @override
  Widget build(BuildContext context) => AzLeaveGuard(
    sending: _paying,
    sendingMessage: 'Still paying. Wait a moment for the answer.',
    child: _page(context),
  );

  // ── The page: the shop's colour above, a light wash of it below ───────────

  Widget _page(BuildContext context) {
    final theme = ref.watch(themeProvider);
    final dark = theme.colors.isDark;
    final inv = _invoice;
    // The list this page was opened from hears about a payment first.
    ref.listen(myInvoicesProvider, (_, next) {
      final fresh = next.invoices.where((i) => i.id == widget.invoiceId);
      if (_invoice != null &&
          !_paying &&
          fresh.isNotEmpty &&
          fresh.first.status != _invoice!.status) {
        unawaited(_load());
      }
    });

    final shop = _shopColour(inv?.businessAccent, dark: dark);
    final onShop = shop.computeLuminance() > 0.4
        ? const Color(0xFF15181C)
        : Colors.white;
    final ground = Color.alphaBlend(
      shop.withValues(alpha: dark ? 0.16 : 0.11),
      dark ? const Color(0xFF0E1214) : Colors.white,
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value:
          (onShop == Colors.white
                  ? SystemUiOverlayStyle.light
                  : SystemUiOverlayStyle.dark)
              .copyWith(statusBarColor: Colors.transparent),
      child: Scaffold(
        backgroundColor: ground,
        body: Stack(
          children: [
            // Pulling past either end shows the tone that belongs there.
            Positioned.fill(
              child: Column(
                children: [
                  Expanded(child: ColoredBox(color: shop)),
                  Expanded(child: ColoredBox(color: ground)),
                ],
              ),
            ),
            AzPullToRefresh(
              onRefresh: _load,
              child: LayoutBuilder(
                builder: (context, box) => SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: box.maxHeight),
                    child: ColoredBox(
                      color: ground,
                      child: Stack(
                        children: [
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            height: 300 + MediaQuery.paddingOf(context).top,
                            child: _upperTone(shop, ground, onShop),
                          ),
                          _content(theme.colors, inv, onShop),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _content(AzamanColors colors, BusinessInvoice? inv, Color onShop) =>
      SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: EdgeInsets.only(
                bottom: navBandClearance(context) + kNavBandGap,
              ),
              child: Column(
                children: [
                  _bar(onShop),
                  const SizedBox(height: 26),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: inv == null
                        ? _empty(colors)
                        : _document(colors, inv),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

  /// The shop's own colour, or Azaman blue for a shop that has none.
  static Color _shopColour(String? hex, {required bool dark}) {
    final m = RegExp(r'^#?([0-9a-fA-F]{6})$').firstMatch(hex?.trim() ?? '');
    final colour = m == null
        ? AzReceiptCard.azamanBlue
        : Color(0xFF000000 | int.parse(m[1]!, radix: 16));
    if (!dark) return colour;
    final hsl = HSLColor.fromColor(colour);
    return hsl.withLightness((hsl.lightness * 0.72).clamp(0.0, 0.4)).toColor();
  }

  Widget _upperTone(Color shop, Color ground, Color onShop) => Stack(
    fit: StackFit.expand,
    children: [
      DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [shop, shop, Color.lerp(shop, ground, 0.5)!, ground],
            stops: const [0, 0.56, 0.82, 1],
          ),
        ),
      ),
      AzDoodleWallpaper(
        page: DoodlePage.bills,
        ink: onShop,
        opacity: 0.16,
        fadeBottom: 150,
      ),
    ],
  );

  Widget _bar(Color ink) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 6, 20, 0),
    child: Row(
      children: [
        Tooltip(
          message: 'Back',
          child: Semantics(
            button: true,
            label: 'Back',
            excludeSemantics: true,
            child: ScaleTap(
              key: const ValueKey('invoice-back'),
              onTap: () {
                AzamanHaptics.nav();
                Navigator.of(context).maybePop();
              },
              child: SizedBox(
                width: 48,
                height: 48,
                child: Center(
                  child: Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: ink.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      HugeIconsStroke.arrowLeft01,
                      color: ink,
                      size: 19,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              'Your bill',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AzText.display.copyWith(color: ink, fontSize: 26),
            ),
          ),
        ),
        ExcludeSemantics(
          child: AzLogoMark(
            outlineColor: ink,
            fillColor: ink,
            fill1: 1,
            fill2: 1,
            fill3: 1,
            size: const Size(23, 22),
          ),
        ),
      ],
    ),
  );

  Widget _empty(AzamanColors colors) {
    final tone = AzPaperTone.of(dark: colors.isDark);
    return AzPaper(
      tone: tone,
      plain: true,
      child: SizedBox(
        width: double.infinity,
        child: _loading
            ? const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBlock(height: 42, width: 190),
                  SizedBox(height: 24),
                  SkeletonBlock(height: 34, width: 130),
                  SizedBox(height: 24),
                  SkeletonBlock(height: 120, width: double.infinity),
                  SizedBox(height: 24),
                  SkeletonBlock(height: 44, width: double.infinity),
                ],
              )
            : Column(
                children: [
                  const SizedBox(height: 24),
                  Text(
                    _error ?? 'Invoice not found',
                    textAlign: TextAlign.center,
                    style: AzText.bodyL.copyWith(color: tone.ink),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () {
                      setState(() => _loading = true);
                      unawaited(_load());
                    },
                    child: Text(
                      'Try again',
                      style: AzText.button.copyWith(color: tone.ink),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
              ),
      ),
    );
  }

  // ── The sheet, and what hangs under it ────────────────────────────────────

  Widget _document(AzamanColors colors, BusinessInvoice inv) {
    final tone = AzPaperTone.of(dark: colors.isDark);
    final print = tone.print(
      _shopColour(inv.businessAccent, dark: colors.isDark),
    );
    final tier = _tier = azTierOf(context, ref);
    final unpaid = inv.status == InvoiceStatus.sent;
    final paid = inv.status == InvoiceStatus.paid;
    // The server takes no payment in the launch edition, and never for a bill
    // in cedis: there is no way yet to pay one from a balance.
    final direct = ref.watch(launchEditionProvider) || inv.isGhs;

    final sheet = AzPaper(
      key: const ValueKey('invoice-sheet'),
      tone: tone,
      folds: const [0.33, 0.67],
      bottom: unpaid
          ? AzPaperEdge.tearLine
          : paid
          ? AzPaperEdge.torn
          : AzPaperEdge.cut,
      child: _sheet(tone, print, tier, inv),
    );
    final Widget under = switch (inv.status) {
      InvoiceStatus.sent => AzPaper(
        key: const ValueKey('invoice-slip'),
        tone: tone,
        top: AzPaperEdge.tearLine,
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
        child: direct
            ? _directSlip(tone, print, inv)
            : _paySlip(tone, print, inv),
      ),
      InvoiceStatus.paid => _afterPaid(colors, inv),
      InvoiceStatus.voided => Padding(
        key: const ValueKey('invoice-void'),
        padding: const EdgeInsets.fromLTRB(12, 20, 12, 8),
        child: Text(
          'The business cancelled this invoice. You do not need to pay it.',
          textAlign: TextAlign.center,
          style: AzText.bodyL.copyWith(color: colors.textPrimary),
        ),
      ),
      InvoiceStatus.draft => const SizedBox.shrink(
        key: ValueKey('invoice-draft'),
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        sheet,
        _SlipTear(moving: tier == AzTier.full, child: under),
      ],
    );
  }

  Widget _sheet(
    AzPaperTone tone,
    Color print,
    AzTier tier,
    BusinessInvoice inv,
  ) {
    final voided = inv.status == InvoiceStatus.voided;
    final branch = [
      inv.locationLabel,
      inv.tableLabel,
    ].whereType<String>().where((s) => s.trim().isNotEmpty).join(', ');
    final address = inv.locationAddress?.trim() ?? '';
    final customer = inv.customerName?.trim() ?? '';
    final note = inv.businessNote?.trim() ?? '';
    final label = AzText.bodyS.copyWith(color: tone.soft);
    final value = AzText.body.copyWith(
      color: tone.ink,
      fontWeight: FontWeight.w600,
    );

    final printed = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.end,
          spacing: 12,
          runSpacing: 6,
          children: [
            Text(
              'Invoice',
              style: TextStyle(
                fontFamily: 'DMSerifDisplay',
                color: print,
                fontSize: 37,
                height: 1.05,
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text.rich(
                TextSpan(
                  text: 'No. ',
                  style: label,
                  children: [TextSpan(text: inv.invoiceRef, style: value)],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 16,
          runSpacing: 8,
          children: [
            if (customer.isNotEmpty)
              _fact('Billed to', '@$customer', label, value),
            _fact('Sent', _day(inv.sentAt ?? inv.createdAt), label, value),
          ],
        ),
        const SizedBox(height: 16),
        _table(tone, print, inv),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            _ShopMark(
              name: inv.businessName,
              url: inv.businessLogoUrl,
              colour: print,
              ink: tone.sheet,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    inv.businessName ?? 'Business',
                    style: AzText.bodyL.copyWith(
                      color: tone.ink,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (branch.isNotEmpty) Text(branch, style: label),
                  if (address.isNotEmpty) Text(address, style: label),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        _faded(voided, printed),
        _totals(tone, tier, inv),
        _faded(voided, _grandTotal(tone, inv)),
        if (note.isNotEmpty)
          _faded(
            voided,
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: _fact(
                'Note from the shop',
                note,
                label,
                AzText.body.copyWith(color: tone.ink, height: 1.4),
              ),
            ),
          ),
      ],
    );
  }

  /// Large text: names and figures no longer fit side by side.
  bool get _large => MediaQuery.textScalerOf(context).scale(1) > 1.3;

  static Widget _faded(bool on, Widget child) =>
      on ? Opacity(opacity: 0.55, child: child) : child;

  static Widget _fact(
    String label,
    String value,
    TextStyle labelStyle,
    TextStyle valueStyle,
  ) => MergeSemantics(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: labelStyle),
        const SizedBox(height: 2),
        Text(value, style: valueStyle),
      ],
    ),
  );

  /// A cedi bill prints the sign once, at the head of the column.
  static String _column(BusinessInvoice inv, String amount) => inv.isGhs
      ? amount.replaceFirst('${AzMoney.ghsSymbol}${AzMoney.nbsp}', '')
      : amount;

  Widget _table(AzPaperTone tone, Color print, BusinessInvoice inv) {
    final money = ref.watch(editionMoneyProvider);
    final head = AzText.bodyS.copyWith(color: tone.soft);
    final longest = inv.lineItems.fold<int>(
      1,
      (n, i) => '${i.quantity}'.length > n ? '${i.quantity}'.length : n,
    );
    final qty = MediaQuery.textScalerOf(
      context,
    ).scale(longest > 2 ? 9.0 * longest : 26.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 6),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: print, width: 2),
                bottom: BorderSide(color: tone.rule),
              ),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: qty,
                  child: Text('Qty', style: head, softWrap: false),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text('Item', style: head)),
                Text(inv.isGhs ? AzMoney.ghsSymbol : 'Amount', style: head),
              ],
            ),
          ),
        ),
        for (final item in inv.lineItems)
          _line(
            tone,
            head,
            qty,
            item,
            unit: money.amount(
              usdc: item.unitPriceUsdc,
              ghs: item.unitPriceGhs,
              isGhs: inv.isGhs,
            ),
            total: money.amount(
              usdc: item.lineTotalUsdc,
              ghs: item.lineTotalGhs,
              isGhs: inv.isGhs,
            ),
            inv: inv,
          ),
        if (inv.lineItems.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text('No line items', style: head),
          ),
      ],
    );
  }

  Widget _line(
    AzPaperTone tone,
    TextStyle small,
    double qty,
    InvoiceLineItem item, {
    required String unit,
    required String total,
    required BusinessInvoice inv,
  }) {
    final several = item.quantity > 1;
    final figure = AzText.body.copyWith(
      color: tone.ink,
      fontWeight: FontWeight.w600,
      fontFeatures: AzText.tabular,
    );
    return Semantics(
      label:
          '${item.quantity} ${item.description}, $total'
          '${several ? ', $unit each' : ''}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: tone.rule)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: qty,
              child: Text(
                '${item.quantity}',
                style: figure.copyWith(
                  color: tone.soft,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.description,
                    style: AzText.body.copyWith(
                      color: tone.ink,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (several) Text('${_column(inv, unit)} each', style: small),
                  if (_large)
                    Align(
                      alignment: Alignment.centerRight,
                      child: Text(_column(inv, total), style: figure),
                    ),
                ],
              ),
            ),
            if (!_large) ...[
              const SizedBox(width: 10),
              Text(_column(inv, total), style: figure),
            ],
          ],
        ),
      ),
    );
  }

  /// The small sums on the right, the stamp in the space they leave.
  Widget _totals(AzPaperTone tone, AzTier tier, BusinessInvoice inv) {
    final money = ref.watch(editionMoneyProvider);
    String show(double usdc, String? ghs) =>
        _column(inv, money.amount(usdc: usdc, ghs: ghs, isGhs: inv.isGhs));
    final style = AzText.bodyS.copyWith(
      color: tone.soft,
      fontSize: 12.5,
      fontFeatures: AzText.tabular,
    );
    Widget row(String name, String amount) => MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2.5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Text(name, style: style)),
            const SizedBox(width: 8),
            Text(amount, style: style),
          ],
        ),
      ),
    );
    final sums = _faded(
      inv.status == InvoiceStatus.voided,
      Column(
        children: [
          row('Subtotal', show(inv.subtotalUsdc, inv.subtotalGhs)),
          for (final tax in inv.taxLines)
            row(
              tax.isPercentage
                  ? '${tax.label} ${_percent(tax.value)}%'
                  : tax.label,
              show(tax.amountUsdc, tax.amountGhs),
            ),
          if (inv.tipUsdc > 0 || (double.tryParse(inv.tipGhs ?? '') ?? 0) > 0)
            row('Tip', show(inv.tipUsdc, inv.tipGhs)),
        ],
      ),
    );
    final stamp = switch (inv.status) {
      InvoiceStatus.paid => _stamp('PAID', tone.paid, inv.paidAt, tier),
      InvoiceStatus.voided => _stamp(
        'VOID',
        tone.cancelled,
        inv.voidedAt,
        tier,
      ),
      _ => null,
    };
    // Large text needs the whole width, so the stamp goes under the sums.
    if (_large) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            sums,
            if (stamp != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Align(alignment: Alignment.centerLeft, child: stamp),
              ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: stamp == null ? 0 : 84),
        child: Row(
          children: [
            Expanded(
              flex: 44,
              child: stamp == null
                  ? const SizedBox.shrink()
                  : Align(alignment: Alignment.centerLeft, child: stamp),
            ),
            Expanded(flex: 56, child: sums),
          ],
        ),
      ),
    );
  }

  Widget _stamp(String word, Color ink, DateTime? on, AzTier tier) => Semantics(
    label: [
      word == 'PAID' ? 'Stamped paid' : 'Stamped void',
      if (on != null) _day(on),
    ].join(', '),
    excludeSemantics: true,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: AzPaperStamp(
          key: ValueKey('invoice-stamp-$word'),
          word: word,
          note: on == null ? null : _day(on),
          ink: ink,
          worn: !MediaQuery.highContrastOf(context),
          delay: tier == AzTier.full && _justPaid
              ? _SlipTear.length
              : const Duration(milliseconds: 260),
          onLanded: _justPaid && word == 'PAID' ? _landed : null,
        ),
      ),
    ),
  );

  void _landed() {
    AzamanHaptics.commit();
    AzSound.success();
  }

  Widget _grandTotal(AzPaperTone tone, BusinessInvoice inv) {
    final money = ref.watch(editionMoneyProvider);
    final name = Text(
      inv.status == InvoiceStatus.sent ? 'Total to pay' : 'Total',
      style: AzText.body.copyWith(color: tone.ink, fontWeight: FontWeight.w600),
    );
    final figure = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerRight,
      child: Text(
        money.billTotal(inv),
        style: TextStyle(
          color: tone.ink,
          fontSize: 25,
          height: 1.1,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.4,
          fontFeatures: AzText.tabular,
          decoration: inv.status == InvoiceStatus.voided
              ? TextDecoration.lineThrough
              : null,
          decorationColor: tone.ink,
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        MergeSemantics(
          child: Container(
            key: const ValueKey('invoice-total'),
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: tone.ink)),
            ),
            child: _large
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [name, figure],
                  )
                : Row(
                    children: [
                      name,
                      const SizedBox(width: 12),
                      Expanded(child: figure),
                    ],
                  ),
          ),
        ),
        // The double rule under a finished sum.
        Container(height: 1.2, color: tone.ink),
        const SizedBox(height: 2),
        Container(height: 1.2, color: tone.ink),
        // An older bill is held in USDC. In a cedi-only edition its cedis are
        // an estimate and say so; otherwise the live estimate is labelled, and
        // says so when no usable rate exists.
        if (money.estimates(isGhs: inv.isGhs))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              "An estimate at today's rate. Ask the business for the exact "
              'amount.',
              textAlign: TextAlign.right,
              style: AzText.bodyS.copyWith(color: tone.soft),
            ),
          )
        else if (!inv.isGhs)
          AmountEntryEquivalent(
            amountUsdc: inv.billTotalUsdc,
            color: tone.soft,
            // Settlement wording follows the status the server sent.
            railNote: switch (inv.status) {
              InvoiceStatus.paid => 'settled in USDC',
              InvoiceStatus.sent => 'payable in USDC',
              _ => 'denominated in USDC',
            },
          ),
      ],
    );
  }

  // ── The slip ──────────────────────────────────────────────────────────────

  Widget _slipHead(
    AzPaperTone tone,
    Color print,
    String title,
    String amount,
  ) => MergeSemantics(
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      children: [
        Text(
          title,
          style: TextStyle(
            fontFamily: 'DMSerifDisplay',
            color: print,
            fontSize: 20,
            height: 1.2,
          ),
        ),
        Text(
          amount,
          style: AzText.body.copyWith(
            color: tone.ink,
            fontWeight: FontWeight.w700,
            fontFeatures: AzText.tabular,
          ),
        ),
      ],
    ),
  );

  Widget _directSlip(AzPaperTone tone, Color print, BusinessInvoice inv) =>
      Column(
        key: const ValueKey('invoice-pay-direct'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _slipHead(
            tone,
            print,
            'Pay the business',
            ref.watch(editionMoneyProvider).billTotal(inv),
          ),
          const SizedBox(height: 6),
          Text(
            'Pay ${inv.businessName ?? 'them'} directly, in cash or by MoMo. '
            'Azaman does not take this payment.',
            style: AzText.body.copyWith(color: tone.soft, height: 1.4),
          ),
          const SizedBox(height: 12),
          _reference(tone, print, inv),
        ],
      );

  /// What to write on the MoMo, so the shop can tell who paid.
  Widget _reference(AzPaperTone tone, Color print, BusinessInvoice inv) =>
      Container(
        padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
        decoration: ShapeDecoration(
          shape: ContinuousRectangleBorder(
            borderRadius: BorderRadius.circular(28),
            side: BorderSide(color: tone.rule),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: MergeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Write this on your MoMo',
                      style: AzText.bodyS.copyWith(color: tone.soft),
                    ),
                    Text(
                      inv.invoiceRef,
                      style: AzText.body.copyWith(
                        color: tone.ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            _PaperButton(
              key: const ValueKey('invoice-copy-reference'),
              label: _copied ? 'Copied' : 'Copy',
              icon: _copied ? HugeIconsStroke.tick02 : HugeIconsStroke.copy01,
              colour: print,
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: inv.invoiceRef));
                AzamanHaptics.selection();
                if (mounted) setState(() => _copied = true);
              },
            ),
          ],
        ),
      );

  Widget _paySlip(AzPaperTone tone, Color print, BusinessInvoice inv) {
    InputDecoration field(String label) => InputDecoration(
      labelText: label,
      labelStyle: AzText.body.copyWith(color: tone.soft),
      filled: true,
      fillColor: print.withValues(alpha: 0.07),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
    );
    final typed = AzText.bodyL.copyWith(color: tone.ink);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _slipHead(
          tone,
          print,
          'Payment slip',
          '${AzMoney.amount(_totalToPay)} USDC',
        ),
        const SizedBox(height: 12),
        if (!_tipOpen || !_noteOpen)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!_tipOpen)
                _PaperButton(
                  key: const ValueKey('invoice-add-tip'),
                  label: 'Add a tip',
                  icon: HugeIconsStroke.coins01,
                  colour: print,
                  onTap: () => setState(() => _tipOpen = true),
                ),
              if (!_noteOpen)
                _PaperButton(
                  key: const ValueKey('invoice-add-note'),
                  label: 'Add a note',
                  icon: HugeIconsStroke.message01,
                  colour: print,
                  onTap: () => setState(() => _noteOpen = true),
                ),
            ],
          ),
        if (_tipOpen) ...[
          const SizedBox(height: 10),
          TextField(
            controller: _tipCtrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
            ],
            onChanged: (_) => setState(() {}),
            style: typed,
            cursorColor: print,
            decoration: field('Tip in USDC'),
          ),
        ],
        if (_noteOpen) ...[
          const SizedBox(height: 10),
          TextField(
            controller: _noteCtrl,
            autofocus: true,
            minLines: 1,
            maxLines: 3,
            style: typed,
            cursorColor: print,
            decoration: field('Note to the business'),
          ),
        ],
        const SizedBox(height: 4),
        Material(
          // The switch paints its ink on a Material of its own.
          type: MaterialType.transparency,
          child: SwitchListTile(
            value: _coverFee,
            contentPadding: EdgeInsets.zero,
            onChanged: (v) {
              AzamanHaptics.toggle();
              setState(() => _coverFee = v);
            },
            activeThumbColor: tone.sheet,
            activeTrackColor: print,
            title: Text(
              'Cover the fee',
              style: AzText.body.copyWith(
                color: tone.ink,
                fontWeight: FontWeight.w600,
              ),
            ),
            subtitle: Text(
              'Add ${AzMoney.amount(inv.feeUsdc)} USDC so the business '
              'receives the full amount',
              style: AzText.bodyS.copyWith(color: tone.soft),
            ),
          ),
        ),
        if (_tip > 0 || _coverFee)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: AmountEntryEquivalent(
              amountUsdc: _totalToPay,
              color: tone.soft,
              railNote: 'payable in USDC',
            ),
          ),
        const SizedBox(height: 6),
        SlideToConfirm(
          key: _slideKey,
          text: 'Slide to pay',
          backgroundColor: print.withValues(alpha: 0.10),
          thumbColor: print,
          isLoading: _paying,
          onConfirmed: _pay,
        ),
      ],
    );
  }

  // ── Paid ──────────────────────────────────────────────────────────────────

  Widget _afterPaid(AzamanColors colors, BusinessInvoice inv) {
    final paid = ref
        .watch(editionMoneyProvider)
        .amount(
          usdc: inv.customerPaidUsdc ?? inv.billTotalUsdc,
          ghs: inv.customerPaidGhs ?? inv.billTotalGhs,
          isGhs: inv.isGhs,
        );
    final ink = colors.isDark
        ? Colors.white
        : AzPaperTone.day.print(_shopColour(inv.businessAccent, dark: false));
    return Padding(
      key: const ValueKey('invoice-paid'),
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'You paid $paid',
            textAlign: TextAlign.center,
            style: AzText.bodyL.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _PaperButton(
                  key: const ValueKey('invoice-receipt'),
                  label: 'Receipt',
                  icon: HugeIconsStroke.invoice01,
                  colour: ink,
                  solid: true,
                  onTap: () {
                    AzamanHaptics.nav();
                    pushWithVerticalTransition(
                      context,
                      ReceiptScreen(
                        invoice: inv,
                        businessName: inv.businessName ?? 'Business',
                        businessLogoUrl: inv.businessLogoUrl,
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _PaperButton(
                  key: const ValueKey('invoice-review'),
                  label: 'Rate the shop',
                  icon: HugeIconsStroke.star,
                  colour: ink,
                  onTap: () => LeaveReviewSheet.forBusiness(
                    context,
                    inv.businessProfileId,
                    inv.businessName ?? 'your purchase',
                    purchase: ReviewPurchase.invoice(inv.id, inv.invoiceRef),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _percent(double v) =>
      v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

  static const _months = [
    ...['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun'],
    ...['Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'],
  ];

  static String _day(DateTime d) {
    final l = d.toLocal();
    return '${l.day} ${_months[l.month - 1]} ${l.year}';
  }
}

/// What hangs under the sheet. With full effects a slip that is no longer
/// owed drops away along the dotted line; otherwise the change is plain.
class _SlipTear extends StatelessWidget {
  const _SlipTear({required this.moving, required this.child});

  static const length = Duration(milliseconds: 460);

  final bool moving;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!moving) return child;
    return AnimatedSize(
      // Only for the slip going: while it hangs there, what is in it may grow
      // (a tip, larger text) and the page must be as long at once.
      duration: child.key == const ValueKey('invoice-slip')
          ? const Duration(milliseconds: 1)
          : length,
      curve: Curves.easeInOut,
      alignment: Alignment.topCenter,
      clipBehavior: Clip.none,
      child: AnimatedSwitcher(
        duration: length,
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.topCenter,
          clipBehavior: Clip.none,
          children: [
            if (current != null) current,
            // The old slip falls without holding the page open for it.
            for (final old in previous)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: ExcludeSemantics(child: IgnorePointer(child: old)),
              ),
          ],
        ),
        transitionBuilder: (child, t) =>
            child.key == const ValueKey('invoice-slip')
            ? AnimatedBuilder(
                animation: t,
                builder: (_, slip) {
                  final gone = Curves.easeIn.transform(1 - t.value);
                  return Opacity(
                    opacity: (1 - gone * 1.15).clamp(0.0, 1.0),
                    child: Transform.translate(
                      offset: Offset(0, 130 * gone),
                      child: Transform.rotate(
                        angle: 0.12 * gone,
                        alignment: Alignment.topLeft,
                        child: slip,
                      ),
                    ),
                  );
                },
                child: child,
              )
            : FadeTransition(opacity: t, child: child),
        child: child,
      ),
    );
  }
}

/// The shop's picture, or its first letter printed in its colour.
class _ShopMark extends StatelessWidget {
  const _ShopMark({
    required this.name,
    required this.url,
    required this.colour,
    required this.ink,
  });

  final String? name;
  final String? url;
  final Color colour;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final said = name?.trim() ?? '';
    final letter = Center(
      child: said.isEmpty
          ? Icon(HugeIconsStroke.store01, color: ink, size: 22)
          : Text(
              said.characters.first.toUpperCase(),
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                fontFamily: 'DMSerifDisplay',
                color: ink,
                fontSize: 24,
                height: 1.1,
              ),
            ),
    );
    final link = url?.trim() ?? '';
    return ExcludeSemantics(
      child: ClipPath(
        clipper: const ShapeBorderClipper(
          shape: ContinuousRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(26)),
          ),
        ),
        child: ColoredBox(
          color: colour,
          child: SizedBox(
            width: 44,
            height: 44,
            child: link.isEmpty
                ? letter
                : AzamanNetworkImage(
                    imageUrl: link,
                    width: 44,
                    height: 44,
                    placeholder: (_, _) => letter,
                    errorWidget: (_, _, _) => letter,
                  ),
          ),
        ),
      ),
    );
  }
}

/// A soft button in the shop's colour, at least 48 high.
class _PaperButton extends StatelessWidget {
  const _PaperButton({
    super.key,
    required this.label,
    required this.icon,
    required this.colour,
    required this.onTap,
    this.solid = false,
  });

  final String label;
  final IconData icon;
  final Color colour;
  final VoidCallback onTap;
  final bool solid;

  @override
  Widget build(BuildContext context) {
    final ink = !solid
        ? colour
        : colour.computeLuminance() > 0.4
        ? const Color(0xFF15181C)
        : Colors.white;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: ScaleTap(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: ShapeDecoration(
            color: solid ? colour : colour.withValues(alpha: 0.11),
            shape: ContinuousRectangleBorder(
              borderRadius: BorderRadius.circular(30),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: ink),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  label,
                  style: AzText.button.copyWith(
                    color: ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
