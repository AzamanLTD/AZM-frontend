// lib/business_stock/order_screen.dart
// =============================================================================
// ONE ORDER OF GOODS: send it to the supplier, say what came, or cancel it.
//
// What came goes on the shelf on the server, once. A delivery is often short,
// so the page asks whether everything came, and only then how much of what. A
// good counted by size asks which sizes. Then, for whoever keeps the books,
// whether it was paid: that is one expense, written once for this order,
// however often it is tried.
// =============================================================================

import 'package:azaman/work/shop/shop_data.dart' show tillServiceProvider;
import 'package:azaman/work/shop/till_branch.dart';
import 'package:azaman/work/shop/till_scan_page.dart' show scanStockBarcode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_money/expense_steps.dart' show readMoneyAgain;
import 'package:azaman/business_money/money_data.dart';
import 'package:azaman/business_people/people_data.dart'
    show Hands, handsProvider;
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/business_sales/sales_data.dart' show ghanaDay;
import 'package:azaman/business_stock/stock_data.dart';
import 'package:azaman/business_stock/stock_screen.dart'
    show expectedWords, manyOf;
import 'package:azaman/business_stock/suppliers_screen.dart';
import 'package:azaman/services/api_client.dart' show ApiClient, ApiException;
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/visual/az_light.dart' show azClockProvider;
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/security/step_slider.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// "6", or "5 packs of 24".
String countWords(int n, int? inPack) =>
    inPack == null ? '$n' : '${manyOf(n, 'pack')} of $inPack';

/// The order as somebody would write it to the supplier: no prices, because
/// those are between the two of them.
String orderMessage(GoodsOrder o, String business) => [
  'Hello ${o.supplier?.person ?? o.from}, '
      '${business.isEmpty ? 'we' : business} would like to order:',
  for (final l in o.lines) '• ${l.name}: ${countWords(l.count, l.inPack)}',
  if (o.expected case final day?)
    'Please bring it on ${DateFormat('EEEE d MMMM').format(day)}.',
  'Order ${o.number}',
].join('\n');

class GoodsOrderScreen extends ConsumerWidget {
  const GoodsOrderScreen({
    super.key,
    required this.businessId,
    required this.orderId,
    this.justMade = false,
    this.openBefore,
    this.send,
  });

  final String businessId;
  final String orderId;
  final String? openBefore;

  /// Opened straight after it was made.
  final bool justMade;

  /// Gives the words to another app; the phone's own sheet when not said.
  final Future<void> Function(String words)? send;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = stockOrderPage(businessId, openBefore);
    final read = ref.watch(page);
    final o = read.isLoading
        ? null
        : read.asData?.value.where((o) => o.id == orderId).firstOrNull;
    final hands = ref.watch(handsProvider(businessId)).asData?.value;
    final may = hands?.can('retail.manage') ?? false;
    final now = ref.watch(azClockProvider)();

    Future<void> act(Widget page) async {
      final done = await pushWithHorizontalTransition<Object?>(context, page);
      if (done == true && context.mounted) Navigator.of(context).pop(true);
    }

