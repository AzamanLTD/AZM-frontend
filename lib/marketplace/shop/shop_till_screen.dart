/// The counter till on the phone, for shop staff with orders.manage.
///
/// Upper tone: the running total in cedis, the item count and the ways the
/// till can take payment now (Cash, Azaman QR), with plain words for a way
/// that is off. Lower tone: the lines (quantity up and down, remove), Scan
/// (the camera reads barcodes and keeps reading: each read adds one) and
/// Add by name.
///
/// Cash: the amount given, the change, then the sale is recorded
/// (POST /pos/order) and the receipt shows. Azaman QR: the till shows a QR
/// with the amount, asks the server every 2 seconds, and turns to "Paid by
/// <name>" when the customer pays it from their cedi wallet.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:azaman/marketplace/shop/shop_till.dart';
import 'package:azaman/marketplace/store_price.dart' show cediPesewas;
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// Looks up one scanned code and puts it on the sale. Answers the words to
/// show under the camera, and whether it went on.
typedef TillCodeHandler =
    Future<({bool added, String message})> Function(String code);

class ShopTillScreen extends ConsumerStatefulWidget {
  const ShopTillScreen({
    super.key,
    this.storeName,
    this.bizId,
    this.canChangeSettings = false,
    this.scanner,
    this.poll = const Duration(seconds: 2),
    this.now,
    this.mintKey,
  });

  final String? storeName;

  /// The store's public id ("BIZ-…"), for Add by name. Without it the till
  /// adds by scanning or by typing a barcode or SKU.
  final String? bizId;

  /// retail.manage, storefront.manage or settings.manage: the till's own
  /// cash and QR switches.
  final bool canChangeSettings;

  /// Replaces the camera page (tests): call the handler once per read.
  final Future<void> Function(BuildContext context, TillCodeHandler onCode)?
  scanner;

  /// How often the QR page asks whether the sale was paid.
  final Duration poll;
  final DateTime Function()? now;

  /// Makes idempotency keys (tests).
  final String Function()? mintKey;

  @override
  ConsumerState<ShopTillScreen> createState() => _ShopTillScreenState();
}

class _ShopTillScreenState extends ConsumerState<ShopTillScreen> {
  TillCart _cart = const TillCart();
  late final TillSaleKey _cashKey = TillSaleKey(mint: widget.mintKey);
  late final TillSaleKey _qrKey = TillSaleKey(mint: widget.mintKey);
  bool _busy = false;

  ShopTillApi get _api => ref.read(shopTillApiProvider);

