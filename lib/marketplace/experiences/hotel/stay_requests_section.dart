// =============================================================================
// ASK THE HOTEL, inside Your stay.
//
//   • Ask: fresh towels, a clean, something to fix, something brought to the
//     room. Each goes to the hotel's housekeepers as a task for the room, and
//     the guest watches it move (Asked, On the way, Done).
//   • Your stay, longer: one more night (or more) at the hotel's own price
//     for those nights, late checkout, and, before arriving, early check-in,
//     at the hotel's prices. Each goes on the room bill. The guest sees the
//     price before confirming; a price that changed in between is shown, not
//     charged. Only the guest who booked can add these.
//   • Message the front desk: the hotel's conversation with the guest, which
//     its staff answer from the business portal.
//
// services/stay_request_service.dart; the server is services/stayRequestService.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/models/stay_request_models.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/room_bill_service.dart';
import 'package:azaman/services/stay_request_service.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/az_loading.dart';

String _said(Object e, String fallback) =>
    e is ApiException && e.message.isNotEmpty ? e.message : fallback;

/// The stay's status, upper case.
String _status(ReservationSummary r) => r.status.toUpperCase();

/// Whether the stay has anything to ask for or add: before it starts and
/// while the guest is in. After checkout, only the front desk.
bool stayHasServices(ReservationSummary r) => switch (_status(r)) {
  'PENDING' ||
  'CONFIRMED' ||
  'CHECKED_IN' ||
  'CHECKED_OUT' ||
  'COMPLETED' => true,
  _ => false,
};

class StayServicesSection extends ConsumerWidget {
  final ReservationSummary stay;
  final AzTwoTone tone;

  const StayServicesSection({
    super.key,
    required this.stay,
    required this.tone,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = _status(stay);
    final inHouse = status == 'CHECKED_IN';
    final before = status == 'CONFIRMED';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (inHouse) _AskCard(stay: stay, tone: tone),
        if (inHouse || before) _ExtrasCard(stay: stay, tone: tone),
        Padding(
          padding: const EdgeInsets.only(bottom: AzSpace.md),
          child: _Secondary(
            key: const Key('stay-front-desk'),
            label: 'Message the front desk',
            icon: HugeIconsStroke.message01,
            tone: tone,
            onTap: () => showFrontDeskSheet(context, stay),
          ),
        ),
      ],
    );
  }
}

// ── Ask ─────────────────────────────────────────────────────────────────────

class _AskCard extends ConsumerStatefulWidget {
  final ReservationSummary stay;
  final AzTwoTone tone;
  const _AskCard({required this.stay, required this.tone});

  @override
  ConsumerState<_AskCard> createState() => _AskCardState();
}

class _AskCardState extends ConsumerState<_AskCard> {
  StayRequestKind? _busy;