    return SettingsPage(
      title: o?.number ?? 'Order',
      onRefresh: () async {
        ref.invalidate(handsProvider(businessId));
        ref.invalidate(page);
        try {
          await ref.read(page.future);
        } catch (_) {
          // The page says it.
        }
      },
      upper: (context, tone, look) => Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              cedis(o?.total),
              key: const ValueKey('order-total'),
              semanticsLabel: o?.total == null ? 'Not known' : null,
              style: TextStyle(
                color: tone.upper.textPrimary,
                fontSize: 34,
                fontWeight: FontWeight.w800,
                decoration: o?.state == OrderState.cancelled
                    ? TextDecoration.lineThrough
                    : null,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            o == null
                ? ' '
                : [
                    o.from,
                    switch (o.state) {
                      OrderState.draft => 'Draft',
                      OrderState.onTheWay =>
                        expectedWords(o, now) ?? 'On the way',
                      OrderState.cancelled => 'Cancelled',
                      OrderState.came =>
                        o.cameAt == null
                            ? 'Came'
                            : 'Came ${DateFormat('EEE d MMM').format(o.cameAt!)}',
                    },
                  ].join('\n'),
            key: const ValueKey('order-state'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: look.upperQuietInk,
              fontSize: 14,
              height: 1.45,
            ),
          ),
        ],
      ),
      lower: (context, tone, look) => o == null
          ? Padding(
              padding: const EdgeInsets.only(top: 16),
              child: read.isLoading
                  ? const Center(child: AzTurning(size: 26))
                  : read.hasError
                  ? SettingsProblem(
                      tone: tone,
                      text: plainError(read.error),
                      onRetry: () => ref.invalidate(page),
                    )
                  : SettingsNote(
                      openBefore != null
                          ? 'This order is no longer on this page. Refresh stock to check its status.'
                          : 'This order is too old to show here. The web portal has it.',
                      look: look,
                    ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (o.open) ...[
                  const SizedBox(height: 16),
                  if (justMade)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                      child: Text(
                        'The order is made. ${o.from} does not know yet.',
                        key: const ValueKey('order-made'),
                        style: TextStyle(
                          color: look.groundInk,
                          fontSize: 14.5,
                          height: 1.4,
                        ),
                      ),
                    ),
                  SettingsButton(
                    key: const ValueKey('order-send'),
                    look: look,
                    solid: justMade || !may,
                    icon: HugeIconsStroke.share01,
                    label: 'Send it to ${o.from}',
                    onTap: () {
                      final words = orderMessage(o, hands?.businessName ?? '');
                      if (send case final send?) {
                        send(words);
                      } else {
                        SharePlus.instance.share(ShareParams(text: words));
                      }
                    },
                  ),
                  if (may) ...[
                    const SizedBox(height: 10),
                    SettingsButton(
                      key: const ValueKey('order-came'),
                      look: look,
                      solid: !justMade,
                      icon: HugeIconsStroke.packageReceive,
                      label: 'It came',
                      onTap: () => act(
                        ReceiveSteps(
                          businessId: businessId,
                          order: o,
                          openBefore: openBefore,
                        ),
                      ),
                    ),
                  ],
                ],
                SettingsGroupTitle(
                  manyOf(o.lines.length, 'product'),
                  look: look,
                ),
                SettingsCard(
                  tone: tone,
                  children: [
                    for (final l in o.lines)
                      SettingsRow(
                        look: look,
                        icon: HugeIconsStroke.package,
                        title: l.name,
                        subtitle: _line(o, l),
                        value: l.cost == null ? null : '${cedis(l.cost)} each',
                      ),
                  ],
                ),
                if (o.lines.any((l) => l.goodId == null) && o.open)
                  SettingsNote(
                    'A line written by hand on the web changes no stock.',
                    look: look,
                  ),
                if (o.notes case final notes?) SettingsNote(notes, look: look),
                const SizedBox(height: 14),
                SettingsCard(
                  tone: tone,
                  children: [
                    if (o.supplier case final s?)
                      SettingsRow(
                        key: const ValueKey('order-supplier'),
                        look: look,
                        icon: HugeIconsStroke.store01,
                        title: s.name,
                        subtitle: s.phone,
                        onTap: () => pushWithHorizontalTransition<Object?>(
                          context,
                          SupplierScreen(
                            businessId: businessId,
                            supplierId: s.id,
                          ),
                        ),
                      ),
                    if (o.open && may)
                      SettingsRow(
                        key: const ValueKey('order-cancel'),
                        look: look,
                        icon: HugeIconsStroke.cancel01,
                        danger: true,
                        title: 'Cancel the order',
                        onTap: () =>
                            act(_CancelOrder(businessId: businessId, order: o)),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
              ],
            ),
    );
  }

  static String _line(GoodsOrder o, OrderLine l) {
    final asked = countWords(l.count, l.inPack);
    if (o.state != OrderState.came) return asked;
    // Orders from before nobody was asked how much came say 0 on every line.
    if (o.lines.every((l) => (l.came ?? 0) == 0)) return asked;
    final came = l.came ?? 0;
    return came == l.count
        ? '$asked came'
        : came == 0
        ? 'None of $asked came'
        : '$came of $asked came';
  }
}

class _CancelOrder extends ConsumerStatefulWidget {
  const _CancelOrder({required this.businessId, required this.order});

  final String businessId;
  final GoodsOrder order;

  @override
  ConsumerState<_CancelOrder> createState() => _CancelOrderState();
}

class _CancelOrderState extends ConsumerState<_CancelOrder>
    with SavesOnce<_CancelOrder> {
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: SettingsPage(
      title: widget.order.number,
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StepQuestion(
            'Cancel this order?',
            look: look,
            under:
                'Nothing is added to your stock. Tell ${widget.order.from} '
                'yourself: Azaman does not.',
            error: error,
            errorKey: const ValueKey('order-error'),
          ),
          StepButtons(
            nextKey: const ValueKey('order-cancel-yes'),
            look: look,
            label: 'Cancel the order',
            busy: busy,
            onNext: () => save(
              () => ref
                  .read(stockApiProvider(widget.businessId))
                  .cancel(widget.order.id),
              done: 'The order is cancelled.',
              after: () => readStockAgain(ref, widget.businessId),
            ),
          ),
        ],
      ),
    ),
  );
}

// ── What came ────────────────────────────────────────────────────────────────

final _receiptMember = authProvider.select((auth) {
  final user = auth.user;
  return user == null || user.token.isEmpty || auth.sessionUnconfirmed
      ? null
      : user.id;
});

final receivingScannerProvider =
    Provider<Future<String?> Function(BuildContext)>(
      (_) =>
          (context) =>
              scanStockBarcode(context, title: 'Scan a delivery barcode'),
    );

