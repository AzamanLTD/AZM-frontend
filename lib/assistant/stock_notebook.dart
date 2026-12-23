import 'package:azaman/services/api_client.dart';
import 'package:azaman/work/shop/shop_data.dart';
import 'package:flutter/material.dart';
import 'stock_request.dart';

/// One review covers one absolute count. The server compares the observed
/// quantity under its product lock, including when two tills submit together.
class StockReview {
  const StockReview._(this.item, this.after, this.factor, this.request);
  final StockItem item;
  final int after;
  final int factor;
  final StockRequest request;

  static StockReview? prepare(
    StockRequest request,
    StockItem item, {
    int? units,
  }) {
    final before = item.stock;
    final factor = request.unit == null ? 1 : units;
    if (before == null ||
        before < 0 ||
        factor == null ||
        factor < 1 ||
        factor > 1000000 ||
        !matches(request, item)) {
      return null;
    }
    final count = request.count;
    final delta = request.delta;
    if (count == null) return null;
    final after = count * factor;
    if (after < 0 ||
        after > 1000000 ||
        after == before ||
        (delta != null && before + delta * factor != after)) {
      return null;
    }
    return StockReview._(item, after, factor, request);
  }

  static bool matches(StockRequest request, StockItem item) {
    final name = item.name.trim().toLowerCase();
    final product = request.product;
    return item.id.isNotEmpty &&
        item.id != 'null' &&
        product.isNotEmpty &&
        (name == product || name.startsWith('$product '));
  }

  Future<StockItem> confirm(TillService service) =>
      service.setCount(item.id, after, expectedStockQty: item.stock);
}

class StockNotebook extends StatefulWidget {
  const StockNotebook({
    super.key,
    required this.store,
    required this.service,
    required this.authorized,
    required this.refresh,
  });
  final String store;
  final TillService service;
  final bool Function() authorized;
  final VoidCallback refresh;
  @override
  State<StockNotebook> createState() => _StockNotebookState();
}

class _StockNotebookState extends State<StockNotebook> {
  final input = TextEditingController();
  final units = TextEditingController();
  final drafts = <String, StockReview>{};
  final saved = <String>[];
  StockRequest? request;
  List<StockItem> choices = [];
  String? notice;
  bool busy = false;
  bool get allowed =>
      mounted &&
      widget.authorized() &&
      ModalRoute.of(context)?.isCurrent == true;

  /// Counts belong to the shop they were checked at. The fields are left
  /// alone: they cannot be cleared while the page is being built.
  @override
  void didUpdateWidget(StockNotebook old) {
    super.didUpdateWidget(old);
    if (identical(old.service, widget.service)) return;
    request = null;
    choices = [];
    drafts.clear();
    saved.clear();
    busy = false;
    notice = 'Your workplace or access changed. Check stock again.';
  }

  bool blocked() {
    if (allowed) return false;
    if (mounted) setState(() => notice = 'Check access and try again.');
    return true;
  }

  @override
  void dispose() {
    input.dispose();
    units.dispose();
    super.dispose();
  }

  void reset() {
    request = null;
    choices = [];
    units.clear();
    notice = null;
  }

  Future<void> lookup() async {
    if (busy || blocked()) return;
    final parsed = parseStockRequest(input.text);
    setState(() {
      reset();
      if (parsed == null) {
        notice = 'Try one product at a time, like “Milk has three left”.';
      } else if (parsed.count == null) {
        notice =
            'How many are left? Include the product and the amount left so a sale is never deducted twice.';
      } else {
        busy = true;
        notice = 'Checking low stock…';
      }
    });
    if (parsed == null || parsed.count == null) return;
    final service = widget.service;
    bool stale() => !mounted || !identical(service, widget.service);
    try {
      final items = await service.lowStock().timeout(
        const Duration(seconds: 10),
      );
      if (stale() || blocked()) return;
      setState(() {
        request = parsed;
        choices = items.where((p) => StockReview.matches(parsed, p)).toList();
        notice = choices.isEmpty
            ? 'No match on the low-stock list. Use Count to scan the product.'
            : !choices.any(
                (item) => item.name.trim().toLowerCase() == parsed.product,
              )
            ? 'No exact match. Check the full product name and SKU below. Exclude reserved units.'
            : 'Choose the item you counted. Exclude stock set aside for orders.';
      });
    } catch (error) {
      if (stale()) return;
      setState(
        () => notice = switch (error) {
          ApiException(statusCode: 403) =>
            'Access refused. Ask a stock manager.',
          _ => 'Could not check stock. Try again online.',
        },
      );
    } finally {
      if (!stale()) setState(() => busy = false);
    }
  }

