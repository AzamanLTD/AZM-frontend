// lib/work/stay/stay_confirm.dart
// =============================================================================
// CONFIRMING A PENDING STAY from the front desk (Work mode, Stay).
//
//   PATCH /reservations/:id/confirm {}
//
// The same route as Confirm on the business portal's Reservations page. The
// server allows reservations.manage or hotel.front_desk.manage (the right that
// opens Arrivals), acts for the business named in x-azaman-business, and only
// moves PENDING to CONFIRMED: anything else is a 409.
//
// The body is always sent, even empty: the server reads a field from it, and
// Express 5 leaves the body undefined when a request carries none.
// =============================================================================

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/models/hotel_staff_models.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/screens/worker/hotel/hotel_work_pieces.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/workplace_headers.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/work/work_ui.dart';

/// Only a stay the server calls PENDING can be confirmed.
bool stayNeedsConfirming(FrontDeskStay stay) => stay.status == 'PENDING';

class StayConfirmService {
  final String? workplaceId;
  StayConfirmService(this._api, {this.workplaceId})
    : _headers = workplaceHeaders(workplaceId);
  final ApiClient _api;
  final Map<String, String>? _headers;

  /// Returns only when the server says this stay is now confirmed.
  Future<void> confirm(String reservationId) async {
    final res = await _api.patch(
      '/reservations/${Uri.encodeComponent(reservationId)}/confirm',
      body: const <String, dynamic>{},
      headers: _headers,
    );
    final d = jsonDecode(res.body);
    final stay = d is Map && d['success'] == true ? d['reservation'] : null;
    if (stay is! Map ||
        '${stay['id']}' != reservationId ||
        stay['status'] != 'CONFIRMED') {
      throw const FormatException('The booking was not confirmed.');
    }
  }
}

final stayConfirmServiceProvider = Provider<StayConfirmService>(
  (ref) => StayConfirmService(
    ref.watch(apiClientProvider),
    workplaceId: ref.watch(activeWorkplaceProvider),
  ),
);

/// What to tell the desk when a confirmation did not go through. [settled]
/// means the stay itself moved on, so asking again is pointless.
({String text, bool settled}) stayConfirmProblem(Object e) {
  if (e is ApiException) {
    switch (e.statusCode) {
      case 409:
        return (
          text: 'This booking had already changed. Check the updated desk.',
          settled: true,
        );
      case 404:
        return (
          text: 'This booking is no longer at this hotel.',
          settled: true,
        );
      case 403:
        return (
          text:
              'You do not have the right to confirm bookings here. Ask your manager.',
          settled: false,
        );
    }
    if (e.statusCode < 500) {
      return (
        text: staffSaid(e, 'The booking was not confirmed.'),
        settled: false,
      );
    }
  }
  // A server fault, a lost answer or an unreadable one: the change may have
  // been recorded. Asking again is safe, the server confirms a stay once.
  return (
    text: 'We could not tell if the booking was confirmed. Try again.',
    settled: false,
  );
}

/// Shows the booking and asks the server to confirm it. The desk is read again
/// when the sheet closes, whatever happened, because an answer can be lost.
Future<void> openStayConfirm(
  BuildContext context,
  FrontDeskStay stay,
  VoidCallback reload, {
  required WorkTone tone,
}) async {
  final scope = ProviderScope.containerOf(context, listen: false);
  final note = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    // A drag would close the sheet past its PopScope while a call is running.
    enableDrag: false,
    shape: const ContinuousRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(48)),
    ),
    builder: (ctx) => UncontrolledProviderScope(
      container: scope,
      child: stayActionSheet(
        ctx,
        tone.seed,
        _ConfirmSheet(stay: stay, tone: tone),
      ),
    ),
  );
  if (!context.mounted) return;
  if (note != null) showStaffNote(context, note, aboveWorkNav: true);
  reload();
}

class _ConfirmSheet extends ConsumerStatefulWidget {
  const _ConfirmSheet({required this.stay, required this.tone});
  final FrontDeskStay stay;
  final WorkTone tone;

  @override
  ConsumerState<_ConfirmSheet> createState() => _ConfirmSheetState();
}

class _ConfirmSheetState extends ConsumerState<_ConfirmSheet> {
  // Held from opening, so the call goes to the hotel this stay was read from.
  late final StayConfirmService _service;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _service = ref.read(stayConfirmServiceProvider);
  }

  Future<void> _confirm() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    String? note;
    String? error;
    try {
      await _service.confirm(widget.stay.id);
      note = 'The booking for ${widget.stay.guest} is confirmed.';
    } catch (e) {
      final problem = stayConfirmProblem(e);
      if (problem.settled) {
        note = problem.text;
      } else {
        error = problem.text;
      }
    }
    if (!mounted) return;
    if (note != null) {
      Navigator.of(context).pop(note);
      return;
    }
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dates = MaterialLocalizations.of(context);
    final s = widget.stay;
    String day(DateTime? d) => d == null ? '\u2014' : dates.formatMediumDate(d);

    Widget fact(String name, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              name,
              style: AzText.body.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(width: AzSpace.md),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: AzText.body.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );

    return PopScope(
      canPop: !_busy,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AzSpace.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Confirm booking for ${s.guest}?', style: AzText.title),
            const SizedBox(height: AzSpace.sm),
            fact('Room', s.room?.number ?? 'Not assigned'),
            fact('Arrives', day(s.start)),
            fact('Leaves', day(s.end)),
            fact('Guests', '${s.partySize ?? '\u2014'}'),
            fact('Reference', s.reference ?? '\u2014'),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: AzSpace.sm),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    _error!,
                    key: const Key('stay-confirm-error'),
                    style: AzText.body.copyWith(color: scheme.error),
                  ),
                ),
              ),
            const SizedBox(height: AzSpace.lg),
            WorkButton(
              key: const Key('stay-confirm-send'),
              label: _busy ? 'Confirming\u2026' : 'Confirm booking',
              tone: widget.tone,
              onTap: _busy ? null : _confirm,
            ),
            const SizedBox(height: AzSpace.sm),
            WorkButton(
              key: const Key('stay-confirm-cancel'),
              label: 'Not yet',
              kind: WorkButtonKind.quiet,
              onTap: _busy ? null : () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}
