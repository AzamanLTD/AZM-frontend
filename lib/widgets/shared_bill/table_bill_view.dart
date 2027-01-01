// lib/widgets/shared_bill/table_bill_view.dart
// =============================================================================
// A restaurant table's shared bill: who is at the table, what each person
// ordered and who is paying for each line, and — once the restaurant brings
// the bill — each person's part with who paid it ("Paid by Kofi for Ama").
// Nobody has to split first: by default each pays what they ordered. Anyone
// can tap a line to say who had it; the host can change the whole split. Flat, compact cards on the screen's lower tone;
// squircle avatars; no shadows or glows. Every figure comes from the server.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/kitchen_state.dart';
import 'package:azaman/models/shared_bill_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/shared_bill/dine_in_kitchen_timeline.dart';
import 'package:azaman/widgets/shared_bill/kitchen_state_pill.dart';

/// Squircle avatar used throughout the shared bill.
class BillAvatar extends StatelessWidget {
  const BillAvatar({super.key, required this.person, this.size = 34});
  final BillPerson? person;
  final double size;

  @override
  Widget build(BuildContext context) => ChatAvatar(
    name: person?.name ?? 'Table',
    imageUrl: person?.avatarUrl,
    size: size,
    cornerRadius: size * 0.32,
  );
}

class TableBillView extends StatelessWidget {
  const TableBillView({
    super.key,
    required this.bill,
    required this.colors,
    this.onRemoveGuest,
    this.onOpenReceipt,
    this.onLineTap,
    this.onChangeSplit,
    this.roomBill = false,
    this.kitchenByLine,
    this.now,
  });

  final TableBill bill;

  final bool roomBill;

  /// The clock for "In kitchen for N min" (tests pass a fixed one).
  final DateTime? now;

  /// Where each line is in the kitchen, by line id, from the tab read. It is
  /// only the fallback: a line's own `kitchenState` on the shared-bill read
  /// wins when the server sent one. Null when the caller has none. A line
  /// missing from it, or null in it, reads "—". When no line has a known
  /// state (an older server) nothing shows.
  final Map<String, KitchenState?>? kitchenByLine;

  /// The lower tone's colour set (cards sit on it).
  final AzamanColors colors;
  final void Function(BillPerson guest)? onRemoveGuest;
  final void Function(String paymentId)? onOpenReceipt;

  /// Someone taps a line they can say something about.
  final void Function(BillLine line)? onLineTap;

  /// The host's "Change split".
  final VoidCallback? onChangeSplit;

  String _nameOf(BillPerson? p) {
    if (p == null) return 'Someone';
    if (p.id == bill.viewerId) return 'You';
    return p.firstName;
  }