  void stage(StockItem item) {
    if (busy || request == null || blocked()) return;
    if (request!.unit != null &&
        !RegExp(r'^[1-9][0-9]{0,6}$').hasMatch(units.text)) {
      setState(
        () =>
            notice = 'Enter the number of sale units in one ${request!.unit}.',
      );
      return;
    }
    final review = StockReview.prepare(
      request!,
      item,
      units: int.tryParse(units.text, radix: 10),
    );
    setState(() {
      if (review == null) {
        notice =
            'Check the unit size and both figures. The new count must agree with the change and differ from current stock.';
        return;
      }
      if (drafts.containsKey(item.id)) {
        notice =
            'Already listed. Remove the earlier count before replacing it.';
        return;
      }
      drafts[item.id] = review;
      reset();
      input.clear();
      notice = 'Added for review. Nothing saved yet.';
    });
  }

  Future<void> save(StockReview review) async {
    if (busy || drafts[review.item.id] != review || blocked()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      reset();
      notice = 'Saving count…';
    });
    final refresh = widget.refresh;
    final service = widget.service;
    // An answer for a shop no longer shown is never listed under this one.
    bool stale() => !mounted || !identical(service, widget.service);
    try {
      final result = await review.confirm(service);
      if (stale()) return;
      setState(() {
        saved.add('${review.item.name} · ${result.stock} saved');
        notice = 'Count confirmed by the shop.';
      });
    } catch (error) {
      if (stale()) return;
      setState(() {
        notice = switch (error) {
          ApiException(statusCode: 409) =>
            'Stock changed. Check the item and count again.',
          ApiException(statusCode: 403) =>
            'Access refused. Ask a stock manager.',
          ApiException(statusCode: 400 || 404 || 429) =>
            'Count refused. Check the product before trying again.',
          _ => 'Count unconfirmed. Check stock history before counting again.',
        };
      });
    } finally {
      if (!stale()) {
        setState(() {
          drafts.remove(review.item.id);
          busy = false;
        });
      }
      refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme;
    final measure = request?.unit;
    return PopScope(
      canPop: !busy,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.store, style: style.titleMedium),
          const Text(
            'Count low-stock items one by one. Closing discards unsaved counts.',
          ),
          TextField(
            controller: input,
            enabled: !busy,
            maxLength: 160,
            enableIMEPersonalizedLearning: false,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: 'What did you count?',
              hintText: 'Milk down by one, three cartons left',
            ),
            onChanged: (_) => setState(reset),
            onSubmitted: (_) => lookup(),
          ),
          OutlinedButton(
            onPressed: busy ? null : lookup,
            child: const Text('Check stock'),
          ),
          if (notice != null) Semantics(liveRegion: true, child: Text(notice!)),
          if (choices.isNotEmpty && measure != null)
            TextField(
              controller: units,
              keyboardType: TextInputType.number,
              maxLength: 7,
              decoration: InputDecoration(
                labelText: 'Sale units per $measure',
                helperText:
                    'Applies to both figures. For loose items, enter the total in sale units.',
                helperMaxLines: 4,
              ),
            ),
          for (final item in choices)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(item.name),
              subtitle: Text(
                'SKU ${item.sku ?? '—'} · ${item.stock ?? '—'} available\n${item.reservationLabel}',
              ),
              onTap: busy ? null : () => stage(item),
            ),
          if (drafts.isNotEmpty)
            Text('Review counts', style: style.titleMedium),
          for (final row in drafts.values) ...[
            const Divider(),
            Text(row.item.name, style: style.titleSmall),
            Text(row.item.reservationLabel),
            Text(
              'SKU ${row.item.sku ?? '—'} · ${row.item.stock} → ${row.after} available',
            ),
            if (row.request.unit != null)
              Text('${row.factor} sale units per ${row.request.unit}'),
            if (row.request.count != null && row.request.unit != null)
              Text(
                '${row.request.count} x ${row.factor} = ${row.after} sale units',
              ),
            if (row.item.threshold != null && row.after <= row.item.threshold!)
              Text('Low stock · reorder threshold ${row.item.threshold}'),
            Wrap(
              spacing: 8,
              children: [
                FilledButton(
                  onPressed: busy ? null : () => save(row),
                  child: Text('Confirm ${row.after} units'),
                ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () => setState(() {
                          drafts.remove(row.item.id);
                          notice = 'Draft removed.';
                        }),
                  child: const Text('Remove'),
                ),
              ],
            ),
          ],
          for (final line in saved) Text(line),
        ],
      ),
    );
  }
}
