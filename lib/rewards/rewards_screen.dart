// =============================================================================
// AZAMAN — REWARDS (the customer's store rewards)
//
// Two tabs on the two-tone frame:
//   * Stores   — a progress card per store (ring, next step, streak when the
//                server sent one, the weekly draw), and the one preference:
//                be named by username if you win a draw (off until you say);
//   * Vouchers — active, used and expired vouchers; an active one opens a big
//                code and QR the server issued.
//
// Everything shown comes from the server through [StoreRewardsRepository].
// There is no ranking of people, no volume, and no balance: a voucher is a
// discount entitlement, not stored money. Amounts are cedi only.
//
// Reached from Settings, and only while the Labs flag `store_rewards` is on
// (off by default: the server side is not live yet).
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/rewards/rewards_models.dart';
import 'package:azaman/rewards/rewards_repository.dart';
import 'package:azaman/rewards/rewards_text.dart';
import 'package:azaman/rewards/rewards_widgets.dart';
import 'package:azaman/rewards/voucher_code_screen.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/az_toggle.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/az_loading.dart';

enum _RewardsTab { stores, vouchers }

class RewardsScreen extends ConsumerStatefulWidget {
  const RewardsScreen({super.key});

  @override
  ConsumerState<RewardsScreen> createState() => _RewardsScreenState();
}

class _RewardsScreenState extends ConsumerState<RewardsScreen> {
  _RewardsTab _tab = _RewardsTab.stores;

  Future<void> _refresh() async {
    ref
      ..invalidate(rewardsStoresProvider)
      ..invalidate(rewardsVouchersProvider)
      ..invalidate(rewardsPreferencesProvider)
      ..invalidate(rewardsDrawProvider);
    await Future.wait<Object?>([
      ref
          .read(rewardsStoresProvider.future)
          .catchError((_) => <StoreProgress>[]),
      ref.read(rewardsVouchersProvider.future).catchError((_) => <Voucher>[]),
    ]);
  }

  Future<void> _showCode(Voucher v) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => VoucherCodeScreen(voucher: v)),
    );
    if (!mounted) return;
    // The till may have used it while the code was open.
    ref.invalidate(rewardsVouchersProvider);
    ref.invalidate(rewardsStoresProvider);
  }

  @override
  Widget build(BuildContext context) {
    return AzTwoToneFrame(
      title: 'Rewards',
      scrollKey: const ValueKey('rewards-scroll'),
      onRefresh: _refresh,
      upper: (context, tone) =>
          _Upper(tone: tone, tab: _tab, onTab: (t) => setState(() => _tab = t)),
      lower: (context, tone) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: _tab == _RewardsTab.stores
            ? _StoresTab(tone: tone)
            : _VouchersTab(tone: tone, onShowCode: _showCode),
      ),
    );
  }
}

class _Upper extends ConsumerWidget {
  const _Upper({required this.tone, required this.tab, required this.onTab});

