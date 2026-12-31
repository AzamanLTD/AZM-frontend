// =============================================================================
// ROOM BILL, inside Your stay: the stay's one bill, live.
//
// Shown once the stay has a bill (from check-in, with the room bill switched
// on). It lists what is on the bill, who ordered what, and the total, and
// leads to the dine-in tab screen for everything else, because the room bill
// IS a dine-in tab:
//
//   • "Order room service": the hotel's menu, on the bill; the kitchen
//     gets the ticket with the room number;
//   • Guests review a final bill and pay the hotel directly at launch.
//     A disabled folio retains its lines here without reopening live controls.
//   • "Add who's staying with you": the guest who booked adds an Azaman
//     friend, who can then see the bill, order on it and pay their part.
//
// Live: the bill reloads when the server says a line was added
// (dine_in_item_added on the guest's socket), when the guest comes back from
// the dine-in screen, and on pull to refresh.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/launch/money_phase.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/models/room_bill_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/room_bill_service.dart';
import 'package:azaman/services/shared_bill_service.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/shared_bill/shared_bill_sheets.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/widgets/az_message.dart';

/// Whether a stay can have a room bill to show: from check-in on.
bool stayMayHaveRoomBill(ReservationSummary r) =>
    switch (r.status.toUpperCase()) {
      'CHECKED_IN' || 'CHECKED_OUT' || 'COMPLETED' => true,
      _ => false,
    };

class RoomBillSection extends ConsumerStatefulWidget {
  final ReservationSummary stay;
  final AzTwoTone tone;

  /// How many lines show before "and N more"; the full bill is one tap away.
  static const visibleLines = 6;

  const RoomBillSection({super.key, required this.stay, required this.tone});

  @override
  ConsumerState<RoomBillSection> createState() => _RoomBillSectionState();
}

class _RoomBillSectionState extends ConsumerState<RoomBillSection> {
  SocketService? _socket;
  bool _adding = false;

  @override
  void initState() {
    super.initState();
    try {
      _socket = ref.read(socketServiceProvider);
      _socket!.onDineInTabEvent(_onTabEvent);
    } catch (_) {
      // No socket (tests, signed out): the bill still reloads on return
      // and on pull to refresh.
      _socket = null;
    }
  }

  @override
  void dispose() {
    _socket?.removeDineInTabEventListener(_onTabEvent);
    super.dispose();
  }

  void _onTabEvent(Map<String, dynamic> event) {
    if (!mounted) return;
    final bill = ref.read(roomBillProvider(widget.stay.id)).valueOrNull;
    final tabId = event['tabId']?.toString();
    if (bill?.tabId != null && tabId == bill!.tabId) {
      ref.invalidate(roomBillProvider(widget.stay.id));
    }
  }

  Future<void> _openBill(RoomBill bill) async {
    await context.push('/business-market/dine-in/${bill.tabId}');
    if (mounted) ref.invalidate(roomBillProvider(widget.stay.id));
  }

