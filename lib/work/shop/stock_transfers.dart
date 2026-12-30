import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/work/shop/shop_data.dart';
import 'package:azaman/work/shop/stock_overview.dart';
import 'package:azaman/work/shop/stock_transfer_data.dart';
import 'package:azaman/work/shop/till_branch.dart';
import 'package:azaman/work/shop/work_stock_history.dart';
import 'package:azaman/work/shop/work_stock_tab.dart';
import 'package:azaman/work/shop/work_till_tab.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef _Scope = ({String user, String profile, String store, String? branch});

final _scope = Provider.autoDispose.family<_Scope?, String>((ref, store) {
  final session = ref.watch(
    authProvider.select(
      (a) => (
        a.user?.id,
        a.user?.token.isNotEmpty == true && !a.sessionUnconfirmed,
      ),
    ),
  );
  final rights = ref.watch(staffAccessProvider);
  final branch = ref.watch(tillBranchProvider(store));
  final workplace = ref.watch(workBusinessIdProvider);
  final access = rights.asData?.value;
  if (session.$1 == null ||
      !session.$2 ||
      workplace != store ||
      rights.isLoading ||
      rights.hasError ||
      branch.isLoading ||
      branch.hasError ||
      access == null ||
      !access.canViewStock ||
      !access.canCountStock ||
      access.business.category != 'RETAIL' ||
      access.business.id != store) {
    return null;
  }
  return (
    user: session.$1!,
    store: store,
    profile: access.business.bizId,
    branch: branch.asData?.value,
  );
});

final stockTransfersProvider = FutureProvider.autoDispose
    .family<TransferBoard, String>((ref, store) {
      if (ref.watch(_scope(store)) == null) {
        throw StateError('Select a shop with stock permissions.');
      }
      return StockTransferApi(ref.watch(apiClientProvider), store).load();
    });

// Hold an uncertain write in memory across station switches. Only this worker
// at this branch can explicitly retry the exact action. Never resend on load.
typedef _Attempt = ({TransferOrder order, bool busy});
final _attempt = StateProvider.family<_Attempt?, _Scope>((ref, key) => null);
final _submit = Provider.family<Future<String?> Function(TransferOrder), _Scope>((
  ref,
  scope,
) {
  var disposed = false;
  ref.onDispose(() => disposed = true);
  return (order) async {
    final store = scope.store;
    final pending = ref.read(_attempt(scope).notifier);
    final last = ref.read(_attempt(scope));
    if (scope != ref.read(_scope(store)) ||
        (last != null && (last.busy || last.order != order))) {
      return null;
    }
    pending.state = (order: order, busy: true);
    BranchTransfer saved;
    try {
      saved = await StockTransferApi(
        ref.read(apiClientProvider),
        store,
      ).submit(order);
    } catch (error) {
      if (disposed) return null;
      if (error is ApiException &&
          const {400, 403, 404, 409}.contains(error.statusCode)) {
        pending.state = null;
        ref.invalidate(stockTransfersProvider(store));
        if (error.statusCode == 403) ref.invalidate(staffAccessProvider);
        return 'Transfer not confirmed. Check branch access and the latest quantities.';
      }
      pending.state = (order: order, busy: false);
      return null;
    }
    if (disposed) return null;
    pending.state = null;
    ref.invalidate(stockTransfersProvider(store));
    ref.invalidate(lowStockProvider(store));
    ref.invalidate(stockOverviewProvider(store));
    ref.invalidate(
      workShelfProvider((bizId: scope.profile, workplaceId: store)),
    );
    for (final kind in StockHistoryKind.values) {
      ref.invalidate(stockHistoryProvider((workplaceId: store, kind: kind)));
    }
    return '${saved.state} · ${saved.remaining} in transit';
  };
});