class ReceiveSteps extends ConsumerStatefulWidget {
  const ReceiveSteps({
    super.key,
    required this.businessId,
    required this.order,
    this.openBefore,
  });

  final String businessId;
  final GoodsOrder order;
  final String? openBefore;

  @override
  ConsumerState<ReceiveSteps> createState() => _ReceiveStepsState();
}

/// The questions of one delivery. A size step carries its line.
typedef _Ask = ({String kind, OrderLine? line});

class _BatchFields {
  final batch = TextEditingController();
  final date = TextEditingController();
  final serials = TextEditingController();
  List<String> get numbers => serials.text
      .split(RegExp(r'\r\n?|\n'))
      .map((s) => s.replaceAll(RegExp(r'^ +| +$'), ''))
      .where((s) => s.isNotEmpty)
      .toList();

  String? checkNumbers(int units, Set<String> seen) {
    final labels = numbers;
    if (labels.isEmpty) return null;
    if (units > 100 || labels.length != units) {
      return 'Enter one serial for each of the $units units received, up to 100 per line, or clear the serials.';
    }
    for (final label in labels) {
      if (label.length > 64 || RegExp(r'[^\x20-\x7e]').hasMatch(label)) {
        return 'Use 1 to 64 printable ASCII characters per serial.';
      }
      if (!seen.add(label.toUpperCase())) {
        return 'A serial appears more than once in this delivery.';
      }
    }
    return null;
  }

  bool expanded = true;

  String get reference => batch.text.trim();
  String get bestBefore => date.text.trim();
  bool get empty => reference.isEmpty && bestBefore.isEmpty;
  String get summary => [
    if (reference.isNotEmpty) 'Batch $reference',
    if (bestBefore.isNotEmpty) 'Best before $bestBefore',
  ].join('\n');

  String? get error {
    if (reference.runes.length > 64 ||
        RegExp(
          r'[\x00-\x1f\x7f-\x9f\u2028-\u202e\u2066-\u2069]',
        ).hasMatch(reference)) {
      return 'Use a batch reference of up to 64 characters.';
    }
    if (bestBefore.isNotEmpty) {
      final parsed = DateTime.tryParse('${bestBefore}T00:00:00Z');
      if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(bestBefore) ||
          parsed == null ||
          parsed.year < 1 ||
          parsed.toIso8601String().substring(0, 10) != bestBefore) {
        return 'Enter a real best-before date as YYYY-MM-DD.';
      }
    }
    return null;
  }

  Json entry(int units, {String? size}) => {
    'quantity': units,
    if (size != null) 'size': size,
    if (reference.isNotEmpty) 'batch': reference,
    if (bestBefore.isNotEmpty) 'bestBefore': bestBefore,
  };

  void dispose() {
    batch.dispose();
    date.dispose();
    serials.dispose();
  }
}

class _ReceiveStepsState extends ConsumerState<ReceiveSteps> {
  static const _all = (kind: 'all', line: null);
  static const _short = (kind: 'short', line: null);
  static const _paid = (kind: 'paid', line: null);

  GoodsOrder get _o => widget.order;

  /// What was said of the lines that came short.
  final _came = <String, int>{};
  bool _missing = false;
  final _sizes = <String, Map<String, TextEditingController>>{};
  final _batches = <String, _BatchFields>{};
  final _sizeBatches = <(String, String), _BatchFields>{};
  // A receipt, its item counter and a possible expense belong to the worker
  // and grant that opened this particular delivery. Never resume it for a
  // second worker, even when both have the same rights at the same shop.
  late final String? _account;
  late final Hands? _grant;
  final _expired = ValueNotifier(false);
  bool get _denied => _expired.value;

  @override
  void initState() {
    super.initState();
    _account = ref.read(_receiptMember);
    _grant = ref.read(handsProvider(widget.businessId)).asData?.value;
    _expired.value = !_allowed('retail.manage');
  }

