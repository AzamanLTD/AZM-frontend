// lib/work/shop/work_till_tab.dart
// =============================================================================
// TILL (Work mode, Shop): the phone as the till. Approved mock: 02-shop.png,
// screens 1 and 2.
//
// Benchmarks: Shopify POS (tile grid, persistent basket, one big Charge
// button), Square POS (search plus scan, tender screen) and local wallet apps
// (the wait state of a Mobile Money prompt).
//
// Money rules: cedis only, no USDC. A sale is "Paid" only after the server
// says so. A cash sale is recorded, never moved by Azaman. A payment prompt
// shows as waiting, in amber, until the customer approves it.
// =============================================================================

import 'package:azaman/assistant/assistant_routes.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/work/shop/shop_data.dart';
import 'package:azaman/services/api_client.dart' show ApiException;
import 'package:azaman/work/work_ui.dart';
import 'package:azaman/widgets/az_loading.dart';

final workShelfProvider = FutureProvider.autoDispose
    .family<List<TillProduct>, ({String bizId, String? workplaceId})>(
      (ref, store) =>
          ref.watch(tillServiceProvider(store.workplaceId)).shelf(store.bizId),
    );

class WorkTillTab extends ConsumerStatefulWidget {
  const WorkTillTab({
    super.key,
    required this.tone,
    required this.bizId,
    this.workplaceId,
    this.demo = false,
    this.scanner,
    this.takeaway = false,
    this.poll = const Duration(seconds: 2),
  });

  final bool demo;
  final bool takeaway;
  final WorkTone tone;

  /// The store's public id (BIZ-…), for the shelf read.
  final String bizId;

  /// The same store's BusinessProfile.id, for the lookups and the sale.
  final String? workplaceId;

  /// Replaces the camera page (tests): returns the code read.
  final Future<String?> Function(BuildContext context)? scanner;
  final Duration poll;

  @override
  ConsumerState<WorkTillTab> createState() => _WorkTillTabState();
}

class _WorkTillTabState extends ConsumerState<WorkTillTab> {
  final _search = TextEditingController();
  static const _batch = 24;
  int _visible = _batch;
  String _lastSearch = '';

  @override
  void initState() {
    super.initState();
    // Also reset after a scan clears the controller programmatically.
    _search.addListener(() {
      if (_lastSearch != _search.text) {
        _lastSearch = _search.text;
        _visible = _batch;
      }
    });
  }
  String? _note;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _say(String? text) {
    if (mounted) setState(() => _note = text);
  }

  void _add(TillProduct p) {
    final ok = ref.read(tillCartProvider(widget.workplaceId).notifier).add(p);
    if (ok) {
      HapticFeedback.selectionClick();
      _say(null);
    } else if (p.soldOut) {
      _say('${p.name} is sold out.');
    } else if (p.pesewas == null) {
      _say('${p.name} has no cedi price yet, so it cannot be sold here.');
    } else {
      _say('That is all the shelf has of ${p.name}.');
    }
  }

  /// A barcode or SKU: ask the server which product it is, then find it on
  /// the shelf. Words filter the tiles instead.
  Future<void> _lookup(String code, List<TillProduct> shelf) async {
    final text = code.trim();
    if (text.isEmpty) return;
    if (!RegExp(r'^[0-9A-Za-z-]{5,}$').hasMatch(text) ||
        RegExp(r'^[A-Za-z]+$').hasMatch(text)) {
      return;
    }
    try {
      final found = await ref
          .read(tillServiceProvider(widget.workplaceId))
          .lookup(text);
      if (!mounted) return;
      if (found == null) {
        _say('No product in this store has the code $text.');
        return;
      }
      final p = shelf.where((p) => p.id == found.id).firstOrNull;
      if (p == null) {
        _say(
          '${found.name} is not on the shelf list, so it cannot be sold here.',
        );
        return;
      }
      _add(p);
      _search.clear();
      setState(() {});
    } catch (e) {
      _say(tillErrorText(e));
    }
  }