  void _say(String text) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const ValueKey('till-note'),
          content: Text(text),
          duration: const Duration(seconds: 3),
        ),
      );
  }

  /// One more of [product], unless it cannot go on.
  ({bool added, String message}) _put(TillProduct product) {
    final why = tillCannotAdd(product, already: _cart.quantityOf(product.id));
    if (why != null) {
      AzamanHaptics.warn();
      return (added: false, message: why);
    }
    HapticFeedback.selectionClick();
    setState(() => _cart = _cart.add(product));
    final qty = _cart.quantityOf(product.id);
    return (
      added: true,
      message: qty == 1 ? 'Added ${product.name}' : '${product.name} × $qty',
    );
  }

  Future<({bool added, String message})> _addCode(String raw) async {
    final code = raw.trim();
    if (code.isEmpty) return (added: false, message: 'Nothing was read.');
    final known = _cart.lineForCode(code);
    if (known != null) return _put(known.product);
    try {
      final product = await _api.lookup(code);
      if (!mounted) return (added: false, message: '');
      if (product == null) {
        AzamanHaptics.warn();
        return (
          added: false,
          message: 'No product in this store has the code $code.',
        );
      }
      return _put(product);
    } catch (e) {
      AzamanHaptics.warn();
      return (
        added: false,
        message: tillRefusal(e, fallback: 'The code could not be checked.'),
      );
    }
  }

  Future<void> _scan() async {
    final hook = widget.scanner;
    if (hook != null) {
      await hook(context, _addCode);
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => TillScanPage(onCode: _addCode)),
    );
  }

  Future<void> _addByName() async {
    final picked = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      backgroundColor: ref.read(themeProvider).colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _FindSheet(bizId: widget.bizId),
    );
    if (!mounted || picked == null) return;
    final result = picked is TillProduct
        ? _put(picked)
        : await _addCode(picked.toString());
    if (mounted && !result.added) _say(result.message);
  }

  void _setQuantity(TillLine line, int quantity) {
    if (quantity > line.quantity) {
      final r = _put(line.product);
      if (!r.added) _say(r.message);
      return;
    }
    HapticFeedback.selectionClick();
    setState(() => _cart = _cart.setQuantity(line.product.id, quantity));
  }

  void _newSale() {
    setState(() => _cart = const TillCart());
    _cashKey.reset();
    _qrKey.reset();
  }

  Future<void> _clear() async {
    final colors = ref.read(themeProvider).colors;
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: colors.surface,
        title: Text(
          'Clear this sale?',
          style: AzText.title.copyWith(color: colors.textPrimary),
        ),
        content: Text(
          'Every line comes off. Nothing has been paid.',
          style: AzText.body.copyWith(color: colors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            style: TextButton.styleFrom(foregroundColor: colors.textPrimary),
            child: const Text('Keep'),
          ),
          TextButton(
            key: const ValueKey('till-clear-confirm'),
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: colors.danger),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (sure == true && mounted) _newSale();
  }

  Future<void> _payCash() async {
    if (_cart.isEmpty) return;
    final cart = _cart;
    final receipt = await showModalBottomSheet<TillReceipt>(
      context: context,
      isScrollControlled: true,
      backgroundColor: ref.read(themeProvider).colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _CashSheet(
        totalPesewas: cart.totalPesewas,
        pay: (given) => _api.cashSale(
          items: cart.wireItems,
          cashGivenGhs: given,
          idempotencyKey: _cashKey.keyFor('${cart.signature}|$given'),
        ),
        onRefused: (e) {
          if (e is ApiException && e.code == 'POS_CASH_OFF') {
            ref.invalidate(tillSettlementProvider);
          }
        },
      ),
    );
    if (receipt == null || !mounted) return;
    AzamanHaptics.success();
    await _showReceipt(receipt);
  }

  Future<void> _payQr() async {
    if (_cart.isEmpty || _busy) return;
    setState(() => _busy = true);
    TillQrSale sale;
    try {
      sale = await _api.createQrSale(
        items: _cart.wireItems,
        idempotencyKey: _qrKey.keyFor(_cart.signature),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        AzamanHaptics.warn();
        _say(tillRefusal(e, fallback: 'The QR could not be made. Try again.'));
        if (e is ApiException && e.code == 'POS_QR_OFF') {
          ref.invalidate(tillSettlementProvider);
        }
      }
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    final outcome = await Navigator.of(context).push<TillQrOutcome>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => TillQrPage(
          sale: sale,
          storeName: widget.storeName,
          api: _api,
          poll: widget.poll,
          now: widget.now,
        ),
      ),
    );
    if (!mounted) return;
    switch (outcome) {
      case TillQrPaid(:final sale):
        await _showReceipt(TillReceipt.fromQrSale(sale));
      case TillQrRenew():
        // The expired sale is finished: a new QR is a new sale.
        _qrKey.reset();
        await _payQr();
      case TillQrCancelled():
        _qrKey.reset();
      case null:
        break;
    }
  }

  Future<void> _showReceipt(TillReceipt receipt) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: ref.read(themeProvider).colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => TillReceiptSheet(receipt: receipt),
    );
    if (mounted) _newSale();
  }

  Future<void> _openSettings() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: ref.read(themeProvider).colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const TillSettingsSheet(),
    );
    if (mounted) ref.invalidate(tillSettlementProvider);
  }

  @override
  Widget build(BuildContext context) {
    final settlement = ref.watch(tillSettlementProvider);
    return Scaffold(
      body: AzTwoToneFrame(
        title: 'Till',
        titleKey: const ValueKey('till-title'),
        onRefresh: () => ref.refresh(tillSettlementProvider.future),
        actions: [
          if (!_cart.isEmpty)
            AzFrameIconButton(
              key: const ValueKey('till-clear'),
              icon: HugeIconsStroke.delete02,
              label: 'Clear the sale',
              onTap: _clear,
            ),
          if (widget.canChangeSettings)
            AzFrameIconButton(
              key: const ValueKey('till-settings'),
              icon: HugeIconsStroke.settings02,
              label: 'Till settings',
              onTap: _openSettings,
            ),
        ],
        upper: (context, tone) => _Upper(
          tone: tone,
          storeName: widget.storeName,
          cart: _cart,
          settlement: settlement,
          busy: _busy,
          onCash: _payCash,
          onQr: _payQr,
        ),
        lower: (context, tone) => _Lines(
          tone: tone,
          cart: _cart,
          onScan: _scan,
          onAddByName: _addByName,
          onQuantity: _setQuantity,
          onRemove: (line) {
            HapticFeedback.selectionClick();
            setState(() => _cart = _cart.remove(line.product.id));
          },
        ),
      ),
    );
  }
}

class _Upper extends StatelessWidget {
  const _Upper({
    required this.tone,
    required this.storeName,
    required this.cart,
    required this.settlement,
    required this.busy,
    required this.onCash,
    required this.onQr,
  });

  final AzTwoTone tone;
  final String? storeName;
  final TillCart cart;
  final AsyncValue<TillSettlement> settlement;
  final bool busy;
  final VoidCallback onCash;
  final VoidCallback onQr;

