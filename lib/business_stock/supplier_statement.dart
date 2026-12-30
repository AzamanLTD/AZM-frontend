import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_people/people_data.dart'
    show Hands, handsProvider;
import 'package:azaman/business_stock/stock_data.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart' show ApiException;
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/security/step_slider.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

String _amount(int value) => cedis(fromPesewas(value));

IconData _icon(SupplierEntryKind kind) => kind == SupplierEntryKind.invoice
    ? HugeIconsStroke.invoice01
    : HugeIconsStroke.money01;

/// A review belongs to one signed-in worker and the grant which opened it.
/// Even if permission is later restored, re-open the statement before writing.
class SupplierAccess {
  const SupplierAccess(this.businessId, this.account, this.grant, this.denied);

  final String businessId;
  final String account;
  final Hands grant;
  final VoidCallback denied;

  static bool refused(Object? e) =>
      e is ApiException && (e.statusCode == 401 || e.statusCode == 403);

  bool allowed(WidgetRef ref, {bool watch = false}) {
    final worker = authProvider.select((a) => a.user?.id);
    final rights = handsProvider(businessId);
    final current = watch ? ref.watch(worker) : ref.read(worker);
    final access = watch ? ref.watch(rights) : ref.read(rights);
    return current == account &&
        !access.isLoading &&
        !access.hasError &&
        identical(access.asData?.value, grant) &&
        grant.can('retail.manage');
  }
}

class SupplierStatementCard extends ConsumerStatefulWidget {
  const SupplierStatementCard({
    super.key,
    required this.access,
    required this.supplier,
    required this.statement,
    required this.tone,
    required this.look,
  });

  final SupplierAccess access;
  String get businessId => access.businessId;
  final Supplier supplier;
  final SupplierStatement statement;
  final AzTwoTone tone;
  final SettingsLook look;

  @override
  ConsumerState<SupplierStatementCard> createState() =>
      _SupplierStatementCardState();
}

class _SupplierStatementCardState extends ConsumerState<SupplierStatementCard> {
  SupplierStatement? _history;
  bool _loading = false;
  bool _failed = false;
  int _request = 0;
  bool _expanded = false;
  bool _comparing = false;
  final _balance = TextEditingController();

