// lib/work/shop/work_stock_history.dart
// =============================================================================
// STOCK HISTORY (Work mode, Shop): what was sold, delivered and counted at this
// store, newest first, with the product's picture and how many units moved.
//
// Benchmark: Shopify's inventory history and Lightspeed Retail's stock log (one
// list, the reason first, the figure before and after).
//
// Reads GET /business-os/retail/stock-movements (retail.view) for the store on
// screen. It says only what the server can prove: a sale of a product nobody
// counts still shows its units, with a note that no figure changed, and an
// unknown change is "—", never 0. No money and no customer is shown.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/work/shop/shop_data.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:azaman/widgets/az_loading.dart';

/// The first page of one store's history, by kind.
typedef StockHistoryKey = ({String? workplaceId, StockHistoryKind kind});

final stockHistoryProvider = FutureProvider.autoDispose
    .family<StockMovementPage, StockHistoryKey>(
      (ref, key) => ref
          .watch(tillServiceProvider(key.workplaceId))
          .stockMovements(kind: key.kind),
    );

/// "+24 units", "−1 unit", "No change"; "—" when the server does not know.
String unitsText(int? change) {
  if (change == null) return '—';
  if (change == 0) return 'No change';
  final n = change.abs();
  return '${change > 0 ? '+' : '−'}$n ${n == 1 ? 'unit' : 'units'}';
}

/// What the line did to the product's own figure; null when the units say all.
String? stockNote(StockMovementLine l) => switch (l.effect) {
  'NOT_TRACKED' => 'Not counted, so no stock figure changed',
  'NOT_LINKED' => 'Not tied to a product, so no stock figure changed',
  'APPLIED' =>
    l.after != null
        ? 'Stock ${l.before ?? '—'} → ${l.after}'
        : l.before != null
        ? 'Stock ${l.before} → no longer counted'
        : null,
  _ => 'Effect on the stock figure not recorded',
};

String _historyErrorText(Object e) {
  if (e is ApiException && e.statusCode == 401) {
    return 'Sign in again to see stock history.';
  }
  if (e is ApiException && e.statusCode == 403) {
    return 'Your role cannot see this store’s stock history.';
  }
  if (e is ApiException && e.statusCode == 404) {
    return 'This store’s server does not keep a stock history yet.';
  }
  return 'Stock history could not be read.';
}

const _months = [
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

String _when(DateTime? at) {
  if (at == null) return '—';
  final t = at.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.day} ${_months[t.month - 1]}, ${two(t.hour)}:${two(t.minute)}';
}

/// A product's picture, or a package when it has none.
class StockPhoto extends ConsumerWidget {
  const StockPhoto({super.key, required this.url, this.size = 44});
  final String? url;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    return ClipPath(
      clipper: ShapeBorderClipper(
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(size * 0.6),
        ),
      ),
      child: Container(
        width: size,
        height: size,
        color: colors.background,
        alignment: Alignment.center,
        child: url == null
            ? Icon(HugeIconsStroke.package, color: colors.textSecondary)
            : AzamanNetworkImage(imageUrl: url, width: size, height: size),
      ),
    );
  }
}

class WorkStockHistory extends ConsumerStatefulWidget {
  const WorkStockHistory({super.key, required this.tone, this.workplaceId});
  final WorkTone tone;

  /// The store whose history this is (BusinessProfile.id).
  final String? workplaceId;

  @override
  ConsumerState<WorkStockHistory> createState() => _WorkStockHistoryState();
}

class _WorkStockHistoryState extends ConsumerState<WorkStockHistory> {
  StockHistoryKind _kind = StockHistoryKind.all;

  /// Pages after the first, which belong to exactly that first page.
  StockMovementPage? _first;
  List<StockMovement> _older = const [];
  String? _cursor;
  bool _busy = false;
  String? _problem;
  ApiException? _denial;

  void _startFrom(StockMovementPage? first) {
    _first = first;
    _denial = null;
    _older = const [];
    _cursor = first?.nextCursor;
    _busy = false;
    _problem = null;
  }