  final AzTwoTone tone;
  final _RewardsTab tab;
  final ValueChanged<_RewardsTab> onTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vouchers = ref.watch(rewardsVouchersProvider);
    final ready = vouchers.maybeWhen(
      data: (list) => list.where((v) => v.isAvailable).length,
      orElse: () => null,
    );
    final summary = ready == null
        ? 'Vouchers ready: $kUnknown'
        : ready == 1
        ? '1 voucher ready to use'
        : '$ready vouchers ready to use';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Come back to the places you like and they give something back.',
            style: AzText.body.copyWith(color: tone.upper.textSecondary),
          ),
          const SizedBox(height: 4),
          Text(
            summary,
            key: const ValueKey('rewards-summary'),
            style: AzText.title.copyWith(color: tone.upper.textPrimary),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _TabButton(
                  label: 'Stores',
                  selected: tab == _RewardsTab.stores,
                  tone: tone,
                  onTap: () => onTab(_RewardsTab.stores),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _TabButton(
                  label: 'Vouchers',
                  selected: tab == _RewardsTab.vouchers,
                  tone: tone,
                  onTap: () => onTab(_RewardsTab.vouchers),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.label,
    required this.selected,
    required this.tone,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final AzTwoTone tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? tone.upperFill : tone.upper.textPrimary;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: selected ? tone.upper.textPrimary : tone.chipFill,
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
        child: InkWell(
          customBorder: ContinuousRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: kRewardsMinTarget),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Text(label, style: AzText.button.copyWith(color: fg)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// STORES
// -----------------------------------------------------------------------------

class _StoresTab extends ConsumerWidget {
  const _StoresTab({required this.tone});

  final AzTwoTone tone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stores = ref.watch(rewardsStoresProvider);
    return stores.when(
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: 48),
        child: AzLoadingRows(rows: 3),
      ),
      error: (e, _) => rewardsFailurePanel(
        e,
        tone,
        what: 'store progress',
        onRetry: () => ref.invalidate(rewardsStoresProvider),
      ),
      data: (list) {
        if (list.isEmpty) {
          return RewardsStatePanel(
            tone: tone,
            icon: HugeIconsStroke.store01,
            title: 'No rewards yet',
            body:
                'Order from a store that offers rewards and your progress '
                'shows up here.',
          );
        }
        return Column(
          children: [
            for (final s in list) ...[
              StoreProgressCard(store: s, tone: tone),
              const SizedBox(height: 12),
            ],
            _DrawNamePreference(tone: tone),
          ],
        );
      },
    );
  }
}

/// "Name me in draws": off until the member says so, and only what the server
/// confirms is shown as on.
class _DrawNamePreference extends ConsumerStatefulWidget {
  const _DrawNamePreference({required this.tone});

  final AzTwoTone tone;

  @override
  ConsumerState<_DrawNamePreference> createState() =>
      _DrawNamePreferenceState();
}

class _DrawNamePreferenceState extends ConsumerState<_DrawNamePreference> {
  bool _saving = false;

  Future<void> _set(bool value) async {
    setState(() => _saving = true);
    try {
      await ref.read(storeRewardsRepositoryProvider).setNameInDraw(value);
      ref.invalidate(rewardsPreferencesProvider);
    } catch (e) {
      if (!mounted) return;
      final message = e is RewardsOffline
          ? 'You are offline. Nothing was changed.'
          : e is RewardsRefused
          ? e.message
          : 'Could not save that. Nothing was changed.';
      ScaffoldMessenger.of(context).showSnackBar(azMessage(message));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tone = widget.tone;
    final prefs = ref.watch(rewardsPreferencesProvider);
    final value = prefs.maybeWhen(
      data: (p) => p.nameInDraw,
      orElse: () => null,
    );
    final ready = value != null && !_saving;
    return RewardsCard(
      tone: tone,
      child: Row(
        children: [
          Icon(HugeIconsStroke.user, size: 22, color: tone.lowerSecondaryInk),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Name me in draws',
                  style: AzText.title.copyWith(color: tone.lowerInk),
                ),
                const SizedBox(height: 2),
                Text(
                  value == null
                      ? 'Your choice shows here once it loads: $kUnknown'
                      : 'If you win a weekly draw, other customers can see '
                            'your username. Off by default.',
                  style: AzText.bodyS.copyWith(color: tone.lowerSecondaryInk),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Opacity(
            opacity: ready ? 1 : 0.5,
            child: IgnorePointer(
              ignoring: !ready,
              child: AzToggle(
                key: const ValueKey('name-in-draw-toggle'),
                value: value ?? false,
                colors: tone.lower,
                semanticLabel: 'Name me in draws',
                onChanged: _set,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// VOUCHERS
// -----------------------------------------------------------------------------

class _VouchersTab extends ConsumerWidget {
  const _VouchersTab({required this.tone, required this.onShowCode});

  final AzTwoTone tone;
  final ValueChanged<Voucher> onShowCode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vouchers = ref.watch(rewardsVouchersProvider);
    return vouchers.when(
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: 48),
        child: AzLoadingRows(rows: 3),
      ),
      error: (e, _) => rewardsFailurePanel(
        e,
        tone,
        what: 'vouchers',
        onRetry: () => ref.invalidate(rewardsVouchersProvider),
      ),
      data: (list) {
        if (list.isEmpty) {
          return RewardsStatePanel(
            tone: tone,
            icon: HugeIconsStroke.giftCard,
            title: 'No vouchers yet',
            body:
                'When a store gives you a voucher it appears here. A '
                'voucher is a discount, not money.',
          );
        }
        final active = list.where((v) => v.isAvailable).toList();
        final used = list.where((v) => v.isUsed).toList();
        final expired = list
            .where((v) => v.status == 'EXPIRED' || v.status == 'REVOKED')
            .toList();
        final other = list
            .where(
              (v) =>
                  !active.contains(v) &&
                  !used.contains(v) &&
                  !expired.contains(v),
            )
            .toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Section(
              title: 'Active',
              vouchers: active,
              tone: tone,
              onShowCode: onShowCode,
            ),
            _Section(title: 'Used', vouchers: used, tone: tone),
            _Section(title: 'Expired', vouchers: expired, tone: tone),
            _Section(title: 'Other', vouchers: other, tone: tone),
          ],
        );
      },
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.vouchers,
    required this.tone,
    this.onShowCode,
  });

  final String title;
  final List<Voucher> vouchers;
  final AzTwoTone tone;
  final ValueChanged<Voucher>? onShowCode;

  @override
  Widget build(BuildContext context) {
    if (vouchers.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
          child: Text(
            title,
            style: AzText.eyebrow.copyWith(color: tone.lowerSecondaryInk),
          ),
        ),
        for (final v in vouchers) ...[
          VoucherCard(
            voucher: v,
            tone: tone,
            onShowCode: onShowCode == null ? null : () => onShowCode!(v),
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }
}