  @override
  Widget build(BuildContext context) {
    final ink = tone.upper.textPrimary;
    final soft = tone.upper.textSecondary;
    final count = cart.itemCount;
    final s = settlement.asData?.value;
    final canPay = !cart.isEmpty && !busy;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (storeName != null)
            Text(storeName!, style: AzText.bodyS.copyWith(color: soft)),
          const SizedBox(height: 4),
          Text(
            cediLabel(cart.totalGhs),
            key: const ValueKey('till-total'),
            style: AzText.display.copyWith(color: ink, fontSize: 34),
          ),
          const SizedBox(height: 2),
          Text(
            count == 0
                ? 'No items yet'
                : count == 1
                ? '1 item'
                : '$count items',
            key: const ValueKey('till-count'),
            style: AzText.bodyS.copyWith(color: soft),
          ),
          const SizedBox(height: 14),
          if (settlement.isLoading && s == null)
            Text(
              'Checking how this till takes payment…',
              style: AzText.bodyS.copyWith(color: soft),
            )
          else if (s == null)
            Text(
              'The till could not check how it takes payment. Pull to try again.',
              key: const ValueKey('till-settlement-error'),
              style: AzText.bodyS.copyWith(color: soft),
            )
          else ...[
            if (s.cash || s.qr)
              Row(
                children: [
                  if (s.cash)
                    Expanded(
                      child: _PayButton(
                        key: const ValueKey('till-pay-cash'),
                        tone: tone,
                        icon: HugeIconsStroke.cash01,
                        label: 'Cash',
                        primary: true,
                        onTap: canPay ? onCash : null,
                      ),
                    ),
                  if (s.cash && s.qr) const SizedBox(width: 10),
                  if (s.qr)
                    Expanded(
                      child: _PayButton(
                        key: const ValueKey('till-pay-qr'),
                        tone: tone,
                        icon: HugeIconsStroke.qrCode,
                        label: busy ? 'Making the QR…' : 'Azaman QR',
                        primary: !s.cash,
                        onTap: canPay ? onQr : null,
                      ),
                    ),
                ],
              ),
            for (final cash in [true, false])
              if (!(cash ? s.cash : s.qr))
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    s.offWords(cash: cash),
                    key: ValueKey(cash ? 'till-cash-off' : 'till-qr-off'),
                    style: AzText.bodyS.copyWith(color: soft),
                  ),
                ),
          ],
        ],
      ),
    );
  }
}

class _PayButton extends StatelessWidget {
  const _PayButton({
    super.key,
    required this.tone,
    required this.icon,
    required this.label,
    required this.primary,
    required this.onTap,
  });

  final AzTwoTone tone;
  final IconData icon;
  final String label;
  final bool primary;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ink = tone.upper.textPrimary;
    final fill = primary ? ink : tone.chipFill;
    final fg = primary ? tone.upperFill : ink;
    return FilledButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 20),
      // Only size and weight: the button's own text style keeps the font.
      label: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
      style: FilledButton.styleFrom(
        backgroundColor: fill,
        foregroundColor: fg,
        disabledBackgroundColor: fill.withValues(alpha: 0.35),
        disabledForegroundColor: fg.withValues(alpha: 0.7),
        minimumSize: const Size.fromHeight(56),
        shape: const StadiumBorder(),
      ),
    );
  }
}

class _Lines extends StatelessWidget {
  const _Lines({
    required this.tone,
    required this.cart,
    required this.onScan,
    required this.onAddByName,
    required this.onQuantity,
    required this.onRemove,
  });

  final AzTwoTone tone;
  final TillCart cart;
  final VoidCallback onScan;
  final VoidCallback onAddByName;
  final void Function(TillLine, int) onQuantity;
  final void Function(TillLine) onRemove;

  @override
  Widget build(BuildContext context) {
    final ink = tone.lowerInk;
    final soft = tone.lowerSecondaryInk;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  key: const ValueKey('till-scan'),
                  onPressed: onScan,
                  icon: const Icon(HugeIconsStroke.barCode02, size: 20),
                  label: const Text('Scan'),
                  style: FilledButton.styleFrom(
                    backgroundColor: ink,
                    foregroundColor: tone.lowerCard,
                    minimumSize: const Size.fromHeight(48),
                    shape: const StadiumBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('till-add-by-name'),
                  onPressed: onAddByName,
                  icon: const Icon(HugeIconsStroke.search01, size: 20),
                  label: const Text('Add by name'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: ink,
                    side: BorderSide(color: ink),
                    minimumSize: const Size.fromHeight(48),
                    shape: const StadiumBorder(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (cart.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 12, 8, 24),
              child: Text(
                'Scan a barcode, or add an item by name. Each scan adds one.',
                key: const ValueKey('till-empty'),
                style: AzText.body.copyWith(color: soft),
              ),
            )
          else
            for (final line in cart.lines.reversed)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _LineTile(
                  tone: tone,
                  line: line,
                  onQuantity: (q) => onQuantity(line, q),
                  onRemove: () => onRemove(line),
                ),
              ),
        ],
      ),
    );
  }
}

class _LineTile extends StatelessWidget {
  const _LineTile({
    required this.tone,
    required this.line,
    required this.onQuantity,
    required this.onRemove,
  });