  Future<void> _ask(StayRequestKind kind) async {
    String? note;
    if (kind.needsNote) {
      note = await _askForNote(context, kind);
      if (note == null || !mounted) return;
    }
    setState(() => _busy = kind);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(stayRequestServiceProvider)
          .ask(widget.stay.id, kind, note: note);
      messenger.showSnackBar(azMessage('${kind.label}: the hotel has it.'));
    } catch (e) {
      messenger.showSnackBar(azMessage(_said(e, 'Could not reach the hotel.')));
    }
    if (!mounted) return;
    setState(() => _busy = null);
    ref.invalidate(stayRequestsProvider(widget.stay.id));
  }

  @override
  Widget build(BuildContext context) {
    final tone = widget.tone;
    final c = tone.lower;
    final list = ref.watch(stayRequestsProvider(widget.stay.id));
    return Padding(
      padding: const EdgeInsets.only(bottom: AzSpace.md),
      child: _Card(
        key: const Key('stay-ask'),
        tone: tone,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Ask the hotel',
              style: AzText.title.copyWith(
                color: c.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AzSpace.sm),
            Wrap(
              spacing: AzSpace.xs,
              runSpacing: AzSpace.xs,
              children: [
                for (final k in StayRequestKind.values)
                  _Pill(
                    key: Key('stay-ask-${k.wire.toLowerCase()}'),
                    label: _busy == k ? 'Asking…' : k.label,
                    tone: tone,
                    onTap: _busy == null ? () => _ask(k) : null,
                  ),
              ],
            ),
            ...list.when(
              loading: () => const [],
              error: (_, _) => [
                const SizedBox(height: AzSpace.sm),
                Text(
                  'Could not load what you asked for.',
                  style: AzText.caption.copyWith(color: tone.lowerSecondaryInk),
                ),
              ],
              data: (items) => [
                if (items.isNotEmpty) const SizedBox(height: AzSpace.sm),
                for (final r in items.take(6)) _RequestRow(r: r, tone: tone),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RequestRow extends StatelessWidget {
  final StayRequest r;
  final AzTwoTone tone;
  const _RequestRow({required this.r, required this.tone});

  @override
  Widget build(BuildContext context) {
    final c = tone.lower;
    return Padding(
      key: Key('stay-request-${r.id}'),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  r.label,
                  style: AzText.body.copyWith(
                    color: c.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (r.note != null)
                  Text(
                    r.note!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AzText.caption.copyWith(
                      color: tone.lowerSecondaryInk,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: AzSpace.sm),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: ShapeDecoration(
              color: r.done ? tone.lowerTrack : c.textPrimary,
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: Text(
              r.statusLabel,
              style: AzText.label.copyWith(
                color: r.done ? c.textPrimary : tone.lowerCard,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<String?> _askForNote(BuildContext context, StayRequestKind kind) {
  final controller = TextEditingController();
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    shape: const ContinuousRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(48)),
    ),
    builder: (sheet) => Padding(
      padding: EdgeInsets.fromLTRB(
        AzSpace.lg,
        AzSpace.lg,
        AzSpace.lg,
        AzSpace.lg + MediaQuery.of(sheet).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(kind.label, style: AzText.title),
          const SizedBox(height: AzSpace.sm),
          TextField(
            textCapitalization: TextCapitalization.sentences,
            key: const Key('stay-ask-note'),
            controller: controller,
            autofocus: true,
            maxLength: 300,
            minLines: 2,
            maxLines: 4,
            decoration: InputDecoration(
              hintText: kind == StayRequestKind.maintenance
                  ? 'What needs fixing? e.g. the shower tap drips'
                  : 'What would you like? e.g. an extra pillow',
            ),
          ),
          const SizedBox(height: AzSpace.sm),
          FilledButton(
            key: const Key('stay-ask-send'),
            style: FilledButton.styleFrom(
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(28),
              ),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            onPressed: () {
              final t = controller.text.trim();
              if (t.isNotEmpty) Navigator.of(sheet).pop(t);
            },
            child: const Text('Send to the hotel'),
          ),
        ],
      ),
    ),
  );
}

// ── Your stay, longer ───────────────────────────────────────────────────────

class _ExtrasCard extends ConsumerWidget {
  final ReservationSummary stay;
  final AzTwoTone tone;
  const _ExtrasCard({required this.stay, required this.tone});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Another night, late checkout and early check-in belong to nights.
    if (stay.forDay) return const SizedBox.shrink();
    final async = ref.watch(stayExtrasProvider(stay.id));
    final x = async.valueOrNull;
    // Nothing to offer, or not the guest who booked: nothing to show.
    if (x == null || !x.isHost) return const SizedBox.shrink();
    final late = x.lateCheckout;
    final early = x.earlyCheckIn;
    final inHouse = _status(stay) == 'CHECKED_IN';
    final rows = <Widget>[
      if (inHouse && x.canExtend)
        _ExtraRow(
          key: const Key('stay-extend'),
          title: 'Stay another night',
          caption: 'At the hotel\'s price for that night, on the room bill.',
          action: 'See the price',
          tone: tone,
          onTap: () => _showExtendSheet(context, ref, stay, x.maxNights),
        ),
      // Not possible now, and the hotel said why (late checkout is taken).
      if (inHouse && !x.canExtend && x.extendReason != null)
        _ExtraRow(
          key: const Key('stay-extend-why'),
          title: 'Stay another night',
          caption: x.extendReason!,
          action: null,
          tone: tone,
          onTap: () {},
        ),
      if (inHouse && late != null)
        _ExtraRow(
          key: const Key('stay-late-checkout'),
          title: 'Late checkout until ${late.time}',
          caption: late.taken
              ? 'Added to the room bill.'
              : (late.reason ?? late.price?.label ?? 'No price set'),
          action: late.taken ? null : (late.possible ? 'Add' : null),
          tone: tone,
          onTap: () => _confirmExtra(
            context,
            ref,
            stay: stay,
            title: 'Late checkout until ${late.time}',
            price: late.price!,
            run: (s) => s.takeLateCheckout(stay.id, late.price!.ghs!),
            done: 'Late checkout until ${late.time} is on your room bill.',
          ),
        ),
      if (!inHouse && early != null)
        _ExtraRow(
          key: const Key('stay-early-check-in'),
          title: 'Early check-in from ${early.time}',
          caption: early.taken
              ? 'Asked. It goes on the room bill when you check in.'
              : (early.reason ?? early.price?.label ?? 'No price set'),
          action: early.taken ? null : (early.possible ? 'Ask' : null),
          tone: tone,
          onTap: () => _confirmExtra(
            context,
            ref,
            stay: stay,
            title: 'Early check-in from ${early.time}',
            price: early.price!,
            run: (s) => s.askEarlyCheckIn(stay.id, early.price!.ghs!),
            done:
                'Asked. ${early.price!.label} goes on the room bill when '
                'you check in.',
          ),
        ),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AzSpace.md),
      child: _Card(
        key: const Key('stay-extras'),
        tone: tone,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Your stay, your times',
              style: AzText.title.copyWith(
                color: tone.lower.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AzSpace.xs),
            ...rows,
          ],
        ),
      ),
    );
  }
}

class _ExtraRow extends StatelessWidget {
  final String title;
  final String caption;
  final String? action;
  final AzTwoTone tone;
  final VoidCallback onTap;

  const _ExtraRow({
    super.key,
    required this.title,
    required this.caption,
    required this.action,
    required this.tone,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = tone.lower;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AzText.body.copyWith(
                    color: c.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  caption,
                  style: AzText.caption.copyWith(color: tone.lowerSecondaryInk),
                ),
              ],
            ),
          ),
          if (action != null) ...[
            const SizedBox(width: AzSpace.sm),
            _Pill(
              key: Key('${(key as ValueKey).value}-action'),
              label: action!,
              tone: tone,
              strong: true,
              onTap: onTap,
            ),
          ],
        ],
      ),
    );
  }
}

