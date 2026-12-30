import 'dart:convert';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/workplace_headers.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/work/shop/till_branch.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

class StockOverviewItem {
  const StockOverviewItem._(
    this.id,
    this.name,
    this.sku,
    this.available,
    this.reserved,
    this.incoming,
    this.draftIncoming,
    this.overdueIncoming,
    this.undatedIncoming,
  );

  final String id, name;
  final String? sku;
  final int? available, reserved, incoming;
  final int? draftIncoming, overdueIncoming, undatedIncoming;

  /// Drafts are already included in incoming. The delivery dates apply to
  /// submitted orders only. Missing details say nothing about timeliness.
  String? get incomingExceptions {
    final parts = [
      if (draftIncoming != null && draftIncoming! > 0)
        '$draftIncoming in draft',
      if (overdueIncoming != null && overdueIncoming! > 0)
        '$overdueIncoming overdue',
      if (undatedIncoming != null && undatedIncoming! > 0)
        '$undatedIncoming without a delivery date',
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  // A purchase still on its way is not on the shelf.
  int? get onShelf =>
      available == null || reserved == null ? null : available! + reserved!;

  factory StockOverviewItem.fromJson(Map<String, dynamic> json) {
    int? units(Object? v) {
      if (v == null) return null;
      if (v is int && v >= 0) return v;
      throw const FormatException('Invalid stock quantity.');
    }

    final id = json['id'];
    final name = json['name'];
    final sku = json['sku'];
    if (id is! String ||
        id.trim().isEmpty ||
        name is! String ||
        name.trim().isEmpty ||
        (sku != null && sku is! String)) {
      throw const FormatException('Invalid stock item.');
    }
    final incoming = units(json['incomingQty']);
    // Do not discard shelf counts for a missing or inconsistent optional
    // breakdown. Compare against the remaining quantity without summing
    // untrusted numbers, which can overflow.
    int? detail(String key) {
      final value = json[key];
      return value is int && value >= 0 ? value : null;
    }

    final draft = detail('draftIncomingQty');
    final overdue = detail('overdueIncomingQty');
    final undated = detail('undatedIncomingQty');
    final consistent =
        incoming != null &&
        (draft ?? 0) <= incoming &&
        (overdue ?? 0) <= incoming - (draft ?? 0) &&
        (undated ?? 0) <= incoming - (draft ?? 0) - (overdue ?? 0);
    return StockOverviewItem._(
      id,
      name.trim(),
      (sku as String?)?.trim(),
      units(json['stockQty']),
      units(json['reservedQty']),
      incoming,
      consistent ? draft : null,
      consistent ? overdue : null,
      consistent ? undated : null,
    );
  }
}

typedef StockOverviewPage = ({List<StockOverviewItem> items, String? next});
typedef _Search = ({String q, List<String> trail});

// Stock belongs to the whole shop. A branch change still clears the search
// and its cursor so an old response cannot appear in a new shift.
final _scope = Provider.autoDispose
    .family<({String user, String profile, String? branch})?, String>((
      ref,
      store,
    ) {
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
          access.business.id != store) {
        return null;
      }
      return (
        user: session.$1!,
        profile: access.business.bizId,
        branch: branch.asData?.value,
      );
    });

final _search = StateProvider.autoDispose.family<_Search, String>((ref, store) {
  ref.watch(_scope(store));
  return (q: '', trail: const <String>[]);
});

final stockOverviewProvider = FutureProvider.autoDispose
    .family<StockOverviewPage, String>((ref, store) async {
      if (ref.watch(_scope(store)) == null) {
        throw StateError('Check workplace access.');
      }
      final search = ref.watch(_search(store));
      final path = Uri(
        path: '/business-os/retail/stock-overview',
        queryParameters: {
          if (search.q.isNotEmpty) 'q': search.q,
          if (search.trail.isNotEmpty) 'cursor': search.trail.last,
          'limit': '25',
        },
      );
      final response = await ref
          .watch(apiClientProvider)
          .get(path.toString(), headers: workplaceHeaders(store));
      if (response.statusCode != 200) throw StateError('Stock unavailable.');
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (body is! Map<String, dynamic> ||
          body['success'] != true ||
          body['businessProfileId'] != store ||
          !body.containsKey('nextCursor')) {
        throw const FormatException('Invalid stock response.');
      }
      final rows = body['items'];
      final next = body['nextCursor'];
      if (rows is! List ||
          rows.length > 25 ||
          (next != null &&
              (next is! String ||
                  next.trim().isEmpty ||
                  rows.isEmpty ||
                  search.trail.contains(next)))) {
        throw const FormatException('Invalid stock page.');
      }
      final ids = <String>{};
      final items = <StockOverviewItem>[];
      for (final row in rows) {
        if (row is! Map<String, dynamic>) {
          throw const FormatException('Invalid row.');
        }
        final item = StockOverviewItem.fromJson(row);
        if (!ids.add(item.id)) {
          throw const FormatException('Duplicate stock item.');
        }
        items.add(item);
      }
      return (items: items, next: next as String?);
    });

class WorkStockOverview extends ConsumerWidget {
  const WorkStockOverview({super.key, required this.store});
  final String store;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = ref.watch(_scope(store));
    if (scope == null) {
      if (ref.watch(staffAccessProvider).isLoading ||
          ref.watch(tillBranchProvider(store)).isLoading) {
        return const AzLoadingRows(rows: 3);
      }
      return const WorkNote(
        kind: WorkNoteKind.warning,
        icon: HugeIconsStroke.wifiDisconnected01,
        text: 'Check your workplace and stock access, then refresh.',
      );
    }
    return _Results(key: ValueKey((store, scope)), store: store);
  }
}