  @override
  Widget build(BuildContext context) {
    final shared = bill.bill;
    final kitchen = kitchenByLine;
    // The server's per-line state first; the join by line id only when an
    // older server sent none.
    final resolved = <String, KitchenState?>{
      for (final l in bill.items) l.id: l.kitchenState ?? kitchen?[l.id],
    };
    final kitchenStates = [for (final l in bill.items) resolved[l.id]];
    final showKitchen =
        kitchenStates.any((s) => s != null) && bill.items.isNotEmpty;
    return ListView(
      key: const Key('table-bill-view'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      children: [
        _PeopleStrip(
          roomBill: roomBill,
          bill: bill,
          colors: colors,
          nameOf: _nameOf,
          onRemoveGuest: onRemoveGuest,
        ),
        const SizedBox(height: 12),
        if (showKitchen) ...[
          if (roomBill)
            KitchenProgressCard(states: kitchenStates, colors: colors)
          else
            DineInKitchenTimeline(states: kitchenStates, colors: colors),
          const SizedBox(height: 12),
        ],
        if (shared != null) ...[
          _BillCard(
            bill: bill,
            shared: shared,
            colors: colors,
            nameOf: _nameOf,
            onOpenReceipt: onOpenReceipt,
            onChangeSplit: bill.canChangeSplit && bill.people.length > 1
                ? onChangeSplit
                : null,
          ),
          const SizedBox(height: 12),
        ] else if (bill.previewByItem.isNotEmpty && bill.people.length > 1) ...[
          _PreviewCard(bill: bill, colors: colors, nameOf: _nameOf),
          const SizedBox(height: 12),
        ],
        for (final group in bill.linesByPerson) ...[
          _LinesCard(
            roomBill: roomBill,
            person: group.$1,
            lines: group.$2,
            colors: colors,
            nameOf: _nameOf,
            onLineTap: bill.linesOpen ? onLineTap : null,
            kitchen: showKitchen ? resolved : null,
            now: now,
            title: group.$1 == null
                ? (roomBill ? 'Added by the hotel' : 'Added by the waiter')
                : '${_nameOf(group.$1)} ordered',
          ),
          const SizedBox(height: 10),
        ],
        if (bill.linesOpen &&
            onLineTap != null &&
            bill.people.length > 1 &&
            bill.items.any((l) => l.canChange)) ...[
          Padding(
            key: const Key('bill-lines-hint'),
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
            child: Text(
              'Shared something, or had a bite of someone else\'s? Tap a line to say who had it.',
              style: TextStyle(color: colors.textTertiary, fontSize: 11.5),
            ),
          ),
        ],
        if (bill.totalGhs != null) _TotalsCard(bill: bill, colors: colors),
      ],
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.colors, required this.child, this.padding});
  final AzamanColors colors;
  final Widget child;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: padding ?? const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: colors.card,
      borderRadius: BorderRadius.circular(18),
    ),
    child: child,
  );
}

class _PeopleStrip extends StatelessWidget {
  final bool roomBill;
  const _PeopleStrip({
    required this.roomBill,
    required this.bill,
    required this.colors,
    required this.nameOf,
    this.onRemoveGuest,
  });
  final TableBill bill;
  final AzamanColors colors;
  final String Function(BillPerson?) nameOf;
  final void Function(BillPerson guest)? onRemoveGuest;

