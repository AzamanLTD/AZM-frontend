// lib/work/eat/service_place.dart
// =============================================================================
// WHICH RESTAURANT, WHICH BRANCH. The floor, the kitchen and the bookings are
// the same pages for a waiter at work and for an owner who opens them from the
// business page. Work names the job that was picked; the owner's page names
// the business it stands in, for as long as it is open.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/floor_models.dart' show FloorBranch;
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/work/eat/floor_sheets.dart';
import 'package:azaman/work/work_ui.dart';

/// Set by the business's own page while it is open.
final serviceOpenProvider = StateProvider<String?>((ref) => null);

/// The business the floor, the kitchen and the bookings are asked for. Null
/// lets the server choose, as it does for somebody with one job.
final serviceBusinessProvider = Provider<String?>(
  (ref) => ref.watch(serviceOpenProvider) ?? ref.watch(activeWorkplaceProvider),
);

/// The branch somebody works in, kept on this phone. Null is every branch.
class ServiceBranch extends StateNotifier<String?> {
  ServiceBranch(String? business)
    : _key = 'service_branch_${business ?? 'mine'}',
      super(null) {
    unawaited(_load());
  }

  final String _key;
  bool _picked = false;

  Future<void> _load() async {
    try {
      final saved = (await SharedPreferences.getInstance()).getString(_key);
      if (mounted && !_picked && saved != null) state = saved;
    } catch (_) {
      // Every branch is shown.
    }
  }

  Future<void> choose(String? branch) async {
    _picked = true;
    state = branch;
    try {
      final kept = await SharedPreferences.getInstance();
      await (branch == null ? kept.remove(_key) : kept.setString(_key, branch));
    } catch (_) {
      // The choice holds until the app closes.
    }
  }
}

final serviceBranchProvider = StateNotifierProvider<ServiceBranch, String?>(
  (ref) => ServiceBranch(ref.watch(serviceBusinessProvider)),
);

/// A small round button over the floor or the kitchen.
class ServicePill extends ConsumerWidget {
  const ServicePill({
    super.key,
    required this.text,
    required this.onTap,
    this.icon,
    this.on = false,
  });
  final String text;
  final IconData? icon;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final ink = on ? colors.background : colors.textPrimary;
    return Semantics(
      button: true,
      selected: on,
      child: Material(
        color: on ? colors.textPrimary : colors.surface,
        shape: StadiumBorder(side: BorderSide(color: colors.border)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            AzamanHaptics.selection();
            onTap();
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 18, color: ink),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Text(
                      text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: ink,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Which branch is shown. Only drawn for a business with more than one.
class ServiceBranchPill extends ConsumerWidget {
  const ServiceBranchPill({super.key, required this.branches});
  final List<FloorBranch> branches;

  static const _all = 'Every branch';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chosen = ref.watch(serviceBranchProvider);
    final name = [
      for (final b in branches)
        if (b.id == chosen) b.name,
    ].firstOrNull;
    return ServicePill(
      key: const ValueKey('service-branch'),
      icon: HugeIconsStroke.location01,
      text: name ?? _all,
      onTap: () => showFloorSheet<void>(
        context,
        child: Consumer(
          builder: (sheet, ref, _) => FloorSheetFrame(
            children: [
              const FloorSheetTitle('Which branch?'),
              const SizedBox(height: 14),
              for (final b in [null, ...branches])
                FloorPick(
                  key: ValueKey('branch-${b?.id ?? 'all'}'),
                  text: b?.name ?? _all,
                  chosen: ref.watch(serviceBranchProvider) == b?.id,
                  tone: WorkTone.of(null),
                  onTap: () {
                    ref.read(serviceBranchProvider.notifier).choose(b?.id);
                    Navigator.of(sheet).pop();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}