  @override
  void didUpdateWidget(ReceiveSteps oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.businessId != oldWidget.businessId ||
        !identical(widget.order, oldWidget.order)) {
      _deny();
    }
  }

  bool _refused(Object? error) =>
      error is ApiException && ApiClient.sessionRefusedBy(error.statusCode);

  void _deny() {
    if (_denied || !mounted) return;
    setState(() {
      _expired.value = true;
      _busy = false;
      _isPaid = null;
    });
  }

  void _checkAccessAgain() {
    _deny();
    ref.invalidate(stockOrderPage(widget.businessId, widget.openBefore));
    ref.invalidate(handsProvider(widget.businessId));
  }

  bool? _isPaid;
  int _at = 0;
  bool _busy = false;
  String? _error;

  int _of(OrderLine l) => _missing ? _came[l.id] ?? l.count : l.count;

  String? get _cost => _o.costOf({for (final l in _o.lines) l.id: _of(l)});

  bool _allowed(String right) {
    if (!mounted ||
        _denied ||
        _account == null ||
        ref.read(_receiptMember) != _account) {
      return false;
    }
    final access = ref.read(handsProvider(widget.businessId));
    return !access.isLoading &&
        !access.hasError &&
        identical(access.asData?.value, _grant) &&
        _grant?.can(right) == true;
  }

  bool get _asksPaid =>
      (pesewasOf(_cost) ?? 0) > 0 && _allowed('finance.ledger.manage');

  /// Only what has to be asked: most deliveries are two taps.
  List<_Ask> get _asks => [
    _all,
    if (_missing) _short,
    for (final l in _o.lines)
      if (l.sizes != null && _of(l) > 0) (kind: 'sizes', line: l),
    if (_asksPaid) _paid,
  ];

  @override
  void dispose() {
    _expired.dispose();
    for (final fields in [..._batches.values, ..._sizeBatches.values]) {
      fields.dispose();
    }
    for (final fields in _sizes.values) {
      for (final c in fields.values) {
        c.dispose();
      }
    }
    super.dispose();
  }

  void _go(int at) {
    FocusScope.of(context).unfocus();
    setState(() {
      // Changing the delivery also changes the amount the member approved.
      if (at < _at) _isPaid = null;
      _at = at;
      _error = null;
    });
  }

  void _next() {
    final seen = <String>{};
    for (final line in _o.lines) {
      final fields = _batches[line.id];
      if (_of(line) == 0) continue;
      final error =
          fields?.error ?? fields?.checkNumbers(line.units(_of(line)), seen);
      if (fields != null && error != null && _of(line) > 0) {
        _go(0);
        setState(() {
          fields.expanded = true;
          _error = '${line.name}. $error';
        });
        return;
      }
    }
    final asks = _asks;
    for (var i = 0; i <= _at && i < asks.length; i++) {
      final line = asks[i].line;
      if (line == null || line.traceOutlet == null) continue;
      final sizes = _receivedSizes(line);
      if (!sizes.keys.any((size) => _detailsFor(line, size) != null)) continue;
      if (sizes.length > 100) {
        _go(i);
        setState(() => _error = 'A line can have at most 100 batch entries.');
        return;
      }
      for (final size in sizes.keys) {
        final details = _detailsFor(line, size);
        final error = details == null
            ? 'Enter a batch or best-before date for every received size, or clear them all.'
            : details.error;
        if (error == null) continue;
        _go(i);
        setState(() {
          _sizeBatches.putIfAbsent((line.id, size), _BatchFields.new).expanded =
              true;
          _error = '$size. $error';
        });
        return;
      }
    }
    if (_at + 1 < asks.length) {
      _go(_at + 1);
    } else {
      _save();
    }
  }

  Map<String, TextEditingController> _fields(OrderLine l) => _sizes.putIfAbsent(
    l.id,
    () => {for (final s in l.sizes!) s: TextEditingController()},
  );

  int _shared(OrderLine l) =>
      _fields(l).values.fold(0, (sum, c) => sum + (int.tryParse(c.text) ?? 0));

  Map<String, int> _receivedSizes(OrderLine line) => {
    for (final MapEntry(:key, :value) in _fields(line).entries)
      if ((int.tryParse(value.text) ?? 0) > 0) key: int.parse(value.text),
  };

  // A different batch must not silently inherit the previous batch's date.
  // Clearing both size fields restores the common details for this line.
  _BatchFields? _detailsFor(OrderLine line, [String? size]) {
    final local = size == null ? null : _sizeBatches[(line.id, size)];
    if (local != null && !local.empty) return local;
    final shared = _batches[line.id];
    return shared == null || shared.empty ? null : shared;
  }

  Future<void> _save() async {
    if (_busy || _denied) return;
    if (!_allowed('retail.manage') || !_o.open || _o.lines.isEmpty) {
      setState(() => _error = 'Reopen this order and check your stock access.');
      return;
    }
    final sizes = {
      for (final l in _o.lines)
        if (l.sizes != null && _of(l) > 0) l.id: _receivedSizes(l),
    };
    final trace = <String, dynamic>{};
    for (final line in _o.lines) {
      final outlet = line.traceOutlet;
      final count = _of(line);
      if (outlet == null || count == 0) continue;
      final bySize = sizes[line.id];
      final batches = [
        if (bySize == null)
          ?_detailsFor(line)?.entry(line.units(count))
        else
          for (final size in bySize.entries)
            ?_detailsFor(line, size.key)?.entry(size.value, size: size.key),
      ];
      final serials = _batches[line.id]?.numbers ?? const <String>[];
      if (batches.isNotEmpty || serials.isNotEmpty) {
        trace[line.id] = {
          'locationId': outlet.id,
          if (batches.isNotEmpty) 'batches': batches,
          if (serials.isNotEmpty) 'serialNumbers': serials,
        };
      }
    }
    final paid = _isPaid == true && _asksPaid;
    final cost = _cost;
    final came = {
      for (final l in _o.lines)
        if (_of(l) != l.count) l.id: _of(l),
    };
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    final api = ref.read(stockApiProvider(widget.businessId));
    try {
      final saved = await api.receive(
        _o.id,
        came: came,
        sizes: sizes,
        receiptTrace: trace,
      );
      if (!saved.confirmsReceipt(_o, came)) {
        throw const FormatException(
          'The delivery differs. Reopen the order to check what came.',
        );
      }
    } catch (e) {
      if (!_allowed('retail.manage')) return;
      if (_refused(e)) {
        _checkAccessAgain();
        return;
      }
      // A refusal or a mismatched success must never turn somebody else's
      // delivery into a payment. A lost response needs a matching read.
      final ambiguous =
          e is! FormatException &&
          (e is! ApiException || e.statusCode >= 500 || e.statusCode == 408);
      // The order list cannot prove a batch or its calendar date.
      final recovered =
          ambiguous && trace.isEmpty && await _cameAlready(api, came);
      if (!_allowed('retail.manage')) return;
      if (!recovered) {
        AzamanHaptics.warn();
        setState(() {
          _busy = false;
          _error = ambiguous && trace.isNotEmpty
              ? 'Check the order and its batch details before trying again. No expense was recorded here.'
              : plainError(e);
        });
        return;
      }
    }
    if (!_allowed('retail.manage')) return;
    String? unwritten;
    if (paid && cost != null) {
      try {
        if (!_allowed('finance.ledger.manage') ||
            !_allowed('retail.manage') ||
            !identical(api, ref.read(stockApiProvider(widget.businessId)))) {
          throw const FormatException('Your access changed.');
        }
        final expense = await ref
            .read(moneyApiProvider(widget.businessId))
            .write(
              NewExpense(
                // One order is one expense, whoever tries again.
                localId: _o.id,
                amount: cost,
                kind: 'GOODS',
                day: ghanaDay(ref.read(azClockProvider)()),
                note: _note(_o),
              ),
            );
        if (expense.amount != cost || expense.takenBack) {
          throw const FormatException(
            'The expense did not match this payment.',
          );
        }
      } catch (e) {
        unwritten = plainError(e);
      }
    }
    if (!mounted || !_allowed('retail.manage')) return;
    readStockAgain(ref, widget.businessId);
    if (paid) readMoneyAgain(ref);
    unwritten == null ? AzamanHaptics.confirm() : AzamanHaptics.warn();
    say(
      context,
      unwritten == null
          ? 'It is on the shelf.'
          : 'It is on the shelf. Payment unconfirmed. Check Money before recording it again. $unwritten',
      problem: unwritten != null,
    );
    Navigator.of(context).pop(true);
  }

  static String _note(GoodsOrder o) {
    final words = '${o.number}, ${o.from}';
    return words.length > 200 ? words.substring(0, 200) : words;
  }

  Future<bool> _cameAlready(StockApi api, Map<String, int> came) async {
    // The list records totals per line, but cannot prove a size breakdown.
    if (_o.lines.any((line) => line.sizes != null && _of(line) > 0)) {
      return false;
    }
    try {
      return (await api.orders()).any((o) => o.confirmsReceipt(_o, came));
    } catch (error) {
      if (_allowed('retail.manage') && _refused(error)) _checkAccessAgain();
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(_receiptMember, (_, account) {
      if (account != _account && !_denied) {
        _deny();
        ref.invalidate(handsProvider(widget.businessId));
      }
    });
    ref.listen(stockOrderPage(widget.businessId, widget.openBefore), (_, read) {
      if (_refused(read.error)) _deny();
    });
    ref.listen(handsProvider(widget.businessId), (_, access) {
      if (access.isLoading ||
          access.hasError ||
          !identical(access.asData?.value, _grant)) {
        _deny();
      }
    });
    if (_denied) {
      return SettingsPage(
        title: 'Delivery',
        lower: (context, tone, look) => SettingsNote(
          'Access changed. Reopen the order to check your permissions. Check stock and payments before trying again.',
          look: look,
        ),
      );
    }
    ref.watch(handsProvider(widget.businessId));
    ref.watch(stockApiProvider(widget.businessId));
    ref.watch(tillBranchProvider(widget.businessId));
    final asks = _asks;
    final at = _at.clamp(0, asks.length - 1);
    final ask = asks[at];
    return PopScope(
      canPop: !_busy && at == 0,
      onPopInvokedWithResult: (left, _) {
        if (!left && !_busy) _go(at - 1);
      },
      child: SettingsPage(
        title: _o.from,
        lower: (context, tone, look) => StepSlider(
          step: at,
          child: switch (ask.kind) {
            'all' => _allPage(tone, look),
            'short' => _shortPage(tone, look),
            'sizes' => _sizesPage(tone, look, ask.line!),
            _ => _paidPage(tone, look),
          },
        ),
      ),
    );
  }

  StepQuestion _question(String text, SettingsLook look, {String? under}) =>
      StepQuestion(
        text,
        look: look,
        under: under,
        error: _error,
        errorKey: const ValueKey('receive-error'),
      );

  Widget _buttons(SettingsLook look, {bool ready = true}) => StepButtons(
    nextKey: const ValueKey('receive-next'),
    look: look,
    label: _at + 1 < _asks.length ? 'Next' : 'Put it on the shelf',
    busy: _busy,
    onBack: _at == 0 ? null : () => _go(_at - 1),
    onNext: ready ? _next : null,
  );

  String? _traceLabel(OrderLine line) {
    final outlet = line.traceOutlet;
    if (outlet == null) return null;
    final count = _batches[line.id]?.numbers.length ?? 0;
    final details = [
      if (_detailsFor(line) case final fields?)
        fields.summary
      else if (count == 0)
        line.serialsAllowed
            ? 'Add a batch, date or serials (optional)'
            : 'Add batch or best-before date (optional)',
      if (count > 0) count == 1 ? '1 serial' : '$count serials',
    ].join(' · ');
    return '${outlet.name}\n$details';
  }

  Widget _batchInputs(
    OrderLine line,
    AzTwoTone tone,
    SettingsLook look, {
    String? size,
  }) {
    final fields = size == null
        ? _batches[line.id]!
        : _sizeBatches[(line.id, size)]!;
    final key = size == null ? line.id : '${line.id}-$size';
    void changed() => setState(() => _error = null);
    return AbsorbPointer(
      absorbing: _busy,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              size != null
                  ? 'These details replace both line fields for $size. Clear both to use the line details.'
                  : line.sizes != null
                  ? 'These details apply to all sizes unless you change them on the sizes step.'
                  : 'Only enter details that apply to every unit received on this line.',
              style: TextStyle(color: look.quietInk),
            ),
            const SizedBox(height: 10),
            StepField(
              key: ValueKey('receive-batch-$key'),
              tone: tone,
              look: look,
              controller: fields.batch,
              capitals: TextCapitalization.none,
              label: 'Batch reference',
              onChanged: changed,
            ),
            const SizedBox(height: 10),
            StepField(
              key: ValueKey('receive-date-$key'),
              tone: tone,
              look: look,
              controller: fields.date,
              label: 'Best before (YYYY-MM-DD)',
              onChanged: changed,
            ),
            if (size == null && line.serialsAllowed) ...[
              const SizedBox(height: 10),
              StepField(
                key: ValueKey('receive-serials-${line.id}'),
                tone: tone,
                look: look,
                controller: fields.serials,
                capitals: TextCapitalization.none,
                lines: 4,
                keyboard: TextInputType.multiline,
                label: 'Serials (optional)',
                onChanged: changed,
              ),
              const SizedBox(height: 6),
              Text(
                'Enter or paste one serial per unit, including each item in a pack. Up to 100 per line.',
                style: TextStyle(color: look.quietInk),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _allPage(AzTwoTone tone, SettingsLook look) => Column(
    key: const ValueKey('receive-all'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _question('Did everything come?', look),
      SettingsCard(
        tone: tone,
        children: [
          for (final l in _o.lines) ...[
            SettingsRow(
              key: ValueKey('receive-line-${l.id}'),
              look: look,
              icon: HugeIconsStroke.package,
              title: l.name,
              value: countWords(l.count, l.inPack),
              subtitle: _traceLabel(l),
              onTap: l.traceOutlet == null || _busy
                  ? null
                  : () {
                      setState(() {
                        final fields = _batches[l.id];
                        if (fields == null) {
                          _batches[l.id] = _BatchFields();
                        } else {
                          fields.expanded = !fields.expanded;
                        }
                      });
                    },
            ),
            if (_batches[l.id]?.expanded == true) _batchInputs(l, tone, look),
          ],
        ],
      ),
      const SizedBox(height: 14),
      SettingsButton(
        key: const ValueKey('receive-everything'),
        look: look,
        solid: true,
        busy: _busy,
        label: 'Yes, everything',
        onTap: () {
          _missing = false;
          _next();
        },
      ),
      const SizedBox(height: 10),
      SettingsButton(
        key: const ValueKey('receive-missing'),
        look: look,
        label: 'Something is missing',
        onTap: _busy
            ? null
            : () {
                _missing = true;
                _go(1);
              },
      ),
    ],
  );

  Future<void> _scanLine() async {
    if (_busy || !_allowed('retail.manage')) return;
    final order = _o;
    final store = widget.businessId;
    final api = ref.read(stockApiProvider(store));
    final branch = ref.read(tillBranchProvider(store));
    if (branch.isLoading || branch.hasError) {
      setState(() => _error = 'Check the branch or choose a product below.');
      return;
    }
    bool current() =>
        mounted &&
        ModalRoute.of(context)?.isCurrent == true &&
        identical(order, _o) &&
        identical(branch, ref.read(tillBranchProvider(store))) &&
        widget.businessId == store &&
        identical(api, ref.read(stockApiProvider(store))) &&
        _allowed('retail.manage');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final code = (await ref.read(receivingScannerProvider)(context))?.trim();
      if (!current() || code == null || code.isEmpty) return;
      if (code.length > 128 || code.contains(RegExp(r'[\x00-\x1f]'))) {
        _error = 'Scan a product barcode or choose a line below.';
        return;
      }
      final product = await ref
          .read(tillServiceProvider(store))
          .lookup(code, locationId: branch.asData?.value);
      if (!current()) return;
      final matches = order.lines.where(
        (l) => l.goodId != null && l.goodId == product?.id,
      );
      if (matches.length != 1) {
        _error = matches.isEmpty
            ? 'This code does not match a product on the order.'
            : 'More than one line matches. Choose the line below.';
        return;
      }
      // A barcode identifies a product, never a pack size or a quantity.
      await _howMany(matches.single, stillCurrent: current);
    } catch (error) {
      if (current()) {
        _error = error is ApiException && error.code == 'AMBIGUOUS_BARCODE'
            ? 'Several products share this barcode. Choose the exact order line below.'
            : 'Could not check that code. Choose a product below or try again.';
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _howMany(OrderLine l, {bool Function()? stillCurrent}) async {
    if (!_allowed('retail.manage')) return;
    final n = await pushWithHorizontalTransition<int>(
      context,
      ValueListenableBuilder(
        valueListenable: _expired,
        builder: (_, expired, child) => expired
            ? SettingsPage(
                title: 'Delivery',
                lower: (_, tone, look) => SettingsNote(
                  'Access changed. Reopen the order to check your permissions.',
                  look: look,
                ),
              )
            : child!,
        child: _HowManyCame(line: l, now: _of(l)),
      ),
    );
    if (n != null &&
        _allowed('retail.manage') &&
        stillCurrent?.call() != false) {
      setState(() => _came[l.id] = n);
    }
  }

  Widget _shortPage(AzTwoTone tone, SettingsLook look) {
    final none = _o.lines.every((l) => _of(l) == 0);
    final same = _o.lines.every((l) => _of(l) == l.count);
    return Column(
      key: const ValueKey('receive-short'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _question(
          'What came short?',
          look,
          under: none
              ? 'Nothing came at all? Then cancel the order instead.'
              : 'Tap it and say how many came. The order is closed after '
                    'this: order again what is missing.',
        ),
        if (_allowed('retail.manage') && _o.lines.any((l) => l.goodId != null))
          SettingsButton(
            key: const ValueKey('receive-scan'),
            look: look,
            label: 'Find by barcode',
            busy: _busy,
            onTap: _busy ? null : _scanLine,
          ),
        SettingsCard(
          tone: tone,
          children: [
            for (final l in _o.lines)
              SettingsRow(
                key: ValueKey('came-${l.id}'),
                look: look,
                icon: HugeIconsStroke.package,
                title: l.name,
                value: _of(l) == l.count
                    ? 'All ${countWords(l.count, l.inPack)}'
                    : '${_of(l)} of ${countWords(l.count, l.inPack)}',
                onTap: _busy ? null : () => _howMany(l),
              ),
          ],
        ),
        _buttons(look, ready: !none && !same),
      ],
    );
  }

  Widget _sizesPage(AzTwoTone tone, SettingsLook look, OrderLine l) {
    final units = l.units(_of(l)), shared = _shared(l), left = units - shared;
    final received = _receivedSizes(l);
    final tracing = received.keys.any((size) => _detailsFor(l, size) != null);
    return Column(
      key: ValueKey('receive-sizes-${l.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _question(
          'Which sizes of ${l.name} came?',
          look,
          under: left == 0
              ? 'All $units are shared out.'
              : left > 0
              ? '$units came. $left still to share out.'
              : 'That is ${-left} too many: $units came.',
        ),
        if (l.traceOutlet != null && received.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              _traceLabel(l)!,
              style: TextStyle(color: look.quietInk),
            ),
          ),
        for (final MapEntry(key: size, value: field) in _fields(l).entries)
          Padding(
            key: ValueKey(('allocation', l.id, size)),
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: StepField(
                        key: ValueKey('size-${l.id}-$size'),
                        tone: tone,
                        look: look,
                        controller: field,
                        label: size,
                        keyboard: TextInputType.number,
                        only: _whole,
                        onChanged: () => setState(() => _error = null),
                      ),
                    ),
                    if (l.traceOutlet != null && received.containsKey(size))
                      Semantics(
                        label: 'Batch details for $size',
                        expanded: _sizeBatches[(l.id, size)]?.expanded == true,
                        child: TextButton(
                          key: ValueKey('receive-size-details-${l.id}-$size'),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(56, 48),
                            foregroundColor: look.ink,
                          ),
                          onPressed: _busy
                              ? null
                              : () {
                                  setState(() {
                                    final key = (l.id, size);
                                    final fields = _sizeBatches[key];
                                    if (fields == null) {
                                      _sizeBatches[key] = _BatchFields();
                                    } else {
                                      fields.expanded = !fields.expanded;
                                    }
                                  });
                                },
                          child: Text(
                            _sizeBatches[(l.id, size)]?.expanded == true
                                ? 'Done'
                                : 'Batch',
                          ),
                        ),
                      ),
                  ],
                ),
                if (l.traceOutlet != null && received.containsKey(size)) ...[
                  if (_sizeBatches[(l.id, size)]?.expanded == true)
                    _batchInputs(l, tone, look, size: size)
                  else if (_sizeBatches[(l.id, size)]?.empty == false)
                    Text(
                      _sizeBatches[(l.id, size)]!.summary,
                      style: TextStyle(color: look.quietInk),
                    )
                  else if (tracing && _detailsFor(l, size) == null)
                    Text(
                      'Add a batch or best-before date for $size',
                      style: TextStyle(color: look.quietInk),
                    ),
                ],
              ],
            ),
          ),
        _buttons(look, ready: left == 0),
      ],
    );
  }

  Widget _paidPage(AzTwoTone tone, SettingsLook look) => Column(
    key: const ValueKey('receive-paid'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _question(
        'Did you pay for it?',
        look,
        under: 'Paid is written down as an expense, under Money.',
      ),
      ChoiceCard(
        key: const ValueKey('paid-yes'),
        tone: tone,
        title: 'Yes, ${cedis(_cost)}',
        chosen: _isPaid == true,
        onTap: () {
          if (!_busy) setState(() => _isPaid = true);
        },
      ),
      ChoiceCard(
        key: const ValueKey('paid-no'),
        tone: tone,
        title: 'Not yet, or another amount',
        words: 'Write it down under Money when you do',
        chosen: _isPaid == false,
        onTap: () {
          if (!_busy) setState(() => _isPaid = false);
        },
      ),
      _buttons(look, ready: _isPaid != null),
    ],
  );
}