/// After a paid extra: the stay, the bill and the offers reload.
void _reloadStay(WidgetRef ref, String id) {
  ref.invalidate(stayExtrasProvider(id));
  ref.invalidate(roomBillProvider(id));
  ref.invalidate(myReservationsProvider);
}

Future<void> _confirmExtra(
  BuildContext context,
  WidgetRef ref, {
  required ReservationSummary stay,
  required String title,
  required StayPrice price,
  required Future<void> Function(StayRequestService) run,
  required String done,
}) async {
  final ok = await showModalBottomSheet<bool>(
    context: context,
    shape: const ContinuousRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(48)),
    ),
    builder: (sheet) => Padding(
      padding: const EdgeInsets.all(AzSpace.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: AzText.title),
          const SizedBox(height: AzSpace.xs),
          Text(
            '${price.label}, added to your room bill. You pay it with the '
            'rest of the bill at checkout.',
            style: AzText.bodyS,
          ),
          const SizedBox(height: AzSpace.md),
          FilledButton(
            key: const Key('stay-extra-confirm'),
            style: FilledButton.styleFrom(
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(28),
              ),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            onPressed: () => Navigator.of(sheet).pop(true),
            child: Text('Add for ${price.label}'),
          ),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  try {
    await run(ref.read(stayRequestServiceProvider));
    messenger.showSnackBar(azMessage(done));
  } catch (e) {
    messenger.showSnackBar(azMessage(_said(e, 'Could not add it.')));
  }
  _reloadStay(ref, stay.id);
}

Future<void> _showExtendSheet(
  BuildContext context,
  WidgetRef ref,
  ReservationSummary stay,
  int maxNights,
) async {
  final added = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    shape: const ContinuousRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(48)),
    ),
    builder: (_) => _ExtendSheet(stay: stay, maxNights: maxNights),
  );
  if (added == true && context.mounted) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(azMessage('Your stay is longer. It is on the room bill.'));
  }
  _reloadStay(ref, stay.id);
}

class _ExtendSheet extends ConsumerStatefulWidget {
  final ReservationSummary stay;
  final int maxNights;
  const _ExtendSheet({required this.stay, required this.maxNights});

  @override
  ConsumerState<_ExtendSheet> createState() => _ExtendSheetState();
}