class _Results extends ConsumerStatefulWidget {
  const _Results({super.key, required this.store});
  final String store;

  @override
  ConsumerState<_Results> createState() => _ResultsState();
}

class _ResultsState extends ConsumerState<_Results> {
  bool _serialMode = false;
  int _version = 0;
  bool _checking = false;
  String? _receipt;

  void _resetSerial() {
    _version++;
    _checking = false;
    _receipt = null;
  }

  Future<void> _checkSerial() async {
    if (_checking) return;
    FocusScope.of(context).unfocus();
    final number = _controller.text.replaceAll(RegExp(r'^ +| +$'), '');
    final version = ++_version;
    if (number.isEmpty ||
        number.length > 64 ||
        RegExp(r'[^\x20-\x7e]').hasMatch(number)) {
      setState(
        () => _receipt =
            'Enter one serial of 1 to 64 printable ASCII characters.',
      );
      return;
    }
    setState(() {
      _checking = true;
      _receipt = null;
    });
    const unavailable =
        'Could not verify this receipt. Check access and try again.';
    String result;
    try {
      final response = await ref.read(apiClientProvider).post(
        '/business-os/retail/serials/lookup',
        {'serialNumber': number},
        headers: workplaceHeaders(widget.store),
      );
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      final row = body is Map ? body['receipt'] : null;
      if (response.statusCode != 200 ||
          body is! Map ||
          body['success'] != true ||
          body['businessProfileId'] != widget.store ||
          row is! Map ||
          [
            'serialNumber',
            'productId',
            'productName',
            'locationId',
            'locationName',
            'poNumber',
            'receivedAt',
          ].any(
            (key) => row[key] is! String || (row[key] as String).trim().isEmpty,
          ) ||
          RegExp(r'[^\x20-\x7e]').hasMatch(row['serialNumber'] as String) ||
          (row['serialNumber'] as String).toUpperCase() !=
              number.toUpperCase()) {
        throw const FormatException('Mismatched receipt.');
      }
      final at = DateTime.parse(row['receivedAt'] as String);
      if (!at.isUtc) throw const FormatException('Unknown receipt timezone.');
      final date = at.toUtc().toIso8601String().split('T').first;
      result =
          '${row['productName']} · ${row['serialNumber']}\n'
          'Received at ${row['locationName']} on $date GMT\n'
          'Purchase order ${row['poNumber']}\n'
          'Original receipt only. The unit may have moved or sold.';
    } on ApiException catch (error) {
      result = error.statusCode == 404 && error.code == 'SERIAL_NOT_FOUND'
          ? 'No matching receipt at this shop.'
          : unavailable;
    } catch (_) {
      result = unavailable;
    }
    if (!mounted || _version != version) return;
    setState(() {
      _receipt = result;
      _checking = false;
    });
  }