  final AzTwoTone tone;
  final TillLine line;
  final ValueChanged<int> onQuantity;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final ink = tone.lowerInk;
    final soft = tone.lowerSecondaryInk;
    final id = line.product.id;
    Widget round(IconData icon, String label, Key key, VoidCallback onTap) =>
        Semantics(
          button: true,
          label: label,
          child: InkResponse(
            key: key,
            onTap: onTap,
            radius: 22,
            child: Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: ShapeDecoration(
                color: tone.chipFill,
                shape: const CircleBorder(),
              ),
              child: Icon(icon, size: 16, color: ink),
            ),
          ),
        );
    return Container(
      key: ValueKey('till-line-$id'),
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      decoration: ShapeDecoration(
        color: tone.lowerCard,
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(32),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line.product.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AzText.title.copyWith(color: ink),
                ),
                const SizedBox(height: 2),
                Text(
                  '${cediLabel(line.product.priceGhs)} each · ${cediLabel(cediString(line.totalPesewas))}',
                  style: AzText.bodyS.copyWith(color: soft),
                ),
              ],
            ),
          ),
          round(
            HugeIconsStroke.minusSign,
            'One less',
            ValueKey('till-minus-$id'),
            () => onQuantity(line.quantity - 1),
          ),
          SizedBox(
            width: 34,
            child: Text(
              '${line.quantity}',
              key: ValueKey('till-qty-$id'),
              textAlign: TextAlign.center,
              style: AzText.title.copyWith(color: ink),
            ),
          ),
          round(
            HugeIconsStroke.plusSign,
            'One more',
            ValueKey('till-plus-$id'),
            () => onQuantity(line.quantity + 1),
          ),
          IconButton(
            key: ValueKey('till-remove-$id'),
            tooltip: 'Remove',
            onPressed: onRemove,
            icon: Icon(HugeIconsStroke.cancel01, size: 18, color: soft),
          ),
        ],
      ),
    );
  }
}

// ── ADD BY NAME ──────────────────────────────────────────────────────────────

/// Search the store's shelf. Pops with a [TillProduct], or with the typed
/// text as a code (a barcode or SKU typed by hand).
class _FindSheet extends ConsumerStatefulWidget {
  const _FindSheet({required this.bizId});
  final String? bizId;

  @override
  ConsumerState<_FindSheet> createState() => _FindSheetState();
}

class _FindSheetState extends ConsumerState<_FindSheet> {
  final _query = TextEditingController();

