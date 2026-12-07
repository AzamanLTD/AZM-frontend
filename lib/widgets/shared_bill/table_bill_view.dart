// lib/widgets/shared_bill/table_bill_view.dart
// =============================================================================
// A restaurant table's shared bill: who is at the table, what each person
// ordered, and — once the bill is split — each person's part with who paid
// it ("Paid by Kofi for Ama"). Flat, compact cards on the screen's lower tone;
// squircle avatars; no shadows or glows. Every figure comes from the server.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/shared_bill_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/chat_avatar.dart';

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
  });

  final TableBill bill;

  /// The lower tone's colour set (cards sit on it).
  final AzamanColors colors;
  final void Function(BillPerson guest)? onRemoveGuest;
  final void Function(String paymentId)? onOpenReceipt;

  String _nameOf(BillPerson? p) {
    if (p == null) return 'Someone';
    if (p.id == bill.viewerId) return 'You';
    return p.firstName;
  }

  @override
  Widget build(BuildContext context) {
    final shared = bill.bill;
    return ListView(
      key: const Key('table-bill-view'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      children: [
        _PeopleStrip(
          bill: bill,
          colors: colors,
          nameOf: _nameOf,
          onRemoveGuest: onRemoveGuest,
        ),
        const SizedBox(height: 12),
        if (shared != null) ...[
          _BillCard(
            bill: bill,
            shared: shared,
            colors: colors,
            nameOf: _nameOf,
            onOpenReceipt: onOpenReceipt,
          ),
          const SizedBox(height: 12),
        ],
        for (final group in bill.linesByPerson) ...[
          _LinesCard(
            person: group.$1,
            lines: group.$2,
            colors: colors,
            title: group.$1 == null
                ? 'Added by the waiter · shared'
                : '${_nameOf(group.$1)} ordered',
          ),
          const SizedBox(height: 10),
        ],
        if (bill.totalGhs != null)
          _TotalsCard(bill: bill, colors: colors),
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
  const _PeopleStrip({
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
    final canRemove = bill.isHost &&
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
              Icon(HugeIconsStroke.userGroup, size: 16, color: colors.textSecondary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  bill.people.length == 1
                      ? 'Just you at this table'
                      : '${bill.people.length} at this table',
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
                            fontSize: 10.5,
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
  'BY_ITEM' => 'Split by item',
  'CUSTOM' => 'Custom amounts',
  _ => 'One bill',
};

class _BillCard extends StatelessWidget {
  const _BillCard({
    required this.bill,
    required this.shared,
    required this.colors,
    required this.nameOf,
    this.onOpenReceipt,
  });
  final TableBill bill;
  final SharedBill shared;
  final AzamanColors colors;
  final String Function(BillPerson?) nameOf;
  final void Function(String paymentId)? onOpenReceipt;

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
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              _Pill(
                text: shared.isPaid ? 'Paid' : '${ghs(shared.remainingGhs)} left',
                fill: shared.isPaid
                    ? colors.success.withValues(alpha: 0.16)
                    : colors.softSurface,
                ink: shared.isPaid ? colors.success : colors.textPrimary,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            ghs(shared.totalGhs),
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 26,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
            ),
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
            InkWell(
              key: Key('bill-share-${s.id}'),
              borderRadius: BorderRadius.circular(12),
              onTap: s.isPaid && s.paymentId != null && onOpenReceipt != null
                  ? () => onOpenReceipt!(s.paymentId!)
                  : null,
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
                            nameOf(s.person),
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            _status(s),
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
                        decoration: s.isPaid ? TextDecoration.lineThrough : null,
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
        ],
      ),
    );
  }
}

class _LinesCard extends StatelessWidget {
  const _LinesCard({
    required this.person,
    required this.lines,
    required this.colors,
    required this.title,
  });
  final BillPerson? person;
  final List<BillLine> lines;
  final AzamanColors colors;
  final String title;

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
              Icon(HugeIconsStroke.restaurant01, size: 18, color: colors.textSecondary),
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
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                SizedBox(
                  width: 26,
                  child: Text(
                    '${l.quantity}×',
                    style: TextStyle(color: colors.textTertiary, fontSize: 13),
                  ),
                ),
                Expanded(
                  child: Text(
                    l.name,
                    style: TextStyle(color: colors.textPrimary, fontSize: 13.5),
                  ),
                ),
                Text(
                  ghs(l.lineTotalGhs),
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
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
        Text(
          label,
          style: TextStyle(
            color: strong ? colors.textPrimary : colors.textSecondary,
            fontSize: strong ? 14 : 12.5,
            fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
        const Spacer(),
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