  Future<void> _scan(List<TillProduct> shelf) async {
    final code =
        await (widget.scanner?.call(context) ??
            Navigator.of(context).push<String>(
              MaterialPageRoute(builder: (_) => const _BarcodeScanPage()),
            ));
    if (code != null && mounted) await _lookup(code, shelf);
  }

  Future<void> _charge() async {
    final store = widget.workplaceId;
    final cart = ref.read(tillCartProvider(store));
    if (cart.isEmpty) return;
    final service = ref.read(tillServiceProvider(store));
    final done = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _TenderSheet(
        demo: widget.demo,
        tone: widget.tone,
        service: service,
        cart: cart,
        poll: widget.poll,
      ),
    );
    if (done == true && mounted) {
      ref.read(tillCartProvider(store).notifier).clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final shelf = ref.watch(
      workShelfProvider((bizId: widget.bizId, workplaceId: widget.workplaceId)),
    );
    final cart = ref.watch(tillCartProvider(widget.workplaceId));
    final words = _search.text.trim().toLowerCase();

    final tiles = shelf.valueOrNull ?? const <TillProduct>[];
    final shown = words.isEmpty
        ? tiles
        : [
            for (final p in tiles)
              if (p.name.toLowerCase().contains(words)) p,
          ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Container(
                height: 52,
                padding: const EdgeInsets.only(left: 14),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: colors.border),
                ),
                child: Row(
                  children: [
                    Icon(
                      HugeIconsStroke.search01,
                      size: 20,
                      color: colors.textSecondary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        key: const ValueKey('till-search'),
                        controller: _search,
                        textInputAction: TextInputAction.search,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 15,
                        ),
                        decoration: InputDecoration(
                          hintText: widget.takeaway
                              ? 'Search the menu'
                              : 'Search or type a barcode',
                          hintStyle: TextStyle(color: colors.textSecondary),
                          border: InputBorder.none,
                          isDense: true,
                        ),
                        onChanged: (_) => setState(() {}),
                        onSubmitted: widget.takeaway
                            ? null
                            : (v) => _lookup(v, tiles),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (!widget.takeaway) const SizedBox(width: 10),
            // Icon-only, so it carries its own spoken name and a tooltip.
            if (!widget.takeaway)
              Semantics(
                button: true,
                label: 'Scan a barcode',
                excludeSemantics: true,
                onTap: () => _scan(tiles),
                child: Tooltip(
                  message: 'Scan a barcode',
                  child: SizedBox(
                    width: 52,
                    height: 52,
                    child: Material(
                      color: widget.tone.seed,
                      borderRadius: BorderRadius.circular(16),
                      child: InkWell(
                        key: const ValueKey('till-scan'),
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => _scan(tiles),
                        child: const Icon(
                          HugeIconsStroke.qrCode,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (_note != null) ...[
          const SizedBox(height: 10),
          WorkNote(
            key: const ValueKey('till-note'),
            kind: WorkNoteKind.warning,
            icon: HugeIconsStroke.alert02,
            text: _note!,
          ),
        ],
        const SizedBox(height: 14),
        if (shelf.isLoading && !shelf.hasValue)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: AzLoadingRows(rows: 3),
          )
        else if (shelf.hasError && !shelf.hasValue)
          const WorkNote(
            kind: WorkNoteKind.warning,
            icon: HugeIconsStroke.wifiDisconnected01,
            text: 'The shelf could not be read. Pull down to try again.',
          )
        else if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: Text(
                widget.takeaway
                    ? (words.isEmpty
                          ? 'No dishes on the menu yet'
                          : 'No matching dishes')
                    : words.isEmpty
                    ? 'No products on the shelf yet'
                    : 'No product matches “$words”',
                style: TextStyle(color: colors.textSecondary),
              ),
            ),
          )
        else
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 0.95,
            children: [
              for (final p in shown.take(_visible))
                _Tile(
                  key: ValueKey('till-tile-${p.id}'),
                  product: p,
                  onTap: () => _add(p),
                ),
            ],
          ),
        const SizedBox(height: 16),
        if (shown.length > _visible)
          Center(
            child: TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => setState(() => _visible += _batch),
              child: Text('Show more ($_visible of ${shown.length})'),
            ),
          ),
        _Basket(
          cart: cart,
          onChange: ref
              .read(tillCartProvider(widget.workplaceId).notifier)
              .change,
          tone: widget.tone,
          onCharge: _charge,
        ),
      ],
    );
  }
}

class _Tile extends ConsumerWidget {
  const _Tile({super.key, required this.product, required this.onTap});
  final TillProduct product;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final p = product;
    // One spoken phrase per tile: the name, then the price or why it cannot
    // be sold. A tap on an unsellable tile still explains itself, so it stays
    // a button.
    final status = p.soldOut
        ? 'sold out'
        : p.pesewas == null
        ? 'no cedi price yet'
        : ghsText(p.pesewas);
    return Semantics(
      button: true,
      label: '${p.name}, $status',
      hint: p.sellable ? 'Adds one to the basket' : null,
      excludeSemantics: true,
      onTap: onTap,
      child: Opacity(
        opacity: p.sellable ? 1 : 0.5,
        child: Material(
          color: colors.surface,
          shape: ContinuousRectangleBorder(
            borderRadius: BorderRadius.circular(28),
            side: BorderSide(color: colors.border),
          ),
          child: InkWell(
            customBorder: ContinuousRectangleBorder(
              borderRadius: BorderRadius.circular(28),
            ),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    HugeIconsStroke.shoppingBag01,
                    size: 22,
                    color: colors.textSecondary,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    p.name,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      height: 1.15,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    p.soldOut ? 'Sold out' : ghsText(p.pesewas),
                    style: TextStyle(color: colors.textSecondary, fontSize: 12),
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

class _Basket extends ConsumerWidget {
  const _Basket({
    required this.cart,
    required this.onChange,
    required this.tone,
    required this.onCharge,
  });
  final TillCartState cart;
  final void Function(TillProduct product, int by) onChange;
  final WorkTone tone;
  final VoidCallback onCharge;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;

    // Quantity steppers: 48 point targets (the Work-mode minimum) and a
    // spoken name that says which product they change.
    Widget step(IconData icon, String key, String label, VoidCallback f) =>
        Semantics(
          button: true,
          label: label,
          excludeSemantics: true,
          onTap: f,
          child: Tooltip(
            message: label,
            child: SizedBox(
              width: kMinInteractiveDimension,
              height: kMinInteractiveDimension,
              child: InkWell(
                key: ValueKey(key),
                borderRadius: BorderRadius.circular(12),
                onTap: f,
                child: Icon(icon, size: 18, color: colors.textPrimary),
              ),
            ),
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: colors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      cart.isEmpty
                          ? 'Basket is empty'
                          : 'Basket · ${cart.count} item${cart.count == 1 ? '' : 's'}',
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  if (!cart.isEmpty)
                    Text(
                      ghsText(cart.pesewas),
                      key: const ValueKey('till-total'),
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                ],
              ),
              for (final l in cart.lines) ...[
                const SizedBox(height: 6),
                Row(
                  key: ValueKey('till-line-${l.product.id}'),
                  children: [
                    Expanded(
                      child: Text(
                        '${l.product.name} ×${l.qty}',
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    Text(
                      ghsText(l.pesewas),
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 14,
                      ),
                    ),
                    step(
                      HugeIconsStroke.minusSign,
                      'till-minus-${l.product.id}',
                      'Remove one ${l.product.name}',
                      () => onChange(l.product, -1),
                    ),
                    step(
                      HugeIconsStroke.plusSign,
                      'till-plus-${l.product.id}',
                      'Add one ${l.product.name}',
                      () => onChange(l.product, 1),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        WorkButton(
          key: const ValueKey('till-charge'),
          label: cart.isEmpty ? 'Charge' : 'Review payment',
          tone: tone,
          onTap: cart.isEmpty ? null : onCharge,
        ),
      ],
    );
  }
}

// ── Charge ──────────────────────────────────────────────────────────────────

enum _Stage { choose, cash, phone, waiting, receipt }

class _TenderSheet extends ConsumerStatefulWidget {
  final bool demo;
  const _TenderSheet({
    required this.demo,
    required this.tone,
    required this.service,
    required this.cart,
    required this.poll,
  });
  final WorkTone tone;

  /// The till of the store the basket was filled at, kept while this is open.
  final TillService service;
  final TillCartState cart;
  final Duration poll;

  @override
  ConsumerState<_TenderSheet> createState() => _TenderSheetState();
}

class _TenderSheetState extends ConsumerState<_TenderSheet> {
  late Future<({bool available, int? tax})> _cashAvailable = widget.service
      .cashTerms(widget.cart.pesewas);
  _Stage _stage = _Stage.choose;
  final _given = TextEditingController();
  final _phone = TextEditingController();
  bool _busy = false;
  String? _problem;
  PaymentIntent? _intent;
  TillReceipt? _receipt;
  Timer? _timer;

  late final String _saleKey = widget.cart.saleKey;
  int? _tax;
  int get _total =>
      _receipt?.pesewas ??
      (widget.cart.pesewas + (_stage == _Stage.cash ? _tax ?? 0 : 0));

  @override
  void dispose() {
    _timer?.cancel();
    _given.dispose();
    _phone.dispose();
    super.dispose();
  }

  int? get _givenPesewas {
    final t = _given.text.trim();
    if (t.isEmpty) return null;
    final match = RegExp(r'^(\d{1,12})(?:\.(\d{0,2}))?$').firstMatch(t);
    return match == null
        ? null
        : int.parse(match[1]! + (match[2] ?? '').padRight(2, '0'));
  }

  Future<void> _cash() async {
    final given = _givenPesewas;
    if (given == null) {
      setState(
        () => _problem = 'Enter cash in cedis with up to two decimal places.',
      );
      return;
    }
    if (given < _total) {
      setState(() => _problem = 'The cash given is less than the total.');
      return;
    }
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      // Same sale, same key: a retry never records the sale twice.
      final r = await widget.service.cash(
        lines: widget.cart.lines,
        given: given,
        key: '$_saleKey-cash',
      );
      HapticFeedback.mediumImpact();
      if (mounted) {
        setState(() {
          _receipt = r;
          _stage = _Stage.receipt;
        });
      }
    } catch (e) {
      if (mounted) {
        final refused =
            e is ApiException &&
            e.statusCode >= 400 &&
            e.statusCode < 500 &&
            e.statusCode != 408;
        setState(
          () => _problem = refused
              ? tillErrorText(e)
              : 'Sale not confirmed. Check the sales record before taking cash again. Retry this basket to recover the receipt.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _start(String method) async {
    String? phone;
    if (method == 'MOMO') {
      phone = _phone.text.replaceAll(RegExp(r'\s'), '');
      if (!RegExp(r'^0\d{9}$').hasMatch(phone)) {
        setState(
          () =>
              _problem = 'Enter the customer’s ten-digit Mobile Money number.',
        );
        return;
      }
    }
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      final i = await widget.service.startIntent(
        lines: widget.cart.lines,
        method: method,
        phone: phone,
        key: '$_saleKey-${method.toLowerCase()}',
      );
      if (!mounted) return;
      setState(() {
        _intent = i;
        _stage = _Stage.waiting;
      });
      _timer?.cancel();
      _timer = Timer.periodic(widget.poll, (_) => _poll());
    } catch (e) {
      if (mounted) setState(() => _problem = tillErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _poll() async {
    final i = _intent;
    if (i == null || !i.waiting) return;
    try {
      final next = await widget.service.intent(i.id);
      if (!mounted) return;
      if (next.paid) {
        _timer?.cancel();
        HapticFeedback.mediumImpact();
        setState(() {
          _intent = next;
          _receipt = TillReceipt(
            orderRef: next.orderRef ?? '—',
            pesewas: next.pesewas,
            method: next.method,
            lines: widget.cart.lines,
          );
          _stage = _Stage.receipt;
        });
      } else if (next.status == 'CANCELLED') {
        _timer?.cancel();
        setState(() {
          _intent = null;
          _stage = _Stage.choose;
          _problem = 'That payment was cancelled. Nothing was charged.';
        });
      }
    } catch (_) {
      // Keep waiting: a missed read is not a payment.
    }
  }

  Future<void> _cancel() async {
    final i = _intent;
    if (i == null) return;
    setState(() => _busy = true);
    try {
      await widget.service.cancelIntent(i.id);
      _timer?.cancel();
      if (mounted) {
        setState(() {
          _intent = null;
          _stage = _Stage.choose;
          _problem = 'Prompt cancelled. Nothing was charged.';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _problem = tillErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resend() async {
    final i = _intent;
    if (i == null) return;
    try {
      await widget.service.resendIntent(i.id);
      if (mounted) setState(() => _problem = 'Prompt sent again.');
    } catch (e) {
      if (mounted) setState(() => _problem = tillErrorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final tone = widget.tone;
    final receipt = _stage == _Stage.receipt;

    Widget method(String key, IconData icon, String label, VoidCallback f) =>
        Expanded(
          child: Material(
            color: colors.surface,
            shape: ContinuousRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: BorderSide(color: colors.border),
            ),
            child: InkWell(
              key: ValueKey(key),
              customBorder: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              onTap: _busy ? null : f,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Column(
                  children: [
                    Icon(icon, size: 24, color: tone.seed),
                    const SizedBox(height: 6),
                    Text(
                      label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

    Widget body;
    switch (_stage) {
      case _Stage.choose:
        if (!widget.demo) {
          body = FutureBuilder<({bool available, int? tax})>(
            future: _cashAvailable,
            builder: (context, state) {
              if (state.connectionState != ConnectionState.done) {
                return const Text('Checking this till...');
              }
              if (state.data?.available != true) {
                return Column(
                  children: [
                    Text(
                      state.hasError
                          ? 'Could not check this till.'
                          : 'Cash sales are unavailable at this till.',
                    ),
                    TextButton(
                      onPressed: () => setState(() {
                        _cashAvailable = widget.service.cashTerms(
                          widget.cart.pesewas,
                        );
                      }),
                      child: const Text('Check again'),
                    ),
                  ],
                );
              }
              return Column(
                children: [
                  Row(
                    children: [
                      method(
                        'tender-cash',
                        HugeIconsStroke.money01,
                        'Cash',
                        () => setState(() {
                          _problem = null;
                          _tax = state.data!.tax;
                          _stage = _Stage.cash;
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Record cash received at the counter. No money moves in Azaman.',
                  ),
                ],
              );
            },
          );
          break;
        }
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                method('tender-momo', HugeIconsStroke.smartPhone01, 'MoMo', () {
                  setState(() {
                    _problem = null;
                    _stage = _Stage.phone;
                  });
                }),
                const SizedBox(width: 10),
                method(
                  'tender-azaman',
                  HugeIconsStroke.qrCode,
                  'Azaman code',
                  () => _start('AZAMAN_CODE'),
                ),
                const SizedBox(width: 10),
                method('tender-cash', HugeIconsStroke.money01, 'Cash', () {
                  setState(() {
                    _problem = null;
                    _stage = _Stage.cash;
                  });
                }),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Payments are in cedis. Cash is recorded, never moved by Azaman.',
              style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
            ),
          ],
        );
      case _Stage.cash:
        final given = _givenPesewas;
        final change = given == null ? null : given - _total;
        final chips = <(String, int)>[
          if (widget.demo || _tax != null) ('Exact', _total),
          for (final n in const [10, 20, 50, 100, 200])
            if (n * 100 > _total) ('GH₵ $n', n * 100),
        ].take(4).toList();
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!widget.demo)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  _tax == null
                      ? 'Tax is unknown. The amount and change shown are before tax. Check the final change on the receipt.'
                      : 'Subtotal ${ghsText(widget.cart.pesewas)} plus tax ${ghsText(_tax)}. The receipt confirms the final amount.',
                ),
              ),
            TextField(
              key: const ValueKey('cash-given'),
              controller: _given,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() => _problem = null),
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w800,
              ),
              decoration: InputDecoration(
                labelText: 'Cash given (GH₵)',
                filled: true,
                fillColor: colors.surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in chips)
                  ActionChip(
                    key: ValueKey('cash-chip-${c.$1}'),
                    label: Text(c.$1),
                    onPressed: () => setState(() {
                      _given.text = (c.$2 / 100).toStringAsFixed(2);
                      _problem = null;
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              change == null
                  ? 'Change: —'
                  : change < 0
                  ? 'Short by ${ghsText(-change)}'
                  : 'Change: ${ghsText(change)}',
              key: const ValueKey('cash-change'),
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.w800,
                fontSize: 18,
              ),
            ),
            const SizedBox(height: 14),
            WorkButton(
              key: const ValueKey('cash-confirm'),
              label: _busy ? 'Recording…' : 'Record cash sale',
              tone: tone,
              onTap: _busy ? null : _cash,
            ),
          ],
        );
      case _Stage.phone:
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const ValueKey('momo-phone'),
              controller: _phone,
              keyboardType: TextInputType.phone,
              onChanged: (_) => setState(() => _problem = null),
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
              decoration: InputDecoration(
                labelText: 'Customer’s Mobile Money number',
                filled: true,
                fillColor: colors.surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
            const SizedBox(height: 14),
            WorkButton(
              key: const ValueKey('momo-send'),
              label: _busy ? 'Sending…' : 'Send prompt',
              tone: tone,
              onTap: _busy ? null : () => _start('MOMO'),
            ),
          ],
        );
      case _Stage.waiting:
        final i = _intent!;
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: colors.border),
              ),
              child: Row(
                children: [
                  Icon(
                    i.method == 'MOMO'
                        ? HugeIconsStroke.smartPhone01
                        : HugeIconsStroke.qrCode,
                    color: tone.seed,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      i.method == 'MOMO'
                          ? '${i.customerLabel}\nPrompt sent'
                          : 'Customer pays with their Azaman code',
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (i.method == 'AZAMAN_CODE') ...[
              const SizedBox(height: 12),
              Center(
                child: Container(
                  padding: const EdgeInsets.all(10),
                  color: Colors.white,
                  child: QrImageView(
                    key: const ValueKey('intent-qr'),
                    data: 'azaman-till:v1:${i.id}',
                    size: 150,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            const WorkNote(
              key: ValueKey('intent-waiting'),
              kind: WorkNoteKind.pending,
              icon: HugeIconsStroke.clock01,
              text: 'Waiting for the customer to approve. Not paid yet.',
            ),
            const SizedBox(height: 8),
            Text(
              'The basket is locked and “Paid” shows only after the payment provider confirms. Customer pays in cedis; there is no USDC option for staff.',
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 12.5,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: WorkButton(
                    key: const ValueKey('intent-cancel'),
                    label: 'Cancel prompt',
                    kind: WorkButtonKind.quiet,
                    onTap: _busy ? null : _cancel,
                  ),
                ),
                if (i.method == 'MOMO') ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: WorkButton(
                      key: const ValueKey('intent-resend'),
                      label: 'Resend',
                      kind: WorkButtonKind.quiet,
                      onTap: _resend,
                    ),
                  ),
                ],
              ],
            ),
          ],
        );
      case _Stage.receipt:
        final r = _receipt!;
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const WorkNote(
              key: ValueKey('intent-paid'),
              kind: WorkNoteKind.confirmed,
              icon: HugeIconsStroke.checkmarkCircle02,
              text: 'Paid. Confirmed by the server.',
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: colors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    r.orderRef,
                    key: const ValueKey('receipt-ref'),
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final l in r.lines)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${l.product.name} ×${l.qty}',
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 14,
                              ),
                            ),
                          ),
                          Text(
                            ghsText(l.pesewas),
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ),
                  const Divider(),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Total',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Text(
                        ghsText(r.pesewas ?? _total),
                        key: const ValueKey('receipt-total'),
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  if (r.tax != null) Text('Includes tax of ${ghsText(r.tax)}'),
                  if (r.cashGiven != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Cash ${ghsText(r.cashGiven)} · Change ${ghsText(r.change)}',
                      key: const ValueKey('receipt-cash'),
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13.5,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            WorkButton(
              key: const ValueKey('receipt-new'),
              label: 'New sale',
              tone: tone,
              onTap: () => Navigator.of(context).pop(true),
            ),
          ],
        );
    }

    final title = switch (_stage) {
      _Stage.choose => widget.demo ? 'Amount due' : 'Subtotal before tax',
      _Stage.cash =>
        widget.demo
            ? 'Cash'
            : _tax == null
            ? 'Cash before tax'
            : 'Estimated total with tax',
      _Stage.phone => 'Mobile Money',
      _Stage.waiting => 'Amount due',
      _Stage.receipt => 'Sale complete',
    };

    return PopScope(
      canPop: _stage != _Stage.waiting,
      child: Container(
        decoration: BoxDecoration(
          color: colors.background,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        padding: EdgeInsets.fromLTRB(
          20,
          14,
          20,
          20 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  if (!receipt && _stage != _Stage.waiting)
                    IconButton(
                      key: const ValueKey('tender-close'),
                      tooltip: _stage == _Stage.choose
                          ? 'Close, keep the basket'
                          : 'Back to payment methods',
                      onPressed: () {
                        if (_stage == _Stage.choose) {
                          Navigator.of(context).pop(false);
                        } else {
                          setState(() {
                            _stage = _Stage.choose;
                            _problem = null;
                          });
                        }
                      },
                      icon: Icon(
                        _stage == _Stage.choose
                            ? HugeIconsStroke.cancel01
                            : HugeIconsStroke.arrowLeft01,
                        color: colors.textPrimary,
                      ),
                    ),
                  const Spacer(),
                ],
              ),
              Center(
                child: Text(
                  title,
                  style: TextStyle(color: colors.textSecondary, fontSize: 13.5),
                ),
              ),
              const SizedBox(height: 4),
              Center(
                child: Text(
                  ghsText(_total),
                  key: const ValueKey('tender-total'),
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 38,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              body,
              if (_problem != null) ...[
                const SizedBox(height: 12),
                Text(
                  _problem!,
                  key: const ValueKey('tender-problem'),
                  style: const TextStyle(
                    color: Color(0xFFC0392B),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _BarcodeScanPage extends StatefulWidget {
  const _BarcodeScanPage();

  @override
  State<_BarcodeScanPage> createState() => _BarcodeScanPageState();
}

class _BarcodeScanPageState extends State<_BarcodeScanPage> with HideAssistant<_BarcodeScanPage> {
  final _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [
      BarcodeFormat.ean13,
      BarcodeFormat.ean8,
      BarcodeFormat.upcA,
      BarcodeFormat.upcE,
      BarcodeFormat.code128,
      BarcodeFormat.qrCode,
    ],
  );
  bool _done = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Scan a barcode'),
      ),
      body: MobileScanner(
        controller: _controller,
        onDetect: (capture) {
          final text = capture.barcodes.firstOrNull?.rawValue;
          if (_done || text == null || text.isEmpty) return;
          _done = true;
          HapticFeedback.mediumImpact();
          Navigator.of(context).pop(text);
        },
      ),
    );
  }
}