  @override
  void initState() {
    super.initState();
    _query.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final ink = colors.textPrimary;
    final bizId = widget.bizId;
    final shelf = bizId == null ? null : ref.watch(tillProductsProvider(bizId));
    final q = _query.text.trim().toLowerCase();
    final all = shelf?.asData?.value ?? const <TillProduct>[];
    final found = q.isEmpty
        ? all
        : all.where((p) => p.name.toLowerCase().contains(q)).toList();
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.8,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          18,
          20,
          MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Add by name', style: AzText.titleL.copyWith(color: ink)),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('till-find-field'),
              controller: _query,
              autofocus: true,
              cursorColor: ink,
              style: AzText.body.copyWith(color: ink),
              textInputAction: TextInputAction.search,
              onSubmitted: (text) {
                // A typed barcode or SKU, when no name matches.
                if (found.isEmpty && text.trim().isNotEmpty) {
                  Navigator.of(context).pop(text.trim());
                }
              },
              decoration: InputDecoration(
                hintText: 'Name, or type a barcode or SKU',
                hintStyle: TextStyle(color: colors.textTertiary),
                prefixIcon: Icon(HugeIconsStroke.search01, color: ink),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: colors.divider),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: ink, width: 2),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: shelf == null
                  ? _hint(colors, 'Type a barcode or SKU, then search.')
                  : shelf.isLoading && all.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : shelf.hasError && all.isEmpty
                  ? _hint(
                      colors,
                      'The products did not load. Type a barcode or SKU instead.',
                    )
                  : found.isEmpty
                  ? _hint(
                      colors,
                      q.isEmpty
                          ? 'This store has no products yet.'
                          : 'Nothing is called “${_query.text.trim()}”. Press search to look it up as a code.',
                    )
                  : ListView.separated(
                      itemCount: found.length,
                      separatorBuilder: (_, _) =>
                          Divider(height: 1, color: colors.divider),
                      itemBuilder: (_, i) {
                        final p = found[i];
                        final why = tillCannotAdd(p);
                        return ListTile(
                          key: ValueKey('till-find-${p.id}'),
                          contentPadding: EdgeInsets.zero,
                          enabled: why == null,
                          title: Text(
                            p.name,
                            style: AzText.body.copyWith(
                              color: why == null ? ink : colors.textTertiary,
                            ),
                          ),
                          subtitle: why == null
                              ? null
                              : Text(
                                  p.outOfStock
                                      ? 'Out of stock'
                                      : p.priceGhs == null
                                      ? 'No cedi price yet'
                                      : 'Not on sale',
                                  style: AzText.bodyS.copyWith(
                                    color: colors.textTertiary,
                                  ),
                                ),
                          trailing: Text(
                            cediLabel(p.priceGhs),
                            style: AzText.title.copyWith(color: ink),
                          ),
                          onTap: () => Navigator.of(context).pop(p),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _hint(AzamanColors colors, String text) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Text(
      text,
      key: const ValueKey('till-find-hint'),
      style: AzText.body.copyWith(color: colors.textSecondary),
    ),
  );
}

// ── CASH ─────────────────────────────────────────────────────────────────────

class _CashSheet extends ConsumerStatefulWidget {
  const _CashSheet({
    required this.totalPesewas,
    required this.pay,
    required this.onRefused,
  });

  final int totalPesewas;
  final Future<TillReceipt> Function(String cashGivenGhs) pay;
  final void Function(Object error) onRefused;

  @override
  ConsumerState<_CashSheet> createState() => _CashSheetState();
}

class _CashSheetState extends ConsumerState<_CashSheet> {
  final _given = TextEditingController();
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _given.addListener(() => setState(() => _error = null));
  }

  @override
  void dispose() {
    _given.dispose();
    super.dispose();
  }

  int? get _givenPesewas {
    final p = cediPesewas(_given.text.trim().replaceAll(',', ''));
    return p == null || p < 0 ? null : p;
  }

  /// Quick amounts: exact, then the notes a customer is likely to hand over.
  List<int> get _quick {
    final total = widget.totalPesewas;
    final out = <int>{total};
    for (final note in const [1000, 2000, 5000, 10000, 20000]) {
      final up = ((total + note - 1) ~/ note) * note;
      if (up > total) out.add(up);
      if (out.length >= 4) break;
    }
    return out.toList()..sort();
  }

  Future<void> _send() async {
    final given = _givenPesewas;
    if (given == null || given < widget.totalPesewas) {
      setState(() => _error = 'Enter the cash the customer gave you.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final receipt = await widget.pay(cediString(given));
      if (mounted) Navigator.of(context).pop(receipt);
    } catch (e) {
      widget.onRefused(e);
      if (!mounted) return;
      AzamanHaptics.warn();
      setState(() {
        _sending = false;
        _error = tillRefusal(
          e,
          fallback: 'The sale was not recorded. Try again.',
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final ink = colors.textPrimary;
    final given = _givenPesewas;
    final change = given == null ? null : given - widget.totalPesewas;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        18,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Cash', style: AzText.titleL.copyWith(color: ink)),
          const SizedBox(height: 4),
          Text(
            'Total ${cediLabel(cediString(widget.totalPesewas))}',
            key: const ValueKey('till-cash-total'),
            style: AzText.body.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: 14),
          TextField(
            key: const ValueKey('till-cash-given'),
            controller: _given,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
            ],
            cursorColor: ink,
            style: AzText.titleL.copyWith(color: ink),
            onSubmitted: (_) => _send(),
            decoration: InputDecoration(
              labelText: 'Cash given',
              prefixText: 'GH₵ ',
              prefixStyle: AzText.titleL.copyWith(color: ink),
              labelStyle: TextStyle(color: colors.textSecondary),
              floatingLabelStyle: TextStyle(color: ink),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: colors.divider),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: ink, width: 2),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in _quick)
                ActionChip(
                  key: ValueKey('till-cash-quick-$p'),
                  label: Text(
                    p == widget.totalPesewas
                        ? 'Exact'
                        : cediLabel(cediString(p)),
                  ),
                  labelStyle: AzText.bodyS.copyWith(
                    color: ink,
                    fontWeight: FontWeight.w600,
                  ),
                  backgroundColor: colors.softSurface,
                  side: BorderSide.none,
                  shape: const StadiumBorder(),
                  onPressed: () => _given.text = cediString(p),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Change',
                  style: AzText.title.copyWith(color: colors.textSecondary),
                ),
              ),
              Text(
                change == null || change < 0
                    ? '—'
                    : cediLabel(cediString(change)),
                key: const ValueKey('till-cash-change'),
                style: AzText.titleL.copyWith(color: ink),
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              key: const ValueKey('till-cash-error'),
              style: AzText.bodyS.copyWith(color: colors.danger),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            height: 52,
            child: FilledButton(
              key: const ValueKey('till-cash-confirm'),
              onPressed: _sending || change == null || change < 0
                  ? null
                  : _send,
              style: FilledButton.styleFrom(
                backgroundColor: ink,
                foregroundColor: colors.surface,
                disabledBackgroundColor: ink.withValues(alpha: 0.3),
                shape: const StadiumBorder(),
              ),
              child: Text(_sending ? 'Recording…' : 'Take the cash'),
            ),
          ),
        ],
      ),
    );
  }
}

// ── RECEIPT ──────────────────────────────────────────────────────────────────

