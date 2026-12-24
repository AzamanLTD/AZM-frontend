// =============================================================================
// INVOICE DETAIL SCREEN — Flutter V3 Marketplace Sprint (2026-06-21)
//
// Full invoice view: business header, line items, tax lines, totals. For a
// SENT invoice it shows the payment section — optional tip, a "cover platform
// fee" toggle, a customer note, and a SlideToConfirm gated by the biometric
// gate. PAID shows a receipt; VOIDED shows a notice.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cached_network_image/cached_network_image.dart';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/services/second_factor_gate.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/utils/edition_money.dart';
import 'package:azaman/widgets/marketplace/pay_direct_note.dart';
import 'package:azaman/widgets/money/native_amount_display.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/leave_review_sheet.dart';
import 'package:azaman/screens/marketplace/receipt_screen.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/services/az_sound.dart';
import 'package:azaman/utils/biometric_gate.dart';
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

  Future<void> _load() async {
    try {
      final invoice = await _service.getInvoice(widget.invoiceId);
      if (!mounted) return;
      setState(() {
        _invoice = invoice;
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
            _invoice = updated;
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

  Widget _page(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.surface,
        elevation: 0,
        iconTheme: IconThemeData(color: colors.textPrimary),
        title: Text(
          'Invoice',
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      body: _loading
          ? Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  SkeletonBlock(
                    height: 100,
                    width: double.infinity,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  const SizedBox(height: 16),
                  SkeletonBlock(
                    height: 50,
                    width: double.infinity,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  const SizedBox(height: 12),
                  SkeletonBlock(
                    height: 50,
                    width: double.infinity,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  const SizedBox(height: 12),
                  SkeletonBlock(
                    height: 50,
                    width: double.infinity,
                    borderRadius: BorderRadius.circular(12),
                  ),
                ],
              ),
            )
          : _invoice == null
          ? Center(
              child: Text(
                _error ?? 'Invoice not found',
                style: TextStyle(color: colors.textTertiary),
              ),
            )
          : _body(colors, _invoice!),
    );
  }

  Widget _body(AzamanColors colors, BusinessInvoice inv) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _header(colors, inv),
        const SizedBox(height: 16),
        _section(colors, 'Items', _lineItems(colors, inv)),
        const SizedBox(height: 12),
        _totals(colors, inv),
        const SizedBox(height: 16),
        if (inv.status == InvoiceStatus.sent)
          // The server refuses in-app payment in the launch edition.
          ref.watch(launchEditionProvider)
              ? PayDirectNote(
                  key: const ValueKey('invoice-pay-direct'),
                  title: 'Pay the business',
                  text:
                      'Pay ${inv.businessName ?? 'them'} directly, in cash or '
                      'by MoMo. Azaman does not take this payment.',
                  colors: colors,
                )
              : _paymentSection(colors, inv),
        if (inv.status == InvoiceStatus.paid) _paidReceipt(colors, inv),
        if (inv.status == InvoiceStatus.voided) _voidedNotice(colors),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _header(AzamanColors colors, BusinessInvoice inv) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.divider),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 24,
            backgroundColor: colors.accentSurface,
            backgroundImage: inv.businessLogoUrl != null
                ? CachedNetworkImageProvider(inv.businessLogoUrl!)
                : null,
            child: inv.businessLogoUrl == null
                ? Icon(
                    Icons.storefront_outlined,
                    color: colors.accent,
                    size: 22,
                  )
                : null,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'BILL FROM',
                  style: TextStyle(
                    color: colors.textTertiary,
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  inv.businessName ?? 'Business',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  inv.invoiceRef,
                  style: TextStyle(color: colors.textTertiary, fontSize: 12),
                ),
                if (inv.locationLabel != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      '${inv.locationLabel}${inv.tableLabel != null ? ' · ${inv.tableLabel}' : ''}',
                      style: TextStyle(
                        color: colors.textTertiary,
                        fontSize: 11,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _section(AzamanColors colors, String title, Widget child) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title.toUpperCase(),
          style: TextStyle(
            color: colors.textTertiary,
            fontSize: 10,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 8),
        child,
      ],
    );
  }

  Widget _lineItems(AzamanColors colors, BusinessInvoice inv) {
    final money = ref.watch(editionMoneyProvider);
    String unit(InvoiceLineItem item) => money.cediOnly || inv.isGhs
        ? money.amount(
            usdc: item.unitPriceUsdc,
            ghs: item.unitPriceGhs,
            isGhs: inv.isGhs,
          )
        : AzMoney.amount(item.unitPriceUsdc);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.divider),
      ),
      child: Column(
        children: [
          for (final item in inv.lineItems)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          item.description,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 13.5,
                          ),
                        ),
                        Text(
                          '${item.quantity} × ${unit(item)}',
                          style: TextStyle(
                            color: colors.textTertiary,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    money.amount(
                      usdc: item.lineTotalUsdc,
                      ghs: item.lineTotalGhs,
                      isGhs: inv.isGhs,
                    ),
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          if (inv.lineItems.isEmpty)
            Text(
              'No line items',
              style: TextStyle(color: colors.textTertiary, fontSize: 12),
            ),
        ],
      ),
    );
  }

  Widget _totals(AzamanColors colors, BusinessInvoice inv) {
    final money = ref.watch(editionMoneyProvider);
    String show(double usdc, String? ghs) =>
        money.amount(usdc: usdc, ghs: ghs, isGhs: inv.isGhs);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.divider),
      ),
      child: Column(
        children: [
          _totalRow(
            colors,
            'Subtotal',
            show(inv.subtotalUsdc, inv.subtotalGhs),
          ),
          for (final tax in inv.taxLines)
            _totalRow(
              colors,
              '${tax.label} (${tax.isPercentage ? '${tax.value.toStringAsFixed(1)}%' : 'flat'})',
              show(tax.amountUsdc, tax.amountGhs),
            ),
          if (inv.tipUsdc > 0 || (double.tryParse(inv.tipGhs ?? '') ?? 0) > 0)
            _totalRow(colors, 'Tip', show(inv.tipUsdc, inv.tipGhs)),
          Divider(color: colors.divider, height: 18),
          _totalRow(
            colors,
            'Bill total',
            money.billTotal(inv),
            emphasize: true,
          ),
          // D2 merchant honesty: the bill is settled USDC-native; a live
          // labelled GHS estimate gives cedi context. Never a guess when
          // the rate is stale — the line is simply absent.
          if (money.estimates(isGhs: inv.isGhs))
            Text(
              "An estimate at today's rate. Ask the business for the exact "
              'amount.',
              textAlign: TextAlign.right,
              style: TextStyle(color: colors.textSecondary, fontSize: 12),
            )
          else if (!inv.isGhs)
            Align(
              alignment: Alignment.centerRight,
              child: AmountEntryEquivalent(
                amountUsdc: inv.billTotalUsdc,
                // The totals breakdown renders in every status, so the
                // rail note must follow the DTO's own evidence: an unpaid
                // (sent) bill is payable, a paid one has settled, a
                // voided one is denominated-only.
                railNote: switch (inv.status) {
                  InvoiceStatus.paid => 'settled in USDC',
                  InvoiceStatus.sent => 'payable in USDC',
                  _ => 'denominated in USDC',
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _totalRow(
    AzamanColors colors,
    String label,
    String value, {
    bool emphasize = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              color: emphasize ? colors.textPrimary : colors.textSecondary,
              fontSize: 13,
              fontWeight: emphasize ? FontWeight.w800 : FontWeight.w500,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              color: emphasize ? colors.textPrimary : colors.textSecondary,
              fontSize: 13,
              fontWeight: emphasize ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _paymentSection(AzamanColors colors, BusinessInvoice inv) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'PAY THIS INVOICE',
          style: TextStyle(
            color: colors.textTertiary,
            fontSize: 10,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 10),
        // Tip
        TextField(
          controller: _tipCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
          ],
          onChanged: (_) => setState(() {}),
          style: TextStyle(color: colors.textPrimary),
          decoration: InputDecoration(
            labelText: 'Tip (optional)',
            labelStyle: TextStyle(color: colors.textTertiary),
            prefixIcon: Icon(
              Icons.widgets_outlined,
              size: 18,
              color: colors.textTertiary,
            ),
            filled: true,
            fillColor: colors.card,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 10),
        // Cover fee toggle
        Container(
          decoration: BoxDecoration(
            color: colors.card,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Material(
            // Material host for the tile's ink: the decorated Container
            // would otherwise swallow state painting and ripples — the
            // framework asserts on this exact nesting.
            type: MaterialType.transparency,
            child: SwitchListTile(
              value: _coverFee,
              onChanged: (v) {
                AzamanHaptics.toggle();
                setState(() => _coverFee = v);
              },
              activeThumbColor: colors.success,
              title: Text(
                'Cover platform fee',
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                'Add ${AzMoney.amount(inv.feeUsdc)} USDC so the business receives the full amount',
                style: TextStyle(color: colors.textTertiary, fontSize: 11.5),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        // Note
        TextField(
          controller: _noteCtrl,
          maxLines: 2,
          style: TextStyle(color: colors.textPrimary),
          decoration: InputDecoration(
            labelText: 'Note to business (optional)',
            labelStyle: TextStyle(color: colors.textTertiary),
            filled: true,
            fillColor: colors.card,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Total to pay',
              style: TextStyle(color: colors.textSecondary, fontSize: 13),
            ),
            Text(
              '${AzMoney.amount(_totalToPay)} USDC',
              style: TextStyle(
                color: colors.accent,
                fontSize: 18,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        // Cedi context for the payable figure, labelled as an estimate
        // and absent entirely when no usable live rate exists.
        Align(
          alignment: Alignment.centerRight,
          child: AmountEntryEquivalent(
            amountUsdc: _totalToPay,
            // The pay sheet renders only while the bill is unpaid.
            railNote: 'payable in USDC',
          ),
        ),
        const SizedBox(height: 12),
        SlideToConfirm(
          key: _slideKey,
          text: 'Slide to pay',
          backgroundColor: colors.card,
          thumbColor: colors.accent,
          isLoading: _paying,
          onConfirmed: _pay,
        ),
      ],
    );
  }

  Widget _paidReceipt(AzamanColors colors, BusinessInvoice inv) {
    final paid = ref
        .watch(editionMoneyProvider)
        .amount(
          usdc: inv.customerPaidUsdc ?? inv.billTotalUsdc,
          ghs: inv.customerPaidGhs ?? inv.billTotalGhs,
          isGhs: inv.isGhs,
        );
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.success.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.success.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          Icon(Icons.check_circle_outline, color: colors.success, size: 40),
          const SizedBox(height: 8),
          Text(
            'Paid',
            style: TextStyle(
              color: colors.success,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'You paid $paid',
            style: TextStyle(color: colors.textSecondary, fontSize: 13),
          ),
          if (inv.paidAt != null)
            Text(
              _fmtDate(inv.paidAt!),
              style: TextStyle(color: colors.textTertiary, fontSize: 11),
            ),
          const SizedBox(height: 14),
          TextButton.icon(
            onPressed: () {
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
            icon: Icon(
              Icons.insert_drive_file_outlined,
              size: 16,
              color: colors.accent,
            ),
            label: Text(
              'View Full Receipt',
              style: TextStyle(
                color: colors.accent,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _voidedNotice(AzamanColors colors) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.softSurface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(Icons.cancel_outlined, color: colors.textTertiary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'This invoice was voided by the business.',
              style: TextStyle(color: colors.textTertiary, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  String _fmtDate(DateTime d) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[d.month - 1]} ${d.day}, ${d.year}';
  }
}
