// lib/work/shop/till_sales.dart
// =============================================================================
// SALES THAT WERE MADE AT THE TILL, newest first; one of them, with its
// receipt for the customer's phone; and taking one back: why,
// proof of who does it, then what to hand to the customer and what went back
// on the shelf. Also the small page for a note on one line of a sale.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_kit/business_api.dart' show cedis;
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_orders/order_words.dart' show whenWords;
import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/work/shop/customer_phone.dart' show ReceiptForPhone;
import 'package:azaman/work/shop/shop_data.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/work/shop/stock_transfer_data.dart'
    show transferSerialLines, transferSerialError;
import 'package:azaman/work/shop/till_serial_field.dart';

class TillSalesPage extends ConsumerStatefulWidget {
  const TillSalesPage({super.key, required this.workplaceId});

  final String workplaceId;

  @override
  ConsumerState<TillSalesPage> createState() => _TillSalesPageState();
}

class _TillSalesPageState extends ConsumerState<TillSalesPage> {
  final _sales = <TillSale>[];
  String? _next;
  bool _busy = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read({bool again = false}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final page = await ref
          .read(tillServiceProvider(widget.workplaceId))
          .sales(after: again ? null : _next);
      if (!mounted) return;
      setState(() {
        if (again) _sales.clear();
        _sales.addAll(page.sales);
        _next = page.next;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = plainError(e);
      });
    }
  }

  Future<void> _open(TillSale sale) async {
    final done = await pushWithHorizontalTransition<bool>(
      context,
      TillSalePage(workplaceId: widget.workplaceId, sale: sale),
    );
    if (done == true && mounted) {
      setState(() => _sales.removeWhere((s) => s.id == sale.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return SettingsPage(
      title: 'Till sales',
      onRefresh: () => _read(again: true),
      lower: (context, tone, look) => Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_sales.isNotEmpty)
              SettingsCard(
                tone: tone,
                children: [
                  for (final s in _sales)
                    SettingsRow(
                      key: ValueKey('till-sale-${s.id}'),
                      look: look,
                      icon: HugeIconsStroke.invoice01,
                      title: s.words,
                      subtitle: [?s.customer, whenWords(s.at)].join(' · '),
                      value: cedis(s.amountGhs),
                      onTap: () => _open(s),
                    ),
                ],
              )
            else if (!_busy && _error == null)
              SettingsNote(
                'Sales you make at the till stand here.',
                look: look,
              ),
            if (_error != null)
              SettingsProblem(
                tone: tone,
                text: 'The sales did not load. $_error',
                onRetry: _read,
              )
            else if (_busy)
              const AzLoadingRows(rows: 3)
            else if (_next != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: SettingsButton(
                  key: const ValueKey('till-sales-more'),
                  look: look,
                  label: 'Show earlier sales',
                  onTap: _read,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// One earlier sale: its receipt, for a customer who asks for it now, and the
/// way to undo it.
class TillSalePage extends ConsumerStatefulWidget {
  const TillSalePage({
    super.key,
    required this.workplaceId,
    required this.sale,
  });

  final String workplaceId;
  final TillSale sale;

  @override
  ConsumerState<TillSalePage> createState() => _TillSalePageState();
}

class _TillSalePageState extends ConsumerState<TillSalePage> {
  late Future<PhoneReceipt?> _receipt = _read();

  Future<PhoneReceipt?> _read() => ref
      .read(tillServiceProvider(widget.workplaceId))
      .receiptOf(widget.sale.id);

  Future<void> _undo() async {
    final done = await pushWithHorizontalTransition<bool>(
      context,
      UndoSaleSteps(workplaceId: widget.workplaceId, sale: widget.sale),
    );
    if (done == true && mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final sale = widget.sale;
    final mayUndo =
        ref
            .watch(handsProvider(widget.workplaceId))
            .valueOrNull
            ?.can('orders.refund') ??
        false;
    return SettingsPage(
      title: 'A sale',
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StepQuestion(
            cedis(sale.amountGhs),
            look: look,
            under: [sale.words, ?sale.customer, whenWords(sale.at)].join(' · '),
          ),
          FutureBuilder<PhoneReceipt?>(
            future: _receipt,
            builder: (context, read) => switch (read) {
              AsyncSnapshot(connectionState: != ConnectionState.done) =>
                const AzLoadingRows(rows: 1),
              AsyncSnapshot(:final error?) => SettingsProblem(
                tone: tone,
                text: 'The receipt did not load. ${plainError(error)}',
                onRetry: () => setState(() => _receipt = _read()),
              ),
              AsyncSnapshot(:final data?) => ReceiptForPhone(
                receipt: data,
                name: sale.customer,
              ),
              _ => SettingsNote('This sale has no receipt.', look: look),
            },
          ),
          if (mayUndo)
            Padding(
              padding: const EdgeInsets.only(top: 18),
              child: SettingsButton(
                key: const ValueKey('sale-undo'),
                look: look,
                label: 'Undo this sale',
                onTap: _undo,
              ),
            ),
        ],
      ),
    );
  }
}

const _whys = ['Wrong product', 'Wrong price', 'The customer brought it back'];

class UndoSaleSteps extends ConsumerStatefulWidget {
  const UndoSaleSteps({
    super.key,
    required this.workplaceId,
    required this.sale,
  });

  final String? workplaceId;
  final TillSale sale;

  @override
  ConsumerState<UndoSaleSteps> createState() => _UndoSaleStepsState();
}

class _UndoSaleStepsState extends ConsumerState<UndoSaleSteps> {
  final _why = TextEditingController();
  final _serials = TextEditingController();
  int get _count => widget.sale.serialUnitCount;
  List<String> get _returned => transferSerialLines(_serials.text);
  String? get _serialError =>
      _count == 0 ? null : transferSerialError(_returned, _count);
  bool _busy = false;
  String? _error;
  UndoneSale? _done;

  String get _reason => _why.text.trim();

  @override
  void dispose() {
    _serials.dispose();
    _why.dispose();
    super.dispose();
  }

  Future<void> _undo() async {
    if (_busy || _serialError != null) return;
    final sale = widget.sale;
    final account = ref.read(authProvider).user?.id;
    final store = widget.workplaceId;
    final reason = _reason;
    final numbers = _returned;
    setState(() {
      _busy = true;
      _error = null;
    });
    final sure = await askIfItIsYou(
      context,
      title: 'Confirm it is you',
      reason: 'The money of this sale goes back to the customer.',
    );
    if (!mounted) return;
    if (!sure) return setState(() => _busy = false);
    bool current() =>
        identical(widget.sale, sale) &&
        widget.workplaceId == store &&
        ref.read(authProvider).user?.id == account;
    if (!current() || reason != _reason) {
      setState(() {
        _busy = false;
        _error = 'Check the original sale and reason before continuing.';
      });
      return;
    }
    try {
      final done = await ref
          .read(tillServiceProvider(store))
          .undo(
            sale.id,
            reason: reason,
            serialUnitCount: sale.serialUnitCount,
            returnedSerialNumbers: numbers,
          );
      if (!mounted) return;
      _serials.clear();
      if (!current()) {
        setState(() {
          _busy = false;
          _error =
              'The till changed. Check the original sale before continuing.';
        });
        return;
      }
      AzamanHaptics.confirm();
      setState(() {
        _busy = false;
        _done = done;
      });
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      setState(() {
        _busy = false;
        _error = _count > 0
            ? 'Return not confirmed. Check the original sale and every returned unit before trying again.'
            : plainError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final done = _done;
    return PopScope(
      // After it is undone, going back also tells the list.
      canPop: !_busy && done == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && done != null) Navigator.of(context).pop(true);
      },
      child: SettingsPage(
        title: 'Undo a sale',
        lower: (context, tone, look) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: done == null
              ? [
                  StepQuestion(
                    'Why do you undo it?',
                    look: look,
                    under:
                        '${widget.sale.words} · ${cedis(widget.sale.amountGhs)}',
                    error: _error,
                    errorKey: const ValueKey('undo-error'),
                  ),
                  StepChips(
                    tone: tone,
                    all: _whys,
                    keyName: 'undo-why',
                    chosen: (w) => _reason == w,
                    onTap: (w) => setState(() {
                      _why.text = w;
                      _error = null;
                    }),
                  ),
                  const SizedBox(height: 12),
                  StepField(
                    key: const ValueKey('undo-reason'),
                    tone: tone,
                    look: look,
                    controller: _why,
                    label: 'Or say it yourself',
                    lines: 3,
                    onChanged: () => setState(() => _error = null),
                  ),
                  if (_count > 0) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'Only return items received in saleable condition. Check every label and enter one serial number per line.',
                    ),
                    TillSerialField(
                      key: const ValueKey('undo-serials'),
                      controller: _serials,
                      readOnly: _busy,
                      label: 'Returned serial numbers · $_count',
                      onChanged: () => setState(() => _error = null),
                    ),
                    if (_serials.text.isNotEmpty && _serialError != null)
                      Semantics(liveRegion: true, child: Text(_serialError!)),
                  ],
                  StepButtons(
                    nextKey: const ValueKey('undo-do'),
                    look: look,
                    label: 'Undo the sale',
                    busy: _busy,
                    onNext:
                        _reason.isEmpty ||
                            _reason.length > 300 ||
                            _serialError != null
                        ? null
                        : _undo,
                  ),
                ]
              : [
                  StepQuestion(
                    'Give ${cedis(done.giveBackGhs)} back',
                    look: look,
                    under: 'The sale is undone.',
                  ),
                  if (done.putBack.isNotEmpty) ...[
                    SettingsGroupTitle('Put back on the shelf', look: look),
                    SettingsCard(
                      tone: tone,
                      children: [
                        for (final line in done.putBack)
                          SettingsRow(
                            look: look,
                            icon: HugeIconsStroke.packageReceive,
                            title: line,
                          ),
                      ],
                    ),
                  ],
                  if (done.countByHand.isNotEmpty) ...[
                    SettingsGroupTitle('Count these yourself', look: look),
                    SettingsCard(
                      tone: tone,
                      children: [
                        for (final line in done.countByHand)
                          SettingsRow(
                            look: look,
                            icon: HugeIconsStroke.alert02,
                            title: line,
                          ),
                      ],
                    ),
                  ],
                  StepButtons(
                    nextKey: const ValueKey('undo-close'),
                    look: look,
                    label: 'Close',
                    onNext: () => Navigator.of(context).pop(true),
                  ),
                ],
        ),
      ),
    );
  }
}

/// A word beside one line of the sale. Null when the person went back; empty
/// when they took the note away.
Future<String?> askLineNote(BuildContext context, TillLine line) =>
    pushWithHorizontalTransition<String>(context, _LineNotePage(line: line));

class _LineNotePage extends StatefulWidget {
  const _LineNotePage({required this.line});
  final TillLine line;

  @override
  State<_LineNotePage> createState() => _LineNotePageState();
}

class _LineNotePageState extends State<_LineNotePage> {
  late final _note = TextEditingController(text: widget.line.note);

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SettingsPage(
    title: widget.line.product.name,
    lower: (context, tone, look) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StepQuestion('What should they know?', look: look),
        StepField(
          key: const ValueKey('line-note'),
          tone: tone,
          look: look,
          controller: _note,
          label: 'Note',
          lines: 4,
          autofocus: true,
          onChanged: () => setState(() {}),
        ),
        StepButtons(
          nextKey: const ValueKey('line-note-save'),
          look: look,
          label: 'Keep the note',
          onNext: _note.text.trim().length > 300
              ? null
              : () => Navigator.of(context).pop(_note.text.trim()),
        ),
      ],
    ),
  );
}