  late final _controller = TextEditingController(
    text: ref.read(_search(widget.store)).q,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final request = stockOverviewProvider(widget.store);
    final result = ref.watch(request);
    final search = _search(widget.store);
    final page = ref.watch(search);
    final changed = _controller.text.trim() != page.q;

    void submit() {
      FocusScope.of(context).unfocus();
      final q = _controller.text.trim();
      if (q == page.q && page.trail.isEmpty) {
        ref.invalidate(request);
      } else {
        ref.read(search.notifier).state = (q: q, trail: const <String>[]);
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _serialMode
              ? 'Find the original delivery. This does not confirm current stock.'
              : 'Across this store · Search by name, SKU or barcode',
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => setState(() {
              _resetSerial();
              _serialMode = !_serialMode;
              _controller.text = _serialMode ? '' : page.q;
            }),
            child: Text(_serialMode ? 'Back to stock' : 'Find a serial number'),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          key: ValueKey(
            _serialMode ? 'stock-serial-search' : 'stock-overview-search',
          ),
          autocorrect: false,
          enableSuggestions: !_serialMode,
          controller: _controller,
          inputFormatters: [LengthLimitingTextInputFormatter(100)],
          textInputAction: TextInputAction.search,
          onChanged: (_) => setState(_resetSerial),
          onSubmitted: (_) => _serialMode ? _checkSerial() : submit(),
          decoration: InputDecoration(
            labelText: _serialMode ? 'Serial number' : 'Find stock',
            suffixIcon: IconButton(
              tooltip: _serialMode ? 'Find receipt' : 'Search stock',
              onPressed: _checking
                  ? null
                  : _serialMode
                  ? _checkSerial
                  : submit,
              icon: const Icon(HugeIconsStroke.search01),
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (_serialMode) ...[
          if (_checking)
            const AzLoadingRows(rows: 1)
          else if (_receipt != null)
            Semantics(liveRegion: true, child: Text(_receipt!)),
        ] else if (changed)
          TextButton(
            onPressed: submit,
            child: Text(
              _controller.text.trim().isEmpty
                  ? 'Show all stock'
                  : 'Search stock',
            ),
          )
        else if (result.isLoading)
          const AzLoadingRows(rows: 3)
        else ...[
          if (result.hasError) ...[
            const WorkNote(
              kind: WorkNoteKind.warning,
              icon: HugeIconsStroke.wifiDisconnected01,
              text: 'Could not load stock for this store.',
            ),
            TextButton(
              onPressed: () => ref.invalidate(request),
              child: const Text('Retry'),
            ),
          ] else if (result.requireValue.items.isEmpty)
            Text(
              page.q.isEmpty ? 'No stock items here.' : 'No matching products.',
            )
          else
            for (final item in result.requireValue.items) _StockLine(item),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [
              if (page.trail.isNotEmpty)
                TextButton(
                  onPressed: () => ref.read(search.notifier).state = (
                    q: page.q,
                    trail: page.trail.sublist(0, page.trail.length - 1),
                  ),
                  child: const Text('Previous'),
                ),
              if (result.asData?.value.next case final String cursor)
                TextButton(
                  onPressed: () => ref.read(search.notifier).state = (
                    q: page.q,
                    trail: [...page.trail, cursor],
                  ),
                  child: const Text('Next'),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _StockLine extends ConsumerWidget {
  const _StockLine(this.item);
  final StockOverviewItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    return Column(
      key: ValueKey('stock-overview-${item.id}'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          item.name,
          style: TextStyle(
            color: colors.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (item.sku?.isNotEmpty == true)
          Text(
            'SKU ${item.sku}',
            style: TextStyle(color: colors.textSecondary),
          ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 14,
          runSpacing: 4,
          children: [
            Text('Available ${item.available ?? '—'}'),
            Text('Set aside ${item.reserved ?? '—'}'),
            Text('On shelf ${item.onShelf ?? '—'}'),
            Text('Incoming ${item.incoming ?? '—'}'),
          ],
        ),
        if (item.incomingExceptions case final String details)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              details,
              key: ValueKey('stock-incoming-${item.id}'),
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 13,
                height: 1.35,
              ),
            ),
          ),
        Divider(height: 24, color: colors.border),
      ],
    );
  }
}
