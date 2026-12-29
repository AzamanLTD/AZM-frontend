// lib/work/shop/work_stock_tab.dart
// =============================================================================
// STOCK (Work mode, Shop): what is running low, counting a product, and what
// has moved (work_stock_history.dart).
// Approved mock: 02-shop.png, screen 3.
//
// Benchmarks: Lightspeed Retail (low-stock filter) and Shopify POS (the
// inventory stepper).
//
// Reads GET /business-os/retail/low-stock (retail.view). A count is applied with
// PATCH /business-os/retail/products/:id/barcode (retail.manage); without that
// right the count goes to a manager as a request (PROPOSED route, see
// shop_data.dart) and says it has not been applied. A product nobody has
// counted shows "—", never 0.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:azaman/services/api_client.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/work/shop/shop_data.dart';
import 'package:azaman/work/shop/till_branch.dart';
import 'package:azaman/work/shop/stock_overview.dart';
import 'package:azaman/work/shop/stock_transfers.dart';
import 'package:azaman/work/shop/work_stock_history.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/az_choice.dart';

final lowStockProvider = FutureProvider.autoDispose
    .family<List<StockItem>, String?>(
      (ref, workplaceId) =>
          ref.watch(tillServiceProvider(workplaceId)).lowStock(),
    );

enum _StockView { low, all, count, history, transfers }

class WorkStockTab extends ConsumerStatefulWidget {
  const WorkStockTab({
    super.key,
    required this.tone,
    this.demo = false,
    this.canLookup = true,
    required this.canCount,
    this.workplaceId,
  });
  final WorkTone tone;

  /// The store whose stock this is (BusinessProfile.id).
  final String? workplaceId;

  /// retail.manage: may apply a count. Others send it to a manager.
  final bool demo, canLookup;
  final bool canCount;

  @override
  ConsumerState<WorkStockTab> createState() => _WorkStockTabState();
}

class _WorkStockTabState extends ConsumerState<WorkStockTab> {
  _StockView _view = _StockView.low;
  final _code = TextEditingController();
  String? _problem;
  StockItem? _found;
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  int _lookupVersion = 0;
  void _clearLookup() {
    _lookupVersion++;
    _found = null;
    _problem = null;
    _busy = false;
  }

  Future<void> _find() async {
    final code = _code.text.trim();
    if (code.isEmpty || _busy) return;
    final store = widget.workplaceId;
    final branch = ref.read(tillBranchProvider(store));
    if (!widget.demo &&
        store != null &&
        (branch.isLoading || branch.hasError)) {
      setState(() => _problem = 'Check the branch and try again.');
      return;
    }
    final current = ++_lookupVersion;
    bool active() =>
        mounted && current == _lookupVersion && widget.workplaceId == store;
    final exact = code.toLowerCase().startsWith('sku:');
    final text = exact ? code.substring(4).trim() : code;
    if (text.isEmpty) return;
    setState(() {
      _busy = true;
      _problem = null;
      _found = null;
    });
    try {
      final item = await ref
          .read(tillServiceProvider(widget.workplaceId))
          .lookup(
            text,
            locationId: widget.demo ? null : branch.asData?.value,
            exactSku: exact,
          );
      if (!active()) return;
      setState(() {
        _found = item;
        _problem = item == null
            ? 'No product in this store has the code $code.'
            : null;
      });
    } catch (e) {
      if (active()) setState(() => _problem = tillErrorText(e));
    } finally {
      if (active()) setState(() => _busy = false);
    }
  }

