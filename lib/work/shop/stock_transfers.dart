import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/work/shop/shop_data.dart';
import 'package:azaman/work/shop/stock_overview.dart';
import 'package:azaman/work/shop/stock_transfer_data.dart';
import 'package:azaman/work/shop/stock_transfer_recovery.dart';
import 'package:azaman/work/shop/till_branch.dart';
import 'package:azaman/work/shop/till_scan_page.dart';
import 'package:azaman/work/shop/work_stock_history.dart';
import 'package:azaman/work/shop/work_stock_tab.dart';
import 'package:azaman/work/shop/work_till_tab.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef _Scope = TransferScope;

final transferScannerProvider =
    Provider<Future<String?> Function(BuildContext)>(
      (_) =>
          (context) => scanStockBarcode(context, title: 'Scan one unit'),
    );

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
    .family<TransferBoard, String>((ref, store) async {
      // A new grant can cover different outlets with the same store rights.
      ref.watch(staffAccessProvider);
      final scope = ref.watch(_scope(store));
      if (scope == null) {
        throw StateError('Select a shop with stock permissions.');
      }
      final recovery = ref.watch(transferRecoveryProvider(scope));
      final board = await StockTransferApi(
        ref.watch(apiClientProvider),
        store,
      ).load();
      await recovery.load();
      recovery.visible(board);
      return board;
    });

// Only the signed-in worker at the reviewed branch can explicitly retry.
// Loading the board or restoring a saved request never sends a transfer.
typedef _Attempt = ({TransferOrder order, bool busy});
final _sending = StateProvider.family<Set<TransferOrder>, _Scope>(
  (ref, key) => const <TransferOrder>{},
);

_Attempt? _visibleAttempt(
  Set<TransferOrder> sending,
  TransferRecovery recovery,
  TransferBoard board,
) {
  for (final order in sending) {
    if (order.visibleOn(board)) return (order: order, busy: true);
  }
  final restored = recovery.visible(board);
  return restored == null ? null : (order: restored, busy: false);
}