  @override
  void dispose() {
    _balance.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(SupplierStatementCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.access.grant, widget.access.grant) ||
        oldWidget.businessId != widget.businessId ||
        oldWidget.supplier.id != widget.supplier.id ||
        oldWidget.statement != widget.statement) {
      _balance.clear();
      _comparing = false;
      _expanded = false;
      _request++;
      _history = null;
      _loading = false;
      _failed = false;
    }
  }

  bool get _allowed => widget.access.allowed(ref);

  Future<void> _loadOlder() async {
    final previous = _history ?? widget.statement;
    if (_loading || previous.nextCursor == null || !_allowed) return;
    final request = ++_request;
    final id = widget.businessId;
    final supplier = widget.supplier.id;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final result = await ref
          .read(stockApiProvider(id))
          .statement(supplier, previous: previous);
      if (!mounted || request != _request || !_allowed) return;
      setState(() {
        _history = result;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || request != _request || !_allowed) return;
      if (SupplierAccess.refused(e)) {
        widget.access.denied();
        return;
      }
      if (e is SupplierStatementChanged ||
          (e is ApiException && e.code == 'INVALID_STATEMENT_CURSOR')) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          azMessage(
            'The statement changed. Refreshing from the latest entries.',
          ),
        );
        ref.invalidate(supplierStatementProvider((id, supplier)));
        return;
      }
      // A failed page leaves the previous, verified pages and comparison intact.
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  String _comparison(SupplierStatement statement) {
    if (_balance.text.trim().isEmpty) {
      return 'Use the same date for both balances. Nothing is saved or paid.';
    }
    final difference = statement.differenceFromSupplier(_balance.text);
    if (difference == null) {
      return 'Enter zero or a positive amount with up to two decimal places.';
    }
    if (difference == 0) {
      return 'Balances match. Check the individual invoices and payments too.';
    }
    final direction = difference > 0 ? 'more' : 'less';
    return 'The supplier shows ${_amount(difference.abs())} $direction due. '
        'Check for missing invoices or payments.';
  }

  @override
  Widget build(BuildContext context) {
    final s = _history ?? widget.statement;
    final look = widget.look;
    final date = DateFormat('d MMM yyyy');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsCard(
          tone: widget.tone,
          children: [
            SettingsRow(
              key: const ValueKey('statement-outstanding'),
              look: look,
              icon: HugeIconsStroke.wallet01,
              title: 'Outstanding',
              value: _amount(s.outstanding),
              subtitle: s.entries.isEmpty
                  ? 'No entries yet'
                  : 'Billed ${_amount(s.billed)}\nPaid ${_amount(s.paid)}',
            ),
            SettingsRow(
              key: const ValueKey('statement-compare'),
              look: look,
              icon: HugeIconsStroke.taskDaily01,
              title: _comparing ? 'Close comparison' : 'Compare balances',
              onTap: () => setState(() {
                _balance.clear();
                _comparing = !_comparing;
              }),
            ),
            if (_comparing)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    StepField(
                      key: const ValueKey('statement-supplier-balance'),
                      tone: widget.tone,
                      look: look,
                      controller: _balance,
                      label: 'Supplier balance in cedis',
                      keyboard: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: () => setState(() {}),
                      onDone: () => FocusScope.of(context).unfocus(),
                    ),
                    const SizedBox(height: 8),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        _comparison(s),
                        style: TextStyle(color: look.ink, height: 1.4),
                      ),
                    ),
                  ],
                ),
              ),
            for (final kind in SupplierEntryKind.values)
              if (kind == SupplierEntryKind.invoice || s.outstanding > 0)
                SettingsRow(
                  key: ValueKey('statement-${kind.name}'),
                  look: look,
                  icon: _icon(kind),
                  title: 'Record ${kind.name}',
                  onTap: () => pushWithHorizontalTransition<Object?>(
                    context,
                    _RecordEntry(
                      access: widget.access,
                      supplier: widget.supplier,
                      kind: kind,
                      statement: s,
                    ),
                  ),
                ),
            if (s.entries.isNotEmpty)
              SettingsRow(
                key: const ValueKey('statement-history'),
                look: look,
                icon: HugeIconsStroke.note01,
                title: _expanded ? 'Hide entries' : 'Show entries',
                subtitle: s.hasMore
                    ? 'Latest ${s.entries.length} entries'
                    : null,
                onTap: () => setState(() => _expanded = !_expanded),
              ),
            if (_expanded)
              for (final entry in s.entries)
                SettingsRow(
                  key: ValueKey('statement-entry-${entry.id}'),
                  look: look,
                  icon: _icon(entry.kind),
                  title: entry.reference,
                  subtitle:
                      '${entry.kind.label} · ${date.format(entry.createdAt)}',
                  value: _amount(entry.pesewas),
                ),
            if (_expanded && s.nextCursor != null)
              SettingsRow(
                key: const ValueKey('statement-older'),
                look: look,
                icon: HugeIconsStroke.note01,
                title: _loading
                    ? 'Loading older entries…'
                    : _failed
                    ? 'Try again'
                    : 'Load older entries',
                subtitle: _failed
                    ? 'Older entries could not be verified.'
                    : null,
                onTap: _loading ? null : _loadOlder,
              ),
          ],
        ),
        SettingsNote(
          'Only invoices and payments recorded here count. Purchase orders do not change this balance.',
          look: look,
        ),
      ],
    );
  }
}

class _RecordEntry extends ConsumerStatefulWidget {
  const _RecordEntry({
    required this.access,
    required this.supplier,
    required this.kind,
    required this.statement,
  });

  final SupplierAccess access;
  String get businessId => access.businessId;
  final Supplier supplier;
  final SupplierEntryKind kind;
  final SupplierStatement statement;
  int get outstanding => statement.outstanding;

  @override
  ConsumerState<_RecordEntry> createState() => _RecordEntryState();
}

