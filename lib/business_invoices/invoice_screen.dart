// lib/business_invoices/invoice_screen.dart
// =============================================================================
// ONE INVOICE, and the one next thing to do with it:
//
//   not sent    send it
//   waiting     they paid, or remind them; a payment they say they made is
//               looked at first
//   paid        how it was paid, and "they have not paid" for a while after
//
// The server says what may be done. Below stand the lines as the customer
// reads them, the customer, whether it repeats, and cancelling it.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';

import 'package:azaman/business_invoices/invoice_data.dart';
import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:azaman/business_sales/sales_data.dart' show ghanaDay;
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/visual/az_light.dart' show azClockProvider;
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class InvoiceScreen extends ConsumerStatefulWidget {
  const InvoiceScreen({
    super.key,
    required this.businessId,
    required this.invoiceId,
  });

  final String businessId;
  final String invoiceId;

  @override
  ConsumerState<InvoiceScreen> createState() => _InvoiceScreenState();
}

class _InvoiceScreenState extends ConsumerState<InvoiceScreen> {
  bool _busy = false;

  String get _id => widget.businessId;
  (String, String) get _key => (_id, widget.invoiceId);

  void _readAgain() => readInvoicesAgain(ref, _id, widget.invoiceId);

  Future<void> _refresh() async {
    _readAgain();
    try {
      await ref.read(invoiceProvider(_key).future);
    } catch (_) {
      // The page says it.
    }
  }

  /// One tap that needs no question. The page changes when the server agrees.
  Future<void> _act(
    Future<void> Function(InvoicesApi) what,
    String done,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await what(ref.read(invoicesApiProvider(_id)));
      if (!mounted) return;
      AzamanHaptics.confirm();
      say(context, done);
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      say(context, plainError(e), problem: true);
    }
    // Also after a refusal: somebody else may have changed it meanwhile.
    await _refresh();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _ask(Widget page) async {
    await pushWithHorizontalTransition<Object?>(context, page);
    if (mounted) _readAgain();
  }