class _ExtendSheetState extends ConsumerState<_ExtendSheet> {
  int _nights = 1;
  ExtensionQuote? _quote;
  String? _error;
  String? _changed;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _quote = null;
      _error = null;
    });
    try {
      final q = await ref
          .read(stayRequestServiceProvider)
          .quoteExtension(widget.stay.id, _nights);
      if (mounted) setState(() => _quote = q);
    } catch (e) {
      if (mounted) {
        setState(() => _error = _said(e, 'Could not get the price.'));
      }
    }
  }

  Future<void> _confirm() async {
    final q = _quote;
    if (q == null || !q.canConfirm) return;
    setState(() => _busy = true);
    try {
      await ref.read(stayRequestServiceProvider).extend(widget.stay.id, q);
      if (mounted) Navigator.of(context).pop(true);
      return;
    } catch (e) {
      final body = e is ApiException ? e.body : null;
      final code = e is ApiException ? e.code : null;
      if ((code == 'PRICE_CHANGED' || code == 'STAY_CHANGED') &&
          body?['quote'] is Map) {
        final fresh = ExtensionQuote.fromJson(body!['quote'] as Map);
        final price = fresh.total?.label ?? 'a price not set';
        if (mounted) {
          setState(() {
            _quote = fresh;
            // STAY_CHANGED: the stay already ends later (an earlier tap
            // went through); the new quote is for the nights after that.
            _changed = code == 'STAY_CHANGED'
                ? '${_said(e, 'Your stay has changed.')} Now $price.'
                : 'The price changed to $price. Look before you confirm.';
          });
        }
      } else if (code == 'LATE_CHECKOUT_TAKEN') {
        if (mounted) {
          setState(() {
            _quote = null;
            _error = _said(e, 'Late checkout is on your bill already.');
          });
        }
        ref.invalidate(stayExtrasProvider(widget.stay.id));
      } else if (mounted) {
        setState(() => _error = _said(e, 'Could not extend your stay.'));
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final q = _quote;
    final to = q?.to;
    return Padding(
      padding: const EdgeInsets.all(AzSpace.lg),
      child: Column(
        key: const Key('stay-extend-sheet'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Stay longer', style: AzText.title),
          const SizedBox(height: AzSpace.sm),
          Row(
            children: [
              IconButton(
                tooltip: 'One night fewer',
                key: const Key('stay-extend-less'),
                onPressed: _nights > 1 && !_busy
                    ? () {
                        setState(() => _nights -= 1);
                        _load();
                      }
                    : null,
                icon: const Icon(HugeIconsStroke.minusSign),
              ),
              Expanded(
                child: Text(
                  _nights == 1 ? '1 more night' : '$_nights more nights',
                  key: const Key('stay-extend-nights'),
                  textAlign: TextAlign.center,
                  style: AzText.body.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                tooltip: 'One night more',
                key: const Key('stay-extend-more'),
                onPressed: _nights < widget.maxNights && !_busy
                    ? () {
                        setState(() => _nights += 1);
                        _load();
                      }
                    : null,
                icon: const Icon(HugeIconsStroke.plusSign),
              ),
            ],
          ),
          const SizedBox(height: AzSpace.xs),
          if (_error != null)
            Text(
              _error!,
              key: const Key('stay-extend-error'),
              style: AzText.bodyS,
            )
          else if (q == null)
            const AzLoadingRows(rows: 3)
          else ...[
            Text(
              q.total?.label ?? 'No price set',
              key: const Key('stay-extend-price'),
              textAlign: TextAlign.center,
              style: AzText.title.copyWith(fontFeatures: AzText.tabular),
            ),
            if (to != null)
              Text(
                'Check out on ${_day(to)} instead.',
                textAlign: TextAlign.center,
                style: AzText.bodyS,
              ),
            if (q.reason != null)
              Padding(
                padding: const EdgeInsets.only(top: AzSpace.xs),
                child: Text(
                  q.reason!,
                  key: const Key('stay-extend-reason'),
                  textAlign: TextAlign.center,
                  style: AzText.bodyS,
                ),
              ),
          ],
          if (_changed != null)
            Padding(
              padding: const EdgeInsets.only(top: AzSpace.xs),
              child: Text(
                _changed!,
                key: const Key('stay-extend-changed'),
                textAlign: TextAlign.center,
                style: AzText.bodyS.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
          const SizedBox(height: AzSpace.md),
          FilledButton(
            key: const Key('stay-extend-confirm'),
            style: FilledButton.styleFrom(
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(28),
              ),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            onPressed: q != null && q.canConfirm && !_busy ? _confirm : null,
            child: Text(
              q?.total != null && q!.canConfirm
                  ? 'Stay on for ${q.total!.label}'
                  : 'Stay on',
            ),
          ),
          const SizedBox(height: AzSpace.xs),
          const Text(
            'It goes on your room bill. You pay it with the rest at checkout.',
            textAlign: TextAlign.center,
            style: AzText.caption,
          ),
        ],
      ),
    );
  }
}

String _day(DateTime d) {
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final u = d.toUtc();
  return '${days[u.weekday - 1]} ${u.day} ${months[u.month - 1]}';
}

// ── The front desk ──────────────────────────────────────────────────────────

Future<void> showFrontDeskSheet(BuildContext context, ReservationSummary stay) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    shape: const ContinuousRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(48)),
    ),
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.8,
      child: _FrontDeskSheet(stay: stay),
    ),
  );
}