final _submit = Provider.family<Future<String?> Function(TransferOrder), _Scope>((
  ref,
  scope,
) {
  var disposed = false;
  ref.onDispose(() => disposed = true);
  return (order) async {
    final store = scope.store;
    if (scope != ref.read(_scope(store))) return null;
    final snapshot = ref.read(stockTransfersProvider(store));
    final board = snapshot.asData?.value;
    if (snapshot.isLoading || board == null || !order.visibleOn(board)) {
      return null;
    }
    final sending = ref.read(_sending(scope).notifier);
    final recovery = ref.read(transferRecoveryProvider(scope));
    final last = _visibleAttempt(sending.state, recovery, board);
    if (last != null &&
        (last.busy || last.order.requestId != order.requestId)) {
      return null;
    }
    final grant = ref.read(staffAccessProvider).asData?.value;
    final client = ref.read(apiClientProvider);
    sending.state = {...sending.state, order};
    Future<bool> retire() async {
      try {
        await recovery.retire(order);
        return true;
      } catch (_) {
        return false;
      }
    }

    try {
      try {
        await recovery.prepare(order);
      } catch (_) {
        return 'Transfer not sent. Check secure storage and try again.';
      }
      // An account, grant or board can be replaced while storage is busy.
      if (disposed ||
          scope != ref.read(_scope(store)) ||
          !identical(grant, ref.read(staffAccessProvider).asData?.value) ||
          !identical(client, ref.read(apiClientProvider)) ||
          ref.read(stockTransfersProvider(store)).isLoading ||
          ref.read(stockTransfersProvider(store)).asData?.value != board) {
        if (last == null) await retire();
        return null;
      }
      final BranchTransfer saved;
      try {
        saved = await StockTransferApi(client, store).submit(order);
      } catch (error) {
        if (error is! ApiException ||
            !const {400, 401, 403, 404, 409}.contains(error.statusCode)) {
          return null;
        }
        final denied = ApiClient.sessionRefusedBy(error.statusCode);
        if (!denied || last == null) await retire();
        if (disposed) return null;
        ref.invalidate(stockTransfersProvider(store));
        if (denied) ref.invalidate(staffAccessProvider);
        return 'Transfer not confirmed. Check branch access and the latest quantities.';
      }
      final cleared = await retire();
      if (disposed) return null;
      ref.invalidate(stockTransfersProvider(store));
      ref.invalidate(lowStockProvider(store));
      ref.invalidate(stockOverviewProvider(store));
      ref.invalidate(
        workShelfProvider((bizId: scope.profile, workplaceId: store)),
      );
      for (final kind in StockHistoryKind.values) {
        ref.invalidate(stockHistoryProvider((workplaceId: store, kind: kind)));
      }
      if (!cleared) {
        return 'Transfer confirmed. Check device storage before leaving.';
      }
      return '${saved.state} · ${saved.remaining} in transit';
    } finally {
      if (!disposed) sending.state = {...sending.state}..remove(order);
    }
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
  final _units = TextEditingController();
  final _serials = TextEditingController();
  bool _scanning = false;
  String? _scanError;

  @override
  void dispose() {
    _units.dispose();
    _serials.dispose();
    super.dispose();
  }

  void _resetUnits() {
    _units.clear();
    _serials.clear();
    qty = 0;
    _scanError = null;
  }

  bool at(String location) =>
      widget.scope.branch == null || location == widget.scope.branch;

  // Index once per board rather than scanning the entire catalogue for
  // each SKU on every quantity keystroke.
  late final origins = _origins();
  // Both branches share the barcode. At the physical branch where the worker
  // is counting, it must identify exactly the row on this transfer.
  late final _byCode = _indexCodes();
  Map<(String, String), BranchStock?> _indexCodes() {
    final codes = <(String, String), BranchStock?>{};
    for (final item in widget.board.products) {
      final key = (item.locationId, item.barcode);
      codes[key] = codes.containsKey(key) ? null : item;
    }
    return codes;
  }

  BranchStock? _countedItem() {
    final line = prior;
    if (line == null) {
      final item = source;
      if (item == null || _byCode[(item.locationId, item.barcode)] != item) {
        return null;
      }
      return item;
    }
    final receiving = action == TransferAction.receive;
    final location = receiving ? line.toId : line.fromId;
    final item = _byCode[(location, line.barcode)];
    if (item == null ||
        item.id != (receiving ? line.toProductId : line.fromProductId) ||
        item.sku != (receiving ? line.toSku : line.fromSku) ||
        item.group != line.sizeGroup ||
        (line.size == null
            ? item.sizes.isNotEmpty
            : !item.sizes.containsKey(line.size))) {
      return null;
    }
    return item;
  }

  Future<void> _scan(BranchStock item, int limit) async {
    final scope = widget.scope;
    final board = widget.board;
    final draft = (action, source, destination, size, prior, qty);
    bool current() =>
        mounted &&
        ModalRoute.of(context)?.isCurrent == true &&
        scope == ref.read(_scope(scope.store)) &&
        board == ref.read(stockTransfersProvider(scope.store)).asData?.value &&
        _visibleAttempt(
              ref.read(_sending(scope)),
              ref.read(transferRecoveryProvider(scope)),
              board,
            ) ==
            null &&
        draft == (action, source, destination, size, prior, qty) &&
        review == null;
    if (_scanning || qty >= limit || qty >= 1000000 || !current()) return;
    setState(() {
      _scanning = true;
      _scanError = null;
    });
    try {
      final code = await ref.read(transferScannerProvider)(context);
      if (!current() || code == null) return;
      if (code != item.barcode) {
        _scanError = 'That barcode does not match. The count stayed the same.';
        return;
      }
      qty++;
      final next = qty.toString();
      _units.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
    } catch (_) {
      if (current()) _scanError = 'Could not scan. Count the units by hand.';
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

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
      _resetUnits();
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
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    final scope = widget.scope;
    final snapshot = ref.read(stockTransfersProvider(scope.store));
    if (snapshot.isLoading || snapshot.asData?.value != widget.board) return;
    final attempt = _visibleAttempt(
      ref.read(_sending(scope)),
      ref.read(transferRecoveryProvider(scope)),
      widget.board,
    );
    if (order.requestId != (attempt?.order ?? review)?.requestId) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final result = await ref.read(_submit(scope))(order);
    if (!mounted ||
        ModalRoute.of(context)?.isCurrent != true ||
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
      onChanged: _scanning
          ? null
          : (item) {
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
    final attempt = _visibleAttempt(
      ref.watch(_sending(widget.scope)),
      ref.watch(transferRecoveryProvider(widget.scope)),
      widget.board,
    );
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
        if (order.serialNumbers.isNotEmpty)
          Text('Serial numbers checked · ${order.serialNumbers.length}'),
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
    final item = _countedItem();
    final chosenSize = line?.size ?? size;
    final showSerials =
        line?.serialsRequired ??
        (from?.serialsAllowed == true && to?.serialsAllowed == true);
    final numbers = showSerials
        ? transferSerialLines(_serials.text)
        : const <String>[];
    final serialError = line?.serialsRequired == true || numbers.isNotEmpty
        ? transferSerialError(numbers, qty)
        : null;
    final canReview =
        serialError == null &&
        !_scanning &&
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
            _resetUnits();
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
              _resetUnits();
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
                _resetUnits();
              },
            ),
          if (limit > 0) Text('$limit available'),
        ],
      ],
      if (line != null || (to != null && limit > 0)) ...[
        TextField(
          key: ValueKey((from, to, size, line)),
          controller: _units,
          readOnly: _scanning,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Units'),
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(7),
          ],
          onChanged: (v) => setState(() {
            qty = int.tryParse(v) ?? 0;
            _scanError = null;
          }),
        ),
        if (qty > limit || qty > 1000000)
          const Text('Enter an available quantity up to 1,000,000.'),
        if (showSerials) ...[
          TextField(
            key: const ValueKey('transfer-serials'),
            controller: _serials,
            readOnly: _scanning,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            smartDashesType: SmartDashesType.disabled,
            smartQuotesType: SmartQuotesType.disabled,
            minLines: 2,
            maxLines: 4,
            keyboardType: TextInputType.multiline,
            decoration: InputDecoration(
              labelText: line == null ? 'Serials (optional)' : 'Serials',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const Text(
            'Check each physical item. Enter one serial per line, up to 100 units.',
          ),
          if (serialError != null && numbers.isNotEmpty)
            Semantics(liveRegion: true, child: Text(serialError)),
        ],
        if (item != null) ...[
          Text(
            chosenSize == null
                ? 'One unit per scan · ${item.barcode}'
                : 'Check size $chosenSize on each label · ${item.barcode}',
          ),
          button(
            'Scan one unit',
            _scanning || qty >= limit || qty >= 1000000
                ? null
                : () => _scan(item, limit),
            quiet: true,
          ),
          if (_scanError != null)
            Semantics(liveRegion: true, child: Text(_scanError!)),
        ] else
          const Text(
            'Check the SKU and count by hand. The barcode is unclear.',
          ),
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
                          serialNumbers: numbers,
                        )
                      : TransferOrder.action(
                          line,
                          action!,
                          qty,
                          serialNumbers: numbers,
                        );
                }),
        ),
      ],
      button('Cancel', _scanning ? null : () => start(null), quiet: true),
    ]);
  }
}
