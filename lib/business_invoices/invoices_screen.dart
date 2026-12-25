// lib/business_invoices/invoices_screen.dart
// =============================================================================
// INVOICES: how much is still to come, and who it comes from.
//
// The figure at the top is what waits, with what is late of it. Below is the
// one thing to do here, a new invoice, and the invoices themselves: all, or
// only those that wait, are not sent or are paid. A tap opens one.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_invoices/invoice_data.dart';
import 'package:azaman/business_invoices/invoice_screen.dart';
import 'package:azaman/business_invoices/invoice_steps.dart';
import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:azaman/business_sales/sales_data.dart' show ghanaDay;
import 'package:azaman/business_stock/stock_screen.dart' show manyOf;
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/visual/az_light.dart' show azClockProvider;
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

const _shown = <String, InvoiceState?>{
  'All': null,
  'Waiting': InvoiceState.waiting,
  'Not sent': InvoiceState.draft,
  'Paid': InvoiceState.paid,
};

class InvoicesScreen extends ConsumerStatefulWidget {
  const InvoicesScreen({super.key, required this.businessId, this.invoiceId});

  final String businessId;

  /// The invoice a notice is about: it opens on top of the list.
  final String? invoiceId;

  @override
  ConsumerState<InvoicesScreen> createState() => _InvoicesScreenState();
}

class _InvoicesScreenState extends ConsumerState<InvoicesScreen> {
  final _word = TextEditingController();
  Timer? _typing;
  InvoiceState? _state;
  String _said = '';

  /// What came after the first page, and whether there is more still.
  List<Invoice> _older = const [];
  String? _next;
  bool _reading = false;

  String get _id => widget.businessId;
  Wanting get _of => (business: _id, state: _state, word: _said);