class WorkStockTransfers extends ConsumerWidget {
  const WorkStockTransfers({
    super.key,
    required this.store,
    required this.tone,
  });
  final String store;
  final WorkTone tone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = ref.watch(_scope(store));
    if (scope == null) {
      return const Text('Check your shop and stock permissions.');
    }
    final board = ref.watch(stockTransfersProvider(store));
    if (board.isLoading) return const AzLoadingRows(rows: 2);
    final data = board.asData?.value;
    if (data == null) {
      return WorkButton(
        label: 'Retry transfers',
        tone: tone,
        onTap: () => ref.invalidate(stockTransfersProvider(store)),
      );
    }
    return _Editor(
      key: ValueKey((scope, data)),
      scope: scope,
      board: data,
      tone: tone,
    );
  }
}

class _Editor extends ConsumerStatefulWidget {
  const _Editor({
    super.key,
    required this.scope,
    required this.board,
    required this.tone,
  });
  final _Scope scope;
  final TransferBoard board;
  final WorkTone tone;
  @override
  ConsumerState<_Editor> createState() => _EditorState();
}

class _EditorState extends ConsumerState<_Editor> {
  TransferAction? action;
  BranchStock? source, destination;
  BranchTransfer? prior;
  String? size;
  int qty = 0;
  TransferOrder? review;
  bool at(String location) =>
      widget.scope.branch == null || location == widget.scope.branch;

  // Index once per board rather than scanning the entire catalogue for
  // each SKU on every quantity keystroke.
  late final origins = _origins();
  List<BranchStock> _origins() {
    final products = widget.board.products;
    final index = <String, List<BranchStock>>{};
    for (final product in products) {
      (index[product.barcode] ??= []).add(product);
    }
    return products
        .where(
          (p) =>
              at(p.locationId) &&
              p.stock > 0 &&
              (p.sizes.isEmpty || p.sizes.values.any((left) => left > 0)) &&
              index[p.barcode]!.any(p.matches),
        )
        .toList();
  }

  void start(TransferAction? next, [BranchTransfer? item]) {
    setState(() {
      action = next;
      prior = item;
      review = null;
      source = destination = null;
      qty = 0;
      size = null;
    });
  }