  @override
  Widget build(BuildContext context) {
    final read = ref.watch(invoiceProvider(_key));
    final whole = read.valueOrNull;
    final invoice = whole?.invoice;
    final today = ghanaDay(ref.watch(azClockProvider)());
    return SettingsPage(
      title: 'Invoice',
      onRefresh: _refresh,
      upper: (context, tone, look) => Column(
        children: [
          Text(
            invoice?.name ?? ' ',
            key: const ValueKey('invoice-who'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: tone.upper.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              cedis(invoice?.total),
              key: const ValueKey('invoice-total'),
              semanticsLabel: invoice?.total == null ? 'Not known' : null,
              style: TextStyle(
                color: tone.upper.textPrimary,
                fontSize: 38,
                fontWeight: FontWeight.w800,
                fontFeatures: const [FontFeature.tabularFigures()],
                decoration: invoice?.state == InvoiceState.cancelled
                    ? TextDecoration.lineThrough
                    : null,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            invoice == null ? ' ' : _stands(whole!, today),
            key: const ValueKey('invoice-state'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: look.upperQuietInk,
              fontSize: 14,
              height: 1.45,
            ),
          ),
        ],
      ),
      lower: (context, tone, look) => whole == null
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: read.hasError && !read.isLoading
                  ? SettingsProblem(
                      tone: tone,
                      text: plainError(read.error),
                      onRetry: _refresh,
                    )
                  : const Center(child: AzTurning(size: 26)),
            )
          : _page(tone, look, whole),
    );
  }

  static String _stands(WholeInvoice w, DateTime today) {
    final i = w.invoice;
    final how = paidWords[i.paidHow];
    return switch (i.state) {
      InvoiceState.paid => [
        '${i.words(today)}${how == null ? '' : ', $how'}',
        if (w.paidBy != null) 'Written down by ${w.paidBy}',
        ?w.paidNote,
      ].join('\n'),
      _ => i.words(today),
    };
  }

  Widget _page(AzTwoTone tone, SettingsLook look, WholeInvoice w) {
    final i = w.invoice;
    final hands = ref.watch(handsProvider(_id)).valueOrNull;
    final manage = hands?.can('invoices.manage') ?? false;
    final open =
        i.state == InvoiceState.draft || i.state == InvoiceState.waiting;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ..._next(look, w, manage: manage),
        SettingsGroupTitle('What it is for', look: look),
        SettingsCard(
          tone: tone,
          children: [
            for (final l in w.lines)
              SettingsRow(
                look: look,
                icon: HugeIconsStroke.note01,
                title: l.what,
                subtitle: l.count == 1 ? null : '${l.count} × ${cedis(l.each)}',
                value: cedis(l.total),
              ),
            for (final t in w.taxes)
              SettingsRow(
                look: look,
                icon: HugeIconsStroke.coins01,
                title: t.name,
                value: cedis(t.amount),
              ),
          ],
        ),
        if (w.note case final note?) SettingsNote(note, look: look),
        const SizedBox(height: 14),
        SettingsCard(
          tone: tone,
          children: [
            SettingsRow(
              key: const ValueKey('invoice-number'),
              look: look,
              icon: HugeIconsStroke.invoice01,
              title: i.number,
              subtitle: i.madeAt == null
                  ? null
                  : 'Made ${DateFormat('EEE d MMM yyyy').format(i.madeAt!)}',
            ),
            if (i.who != null && (hands?.can('customers.messages') ?? false))
              SettingsRow(
                key: const ValueKey('invoice-chat'),
                look: look,
                icon: HugeIconsStroke.message01,
                title: 'Write to ${i.name}',
                onTap: () => context.push(
                  AzRoutes.businessChats(_id, customer: '${i.who!.id}'),
                ),
              ),
            if (manage &&
                (i.repeats != null || i.state != InvoiceState.cancelled))
              SettingsRow(
                key: const ValueKey('invoice-repeat'),
                look: look,
                icon: HugeIconsStroke.repeat,
                title: 'Repeats',
                subtitle: i.repeats == null
                    ? null
                    : i.state == InvoiceState.draft
                    ? 'It begins when you send this one'
                    : i.nextAt == null
                    ? null
                    : 'Next ${DateFormat('EEE d MMM').format(i.nextAt!)}',
                value: repeatWords[i.repeats] ?? 'Only once',
                onTap: () => _ask(_Repeat(businessId: _id, invoice: i)),
              ),
            if (w.canUndo)
              SettingsRow(
                key: const ValueKey('invoice-undo'),
                look: look,
                icon: HugeIconsStroke.undo02,
                title: 'They have not paid',
                onTap: () => _ask(
                  _Sure(
                    businessId: _id,
                    invoice: i,
                    question: 'Not paid after all?',
                    under:
                        '${i.name} is told that ${cedis(i.total)} is still to '
                        'pay.',
                    yes: 'It is not paid',
                    done: 'It waits to be paid again.',
                    act: (api) => api.notPaid(i.id),
                  ),
                ),
              ),
            if (open && (hands?.can('invoices.void') ?? false))
              SettingsRow(
                key: const ValueKey('invoice-cancel'),
                look: look,
                icon: HugeIconsStroke.cancel01,
                danger: true,
                title: 'Cancel this invoice',
                onTap: () => _ask(
                  _Sure(
                    businessId: _id,
                    invoice: i,
                    question: 'Cancel this invoice?',
                    under: i.state == InvoiceState.draft
                        ? '${i.name} never saw it. It cannot be opened again.'
                        : '${i.name} does not have to pay it any more. It '
                              'cannot be opened again.',
                    yes: 'Cancel the invoice',
                    done: 'The invoice is cancelled.',
                    act: (api) => api.cancel(i.id),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  /// The one thing to do now, and a second one where there is one.
  List<Widget> _next(
    SettingsLook look,
    WholeInvoice w, {
    required bool manage,
  }) {
    final i = w.invoice;
    if (!manage) return const [];
    if (i.state == InvoiceState.draft) {
      return [
        const SizedBox(height: 16),
        SettingsButton(
          key: const ValueKey('invoice-send'),
          look: look,
          solid: true,
          icon: HugeIconsStroke.sent,
          label: 'Send it to ${i.name}',
          busy: _busy,
          onTap: () =>
              _act((api) => api.send(i.id), '${i.name} has the invoice.'),
        ),
        SettingsNote(
          'It comes to them in Azaman. Look at it once more: after it is sent '
          'it can be cancelled, not changed.',
          look: look,
        ),
      ];
    }
    if (i.state != InvoiceState.waiting) return const [];
    return [
      if (w.toCheck) ...[
        const SizedBox(height: 16),
        SettingsButton(
          key: const ValueKey('invoice-check'),
          look: look,
          solid: true,
          icon: HugeIconsStroke.invoice01,
          label: 'They say they paid. Look',
          onTap: () async {
            await context.push(AzRoutes.paymentToCheck('INVOICE', i.id));
            if (mounted) _readAgain();
          },
        ),
      ] else if (w.canMark) ...[
        const SizedBox(height: 16),
        SettingsButton(
          key: const ValueKey('invoice-paid'),
          look: look,
          solid: true,
          icon: HugeIconsStroke.tick02,
          label: 'They paid me',
          onTap: () => _ask(_Paid(businessId: _id, invoice: i)),
        ),
      ],
      if (w.canRemind) ...[
        const SizedBox(height: 10),
        SettingsButton(
          key: const ValueKey('invoice-remind'),
          look: look,
          icon: HugeIconsStroke.notification03,
          label: 'Remind them',
          busy: _busy,
          onTap: () =>
              _act((api) => api.remind(i.id), '${i.name} is reminded.'),
        ),
      ] else if (w.remindedAt case final at?)
        SettingsNote(
          'Reminded ${DateFormat('EEE d MMM, HH:mm').format(at)}. Once a day '
          'is enough.',
          look: look,
        ),
    ];
  }
}

/// How they paid, and a word about it for the books.
class _Paid extends ConsumerStatefulWidget {
  const _Paid({required this.businessId, required this.invoice});

  final String businessId;
  final Invoice invoice;

  @override
  ConsumerState<_Paid> createState() => _PaidState();
}

class _PaidState extends ConsumerState<_Paid> with SavesOnce<_Paid> {
  static const _ways = {
    'CASH': 'Cash',
    'MOMO': 'MoMo to our own number',
    'BANK': 'Bank transfer',
  };

  String? _how;
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: SettingsPage(
      title: 'Paid',
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StepQuestion(
            'How did ${widget.invoice.name} pay ${cedis(widget.invoice.total)}?',
            look: look,
            under: 'Say so only when you have the money. They are told.',
            error: error,
            errorKey: const ValueKey('paid-error'),
          ),
          for (final MapEntry(key: how, value: words) in _ways.entries)
            ChoiceCard(
              key: ValueKey('paid-$how'),
              tone: tone,
              title: words,
              chosen: _how == how,
              onTap: () => setState(() => _how = how),
            ),
          StepField(
            key: const ValueKey('paid-note'),
            tone: tone,
            look: look,
            controller: _note,
            label: 'A note for your books, if you like',
            onChanged: () {},
            onDone: () => FocusScope.of(context).unfocus(),
          ),
          StepButtons(
            nextKey: const ValueKey('paid-save'),
            look: look,
            label: 'It is paid',
            busy: busy,
            onNext: _how == null
                ? null
                : () => save(
                    () => ref
                        .read(invoicesApiProvider(widget.businessId))
                        .paid(
                          widget.invoice.id,
                          _how!,
                          note: _note.text.trim(),
                        ),
                    done: 'The invoice is paid.',
                  ),
          ),
        ],
      ),
    ),
  );
}

/// How often the next one is made.
class _Repeat extends ConsumerStatefulWidget {
  const _Repeat({required this.businessId, required this.invoice});

  final String businessId;
  final Invoice invoice;

  @override
  ConsumerState<_Repeat> createState() => _RepeatState();
}

class _RepeatState extends ConsumerState<_Repeat> with SavesOnce<_Repeat> {
  late String? _every = widget.invoice.repeats;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: SettingsPage(
      title: 'Repeats',
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StepQuestion(
            'How often does ${widget.invoice.name} pay this?',
            look: look,
            under:
                'Each time a new one is made for you to look at. Nothing is '
                'sent until you send it.',
            error: error,
            errorKey: const ValueKey('repeat-error'),
          ),
          for (final (every, words) in [
            (null, 'Only once'),
            for (final e in repeatWords.entries) (e.key, e.value),
          ])
            ChoiceCard(
              key: ValueKey('repeat-${every ?? 'ONCE'}'),
              tone: tone,
              title: words,
              chosen: _every == every,
              onTap: () => setState(() => _every = every),
            ),
          StepButtons(
            nextKey: const ValueKey('repeat-save'),
            look: look,
            label: 'Save',
            busy: busy,
            onNext: _every == widget.invoice.repeats
                ? null
                : () => save(
                    () => ref
                        .read(invoicesApiProvider(widget.businessId))
                        .again(widget.invoice.id, _every),
                    done: _every == null
                        ? 'It does not repeat any more.'
                        : '${repeatWords[_every]!}, a new one is made.',
                  ),
          ),
        ],
      ),
    ),
  );
}

/// One question that is answered with yes or by going back.
class _Sure extends ConsumerStatefulWidget {
  const _Sure({
    required this.businessId,
    required this.invoice,
    required this.question,
    required this.under,
    required this.yes,
    required this.done,
    required this.act,
  });

  final String businessId;
  final Invoice invoice;
  final String question;
  final String under;
  final String yes;
  final String done;
  final Future<void> Function(InvoicesApi) act;

  @override
  ConsumerState<_Sure> createState() => _SureState();
}

class _SureState extends ConsumerState<_Sure> with SavesOnce<_Sure> {
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: SettingsPage(
      title: 'Invoice',
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StepQuestion(
            widget.question,
            look: look,
            under: widget.under,
            error: error,
            errorKey: const ValueKey('sure-error'),
          ),
          StepButtons(
            nextKey: const ValueKey('sure-yes'),
            look: look,
            label: widget.yes,
            busy: busy,
            onNext: () => save(
              () =>
                  widget.act(ref.read(invoicesApiProvider(widget.businessId))),
              done: widget.done,
            ),
          ),
        ],
      ),
    ),
  );
}