class TillReceiptSheet extends ConsumerWidget {
  const TillReceiptSheet({super.key, required this.receipt});
  final TillReceipt receipt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final ink = colors.textPrimary;
    final soft = colors.textSecondary;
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
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(HugeIconsStroke.checkmarkCircle02, color: ink, size: 26),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    receipt.paidBy != null
                        ? 'Paid by ${receipt.paidBy}'
                        : receipt.isCash
                        ? 'Paid in cash'
                        : 'Paid with Azaman',
                    key: const ValueKey('till-receipt-title'),
                    style: AzText.titleL.copyWith(color: ink),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              receipt.orderRef,
              key: const ValueKey('till-receipt-ref'),
              style: AzText.bodyS.copyWith(color: soft),
            ),
            const SizedBox(height: 12),
            for (final l in receipt.lines)
              row('${l.quantity} × ${l.name}', cediLabel(l.lineTotalGhs)),
            Divider(color: colors.divider, height: 18),
            if (receipt.taxGhs != null) row('Tax', cediLabel(receipt.taxGhs)),
            row(
              'Total',
              cediLabel(receipt.totalGhs),
              key: const ValueKey('till-receipt-total'),
              strong: true,
            ),
            if (receipt.isCash) ...[
              row('Cash given', cediLabel(receipt.cashGivenGhs)),
              row(
                'Change',
                cediLabel(receipt.changeGhs),
                key: const ValueKey('till-receipt-change'),
                strong: true,
              ),
            ],
            const SizedBox(height: 16),
            SizedBox(
              height: 52,
              child: FilledButton(
                key: const ValueKey('till-new-sale'),
                onPressed: () => Navigator.of(context).pop(),
                style: FilledButton.styleFrom(
                  backgroundColor: ink,
                  foregroundColor: colors.surface,
                  shape: const StadiumBorder(),
                ),
                child: const Text('New sale'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── AZAMAN QR ────────────────────────────────────────────────────────────────

sealed class TillQrOutcome {
  const TillQrOutcome();
}

class TillQrPaid extends TillQrOutcome {
  const TillQrPaid(this.sale);
  final TillQrSale sale;
}

class TillQrRenew extends TillQrOutcome {
  const TillQrRenew();
}

class TillQrCancelled extends TillQrOutcome {
  const TillQrCancelled();
}

/// The QR the customer scans, full screen. Asks the server every [poll]
/// whether it was paid.
class TillQrPage extends ConsumerStatefulWidget {
  const TillQrPage({
    super.key,
    required this.sale,
    required this.api,
    this.storeName,
    this.poll = const Duration(seconds: 2),
    this.now,
  });

  final TillQrSale sale;
  final ShopTillApi api;
  final String? storeName;
  final Duration poll;
  final DateTime Function()? now;

  @override
  ConsumerState<TillQrPage> createState() => _TillQrPageState();
}

class _TillQrPageState extends ConsumerState<TillQrPage> {
  late TillQrSale _sale = widget.sale;
  Timer? _poll;
  Timer? _tick;
  bool _asking = false;
  bool _cancelling = false;

  DateTime _now() => (widget.now ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    if (widget.poll > Duration.zero) {
      _poll = Timer.periodic(widget.poll, (_) => _check());
    }
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _sale.isWaiting) setState(() {});
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  void _stop() {
    _poll?.cancel();
    _tick?.cancel();
  }

  Future<void> _check() async {
    if (_asking || !_sale.isWaiting) return;
    _asking = true;
    try {
      final next = await widget.api.qrSale(_sale.id);
      if (!mounted) return;
      _show(next);
    } catch (_) {
      // A missed read is asked again on the next beat.
    } finally {
      _asking = false;
    }
  }

  void _show(TillQrSale next) {
    final wasWaiting = _sale.isWaiting;
    setState(() => _sale = next.withQrText(_sale.qrText));
    if (!next.isWaiting) _stop();
    if (wasWaiting && next.isPaid) {
      AzamanHaptics.success();
      HapticFeedback.heavyImpact();
    }
  }

  Future<void> _cancel() async {
    if (_cancelling) return;
    setState(() => _cancelling = true);
    try {
      final next = await widget.api.cancelQrSale(_sale.id);
      if (!mounted) return;
      if (next.isPaid) {
        // Paid a moment before the cancel: the sale stands.
        setState(() => _cancelling = false);
        _show(next);
        return;
      }
      _stop();
      Navigator.of(context).pop(const TillQrCancelled());
    } catch (e) {
      if (!mounted) return;
      setState(() => _cancelling = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tillRefusal(e, fallback: 'The sale could not be cancelled.'),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final ink = colors.textPrimary;
    final soft = colors.textSecondary;
    final sale = _sale;
    final left = sale.expiresAt?.difference(_now());
    final Widget body;
    if (sale.isPaid) {
      body = _Result(
        key: const ValueKey('till-qr-paid'),
        icon: HugeIconsStroke.checkmarkCircle02,
        title: sale.customerName == null
            ? 'Paid'
            : 'Paid by ${sale.customerName}',
        detail: '${cediLabel(sale.amountGhs)} · ${sale.orderRef}',
        primary: (
          'Receipt',
          const ValueKey('till-qr-done'),
          () {
            Navigator.of(context).pop(TillQrPaid(sale));
          },
        ),
      );
    } else if (sale.isExpired || sale.isCancelled) {
      body = _Result(
        key: const ValueKey('till-qr-expired'),
        icon: HugeIconsStroke.cancel01,
        title: sale.isExpired
            ? 'This QR has expired'
            : 'This sale was cancelled',
        detail: 'Nothing was paid. Make a new QR for the same items.',
        primary: (
          'New QR',
          const ValueKey('till-qr-renew'),
          () {
            Navigator.of(context).pop(const TillQrRenew());
          },
        ),
        secondary: (
          'Back to the sale',
          const ValueKey('till-qr-back'),
          () {
            Navigator.of(context).pop(const TillQrCancelled());
          },
        ),
      );
    } else {
      body = Column(
        key: const ValueKey('till-qr-waiting'),
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.storeName != null)
            Text(widget.storeName!, style: AzText.body.copyWith(color: soft)),
          const SizedBox(height: 4),
          Text(
            cediLabel(sale.amountGhs),
            key: const ValueKey('till-qr-amount'),
            style: AzText.display.copyWith(color: ink, fontSize: 36),
          ),
          const SizedBox(height: 18),
          Container(
            key: const ValueKey('till-qr-code'),
            padding: const EdgeInsets.all(18),
            decoration: ShapeDecoration(
              // A QR reads best dark on white, in both modes.
              color: Colors.white,
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(48),
              ),
            ),
            child: sale.qrText == null
                ? const SizedBox(width: 220, height: 220)
                : QrImageView(
                    data: sale.qrText!,
                    version: QrVersions.auto,
                    errorCorrectionLevel: QrErrorCorrectLevel.M,
                    size: 220,
                    padding: EdgeInsets.zero,
                    eyeStyle: const QrEyeStyle(
                      eyeShape: QrEyeShape.square,
                      color: Color(0xFF111111),
                    ),
                    dataModuleStyle: const QrDataModuleStyle(
                      dataModuleShape: QrDataModuleShape.square,
                      color: Color(0xFF111111),
                    ),
                  ),
          ),
          const SizedBox(height: 18),
          Text(
            'Scan with the Azaman app to pay',
            style: AzText.title.copyWith(color: ink),
          ),
          const SizedBox(height: 4),
          Text(
            left == null
                ? sale.orderRef
                : '${sale.orderRef} · expires in ${tillCountdown(left)}',
            key: const ValueKey('till-qr-countdown'),
            style: AzText.bodyS.copyWith(color: soft),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(strokeWidth: 1.6, color: soft),
              ),
              const SizedBox(width: 8),
              Text(
                'Waiting for the payment',
                style: AzText.bodyS.copyWith(color: soft),
              ),
            ],
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: OutlinedButton(
              key: const ValueKey('till-qr-cancel'),
              onPressed: _cancelling ? null : _cancel,
              style: OutlinedButton.styleFrom(
                foregroundColor: ink,
                side: BorderSide(color: ink),
                shape: const StadiumBorder(),
              ),
              child: Text(_cancelling ? 'Cancelling…' : 'Cancel'),
            ),
          ),
        ],
      );
    }
    return PopScope(
      canPop: !sale.isWaiting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancel();
      },
      child: Scaffold(
        backgroundColor: colors.surface,
        appBar: AppBar(
          backgroundColor: colors.surface,
          foregroundColor: ink,
          elevation: 0,
          automaticallyImplyLeading: false,
          title: Text('Azaman QR', style: AzText.title.copyWith(color: ink)),
        ),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              child: body,
            ),
          ),
        ),
      ),
    );
  }
}

