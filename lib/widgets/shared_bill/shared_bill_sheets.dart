// lib/widgets/shared_bill/shared_bill_sheets.dart
// =============================================================================
// The shared bill's sheets: Change split (the host's: by what each ordered /
// evenly / set amounts), who had a line (anyone at the table), Ask a friend to
// pay, and the receipt. Sheets sit on the mode's panel colour (white in
// light mode, near-black in dark), flat, with squircle avatars.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/shared_bill_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/shared_bill_service.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/widgets/shared_bill/table_bill_view.dart';

Future<T?> _sheet<T>(
  BuildContext context,
  ThemeProvider theme,
  Widget Function(BuildContext, AzamanColors) builder,
) {
  final colors = homePanelColors(theme);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: homePanelFill(colors.isDark),
    elevation: 0,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: builder(ctx, colors),
    ),
  );
}

Widget _grabber(AzamanColors c) => Center(
  child: Container(
    width: 36,
    height: 4,
    margin: const EdgeInsets.only(bottom: 14),
    decoration: BoxDecoration(
      color: c.divider,
      borderRadius: BorderRadius.circular(99),
    ),
  ),
);

Widget _title(AzamanColors c, String text, {String? sub}) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Text(
      text,
      style: TextStyle(
        color: c.textPrimary,
        fontSize: 18,
        fontWeight: FontWeight.w800,
      ),
    ),
    if (sub != null) ...[
      const SizedBox(height: 4),
      Text(sub, style: TextStyle(color: c.textSecondary, fontSize: 12.5)),
    ],
  ],
);

// The label keeps the app's own font: a button's textStyle replaces the
// theme's, so it starts from the theme's label style.
ButtonStyle billPrimaryButton(BuildContext context, AzamanColors c) =>
    ElevatedButton.styleFrom(
      backgroundColor: c.accent,
      foregroundColor: c.onAccent,
      disabledBackgroundColor: c.softSurface,
      disabledForegroundColor: c.textTertiary,
      elevation: 0,
      shadowColor: Colors.transparent,
      padding: const EdgeInsets.symmetric(vertical: 14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
        fontSize: 15,
        fontWeight: FontWeight.w700,
      ),
    );

ButtonStyle billSecondaryButton(BuildContext context, AzamanColors c) =>
    OutlinedButton.styleFrom(
      foregroundColor: c.textPrimary,
      backgroundColor: c.softSurface,
      side: BorderSide.none,
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
        fontSize: 13.5,
        fontWeight: FontWeight.w700,
      ),
    );

// ── Split ───────────────────────────────────────────────────────────────────

class SplitChoice {
  final String mode; // BY_ITEM | EVEN | CUSTOM
  final Map<String, String>? amounts;
  const SplitChoice(this.mode, {this.amounts});
}

Future<SplitChoice?> showSplitSheet(
  BuildContext context, {
  required ThemeProvider theme,
  required TableBill bill,
}) => _sheet<SplitChoice>(
  context,
  theme,
  (ctx, c) => SplitSheet(bill: bill, colors: c),
);

class SplitSheet extends StatefulWidget {
  const SplitSheet({super.key, required this.bill, required this.colors});
  final TableBill bill;
  final AzamanColors colors;

  @override
  State<SplitSheet> createState() => _SplitSheetState();
}

class _SplitSheetState extends State<SplitSheet> {
  String _mode = 'BY_ITEM';
  final Map<String, TextEditingController> _custom = {};

  @override
  void initState() {
    super.initState();
    final current = widget.bill.bill?.splitMode ?? widget.bill.splitMode;
    if (current == 'EVEN' || current == 'CUSTOM' || current == 'BY_ITEM') {
      _mode = current;
    }
    for (final p in widget.bill.people) {
      final existing = widget.bill.bill?.shareOf(p.id)?.amountGhs;
      _custom[p.id] = TextEditingController(text: existing ?? '');
    }
  }

  @override
  void dispose() {
    for (final c in _custom.values) {
      c.dispose();
    }
    super.dispose();
  }

  int get _total => pesewas(widget.bill.totalGhs);

  int get _customSum => _custom.values.fold(
    0,
    (a, c) => a + (c.text.trim().isEmpty ? 0 : pesewas(c.text.trim())),
  );

  bool get _customValid {
    for (final c in _custom.values) {
      final t = c.text.trim();
      if (t.isNotEmpty && !RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(t)) {
        return false;
      }
    }
    return _customSum == _total;
  }