final _whole = [
  FilteringTextInputFormatter.digitsOnly,
  LengthLimitingTextInputFormatter(7),
];

/// How many of one line came. Leaves with the number.
class _HowManyCame extends StatefulWidget {
  const _HowManyCame({required this.line, required this.now});

  final OrderLine line;
  final int now;

  @override
  State<_HowManyCame> createState() => _HowManyCameState();
}

class _HowManyCameState extends State<_HowManyCame> {
  late final _text = TextEditingController(
    text: widget.now == widget.line.count ? '' : '${widget.now}',
  );
  OrderLine get _l => widget.line;
  int? get _n => int.tryParse(_text.text);
  bool get _ready => _n != null && _n! <= _l.count;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _done() {
    if (_ready) Navigator.of(context).pop(_n);
  }

  @override
  Widget build(BuildContext context) => SettingsPage(
    title: _l.name,
    lower: (context, tone, look) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StepQuestion(
          _l.inPack == null ? 'How many came?' : 'How many packs came?',
          look: look,
          under: 'You ordered ${countWords(_l.count, _l.inPack)}.',
          error: _n != null && _n! > _l.count
              ? 'That is more than you ordered. Put the rest in with a count.'
              : null,
        ),
        StepField(
          key: const ValueKey('came-many'),
          tone: tone,
          look: look,
          controller: _text,
          label: 'How many',
          size: 24,
          autofocus: true,
          keyboard: TextInputType.number,
          only: _whole,
          onChanged: () => setState(() {}),
          onDone: _done,
        ),
        StepButtons(
          nextKey: const ValueKey('came-save'),
          look: look,
          label: 'Done',
          onNext: _ready ? _done : null,
        ),
      ],
    ),
  );
}

// ── Before ───────────────────────────────────────────────────────────────────

class PastOrdersScreen extends ConsumerWidget {
  const PastOrdersScreen({super.key, required this.businessId});

  final String businessId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final read = ref.watch(goodsOrdersProvider(businessId));
    final all = [
      for (final o in read.asData?.value ?? const <GoodsOrder>[])
        if (!o.open) o,
    ];
    return SettingsPage(
      title: 'Orders before',
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          if (read.hasError)
            SettingsProblem(
              tone: tone,
              text: plainError(read.error),
              onRetry: () => ref.invalidate(goodsOrdersProvider(businessId)),
            )
          else if (!read.hasValue)
            const Center(child: AzTurning(size: 26))
          else if (all.isEmpty)
            SettingsNote('Nothing came yet.', look: look)
          else
            SettingsCard(
              tone: tone,
              children: [
                for (final o in all)
                  PastOrderRow(
                    businessId: businessId,
                    order: o,
                    look: look,
                    showFrom: true,
                  ),
              ],
            ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}