  Future<void> _more() async {
    final cursor = _cursor;
    final first = _first;
    if (cursor == null || _busy) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      final page = await ref
          .read(tillServiceProvider(widget.workplaceId))
          .stockMovements(kind: _kind, cursor: cursor);
      // The list was refreshed or changed meanwhile: these rows are not its.
      if (!mounted || !identical(first, _first)) return;
      setState(() {
        _older = [..._older, ...page.movements];
        _cursor = page.nextCursor;
        _busy = false;
      });
    } catch (e) {
      if (!mounted || !identical(first, _first)) return;
      setState(() {
        _busy = false;
        if (e is ApiException && ApiClient.sessionRefusedBy(e.statusCode)) {
          // A failed access check applies to the whole history. A retry must
          // start at the first page and cannot reuse this account's cursor.
          _denial = e;
          _older = const [];
          _cursor = null;
        } else {
          _problem = 'Older movements could not be read. Try again.';
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final key = (workplaceId: widget.workplaceId, kind: _kind);
    final page = ref.watch(stockHistoryProvider(key));
    final first = page.isLoading ? null : page.asData?.value;
    if (!identical(first, _first)) _startFrom(first);
    final error = _denial ?? page.error;
    final rows = [...?first?.movements, ..._older];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final kind in StockHistoryKind.values)
              _KindPill(
                key: ValueKey('stock-history-${kind.name}'),
                label: kind.label,
                on: kind == _kind,
                tone: widget.tone,
                onTap: () => setState(() => _kind = kind),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          'Quantities are single units, not packs.',
          style: TextStyle(color: colors.textSecondary, fontSize: 13),
        ),
        const SizedBox(height: 12),
        if (page.isLoading && first == null)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: AzLoadingRows(rows: 3),
          )
        else if (error != null) ...[
          WorkNote(
            key: const ValueKey('stock-history-problem'),
            kind: WorkNoteKind.warning,
            icon: HugeIconsStroke.wifiDisconnected01,
            text: _historyErrorText(error),
          ),
          const SizedBox(height: 10),
          WorkButton(
            key: const ValueKey('stock-history-retry'),
            label: 'Try again',
            kind: WorkButtonKind.quiet,
            onTap: () => ref.invalidate(stockHistoryProvider(key)),
          ),
        ] else if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 28),
            child: Center(
              child: Text(
                'Nothing has moved yet',
                style: TextStyle(color: colors.textSecondary),
              ),
            ),
          )
        else ...[
          for (final m in rows)
            _MovementCard(key: ValueKey('stock-move-${m.id}'), movement: m),
          if (_problem != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                _problem!,
                key: const ValueKey('stock-history-more-problem'),
                style: const TextStyle(color: Color(0xFFC0392B)),
              ),
            ),
          if (_cursor != null)
            WorkButton(
              key: const ValueKey('stock-history-more'),
              label: _busy ? 'Loading…' : 'Show older',
              kind: WorkButtonKind.quiet,
              onTap: _busy ? null : _more,
            ),
        ],
      ],
    );
  }
}

class _KindPill extends ConsumerWidget {
  const _KindPill({
    super.key,
    required this.label,
    required this.on,
    required this.tone,
    required this.onTap,
  });
  final String label;
  final bool on;
  final WorkTone tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    return Semantics(
      button: true,
      selected: on,
      child: Material(
        color: on ? tone.seed : colors.surface,
        shape: StadiumBorder(
          side: BorderSide(color: on ? tone.seed : colors.border),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Text(
              label,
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
}

(String, IconData) _wordsFor(StockMovement m) => switch (m.kind) {
  'SALE_TILL' => ('Sold at the till', HugeIconsStroke.store01),
  'SALE_APP' => (
    m.held ? 'Held for an app order' : 'Sold in the app',
    HugeIconsStroke.shoppingBag01,
  ),
  'ORDER_RETURN' => (
    'App order ended, units released',
    HugeIconsStroke.refresh,
  ),
  'RECEIPT' => ('Received from supplier', HugeIconsStroke.deliveryTruck01),
  'COUNT' => ('Stock count', HugeIconsStroke.package),
  'ADJUST' => switch (m.transferKind) {
    'DISPATCH' => ('Sent to another branch', HugeIconsStroke.deliveryTruck01),
    'RECEIVE' => ('Received from another branch', HugeIconsStroke.package),
    'RETURN' => ('Returned to sending branch', HugeIconsStroke.refresh),
    _ => ('Figure corrected', HugeIconsStroke.pencilEdit01),
  },
  _ => ('Stock moved', HugeIconsStroke.package),
};

class _MovementCard extends ConsumerWidget {
  const _MovementCard({super.key, required this.movement});
  final StockMovement movement;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final m = movement;
    final (title, icon) = _wordsFor(m);
    final more = m.lineCount - m.lines.length;
    final muted = TextStyle(color: colors.textSecondary, fontSize: 13);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: ShapeDecoration(
        color: colors.surface,
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(28),
          side: BorderSide(color: colors.border),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: colors.textSecondary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            [
              _when(m.at),
              ?m.ref,
              ?m.supplier,
              if (m.by != null) 'by ${m.by}',
              if (m.held) 'not paid yet',
            ].join(' · '),
            style: muted,
          ),
          for (final l in m.lines) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                StockPhoto(url: l.photoUrl),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l.name ?? 'Product no longer listed',
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                      if (m.kind == 'RECEIPT' && l.packs != null)
                        Text(l.packs!, style: muted),
                      if (m.kind == 'RECEIPT')
                        for (final detail in l.batchNotes)
                          Text(detail, style: muted),
                      if (stockNote(l) case final note?)
                        Text(note, style: muted),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  unitsText(l.change),
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ],
          if (more > 0) ...[
            const SizedBox(height: 10),
            Text(
              'and $more more ${more == 1 ? 'line' : 'lines'}',
              style: muted,
            ),
          ],
        ],
      ),
    );
  }
}