  String? _amountFor(String userId) {
    final parts = _mode == 'EVEN'
        ? widget.bill.previewEven
        : _mode == 'BY_ITEM'
        ? widget.bill.previewByItem
        : const <BillPreviewPart>[];
    for (final p in parts) {
      if (p.userId == userId) return p.amountGhs;
    }
    // A split already saved in this mode shows its own figures.
    if (widget.bill.bill?.splitMode == _mode) {
      return widget.bill.bill?.shareOf(userId)?.amountGhs ?? '0.00';
    }
    // Evenly, worked out the way the server does: whole pesewas, the
    // first people get the odd one.
    if (_mode == 'EVEN' && widget.bill.people.isNotEmpty) {
      final n = widget.bill.people.length;
      final i = widget.bill.people.indexWhere((p) => p.id == userId);
      if (i < 0) return null;
      return cedisFromPesewas(_total ~/ n + (i < _total % n ? 1 : 0));
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final left = _total - _customSum;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _grabber(c),
            _title(
              c,
              'Change split',
              sub:
                  'Total ${ghs(widget.bill.totalGhs)} for '
                  '${widget.bill.people.length} people. Everyone at the table is told.',
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: c.softSurface,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  for (final (mode, label, icon) in const [
                    ('BY_ITEM', 'By order', HugeIconsStroke.menuRestaurant),
                    ('EVEN', 'Evenly', HugeIconsStroke.divideSign),
                    ('CUSTOM', 'Amounts', HugeIconsStroke.pieChart),
                  ])
                    Expanded(
                      child: GestureDetector(
                        key: Key('split-mode-$mode'),
                        onTap: () => setState(() => _mode = mode),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          decoration: BoxDecoration(
                            color: _mode == mode
                                ? c.accent
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                icon,
                                size: 15,
                                color: _mode == mode
                                    ? c.onAccent
                                    : c.textSecondary,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                label,
                                style: TextStyle(
                                  color: _mode == mode
                                      ? c.onAccent
                                      : c.textSecondary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(switch (_mode) {
              'BY_ITEM' =>
                'Split by what you ordered: each person pays for their own lines. Lines nobody claimed are shared evenly, and tax is shared in proportion. Anyone can tap a line to say who had it.',
              'EVEN' =>
                'Everyone pays the same. An odd pesewa goes to the first people.',
              _ => 'Type what each person pays. It must add up to the total.',
            }, style: TextStyle(color: c.textTertiary, fontSize: 11.5)),
            const SizedBox(height: 10),
            for (final p in widget.bill.people)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    BillAvatar(person: p, size: 32),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        p.id == widget.bill.viewerId ? 'You' : p.firstName,
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (_mode == 'CUSTOM')
                      SizedBox(
                        width: 112,
                        child: TextField(
                          key: Key('split-custom-${p.id}'),
                          controller: _custom[p.id],
                          onChanged: (_) => setState(() {}),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                              RegExp(r'[0-9.]'),
                            ),
                          ],
                          textAlign: TextAlign.end,
                          style: TextStyle(
                            color: c.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                          decoration: InputDecoration(
                            isDense: true,
                            prefixText: 'GH₵ ',
                            filled: true,
                            fillColor: c.softSurface,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      )
                    else
                      Text(
                        _amountFor(p.id) == null ? '—' : ghs(_amountFor(p.id)),
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                  ],
                ),
              ),
            if (_mode == 'CUSTOM') ...[
              const SizedBox(height: 6),
              Text(
                left == 0
                    ? 'Adds up to the total.'
                    : left > 0
                    ? '${ghs(cedisFromPesewas(left))} still to share out'
                    : '${ghs(cedisFromPesewas(-left))} more than the total',
                key: const Key('split-custom-left'),
                style: TextStyle(
                  color: left == 0 ? c.success : c.danger,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 16),
            ElevatedButton(
              key: const Key('split-confirm'),
              style: billPrimaryButton(context, c),
              onPressed: _mode == 'CUSTOM' && !_customValid
                  ? null
                  : () => Navigator.of(context).pop(
                      SplitChoice(
                        _mode,
                        amounts: _mode == 'CUSTOM'
                            ? {
                                for (final e in _custom.entries)
                                  if (e.value.text.trim().isNotEmpty &&
                                      pesewas(e.value.text.trim()) > 0)
                                    e.key: cedisFromPesewas(
                                      pesewas(e.value.text.trim()),
                                    ),
                              }
                            : null,
                      ),
                    ),
              child: const Text('Use this split'),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Who had a line ──────────────────────────────────────────────────────────

/// CLAIM ("I had this"), UNCLAIM ("I didn't have this") or SHARE (the
/// whole table had it); null when dismissed.
Future<String?> showLineSheet(
  BuildContext context, {
  required ThemeProvider theme,
  required BillLine line,
  required String Function(BillPerson?) nameOf,
}) => _sheet<String>(
  context,
  theme,
  (ctx, c) => LineSheet(line: line, colors: c, nameOf: nameOf),
);

class LineSheet extends StatelessWidget {
  const LineSheet({
    super.key,
    required this.line,
    required this.colors,
    required this.nameOf,
  });
  final BillLine line;
  final AzamanColors colors;
  final String Function(BillPerson?) nameOf;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final who = line.sharedByTable
        ? 'Shared by the table'
        : line.paidForBy.isEmpty
        ? 'Nobody yet'
        : '${namesOf(line.paidForBy, nameOf)} ${line.paidForBy.length == 1 ? 'pays' : 'share'} for this';
    Widget option(String action, String label, String hint, IconData icon) =>
        InkWell(
          key: Key('line-$action'),
          borderRadius: BorderRadius.circular(14),
          onTap: () => Navigator.of(context).pop(action),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: c.softSurface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, size: 19, color: c.textPrimary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        hint,
                        style: TextStyle(color: c.textTertiary, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
    return SafeArea(
      child: Padding(
        key: const Key('line-sheet'),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _grabber(c),
            _title(
              c,
              '${line.quantity}× ${line.name} · ${ghs(line.lineTotalGhs)}',
              sub: who,
            ),
            const SizedBox(height: 10),
            if (line.canClaim)
              option(
                'CLAIM',
                'I had this',
                line.paidForBy.isEmpty || line.sharedByTable
                    ? 'It goes on your part.'
                    : 'You share it with ${namesOf(line.paidForBy, nameOf)}.',
                HugeIconsStroke.userAdd01,
              ),
            if (line.canUnclaim)
              option(
                'UNCLAIM',
                "I didn't have this",
                line.paidForBy.length > 1
                    ? 'It comes off your part.'
                    : 'Nobody else has it, so the table shares it.',
                HugeIconsStroke.userRemove01,
              ),
            if (line.canShare)
              option(
                'SHARE',
                'Shared by the table',
                'Everyone at the table pays the same part of it.',
                HugeIconsStroke.userGroup,
              ),
          ],
        ),
      ),
    );
  }
}

// ── Ask a friend ────────────────────────────────────────────────────────────

Future<BillFriend?> showAskFriendSheet(
  BuildContext context, {
  required ThemeProvider theme,
  required Future<List<BillFriend>> friends,
  required String amountGhs,
  required String? businessName,
  String? title,
  String? subtitle,
}) => _sheet<BillFriend>(
  context,
  theme,
  (ctx, c) => AskFriendSheet(
    colors: c,
    friends: friends,
    amountGhs: amountGhs,
    businessName: businessName,
    title: title,
    subtitle: subtitle,
  ),
);

class AskFriendSheet extends StatefulWidget {
  const AskFriendSheet({
    super.key,
    required this.colors,
    required this.friends,
    required this.amountGhs,
    this.businessName,
    this.title,
    this.subtitle,
  });
  final AzamanColors colors;
  final Future<List<BillFriend>> friends;
  final String amountGhs;
  final String? businessName;

  /// Another use of the same friend list (adding a companion to a room
  /// bill): its own title and line, instead of "Ask a friend to pay".
  final String? title;
  final String? subtitle;

  @override
  State<AskFriendSheet> createState() => _AskFriendSheetState();
}

class _AskFriendSheetState extends State<AskFriendSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.75,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _grabber(c),
              _title(
                c,
                widget.title ?? 'Ask a friend to pay',
                sub:
                    widget.subtitle ??
                    '${ghs(widget.amountGhs)}'
                        '${widget.businessName == null ? '' : ' at ${widget.businessName}'}'
                        '. It stays your bill; they pay it in your name from their wallet.',
              ),
              const SizedBox(height: 12),
              TextField(
                onChanged: (v) =>
                    setState(() => _query = v.trim().toLowerCase()),
                style: TextStyle(color: c.textPrimary),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Search friends',
                  hintStyle: TextStyle(color: c.textTertiary),
                  prefixIcon: Icon(
                    HugeIconsStroke.search01,
                    size: 18,
                    color: c.textTertiary,
                  ),
                  filled: true,
                  fillColor: c.softSurface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: FutureBuilder<List<BillFriend>>(
                  future: widget.friends,
                  builder: (ctx, snap) {
                    if (snap.connectionState != ConnectionState.done) {
                      return const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      );
                    }
                    final all = snap.data ?? const <BillFriend>[];
                    final list = all
                        .where(
                          (f) =>
                              _query.isEmpty ||
                              f.name.toLowerCase().contains(_query),
                        )
                        .toList();
                    if (list.isEmpty) {
                      return Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          all.isEmpty
                              ? 'Add friends on Azaman to send them a bill.'
                              : 'No friend by that name.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: c.textSecondary),
                        ),
                      );
                    }
                    return ListView.builder(
                      shrinkWrap: true,
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final f = list[i];
                        return InkWell(
                          key: Key('ask-friend-${f.userId}'),
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => Navigator.of(context).pop(f),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 8,
                              horizontal: 4,
                            ),
                            child: Row(
                              children: [
                                BillAvatar(
                                  person: BillPerson(
                                    id: f.userId,
                                    name: f.name,
                                    avatarUrl: f.avatarUrl,
                                  ),
                                  size: 38,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    f.name,
                                    style: TextStyle(
                                      color: c.textPrimary,
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                Icon(
                                  HugeIconsStroke.sent,
                                  size: 18,
                                  color: c.textTertiary,
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Receipt ─────────────────────────────────────────────────────────────────

Future<void> showBillReceiptSheet(
  BuildContext context, {
  required ThemeProvider theme,
  required BillReceipt receipt,
  String? viewerId,
}) => _sheet<void>(
  context,
  theme,
  (ctx, c) => BillReceiptView(receipt: receipt, colors: c, viewerId: viewerId),
);

class BillReceiptView extends StatelessWidget {
  const BillReceiptView({
    super.key,
    required this.receipt,
    required this.colors,
    this.viewerId,
  });
  final BillReceipt receipt;
  final AzamanColors colors;
  final String? viewerId;

  String _name(BillPerson? p, {bool start = true}) => p == null
      ? 'Someone'
      : (p.id == viewerId ? (start ? 'You' : 'you') : p.firstName);

  @override
  Widget build(BuildContext context) {
    final c = colors;
    Widget row(String k, String v, {bool strong = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(k, style: TextStyle(color: c.textSecondary, fontSize: 13)),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              v,
              textAlign: TextAlign.end,
              style: TextStyle(
                color: c.textPrimary,
                fontSize: strong ? 15 : 13,
                fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    return SafeArea(
      child: Padding(
        key: const Key('bill-receipt'),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _grabber(c),
            Row(
              children: [
                Icon(HugeIconsStroke.invoice03, size: 20, color: c.success),
                const SizedBox(width: 8),
                Text(
                  'Paid',
                  style: TextStyle(
                    color: c.success,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const Spacer(),
                Text(
                  receipt.receiptRef,
                  style: TextStyle(color: c.textTertiary, fontSize: 11.5),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              ghs(receipt.amountGhs),
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 30,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (receipt.businessName != null)
              Text(
                [
                  receipt.businessName!,
                  if (receipt.tableLabel != null) receipt.tableLabel!,
                ].join(' · '),
                style: TextStyle(color: c.textSecondary, fontSize: 13),
              ),
            const SizedBox(height: 14),
            if (receipt.onBehalf)
              row(
                'Paid by',
                '${_name(receipt.paidBy)} for ${_name(receipt.paidFor, start: false)}',
              )
            else
              row('Paid by', _name(receipt.paidBy)),
            row('Bill in the name of', _name(receipt.paidFor)),
            for (final b in receipt.breakdown)
              row(
                b.sharedWith != null && b.sharedWith! > 1
                    ? '${b.name} (shared by ${b.sharedWith})'
                    : b.name,
                ghs(b.amountGhs),
              ),
            Divider(color: c.divider, height: 20),
            row('Bill total', ghs(receipt.billTotalGhs)),
            row('Paid so far', ghs(receipt.billPaidGhs)),
            row(
              receipt.billStatus == 'PAID' ? 'Bill settled' : 'Still to pay',
              ghs(receipt.billRemainingGhs),
              strong: true,
            ),
          ],
        ),
      ),
    );
  }
}