class _Result extends ConsumerWidget {
  const _Result({
    super.key,
    required this.icon,
    required this.title,
    required this.detail,
    required this.primary,
    this.secondary,
  });

  final IconData icon;
  final String title;
  final String detail;
  final (String, Key, VoidCallback) primary;
  final (String, Key, VoidCallback)? secondary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final ink = colors.textPrimary;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 72, color: ink),
        const SizedBox(height: 14),
        Text(
          title,
          textAlign: TextAlign.center,
          style: AzText.titleXl.copyWith(color: ink),
        ),
        const SizedBox(height: 6),
        Text(
          detail,
          textAlign: TextAlign.center,
          style: AzText.body.copyWith(color: colors.textSecondary),
        ),
        const SizedBox(height: 28),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: FilledButton(
            key: primary.$2,
            onPressed: primary.$3,
            style: FilledButton.styleFrom(
              backgroundColor: ink,
              foregroundColor: colors.surface,
              shape: const StadiumBorder(),
            ),
            child: Text(primary.$1),
          ),
        ),
        if (secondary != null) ...[
          const SizedBox(height: 8),
          TextButton(
            key: secondary!.$2,
            onPressed: secondary!.$3,
            style: TextButton.styleFrom(foregroundColor: ink),
            child: Text(secondary!.$1),
          ),
        ],
      ],
    );
  }
}

// ── SETTINGS ─────────────────────────────────────────────────────────────────

/// The store's own cash and QR switches, and what Azaman allows.
class TillSettingsSheet extends ConsumerStatefulWidget {
  const TillSettingsSheet({super.key});

  @override
  ConsumerState<TillSettingsSheet> createState() => _TillSettingsSheetState();
}

class _TillSettingsSheetState extends ConsumerState<TillSettingsSheet> {
  TillSettings? _saved;
  bool _saving = false;
  String? _error;