  @override
  Widget build(BuildContext context) {
    final canRemove =
        bill.isHost &&
        onRemoveGuest != null &&
        !(bill.bill?.locked ?? false) &&
        (bill.status == 'OPEN' || bill.status == 'FINALIZED');
    return _Card(
      colors: colors,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                HugeIconsStroke.userGroup,
                size: 16,
                color: colors.textSecondary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  bill.people.length == 1
                      ? (roomBill ? 'Your room bill' : 'Just you at this table')
                      : (roomBill
                            ? '${bill.people.length} on this bill'
                            : '${bill.people.length} at this table'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 14,
            runSpacing: 10,
            children: [
              for (final p in bill.people)
                GestureDetector(
                  key: Key('table-person-${p.id}'),
                  onLongPress: canRemove && !p.isHost
                      ? () => onRemoveGuest!(p)
                      : null,
                  child: SizedBox(
                    width: 56,
                    child: Column(
                      children: [
                        BillAvatar(person: p, size: 40),
                        const SizedBox(height: 4),
                        Text(
                          nameOf(p),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          p.isHost ? 'Host' : 'Guest',
                          style: TextStyle(
                            color: colors.textTertiary,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          if (canRemove && bill.people.length > 1) ...[
            const SizedBox(height: 8),
            Text(
              'Press and hold a guest to take them off the bill.',
              style: TextStyle(color: colors.textTertiary, fontSize: 11),
            ),
          ],
        ],
      ),
    );
  }
}

String splitModeLabel(String mode) => switch (mode) {
  'EVEN' => 'Split evenly',
  'CUSTOM' => 'Split into set amounts',
  _ => 'Split by what you ordered',
};

/// "You", "Kofi", "You & Kofi", "Kofi, Esi & Yaw".
String namesOf(List<BillPerson> people, String Function(BillPerson?) nameOf) {
  final names = [for (final p in people) nameOf(p)];
  if (names.isEmpty) return 'The table';
  if (names.length == 1) return names.first;
  return '${names.sublist(0, names.length - 1).join(', ')} & ${names.last}';
}

class _PreviewCard extends StatelessWidget {
  const _PreviewCard({
    required this.bill,
    required this.colors,
    required this.nameOf,
  });
  final TableBill bill;
  final AzamanColors colors;
  final String Function(BillPerson?) nameOf;

  @override
  Widget build(BuildContext context) => _Card(
    colors: colors,
    child: Column(
      key: const Key('table-bill-preview'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'So far, by what each of you ordered',
          style: TextStyle(
            color: colors.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        for (final part in bill.previewByItem)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                BillAvatar(person: bill.personById(part.userId), size: 28),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    nameOf(bill.personById(part.userId)),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  ghs(part.amountGhs),
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 4),
        Text(
          'Everyone pays their own part when the bill comes. Nobody needs to split it.',
          style: TextStyle(color: colors.textTertiary, fontSize: 11.5),
        ),
      ],
    ),
  );
}

class _BillCard extends StatelessWidget {
  const _BillCard({
    required this.bill,
    required this.shared,
    required this.colors,
    required this.nameOf,
    this.onOpenReceipt,
    this.onChangeSplit,
  });
  final TableBill bill;
  final SharedBill shared;
  final AzamanColors colors;
  final String Function(BillPerson?) nameOf;
  final void Function(String paymentId)? onOpenReceipt;
  final VoidCallback? onChangeSplit;

  String _status(BillShare s) {
    if (s.isPaid) {
      if (s.paidByFriend && s.paidBy != null) {
        final forWhom = nameOf(s.person);
        return 'Paid by ${nameOf(s.paidBy)} for ${forWhom == 'You' ? 'you' : forWhom}';
      }
      return 'Paid';
    }
    if (s.pendingPayer != null) return 'Sent to ${nameOf(s.pendingPayer)}';
    return 'To pay';
  }

  @override
  Widget build(BuildContext context) {
    return _Card(
      colors: colors,
      child: Column(
        key: const Key('table-bill-card'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  splitModeLabel(shared.splitMode),
                  key: const Key('bill-split-mode'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (onChangeSplit != null) ...[
                GestureDetector(
                  key: const Key('bill-change-split'),
                  onTap: onChangeSplit,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: colors.softSurface,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          HugeIconsStroke.divideSign,
                          size: 13,
                          color: colors.textPrimary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Change split',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  ghs(shared.totalGhs),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                  ),
                ),
              ),
              _Pill(
                text: shared.isPaid
                    ? 'Paid'
                    : '${ghs(shared.remainingGhs)} left',
                fill: shared.isPaid
                    ? colors.success.withValues(alpha: 0.16)
                    : colors.softSurface,
                ink: shared.isPaid ? colors.success : colors.textPrimary,
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: shared.progress,
              minHeight: 6,
              backgroundColor: colors.softSurface,
              color: colors.success,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${ghs(shared.paidGhs)} paid of ${ghs(shared.totalGhs)}',
            style: TextStyle(color: colors.textTertiary, fontSize: 11.5),
          ),
          const SizedBox(height: 10),
          for (final s in shared.shares)
            _ShareRow(
              share: s,
              colors: colors,
              nameOf: nameOf,
              status: _status(s),
              onOpenReceipt: onOpenReceipt,
            ),
        ],
      ),
    );
  }
}

/// One person's part: who it is, what it comes to, whether the server says it
/// is paid and by whom. A chevron opens what is in the part (the server's
/// breakdown, by item). Paid shows only once the server reports the share
/// paid; tapping a paid part opens its receipt.
class _ShareRow extends StatefulWidget {
  const _ShareRow({
    required this.share,
    required this.colors,
    required this.nameOf,
    required this.status,
    this.onOpenReceipt,
  });
  final BillShare share;
  final AzamanColors colors;
  final String Function(BillPerson?) nameOf;
  final String status;
  final void Function(String paymentId)? onOpenReceipt;

  @override
  State<_ShareRow> createState() => _ShareRowState();
}

class _ShareRowState extends State<_ShareRow> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.share;
    final colors = widget.colors;
    final canOpenReceipt =
        s.isPaid && s.paymentId != null && widget.onOpenReceipt != null;
    final hasParts = s.breakdown.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: InkWell(
                key: Key('bill-share-${s.id}'),
                borderRadius: BorderRadius.circular(12),
                onTap: canOpenReceipt
                    ? () => widget.onOpenReceipt!(s.paymentId!)
                    : null,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        BillAvatar(person: s.person, size: 32),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.nameOf(s.person),
                                style: TextStyle(
                                  color: colors.textPrimary,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                widget.status,
                                style: TextStyle(
                                  color: s.isPaid
                                      ? colors.success
                                      : colors.textTertiary,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          ghs(s.amountGhs),
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            decoration: s.isPaid
                                ? TextDecoration.lineThrough
                                : null,
                            decorationColor: colors.textTertiary,
                          ),
                        ),
                        if (s.isPaid) ...[
                          const SizedBox(width: 6),
                          Icon(
                            HugeIconsStroke.checkmarkCircle02,
                            size: 18,
                            color: colors.success,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (hasParts)
              IconButton(
                key: Key('bill-share-toggle-${s.id}'),
                tooltip: _open
                    ? 'Hide what is in this part'
                    : 'What is in this part',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: () => setState(() => _open = !_open),
                icon: Icon(
                  _open
                      ? HugeIconsStroke.arrowUp01
                      : HugeIconsStroke.arrowDown01,
                  size: 18,
                  color: colors.textSecondary,
                ),
              ),
          ],
        ),
        if (_open && hasParts)
          Container(
            key: Key('bill-share-parts-${s.id}'),
            margin: const EdgeInsets.only(left: 42, bottom: 6),
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            decoration: BoxDecoration(
              color: colors.softSurface,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                for (final b in s.breakdown)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            (b.sharedWith ?? 1) > 1
                                ? '${b.name} · split ${b.sharedWith} ways'
                                : b.name,
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          ghs(b.amountGhs),
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _LinesCard extends StatelessWidget {
  final bool roomBill;
  const _LinesCard({
    required this.roomBill,
    required this.person,
    required this.lines,
    required this.colors,
    required this.title,
    required this.nameOf,
    this.onLineTap,
    this.kitchen,
    this.now,
  });

  final DateTime? now;

  /// Kitchen state by line id; null hides the status (see TableBillView).
  final Map<String, KitchenState?>? kitchen;
  final BillPerson? person;
  final List<BillLine> lines;
  final AzamanColors colors;
  final String title;
  final String Function(BillPerson?) nameOf;
  final void Function(BillLine line)? onLineTap;

  /// Who pays for a line, when that is not simply the person who ordered it.
  String? _payingFor(BillLine l) {
    if (l.sharedByTable) {
      return roomBill ? 'Shared by the guests' : 'Shared by the table';
    }
    if (l.paidForBy.isEmpty) return null;
    if (l.paidForBy.length == 1 && l.paidForBy.first.id == l.orderedBy?.id) {
      return null;
    }
    return '${namesOf(l.paidForBy, nameOf)} ${l.paidForBy.length == 1 ? 'had' : 'shared'} this';
  }

  /// "In kitchen for 12 min" for a dish being cooked, only from the server's
  /// `kitchenStateSince`; "—" when the server sent none. Never 0.
  String? _inKitchen(BillLine l) {
    final state = kitchen?[l.id];
    if (state != KitchenState.sent && state != KitchenState.preparing) {
      return null;
    }
    final since = l.kitchenStateSince;
    if (since == null) return 'In kitchen for —';
    final elapsed = (now ?? DateTime.now()).difference(since);
    if (elapsed.isNegative) return 'In kitchen for —';
    final mins = elapsed.inMinutes;
    return mins < 1 ? 'In kitchen for under 1 min' : 'In kitchen for $mins min';
  }

  /// "Ama's part: Paid by Kofi" for each paid part of a line, only from the
  /// line's `paidBy`. A friend the server did not name reads "a friend".
  List<String> _paidParts(BillLine l) => [
    for (final p in l.paidBy)
      () {
        final who = p.paidByFriend
            ? (p.payer == null ? 'a friend' : nameOf(p.payer))
            : (p.payer == null ? null : nameOf(p.payer));
        final name = p.person == null ? null : nameOf(p.person);
        final owner = name == null
            ? 'Part'
            : name == 'You'
            ? 'Your part'
            : '$name\'s part';
        final amount = p.amountGhs == null ? '' : ' · ${ghs(p.amountGhs)}';
        return '$owner: ${who == null ? 'Paid' : 'Paid by $who'}$amount';
      }(),
  ];

  @override
  Widget build(BuildContext context) => _Card(
    colors: colors,
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (person != null)
              BillAvatar(person: person, size: 22)
            else
              Icon(
                roomBill
                    ? HugeIconsStroke.hotel01
                    : HugeIconsStroke.restaurant01,
                size: 18,
                color: colors.textSecondary,
              ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        for (final l in lines)
          InkWell(
            key: Key('bill-line-${l.id}'),
            borderRadius: BorderRadius.circular(10),
            onTap: onLineTap != null && l.canChange
                ? () => onLineTap!(l)
                : null,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: onLineTap != null && l.canChange ? 48 : 0,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 26,
                      child: Text(
                        '${l.quantity}×',
                        style: TextStyle(
                          color: colors.textTertiary,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l.name,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 13.5,
                            ),
                          ),
                          if (kitchen != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: KitchenStatePill(
                                key: ValueKey('kitchen-state-${l.id}'),
                                state: kitchen![l.id],
                                colors: colors,
                              ),
                            ),
                          if (_inKitchen(l) != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                _inKitchen(l)!,
                                key: Key('bill-line-in-kitchen-${l.id}'),
                                style: TextStyle(
                                  color: colors.textTertiary,
                                  fontSize: 11.5,
                                ),
                              ),
                            ),
                          for (final (i, text) in _paidParts(l).indexed)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                text,
                                key: Key('bill-line-paid-by-${l.id}-$i'),
                                style: TextStyle(
                                  color: colors.success,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          if (_payingFor(l) != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                _payingFor(l)!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: l.mine
                                      ? colors.accent
                                      : colors.textTertiary,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Text(
                      ghsOrDash(l.lineTotalGhs),
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (l.locked) ...[
                      const SizedBox(width: 6),
                      Text(
                        // Money was paid on this line. When several people
                        // share it, only some parts may be paid.
                        l.sharedByTable || l.paidForBy.length > 1
                            ? 'Part paid'
                            : 'Paid',
                        key: Key('bill-line-paid-${l.id}'),
                        style: TextStyle(
                          color: colors.success,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                    if (onLineTap != null) ...[
                      const SizedBox(width: 4),
                      SizedBox(
                        width: 18,
                        child: l.canChange
                            ? Icon(
                                HugeIconsStroke.moreVertical,
                                size: 16,
                                color: colors.textTertiary,
                              )
                            : null,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class _TotalsCard extends StatelessWidget {
  const _TotalsCard({required this.bill, required this.colors});
  final TableBill bill;
  final AzamanColors colors;

  Widget _row(String label, String? value, {bool strong = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: strong ? colors.textPrimary : colors.textSecondary,
              fontSize: strong ? 14 : 12.5,
              fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
        Text(
          ghs(value),
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: strong ? 14 : 12.5,
            fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => _Card(
    colors: colors,
    padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
    child: Column(
      children: [
        _row('Subtotal', bill.subtotalGhs),
        if (pesewas(bill.taxTotalGhs) > 0) _row('Tax', bill.taxTotalGhs),
        _row('Total', bill.totalGhs, strong: true),
      ],
    ),
  );
}

class _Pill extends StatelessWidget {
  const _Pill({required this.text, required this.fill, required this.ink});
  final String text;
  final Color fill;
  final Color ink;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: fill,
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(
      text,
      style: TextStyle(color: ink, fontSize: 11, fontWeight: FontWeight.w700),
    ),
  );
}