  @override
  void initState() {
    super.initState();
    if (widget.invoiceId case final id?) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _open(id));
    }
  }

  @override
  void dispose() {
    _typing?.cancel();
    _word.dispose();
    super.dispose();
  }

  void _forgetOlder() {
    _older = const [];
    _next = null;
  }

  void _typed() {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 350), () {
      final said = _word.text.trim();
      if (!mounted || said == _said) return;
      setState(() {
        _said = said;
        _forgetOlder();
      });
    });
  }

  Future<void> _refresh() async {
    setState(_forgetOlder);
    readInvoicesAgain(ref, _id);
    ref.invalidate(handsProvider(_id));
    try {
      await Future.wait([
        ref.read(waitingProvider(_id).future),
        ref.read(invoicesProvider(_of).future),
      ]);
    } catch (_) {
      // The page says it.
    }
  }

  Future<void> _more(String after) async {
    if (_reading) return;
    final of = _of;
    setState(() => _reading = true);
    try {
      final page = await ref
          .read(invoicesApiProvider(_id))
          .list(of.state, word: of.word, after: after);
      if (!mounted || of != _of) return;
      setState(() {
        _older = [..._older, ...page.all];
        _next = page.next;
      });
    } catch (e) {
      if (mounted) say(context, plainError(e), problem: true);
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  Future<void> _go(Widget page) async {
    await pushWithHorizontalTransition<Object?>(context, page);
    if (!mounted) return;
    setState(_forgetOlder);
    readInvoicesAgain(ref, _id);
  }

  Future<void> _open(String id) =>
      _go(InvoiceScreen(businessId: _id, invoiceId: id));

  @override
  Widget build(BuildContext context) {
    final waiting = ref.watch(waitingProvider(_id));
    final page = ref.watch(invoicesProvider(_of));
    final may =
        ref.watch(handsProvider(_id)).valueOrNull?.can('invoices.manage') ??
        false;
    return SettingsPage(
      title: 'Invoices',
      scrollKey: const PageStorageKey('business-invoices'),
      onRefresh: _refresh,
      upper: (context, tone, look) => _upper(tone, look, waiting.valueOrNull),
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (may)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: SettingsButton(
                key: const ValueKey('invoice-new'),
                look: look,
                solid: true,
                icon: HugeIconsStroke.add01,
                label: 'New invoice',
                onTap: () => _go(InvoiceSteps(businessId: _id)),
              ),
            ),
          const SizedBox(height: 16),
          StepChips(
            tone: tone,
            keyName: 'show',
            all: [..._shown.keys],
            chosen: (one) => _shown[one] == _state,
            onTap: (one) => setState(() {
              _state = _shown[one];
              _forgetOlder();
            }),
          ),
          const SizedBox(height: 12),
          ...page.when(
            skipLoadingOnReload: true,
            loading: () => const [
              Padding(
                padding: EdgeInsets.symmetric(vertical: 50),
                child: Center(child: AzTurning(size: 26)),
              ),
            ],
            error: (e, _) => [
              SettingsProblem(
                tone: tone,
                text: plainError(e),
                onRetry: _refresh,
              ),
            ],
            data: (first) => _list(tone, look, first),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  Widget _upper(AzTwoTone tone, SettingsLook look, Waiting? w) {
    final late = w?.late ?? 0;
    return Column(
      children: [
        Text(
          'Still to be paid',
          style: TextStyle(
            color: look.upperQuietInk,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            cedis(w?.amount),
            key: const ValueKey('invoices-waiting'),
            semanticsLabel: w?.amount == null ? 'Not known' : null,
            maxLines: 1,
            style: TextStyle(
              color: tone.upper.textPrimary,
              fontSize: 38,
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          switch (w?.count) {
            null => ' ',
            0 => 'Nobody owes you on an invoice',
            final n when late == 0 =>
              '${manyOf(n, 'invoice')}, ${n == 1 ? 'not late' : 'none of them late'}',
            final n =>
              '${manyOf(n, 'invoice')} · ${cedis(w!.lateAmount)} is late',
          },
          key: const ValueKey('invoices-late'),
          textAlign: TextAlign.center,
          style: TextStyle(
            color: look.upperQuietInk,
            fontSize: 13.5,
            height: 1.35,
          ),
        ),
      ],
    );
  }

  List<Widget> _list(AzTwoTone tone, SettingsLook look, InvoicesPage first) {
    final today = ghanaDay(ref.watch(azClockProvider)());
    final all = [...first.all, ..._older];
    final next = _older.isEmpty ? first.next : _next;
    return [
      // A few are found by looking; a word is for more than one page.
      if (first.next != null || _said.isNotEmpty) ...[
        StepField(
          key: const ValueKey('invoice-word'),
          tone: tone,
          look: look,
          controller: _word,
          label: 'A name or an invoice number',
          onChanged: _typed,
          onDone: () => FocusScope.of(context).unfocus(),
        ),
        const SizedBox(height: 12),
      ],
      if (all.isEmpty)
        SettingsNote(
          _said.isNotEmpty
              ? 'Nothing is found for “$_said”.'
              : switch (_state) {
                  InvoiceState.waiting => 'Nothing waits to be paid.',
                  InvoiceState.draft => 'Everything you made was sent.',
                  InvoiceState.paid => 'No invoice was paid yet.',
                  _ =>
                    'An invoice tells somebody what they owe you. It comes to '
                        'them in Azaman, and you see here when it is paid.',
                },
          look: look,
        )
      else
        SettingsCard(
          tone: tone,
          children: [
            for (final i in all)
              SettingsRow(
                key: ValueKey('invoice-${i.id}'),
                look: look,
                icon: switch (i.state) {
                  InvoiceState.draft => HugeIconsStroke.pencilEdit02,
                  InvoiceState.paid => HugeIconsStroke.tick02,
                  InvoiceState.cancelled => HugeIconsStroke.cancel01,
                  _ when i.late(today) > 0 => HugeIconsStroke.alertCircle,
                  _ => HugeIconsStroke.clock01,
                },
                danger: i.late(today) > 0,
                title: i.name,
                subtitle: i.words(today),
                value: cedis(i.total),
                onTap: () => _open(i.id),
              ),
          ],
        ),
      if (next != null)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: SettingsButton(
            key: const ValueKey('invoices-more'),
            look: look,
            label: 'Show more',
            busy: _reading,
            onTap: () => _more(next),
          ),
        ),
    ];
  }
}
