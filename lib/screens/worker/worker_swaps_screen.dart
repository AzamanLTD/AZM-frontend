import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/screens/worker/shift_cover.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/workplace_headers.dart';
import 'package:azaman/theme/nav_band_clearance.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';

/// The shifts colleagues at the picked workplace want covered. A failed read
/// is an error, never an empty list.
final openSwapsProvider = FutureProvider<List<dynamic>>((ref) async {
  final client = ref.read(apiClientProvider);
  final workplaceId = ref.watch(activeWorkplaceProvider);
  final res = await client.get(
    workplacePath('/business-os/employees/shifts/open', workplaceId),
    headers: workplaceHeaders(workplaceId),
  );
  final body = jsonDecode(res.body) as Map<String, dynamic>;
  if (body['success'] != true) {
    throw const FormatException('Open shifts were not returned.');
  }
  return body['swaps'] as List<dynamic>;
});

class WorkerSwapsScreen extends ConsumerStatefulWidget {
  const WorkerSwapsScreen({super.key, this.embedded = false});
  final bool embedded;

  @override
  ConsumerState<WorkerSwapsScreen> createState() => _WorkerSwapsScreenState();
}

class _WorkerSwapsScreenState extends ConsumerState<WorkerSwapsScreen> {
  /// The swap being confirmed or sent. One at a time.
  String? _busyId;
  String? _notice;