class _FrontDeskSheet extends ConsumerStatefulWidget {
  final ReservationSummary stay;
  const _FrontDeskSheet({required this.stay});

  @override
  ConsumerState<_FrontDeskSheet> createState() => _FrontDeskSheetState();
}

class _FrontDeskSheetState extends ConsumerState<_FrontDeskSheet> {
  final _text = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final t = _text.text.trim();
    if (t.isEmpty || _sending) return;
    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(stayRequestServiceProvider)
          .messageFrontDesk(widget.stay.id, t);
      _text.clear();
    } catch (e) {
      messenger.showSnackBar(azMessage(_said(e, 'Could not send it.')));
    }
    if (!mounted) return;
    setState(() => _sending = false);
    ref.invalidate(frontDeskProvider(widget.stay.id));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final async = ref.watch(frontDeskProvider(widget.stay.id));
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AzSpace.lg,
        AzSpace.lg,
        AzSpace.lg,
        AzSpace.md + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        key: const Key('stay-front-desk-sheet'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.stay.businessName, style: AzText.title),
          const Text('Front desk', style: AzText.caption),
          const SizedBox(height: AzSpace.sm),
          Expanded(
            child: async.when(
              loading: () => const AzLoadingRows(),
              error: (_, _) => Center(
                child: TextButton(
                  onPressed: () =>
                      ref.invalidate(frontDeskProvider(widget.stay.id)),
                  child: const Text('Could not load. Try again'),
                ),
              ),
              data: (messages) => messages.isEmpty
                  ? const Center(
                      child: Text(
                        'Ask the front desk anything about your stay.',
                        textAlign: TextAlign.center,
                        style: AzText.bodyS,
                      ),
                    )
                  : ListView(
                      reverse: true,
                      children: [
                        for (final m in messages.reversed)
                          Align(
                            alignment: m.mine
                                ? Alignment.centerRight
                                : Alignment.centerLeft,
                            child: Container(
                              key: Key('front-desk-message-${m.id}'),
                              margin: const EdgeInsets.symmetric(vertical: 4),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              constraints: const BoxConstraints(maxWidth: 300),
                              decoration: ShapeDecoration(
                                color: m.mine
                                    ? scheme.primary
                                    : scheme.surfaceContainerHighest,
                                shape: ContinuousRectangleBorder(
                                  borderRadius: BorderRadius.circular(28),
                                ),
                              ),
                              child: Text(
                                m.text,
                                style: AzText.body.copyWith(
                                  color: m.mine
                                      ? scheme.onPrimary
                                      : scheme.onSurface,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  textCapitalization: TextCapitalization.sentences,
                  key: const Key('stay-front-desk-input'),
                  controller: _text,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: 4000,
                  decoration: const InputDecoration(
                    hintText: 'Write to the front desk',
                    counterText: '',
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Send to the front desk',
                key: const Key('stay-front-desk-send'),
                onPressed: _sending ? null : _send,
                icon: const Icon(HugeIconsStroke.sent),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Pieces ──────────────────────────────────────────────────────────────────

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

class _Pill extends StatelessWidget {
  final String label;
  final AzTwoTone tone;
  final VoidCallback? onTap;
  final bool strong;

  const _Pill({
    super.key,
    required this.label,
    required this.tone,
    required this.onTap,
    this.strong = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = tone.lower;
    return Material(
      color: strong ? c.textPrimary : tone.lowerTrack,
      shape: ContinuousRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: InkWell(
        customBorder: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Text(
            label,
            style: AzText.label.copyWith(
              color: strong ? tone.lowerCard : c.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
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