  Future<void> _addCompanion(RoomBill bill) async {
    final friends = ref.read(sharedBillServiceProvider).friends();
    final friend = await showAskFriendSheet(
      context,
      theme: ref.read(themeProvider),
      friends: friends,
      amountGhs: '0.00',
      businessName: widget.stay.businessName,
      title: "Who's staying with you?",
      subtitle: ref.read(payDirectOnlyProvider)
          ? 'They can see the room bill and order room service on it. '
                'The front desk confirms payment.'
          : 'They can see the room bill, order room service on it and pay '
                'their part at checkout.',
    );
    if (friend == null || !mounted) return;
    setState(() => _adding = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(roomBillServiceProvider)
          .addCompanion(widget.stay.id, friend.userId);
      messenger.showSnackBar(azMessage('${friend.name} is on your room bill.'));
    } catch (e) {
      messenger.showSnackBar(
        azMessage(
          e is ApiException && e.message.isNotEmpty
              ? e.message
              : 'Could not add ${friend.name}.',
        ),
      );
    }
    if (!mounted) return;
    setState(() => _adding = false);
    ref.invalidate(roomBillProvider(widget.stay.id));
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(roomBillProvider(widget.stay.id));
    final direct = ref.watch(payDirectOnlyProvider);
    final tone = widget.tone;
    final c = tone.lower;
    return async.when(
      // While it loads, nothing: the payment section below stays in place.
      loading: () => const SizedBox.shrink(),
      error: (_, _) => Padding(
        padding: const EdgeInsets.only(bottom: AzSpace.md),
        child: _Card(
          key: const Key('room-bill-error'),
          tone: tone,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Could not load your room bill.',
                  style: AzText.bodyS.copyWith(color: tone.lowerSecondaryInk),
                ),
              ),
              TextButton(
                onPressed: () =>
                    ref.invalidate(roomBillProvider(widget.stay.id)),
                child: const Text('Try again'),
              ),
            ],
          ),
        ),
      ),
      data: (bill) {
        // No bill yet (switched off, or nothing opened): nothing to show.
        if (!bill.exists) return const SizedBox.shrink();
        final readOnly = !bill.enabled && !bill.settled;
        final shown = readOnly
            ? bill.lines
            : bill.lines.take(RoomBillSection.visibleLines).toList();
        final more = bill.lines.length - shown.length;
        final people = [?bill.host, ...bill.companions];
        return Padding(
          padding: const EdgeInsets.only(bottom: AzSpace.md),
          child: _Card(
            key: const Key('room-bill'),
            tone: tone,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Room bill',
                        style: AzText.title.copyWith(
                          color: c.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Container(
                      key: const Key('room-bill-status'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: ShapeDecoration(
                        color: tone.lowerTrack,
                        shape: ContinuousRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      child: Text(
                        bill.status == 'FINALIZED' && (direct || readOnly)
                            ? 'Bill ready'
                            : bill.statusLabel,
                        style: AzText.label.copyWith(
                          color: c.textPrimary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                if (people.length > 1) ...[
                  const SizedBox(height: AzSpace.xxs),
                  Text(
                    'Shared by ${people.map((p) => p.name).join(', ')}',
                    key: const Key('room-bill-people'),
                    style: AzText.caption.copyWith(
                      color: tone.lowerSecondaryInk,
                    ),
                  ),
                ],
                const SizedBox(height: AzSpace.sm),
                if (bill.lines.isEmpty)
                  Text(
                    readOnly
                        ? 'No charges on this bill.'
                        : 'Nothing on the bill yet. Room service you order, and '
                              'what the hotel adds, shows here.',
                    key: const Key('room-bill-empty'),
                    style: AzText.bodyS.copyWith(color: tone.lowerSecondaryInk),
                  ),
                for (final line in shown) _Line(line: line, tone: tone),
                if (more > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: AzSpace.xxs),
                    child: Text(
                      'and $more more',
                      key: const Key('room-bill-more'),
                      style: AzText.caption.copyWith(
                        color: tone.lowerSecondaryInk,
                      ),
                    ),
                  ),
                if (bill.lines.isNotEmpty) ...[
                  Divider(height: 18, thickness: 1, color: c.divider),
                  if (bill.tax != null) ...[
                    _Amount(
                      label: 'Subtotal',
                      value: bill.subtotal?.label ?? '—',
                      tone: tone,
                    ),
                    _Amount(label: 'Tax', value: bill.tax!.label, tone: tone),
                  ],
                  _Amount(
                    label: bill.settled ? 'Paid' : 'Total',
                    value: bill.totalsKnown
                        ? (bill.total?.label ?? '—')
                        : 'Some prices are not set',
                    valueKey: const Key('room-bill-total'),
                    strong: true,
                    tone: tone,
                  ),
                ],
                const SizedBox(height: AzSpace.md),
                if (readOnly)
                  Text(
                    'This bill is view only. Ask the front desk about charges '
                    'or payment.',
                    style: AzText.caption.copyWith(
                      color: tone.lowerSecondaryInk,
                    ),
                  )
                else if (bill.enabled &&
                    bill.canPay &&
                    bill.status == 'FINALIZED')
                  _Primary(
                    key: Key(direct ? 'room-bill-review' : 'room-bill-pay'),
                    label: direct
                        ? 'Review room bill'
                        : 'Pay or split the bill',
                    icon: HugeIconsStroke.invoice01,
                    tone: tone,
                    onTap: () => _openBill(bill),
                  )
                else if (bill.enabled && bill.canOrder && bill.status == 'OPEN')
                  _Primary(
                    key: const Key('room-bill-order'),
                    label: 'Order room service',
                    icon: HugeIconsStroke.menuRestaurant,
                    tone: tone,
                    onTap: () => _openBill(bill),
                  )
                else
                  _Secondary(
                    key: const Key('room-bill-open'),
                    label: bill.settled ? 'See the receipt' : 'See the bill',
                    icon: HugeIconsStroke.invoice01,
                    tone: tone,
                    onTap: () => _openBill(bill),
                  ),
                if (bill.enabled &&
                    bill.canAddCompanion &&
                    bill.status == 'OPEN') ...[
                  const SizedBox(height: AzSpace.xs),
                  _Secondary(
                    key: const Key('room-bill-add-companion'),
                    label: _adding ? 'Adding…' : "Add who's staying with you",
                    icon: HugeIconsStroke.userAdd01,
                    tone: tone,
                    onTap: _adding ? null : () => _addCompanion(bill),
                  ),
                ],
                if (bill.enabled && bill.status == 'OPEN') ...[
                  const SizedBox(height: AzSpace.xs),
                  Text(
                    direct
                        ? 'Pay the hotel directly at checkout.'
                        : 'The front desk brings the bill at checkout. You can '
                              'then pay it together or split it.',
                    style: AzText.caption.copyWith(
                      color: tone.lowerSecondaryInk,
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Card extends StatelessWidget {
  final AzTwoTone tone;
  final Widget child;
  const _Card({super.key, required this.tone, required this.child});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(AzSpace.lg),
    decoration: ShapeDecoration(
      color: tone.lowerCard,
      shape: ContinuousRectangleBorder(borderRadius: BorderRadius.circular(40)),
    ),
    child: child,
  );
}

class _Line extends StatelessWidget {
  final RoomBillLine line;
  final AzTwoTone tone;
  const _Line({required this.line, required this.tone});

  @override
  Widget build(BuildContext context) {
    final c = tone.lower;
    final who = line.orderedBy == null
        ? 'From the hotel'
        : 'Ordered by ${line.orderedBy!.name}';
    return Padding(
      key: Key('room-bill-line-${line.id}'),
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line.quantity > 1
                      ? '${line.quantity} × ${line.name}'
                      : line.name,
                  style: AzText.body.copyWith(color: c.textPrimary),
                ),
                Text(
                  who,
                  style: AzText.caption.copyWith(color: tone.lowerSecondaryInk),
                ),
              ],
            ),
          ),
          Text(
            line.lineTotal?.label ?? 'No price set',
            style: AzText.body.copyWith(
              color: c.textPrimary,
              fontWeight: FontWeight.w600,
              fontFeatures: AzText.tabular,
            ),
          ),
        ],
      ),
    );
  }
}

class _Amount extends StatelessWidget {
  final String label;
  final String value;
  final Key? valueKey;
  final bool strong;
  final AzTwoTone tone;
  const _Amount({
    required this.label,
    required this.value,
    required this.tone,
    this.valueKey,
    this.strong = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = tone.lower;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: AzText.body.copyWith(
                color: strong ? c.textPrimary : tone.lowerSecondaryInk,
                fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          Text(
            value,
            key: valueKey,
            style: AzText.body.copyWith(
              color: c.textPrimary,
              fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
              fontFeatures: AzText.tabular,
            ),
          ),
        ],
      ),
    );
  }
}

class _Primary extends StatelessWidget {
  final String label;
  final IconData icon;
  final AzTwoTone tone;
  final VoidCallback onTap;
  const _Primary({
    super.key,
    required this.label,
    required this.icon,
    required this.tone,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    style: FilledButton.styleFrom(
      backgroundColor: tone.lower.textPrimary,
      foregroundColor: tone.lowerCard,
      shape: ContinuousRectangleBorder(borderRadius: BorderRadius.circular(28)),
      padding: const EdgeInsets.symmetric(vertical: 14),
    ),
    onPressed: onTap,
    icon: Icon(icon, size: 18),
    label: Text(label),
  );
}

class _Secondary extends StatelessWidget {
  final String label;
  final IconData icon;
  final AzTwoTone tone;
  final VoidCallback? onTap;
  const _Secondary({
    super.key,
    required this.label,
    required this.icon,
    required this.tone,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    style: OutlinedButton.styleFrom(
      foregroundColor: tone.lower.textPrimary,
      side: BorderSide(color: tone.lower.border),
      shape: ContinuousRectangleBorder(borderRadius: BorderRadius.circular(28)),
      padding: const EdgeInsets.symmetric(vertical: 14),
    ),
    onPressed: onTap,
    icon: Icon(icon, size: 18),
    label: Text(label),
  );
}