  Widget button(String label, VoidCallback? tap, {bool quiet = false}) =>
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: WorkButton(
          label: label,
          onTap: tap,
          tone: widget.tone,
          kind: quiet ? WorkButtonKind.quiet : WorkButtonKind.primary,
        ),
      );

  Future<void> confirm(TransferOrder order) async {
    final scope = widget.scope;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final result = await ref.read(_submit(scope))(order);
    if (!mounted ||
        messenger?.mounted != true ||
        result == null ||
        ref.read(_scope(scope.store)) != scope) {
      return;
    }
    messenger!.showSnackBar(azMessage(result));
  }

  Widget choose<T extends Object>(
    String label,
    T? value,
    Iterable<T> choices,
    String Function(T) name,
    ValueChanged<T> change,
  ) {
    return DropdownButton<T>(
      key: ValueKey(label),
      value: value,
      isExpanded: true,
      itemHeight: null,
      hint: Text(label),
      items: [
        for (final item in choices)
          DropdownMenuItem(
            value: item,
            child: Text(
              name(item),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (item) {
        if (mounted && item != null) setState(() => change(item));
      },
    );
  }

  Widget column(List<Widget> children) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: children,
  );

  @override
  Widget build(BuildContext context) {
    final attempt = ref.watch(_attempt(widget.scope));
    final order = attempt?.order ?? review;
    final heading = Theme.of(context).textTheme.titleMedium;
    if (order != null) {
      final busy = attempt?.busy == true;
      return column([
        Text(
          '${order.action.label} ${order.quantity} × ${order.title}',
          style: heading,
        ),
        Text(order.route),
        Text(switch (order.action) {
          TransferAction.dispatch =>
            'These units leave the shelf until received or returned.',
          TransferAction.receive =>
            'Confirm only units that arrived at ${order.prior!.to}.',
          TransferAction.sendBack =>
            'Confirm only units physically back at ${order.prior!.from}.',
        }),
        if (attempt != null && !busy)
          const Text(
            'Result unknown. Retry this same transfer to check it safely.',
          ),
        button(
          busy
              ? 'Checking…'
              : attempt != null
              ? 'Retry transfer'
              : 'Confirm ${order.action.label.toLowerCase()}',
          busy ? null : () => confirm(order),
        ),
        if (attempt == null) button('Cancel', () => start(null), quiet: true),
      ]);
    }
    final products = widget.board.products;
    if (action == null) {
      final history = widget.board.transfers
          .where((t) => at(t.fromId) || at(t.toId))
          .toList();
      return column([
        button('New transfer', () => start(TransferAction.dispatch)),
        const SizedBox(height: 14),
        Text('Open and recent transfers', style: heading),
        if (history.isEmpty) const Text('No transfers here yet.'),
        for (final t in history) ...[
          const Divider(height: 24),
          Text([t.name, ?t.size].join(' · '), style: heading),
          Text('${t.from} (${t.fromSku}) → ${t.to} (${t.toSku})'),
          Text(
            '${MaterialLocalizations.of(context).formatShortDate(t.created)} · ${TimeOfDay.fromDateTime(t.created).format(context)}',
          ),
          Text('${t.state} · ${t.remaining} in transit'),
          Text(
            '${t.sent} sent · ${t.received} received · ${t.returned} returned',
          ),
          if (t.remaining > 0 && at(t.toId))
            button('Receive', () => start(TransferAction.receive, t)),
          if (t.remaining > 0 && at(t.fromId))
            button(
              'Return',
              () => start(TransferAction.sendBack, t),
              quiet: true,
            ),
        ],
      ]);
    }
    final from = source;
    final to = destination;
    final line = prior;
    final limit = line?.remaining ?? from?.available(size) ?? 0;
    final canReview =
        (line != null || (from != null && to != null)) &&
        qty > 0 &&
        qty <= limit &&
        qty <= 1000000;
    return column([
      Text(action!.label, style: heading),
      if (line != null) ...[
        Text([line.name, ?line.size].join(' · ')),
        Text('${line.from} → ${line.to}'),
        Text('$limit in transit'),
      ] else if (origins.isEmpty)
        const Text(
          'Match the same barcode and sizes at two branches with separate SKUs. The sending branch needs available stock.',
        )
      else ...[
        choose(
          'From branch and item',
          from,
          origins,
          (p) => '${p.location} · ${p.name} (${p.sku})',
          (p) {
            source = p;
            destination = null;
            size = null;
            qty = 0;
          },
        ),
        if (from != null) ...[
          choose(
            'To branch',
            to,
            products.where(from.matches),
            (p) => '${p.location} · ${p.name} (${p.sku})',
            (p) {
              destination = p;
              qty = 0;
            },
          ),
          if (from.sizes.isNotEmpty)
            choose(
              'Size',
              size,
              from.sizes.keys.where((s) => from.available(s) > 0),
              (s) => '$s · ${from.available(s)} left',
              (s) {
                size = s;
                qty = 0;
              },
            ),
          if (limit > 0) Text('$limit available'),
        ],
      ],
      if (line != null || (to != null && limit > 0)) ...[
        TextField(
          key: ValueKey((from, to, size, line)),
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Units'),
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(7),
          ],
          onChanged: (v) => setState(() => qty = int.tryParse(v) ?? 0),
        ),
        if (qty > limit || qty > 1000000)
          const Text('Enter an available quantity up to 1,000,000.'),
        button(
          'Review',
          !canReview
              ? null
              : () => setState(() {
                  review = line == null
                      ? TransferOrder.dispatch(
                          from!,
                          to!,
                          quantity: qty,
                          size: size,
                        )
                      : TransferOrder.action(line, action!, qty);
                }),
        ),
      ],
      button('Cancel', () => start(null), quiet: true),
    ]);
  }
}