  Future<void> _set({bool? cash, bool? qr}) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final next = await ref
          .read(shopTillApiProvider)
          .saveSettings(cash: cash, qr: qr);
      if (!mounted) return;
      AzamanHaptics.toggle();
      setState(() {
        _saved = next;
        _saving = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = tillRefusal(e, fallback: 'The setting was not saved.');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final ink = colors.textPrimary;
    final soft = colors.textSecondary;
    final loaded = ref.watch(tillSettingsProvider);
    final s = _saved ?? loaded.asData?.value;
    Widget toggle({
      required Key key,
      required String title,
      required bool value,
      required bool allowed,
      required String offNote,
      required ValueChanged<bool> onChanged,
    }) => SwitchListTile(
      key: key,
      contentPadding: EdgeInsets.zero,
      value: allowed && value,
      onChanged: allowed && !_saving ? onChanged : null,
      activeThumbColor: colors.surface,
      activeTrackColor: ink,
      title: Text(title, style: AzText.title.copyWith(color: ink)),
      subtitle: Text(
        allowed ? (value ? 'On' : 'Off') : offNote,
        style: AzText.bodyS.copyWith(color: soft),
      ),
    );
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Till settings', style: AzText.titleL.copyWith(color: ink)),
            const SizedBox(height: 4),
            Text(
              'How this store takes payment at the counter.',
              style: AzText.bodyS.copyWith(color: soft),
            ),
            const SizedBox(height: 10),
            if (s == null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: loaded.hasError
                    ? Text(
                        tillRefusal(
                          loaded.error!,
                          fallback: 'The settings did not load.',
                        ),
                        key: const ValueKey('till-settings-error'),
                        style: AzText.body.copyWith(color: soft),
                      )
                    : const Center(child: CircularProgressIndicator()),
              )
            else ...[
              toggle(
                key: const ValueKey('till-settings-cash'),
                title: 'Cash',
                value: s.cash,
                allowed: s.cashAllowed,
                offNote:
                    'Azaman does not allow cash at the till for this store yet.',
                onChanged: (v) => _set(cash: v),
              ),
              toggle(
                key: const ValueKey('till-settings-qr'),
                title: 'Azaman QR',
                value: s.qr,
                allowed: s.qrAllowed,
                offNote:
                    'Azaman QR at the till is not switched on by Azaman yet.',
                onChanged: (v) => _set(qr: v),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 6),
              Text(_error!, style: AzText.bodyS.copyWith(color: colors.danger)),
            ],
          ],
        ),
      ),
    );
  }
}

// ── THE CAMERA ───────────────────────────────────────────────────────────────

/// Keeps one held-up barcode from adding itself many times: the same code
/// is taken again only after [sameGap], any code only after [anyGap].
class TillScanDebouncer {
  TillScanDebouncer({
    this.sameGap = const Duration(milliseconds: 1500),
    this.anyGap = const Duration(milliseconds: 350),
  });

  final Duration sameGap;
  final Duration anyGap;
  String? _last;
  DateTime? _at;

  bool accept(String code, DateTime now) {
    final at = _at;
    if (at != null) {
      final gap = now.difference(at);
      if (gap < anyGap) return false;
      if (code == _last && gap < sameGap) return false;
    }
    _last = code;
    _at = now;
    return true;
  }
}

/// The camera, reading barcodes until Done. Each read adds one item.
class TillScanPage extends StatefulWidget {
  const TillScanPage({super.key, required this.onCode});
  final TillCodeHandler onCode;

  @override
  State<TillScanPage> createState() => _TillScanPageState();
}

class _TillScanPageState extends State<TillScanPage> {
  final _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
    formats: const [
      BarcodeFormat.ean13,
      BarcodeFormat.ean8,
      BarcodeFormat.upcA,
      BarcodeFormat.upcE,
      BarcodeFormat.code128,
      BarcodeFormat.qrCode,
    ],
  );
  final _debounce = TillScanDebouncer();
  bool _looking = false;
  int _added = 0;
  ({bool added, String message})? _last;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    final code = capture.barcodes.firstOrNull?.rawValue?.trim();
    if (code == null || code.isEmpty || _looking) return;
    if (!_debounce.accept(code, DateTime.now())) return;
    _looking = true;
    try {
      final result = await widget.onCode(code);
      if (!mounted) return;
      setState(() {
        _last = result;
        if (result.added) _added++;
      });
    } finally {
      _looking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final last = _last;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Scan items'),
        actions: [
          IconButton(
            tooltip: 'Torch',
            onPressed: () => _controller.toggleTorch(),
            icon: const Icon(Icons.bolt_outlined),
          ),
          TextButton(
            key: const ValueKey('till-scan-done'),
            onPressed: () => Navigator.of(context).pop(),
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            child: const Text('Done'),
          ),
        ],
      ),
      body: Stack(
        children: [
          MobileScanner(controller: _controller, onDetect: _onDetect),
          Positioned(
            left: 16,
            right: 16,
            bottom: 32,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: ShapeDecoration(
                color: Colors.black.withValues(alpha: 0.72),
                shape: ContinuousRectangleBorder(
                  borderRadius: BorderRadius.circular(32),
                ),
              ),
              child: Text(
                last == null
                    ? 'Point the camera at a barcode. Each scan adds one.'
                    : '${last.message}${_added > 0 ? ' · $_added scanned' : ''}',
                key: const ValueKey('till-scan-note'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: last == null || last.added
                      ? Colors.white
                      : const Color(0xFFFFB4A8),
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