  @override
  void initState() {
    super.initState();
    // A list read earlier may be old: read it again on opening.
    if (ref.exists(openSwapsProvider)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.invalidate(openSwapsProvider);
      });
    }
  }

  void _reload() {
    ref.invalidate(openSwapsProvider);
    ref.invalidate(myShiftCoversProvider);
  }

  Future<void> _pullToRefresh() async {
    _reload();
    try {
      await Future.wait([
        ref.read(openSwapsProvider.future),
        ref.read(myShiftCoversProvider.future),
      ]);
    } catch (_) {
      // The list shows the failure.
    }
  }

  Future<void> _claim(ShiftCover cover) async {
    if (_busyId != null) return;
    setState(() => _busyId = cover.id);
    final workplaceId = ref.read(activeWorkplaceProvider);
    String? message;
    try {
      final agreed = await AzamanConfirmSheet.show(
        context,
        title: 'Cover this shift?',
        message:
            '${cover.when}, for ${cover.requester}. A manager must approve before the shift is yours.',
        confirmLabel: 'Offer to cover',
        cancelLabel: 'Not now',
      );
      if (agreed != true || !mounted) return;
      await ref
          .read(shiftCoverServiceProvider)
          .claim(cover, workplaceId: workplaceId);
      message = 'Offer sent. Waiting for a manager to approve.';
    } catch (error) {
      message = shiftCoverError(error);
    } finally {
      if (mounted) {
        setState(() => _busyId = null);
        if (message != null) {
          _reload();
          if (widget.embedded) {
            setState(() => _notice = message);
          } else {
            showShiftCoverMessage(context, message);
          }
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final swapsAsync = ref.watch(openSwapsProvider);
    final mineAsync = ref.watch(myShiftCoversProvider);
    final now = DateTime.now();
    // The server lists offers from every job; show this workplace's.
    final businessId = ref.watch(scheduleBusinessIdProvider);
    final offers = (mineAsync.valueOrNull ?? const <ShiftCover>[])
        .where(
          (c) =>
              !c.isMine &&
              (businessId == null || c.businessId == businessId) &&
              (c.end?.isAfter(now) ?? false),
        )
        .toList();

    return Scaffold(
      backgroundColor: widget.embedded
          ? colors.background
          : colors.scaffoldBackground,
      appBar: widget.embedded
          ? null
          : AppBar(
              title: const Text(
                'Open Shift Swaps',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              backgroundColor: colors.surface,
              iconTheme: IconThemeData(color: colors.textPrimary),
            ),
      body: RefreshIndicator(
        onRefresh: _pullToRefresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: widget.embedded
              ? const EdgeInsets.all(16)
              : navBandScrollPadding(context, base: const EdgeInsets.all(16)),
          children: [
            if (_notice != null)
              Semantics(
                liveRegion: true,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    _notice!,
                    style: TextStyle(color: colors.textPrimary),
                  ),
                  trailing: IconButton(
                    tooltip: 'Dismiss',
                    icon: const Icon(HugeIconsStroke.cancel01),
                    onPressed: () => setState(() => _notice = null),
                  ),
                ),
              ),
            if (mineAsync.hasError)
              ShiftCoverRetry(
                key: const ValueKey('cover-offers-retry'),
                colors: colors,
                message: 'Your offers could not be loaded.',
                onRetry: () => ref.invalidate(myShiftCoversProvider),
              )
            else if (offers.isNotEmpty) ...[
              _Heading('Your offers', colors: colors),
              for (final cover in offers)
                _SwapCard(
                  key: ValueKey('cover-offer-${cover.id}'),
                  cover: cover,
                  colors: colors,
                  status: switch (cover.status) {
                    'PENDING' => 'Waiting for a manager to approve',
                    'APPROVED' => 'Approved. This shift is yours.',
                    'REJECTED' =>
                      cover.managerNote == null
                          ? 'Not approved'
                          : 'Not approved: ${cover.managerNote}',
                    _ => 'No longer open',
                  },
                ),
              _Heading('Open now', colors: colors),
            ],
            ...swapsAsync.when(
              loading: () => [
                Padding(
                  padding: const EdgeInsets.only(top: 80),
                  child: Center(
                    child: CircularProgressIndicator(color: colors.accent),
                  ),
                ),
              ],
              error: (_, _) => [
                ShiftCoverRetry(
                  key: const ValueKey('open-swaps-retry'),
                  colors: colors,
                  message: 'Open shifts could not be loaded.',
                  onRetry: () => ref.invalidate(openSwapsProvider),
                ),
              ],
              data: (rows) {
                final swaps = rows
                    .whereType<Map<String, dynamic>>()
                    .map(ShiftCover.fromJson)
                    .toList();
                if (swaps.isEmpty && widget.embedded && offers.isNotEmpty) {
                  return [
                    Text(
                      'No open swap requests',
                      style: TextStyle(color: colors.textSecondary),
                    ),
                  ];
                }
                if (swaps.isEmpty) return [_Empty(colors: colors)];
                return [
                  for (final cover in swaps)
                    _SwapCard(
                      key: ValueKey('open-swap-${cover.id}'),
                      cover: cover,
                      colors: colors,
                      status: cover.isMine
                          ? 'You asked for this cover'
                          : cover.canClaim
                          ? null
                          : cover.blockedCode == 'SHIFT_OVERLAP'
                          ? 'You are already busy at this time'
                          : 'Not available to you',
                      busy: _busyId == cover.id,
                      onClaim: _busyId == null ? () => _claim(cover) : null,
                    ),
                ];
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text, {required this.colors});

  final String text;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4, bottom: 8),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: TextStyle(
          color: colors.textSecondary,
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty({required this.colors});

  final AzamanColors colors;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 80),
    child: Column(
      children: [
        Icon(
          HugeIconsStroke.arrowDataTransferHorizontal,
          size: 44,
          color: colors.textTertiary,
        ),
        const SizedBox(height: 12),
        Text(
          'No open swap requests',
          style: TextStyle(color: colors.textSecondary, fontSize: 15),
        ),
      ],
    ),
  );
}

class _SwapCard extends StatelessWidget {
  const _SwapCard({
    super.key,
    required this.cover,
    required this.colors,
    this.status,
    this.busy = false,
    this.onClaim,
  });

  final ShiftCover cover;
  final AzamanColors colors;

  /// Shown in place of the button when there is nothing to do.
  final String? status;
  final bool busy;
  final VoidCallback? onClaim;

  @override
  Widget build(BuildContext context) {
    final label = cover.label;
    final reason = cover.reason;
    final status = this.status;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            cover.when,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            [cover.isMine ? 'Your shift' : cover.requester, ?label].join(' · '),
            style: TextStyle(color: colors.textSecondary, fontSize: 13),
          ),
          if (reason != null) ...[
            const SizedBox(height: 6),
            Text(
              reason,
              style: TextStyle(color: colors.textSecondary, fontSize: 13),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          const SizedBox(height: 10),
          if (status != null)
            Text(
              status,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            )
          else
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: ValueKey('claim-${cover.id}'),
                onPressed: onClaim,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(48, 50),
                  backgroundColor: colors.accent,
                  foregroundColor: colors.isDark ? Colors.black : Colors.white,
                ),
                child: Text(busy ? 'Offering…' : 'Cover this shift'),
              ),
            ),
        ],
      ),
    );
  }
}