  Future<void> _adjust(StockItem item) async {
    final store = widget.workplaceId;
    final demo = widget.demo;
    final version = _lookupVersion;
    final account = demo ? null : ref.read(authProvider).user?.id;
    // A modal has its own route and can outlive the station underneath.
    bool matches() {
      if (!mounted || widget.workplaceId != store || widget.demo != demo) {
        return false;
      }
      if (demo) return true;
      if (version != _lookupVersion) return false;
      if (account == null || ref.read(authProvider).user?.id != account) {
        return false;
      }
      final rights = ref.read(staffAccessProvider);
      final access = rights.asData?.value;
      return !rights.isLoading &&
          !rights.hasError &&
          access != null &&
          access.business.id == store &&
          access.canViewStock &&
          access.canCountStock &&
          widget.canCount;
    }

    // A restored grant must not revive a draft from an earlier session.
    var expired = false;
    bool stillCurrent() {
      if (!expired && !matches()) expired = true;
      return !expired;
    }

    final service = ref.read(tillServiceProvider(store));
    final saved = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SingleChildScrollView(
        child: _CountSheet(
          item: item,
          service: service,
          tone: widget.tone,
          canCount: widget.canCount,
          demo: demo,
          stillCurrent: stillCurrent,
        ),
      ),
    );
    if (!mounted || !stillCurrent()) return;
    ref.invalidate(lowStockProvider(store));
    if (saved != null) {
      setState(() => _found = null);
      ScaffoldMessenger.of(context).showSnackBar(azMessage(saved));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final low = ref.watch(lowStockProvider(widget.workplaceId));
    final lowCount = low.valueOrNull?.length;

    // A right taken away while a view is open falls back to the low list.
    final canCountHere = widget.canLookup && (widget.canCount || widget.demo);
    // The demo store keeps no history, so it offers none.
    final canSeeHistory = !widget.demo;
    final canSeeAll = !widget.demo && widget.workplaceId != null;
    final canTransfer = canSeeAll && widget.canCount;
    final view = switch (_view) {
      _StockView.transfers when !canTransfer => _StockView.low,
      _StockView.all when !canSeeAll => _StockView.low,
      _StockView.count when !canCountHere => _StockView.low,
      _StockView.history when !canSeeHistory => _StockView.low,
      _ => _view,
    };

    if (view == _StockView.count &&
        !widget.demo &&
        widget.workplaceId != null) {
      ref.listen(
        tillBranchProvider(widget.workplaceId),
        (_, _) => setState(_clearLookup),
      );
      ref.listen(
        authProvider.select((a) => a.user?.id),
        (_, _) => setState(_clearLookup),
      );
    }

    Widget seg(String label, _StockView v) {
      final on = view == v;
      return Expanded(
        child: AzChoice(
          selected: on,
          child: GestureDetector(
            key: ValueKey('stock-seg-${label.split(' ').first.toLowerCase()}'),
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() {
              if (_view != v) _clearLookup();
              _view = v;
            }),
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on ? widget.tone.seed : Colors.transparent,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: on ? Colors.white : colors.textSecondary,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: colors.border),
          ),
          child: LayoutBuilder(
            builder: (context, bounds) {
              final choices = [
                seg('Low ${lowCount ?? '—'}', _StockView.low),
                if (canSeeAll) seg('All stock', _StockView.all),
                if (canCountHere) seg('Count', _StockView.count),
                if (canSeeHistory) seg('History', _StockView.history),
                if (canTransfer) seg('Transfers', _StockView.transfers),
              ];
              final width = MediaQuery.textScalerOf(context).scale(14) * 5.5;
              if (bounds.maxWidth >= choices.length * width ||
                  choices.length <= 2) {
                return Row(children: choices);
              }
              return Column(
                children: [
                  for (var i = 0; i < choices.length; i += 2)
                    Row(children: choices.skip(i).take(2).toList()),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        if (view == _StockView.transfers)
          WorkStockTransfers(store: widget.workplaceId!, tone: widget.tone)
        else if (view == _StockView.all)
          WorkStockOverview(store: widget.workplaceId!)
        else if (view == _StockView.history)
          WorkStockHistory(tone: widget.tone, workplaceId: widget.workplaceId)
        else if (view == _StockView.low) ...[
          if (low.isLoading && !low.hasValue)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: AzLoadingRows(rows: 3),
            )
          else if (low.hasError && !low.hasValue)
            const WorkNote(
              kind: WorkNoteKind.warning,
              icon: HugeIconsStroke.wifiDisconnected01,
              text: 'Stock could not be read. Nothing is shown as counted.',
            )
          else if ((low.valueOrNull ?? const []).isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: Text(
                  'Nothing is running low',
                  style: TextStyle(color: colors.textSecondary),
                ),
              ),
            )
          else
            for (final p in low.valueOrNull!)
              _StockRow(
                key: ValueKey('stock-row-${p.id}'),
                item: p,
                onTap: widget.canCount || widget.demo ? () => _adjust(p) : null,
              ),
        ] else ...[
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('stock-code'),
                  controller: _code,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _find(),
                  onChanged: (_) => setState(_clearLookup),
                  style: TextStyle(color: colors.textPrimary),
                  decoration: InputDecoration(
                    hintText: 'Barcode or SKU of the product',
                    filled: true,
                    fillColor: colors.surface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 52,
                height: 52,
                child: Material(
                  color: widget.tone.seed,
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    key: const ValueKey('stock-find'),
                    borderRadius: BorderRadius.circular(16),
                    onTap: _busy ? null : _find,
                    child: const Icon(
                      HugeIconsStroke.search01,
                      semanticLabel: 'Find in stock',
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_problem != null)
            Text(
              _problem!,
              key: const ValueKey('stock-problem'),
              style: const TextStyle(color: Color(0xFFC0392B)),
            ),
          if (_found != null)
            _StockRow(
              key: const ValueKey('stock-found'),
              item: _found!,
              onTap: () => _adjust(_found!),
            ),
        ],
      ],
    );
  }
}

class _StockRow extends ConsumerWidget {
  const _StockRow({super.key, required this.item, required this.onTap});
  final StockItem item;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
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
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                StockPhoto(url: item.photoUrl),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.name,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                      Text(
                        item.stock == null
                            ? 'Not counted yet'
                            : item.threshold == null
                            ? 'Reorder level not set'
                            : 'Reorder at ${item.threshold}',
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        item.reservationLabel,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                if (item.low)
                  Container(
                    margin: const EdgeInsets.only(right: 10),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFBE3E0),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Text(
                      'Low',
                      style: TextStyle(
                        color: Color(0xFFB03A2E),
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                      ),
                    ),
                  ),
                Text(
                  item.stock == null ? '—' : '${item.stock}',
                  key: ValueKey('stock-qty-${item.id}'),
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w900,
                    fontSize: 20,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CountSheet extends ConsumerStatefulWidget {
  const _CountSheet({
    required this.item,
    required this.service,
    required this.tone,
    required this.canCount,
    required this.demo,
    required this.stillCurrent,
  });
  final StockItem item;

  /// The store the product was read from, kept while this is open.
  final TillService service;
  final WorkTone tone;
  final bool canCount;
  final bool demo;
  final bool Function() stillCurrent;

  @override
  ConsumerState<_CountSheet> createState() => _CountSheetState();
}

class _CountSheetState extends ConsumerState<_CountSheet> {
  late final _units = TextEditingController(
    text: widget.item.stock?.toString() ?? '',
  );
  int? get _count => int.tryParse(_units.text);
  static const _max = 1000000;
  void _step(int change) {
    final n = (_count ?? 0) + change;
    if (_busy || n < 0 || n > _max) return;
    setState(() => _units.text = n.toString());
  }

  @override
  void dispose() {
    _units.dispose();
    super.dispose();
  }

  bool _busy = false;
  String? _problem;

  Future<void> _save() async {
    final n = _count;
    if (_busy || n == null || n > _max || n < 0) return;
    if (!widget.stillCurrent()) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    final svc = widget.service;
    try {
      if (widget.canCount) {
        final saved = await svc.setCount(
          widget.item.id,
          n,
          expectedStockQty: widget.item.stock,
        );
        if (mounted && widget.stillCurrent()) {
          HapticFeedback.mediumImpact();
          Navigator.of(
            context,
          ).pop('${widget.item.name}: ${saved.stock ?? '—'} saved');
        }
      } else {
        await svc.sendCount(widget.item.id, n);
        if (mounted) {
          Navigator.of(context).pop(
            'Count of $n sent to a manager. The stock changes when they apply it.',
          );
        }
      }
    } catch (e) {
      if (!mounted || !widget.stillCurrent()) return;
      if (e is ApiException && e.code == 'STOCK_COUNT_CHANGED') {
        Navigator.of(
          context,
        ).pop('Stock changed. Check the item and count again.');
        return;
      }
      setState(
        () => _problem = e is ApiException && e.statusCode < 500
            ? e.message
            : 'Count unconfirmed. Check stock before trying again.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    if (!widget.demo) {
      ref.watch(authProvider.select((auth) => auth.user?.id));
      ref.watch(staffAccessProvider);
      if (!widget.stillCurrent()) {
        return Material(
          color: colors.background,
          child: SafeArea(
            top: false,
            child: TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Access changed. Close and reopen Stock.'),
            ),
          ),
        );
      }
    }
    Widget step(IconData icon, String key, VoidCallback f) => SizedBox(
      width: 52,
      height: 52,
      child: OutlinedButton(
        key: ValueKey(key),
        onPressed: _busy ? null : f,
        style: OutlinedButton.styleFrom(
          padding: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        child: Icon(icon, color: colors.textPrimary),
      ),
    );
    return Container(
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        20 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Adjust ${widget.item.name}',
            style: TextStyle(
              color: colors.textPrimary,
              fontWeight: FontWeight.w800,
              fontSize: 18,
            ),
          ),
          Text(
            widget.item.reservationLabel,
            style: TextStyle(
              color: colors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Count only units available to sell. Leave out items set aside for orders.',
            style: TextStyle(color: colors.textSecondary),
          ),
          if (widget.item.stock == null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Not counted yet. Count the shelf, then enter the number.',
                style: TextStyle(color: colors.textSecondary, fontSize: 13.5),
              ),
            ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              step(HugeIconsStroke.minusSign, 'count-minus', () => _step(-1)),
              Expanded(
                child: TextField(
                  key: const ValueKey('count-value'),
                  controller: _units,
                  enabled: !_busy,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    TextInputFormatter.withFunction(
                      (old, next) =>
                          RegExp(r'^[0-9]*$').hasMatch(next.text) ? next : old,
                    ),
                  ],
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Units',
                    hintText: '\u2014',
                    errorText:
                        _units.text.isNotEmpty &&
                            (_count == null || _count! > _max)
                        ? 'Up to 1,000,000'
                        : null,
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 30,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              step(HugeIconsStroke.plusSign, 'count-plus', () => _step(1)),
            ],
          ),
          const SizedBox(height: 16),
          WorkButton(
            key: const ValueKey('count-save'),
            label: _busy
                ? 'Sending…'
                : widget.canCount
                ? 'Save count'
                : 'Send count to manager',
            tone: widget.tone,
            onTap: _busy || _count == null || _count! > _max ? null : _save,
          ),
          if (_problem != null) ...[
            const SizedBox(height: 10),
            Text(
              _problem!,
              key: const ValueKey('count-problem'),
              style: const TextStyle(color: Color(0xFFC0392B)),
            ),
          ],
        ],
      ),
    );
  }
}