class _RecordEntryState extends ConsumerState<_RecordEntry>
    with SavesOnce<_RecordEntry> {
  final _money = TextEditingController(), _reference = TextEditingController();
  final _requestId = const Uuid().v4();
  ({int amount, String reference})? _review;
  bool _sent = false, _changed = false;

  bool get _payment => widget.kind == SupplierEntryKind.payment;
  int? get _pesewas {
    final text = _money.text.trim();
    if (!RegExp(r'^\d{1,10}(?:\.\d{1,2})?$').hasMatch(text)) return null;
    return pesewasOf(twoPlaces(text));
  }

  bool get _over => _payment && (_pesewas ?? 0) > widget.outstanding;
  bool get _ready =>
      (_pesewas ?? 0) > 0 &&
      !_over &&
      SupplierStatement.validReference(_reference.text);

  @override
  void dispose() {
    _money.dispose();
    _reference.dispose();
    super.dispose();
  }

  void _check() {
    if (!_ready || _sent) return;
    FocusScope.of(context).unfocus();
    setState(
      () => _review = (amount: _pesewas!, reference: _reference.text.trim()),
    );
  }

  void _edit() {
    if (!busy && !_sent) setState(() => _review = null);
  }

  void _record() {
    final reviewed = _review;
    if (busy ||
        reviewed == null ||
        _changed ||
        !widget.access.allowed(ref) ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    // An uncertain reply can only be retried with the same reviewed data and ID.
    _sent = true;
    save(() async {
      try {
        await ref
            .read(stockApiProvider(widget.businessId))
            .recordSupplierEntry(
              widget.supplier.id,
              kind: widget.kind,
              pesewas: reviewed.amount,
              reference: reviewed.reference,
              reviewed: widget.statement,
              requestId: _requestId,
            );
        if (!mounted ||
            !widget.access.allowed(ref) ||
            ModalRoute.of(context)?.isCurrent != true) {
          throw const FormatException('Check the current statement again.');
        }
      } on ApiException catch (e) {
        _changed = e.statusCode == 409;
        if (mounted &&
            widget.access.allowed(ref) &&
            SupplierAccess.refused(e)) {
          widget.access.denied();
        }
        rethrow;
      } finally {
        if (mounted && widget.access.allowed(ref)) {
          ref.invalidate(
            supplierStatementProvider((widget.businessId, widget.supplier.id)),
          );
        }
      }
    }, done: '${widget.kind.label} recorded.');
  }

  @override
  Widget build(BuildContext context) {
    final allowed = widget.access.allowed(ref, watch: true);
    final review = _review;
    return PopScope(
      canPop: !busy && (!allowed || review == null || _sent),
      onPopInvokedWithResult: (left, _) {
        if (!left) _edit();
      },
      child: SettingsPage(
        title: allowed ? widget.supplier.name : 'Supplier',
        lower: (context, tone, look) => !allowed
            ? SettingsNote('You need permission to record entries.', look: look)
            : StepSlider(
                step: review == null ? 0 : 1,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: review == null
                      ? [
                          StepQuestion(
                            'Record ${widget.kind.name}',
                            look: look,
                            under: _payment
                                ? 'Enter a payment already made. You owe ${_amount(widget.outstanding)}.'
                                : 'Enter the amount and reference on the supplier’s invoice.',
                            error: _over
                                ? 'The payment exceeds the outstanding balance.'
                                : _money.text.isNotEmpty && (_pesewas ?? 0) == 0
                                ? 'Enter a positive amount with up to 10 digits and two decimal places.'
                                : null,
                          ),
                          StepField(
                            key: const ValueKey('entry-amount'),
                            tone: tone,
                            look: look,
                            controller: _money,
                            label: 'Amount in cedis',
                            keyboard: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            onChanged: () => setState(() {}),
                          ),
                          const SizedBox(height: 12),
                          StepField(
                            key: const ValueKey('entry-reference'),
                            tone: tone,
                            look: look,
                            controller: _reference,
                            label: _payment
                                ? 'Payment reference'
                                : 'Invoice reference',
                            capitals: TextCapitalization.none,
                            only: [LengthLimitingTextInputFormatter(80)],
                            onChanged: () => setState(() {}),
                            onDone: _check,
                          ),
                          StepButtons(
                            nextKey: const ValueKey('entry-review'),
                            look: look,
                            label: 'Review',
                            onNext: _ready ? _check : null,
                          ),
                        ]
                      : [
                          StepQuestion(
                            'Record this ${widget.kind.name}?',
                            look: look,
                            under:
                                'This updates the supplier statement. No money will be sent.',
                            error: error,
                            errorKey: const ValueKey('entry-error'),
                          ),
                          SettingsCard(
                            tone: tone,
                            children: [
                              SettingsRow(
                                look: look,
                                icon: _icon(widget.kind),
                                title: review.reference,
                                subtitle: widget.kind.label,
                                value: _amount(review.amount),
                              ),
                              SettingsRow(
                                look: look,
                                icon: HugeIconsStroke.wallet01,
                                title: 'Outstanding after entry',
                                subtitle: 'Now ${_amount(widget.outstanding)}',
                                value: _amount(
                                  widget.outstanding +
                                      (_payment
                                          ? -review.amount
                                          : review.amount),
                                ),
                              ),
                            ],
                          ),
                          StepButtons(
                            nextKey: const ValueKey('entry-confirm'),
                            look: look,
                            label: _changed
                                ? 'Check statement'
                                : _sent && !busy
                                ? 'Try again'
                                : 'Record ${widget.kind.name}',
                            busy: busy,
                            onBack: _sent ? null : _edit,
                            onNext: _changed
                                ? () => Navigator.of(context).pop()
                                : _record,
                          ),
                        ],
                ),
              ),
      ),
    );
  }
}
