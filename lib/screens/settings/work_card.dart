import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart' show GoRouterHelper;
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/work/work_shell_screen.dart';

/// A business the person owns, or a place they work at.
@immutable
class WorkEntry {
  const WorkEntry({required this.name, required this.owner, this.workplaceId});

  final String name;
  final bool owner;

  /// Null for the owner, and on a server that does not list workplaces.
  final String? workplaceId;
}

/// Everywhere this person works, their own business first. Empty for everyone
/// else, and while it is not known.
final workEntriesProvider = Provider<List<WorkEntry>>((ref) {
  final business = ref.watch(myBusinessProvider).profile;
  final jobs = ref.watch(myWorkplacesProvider).valueOrNull ?? const [];
  final employee = ref.watch(myEmployeeProvider).valueOrNull;
  return [
    if (business != null) WorkEntry(name: business.businessName, owner: true),
    if (jobs.isNotEmpty)
      for (final job in jobs)
        WorkEntry(name: job.businessName, owner: false, workplaceId: job.id)
    else if (employee != null)
      WorkEntry(name: employee.businessName ?? 'Workplace', owner: false),
  ];
});

/// The person's work, one tap away. Nothing is drawn for anyone without one.
class WorkCard extends ConsumerStatefulWidget {
  const WorkCard({super.key, required this.tone});

  final AzTwoTone tone;

  @override
  ConsumerState<WorkCard> createState() => _WorkCardState();
}

class _WorkCardState extends ConsumerState<WorkCard> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final business = ref.read(myBusinessProvider);
      if (!business.hasLoaded && !business.isLoading) {
        ref.read(myBusinessProvider.notifier).load();
      }
    });
  }

  void _openPlace(WorkEntry place) {
    if (place.owner) {
      context.push(AzRoutes.businessMarketDashboard);
      return;
    }
    if (place.workplaceId != null) {
      ref.read(activeWorkplaceProvider.notifier).state = place.workplaceId;
    }
    openWorkMode(context);
  }

  Future<void> _open(List<WorkEntry> places) async {
    if (places.length == 1) return _openPlace(places.single);
    final look = SettingsLook.of(widget.tone);
    final picked = await AzamanSheet.showWhisper<WorkEntry>(
      context,
      maxHeightFraction: 0.6,
      builder: (sheet) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
              child: Text(
                'Where to?',
                style: TextStyle(
                  color: widget.tone.upper.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            SettingsCard(
              tone: widget.tone,
              children: [
                for (final place in places)
                  SettingsRow(
                    look: look,
                    icon: place.owner
                        ? HugeIconsStroke.store01
                        : HugeIconsStroke.briefcase01,
                    title: place.name,
                    subtitle: place.owner ? 'Your business' : 'You work here',
                    onTap: () => Navigator.of(sheet).pop(place),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) _openPlace(picked);
  }

  @override
  Widget build(BuildContext context) {
    final places = ref.watch(workEntriesProvider);
    if (places.isEmpty) return const SizedBox.shrink();
    final tone = widget.tone;
    final look = SettingsLook.of(tone);
    final current = ref.watch(currentWorkplaceProvider);
    final first = places.firstWhere(
      (p) => p.owner || p.workplaceId == current?.id,
      orElse: () => places.first,
    );
    final more = places.length - 1;
    final what = first.owner ? 'Your business' : 'Your work';
    final stack = settingsStacks(context);
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          first.name,
          style: TextStyle(
            color: tone.upper.textPrimary,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          more == 0
              ? what
              : '$what, and $more more ${more == 1 ? 'place' : 'places'}',
          style: TextStyle(
            color: look.upperQuietInk,
            fontSize: 12.5,
            height: 1.35,
          ),
        ),
      ],
    );
    final button = Semantics(
      label: 'Open ${first.name}',
      excludeSemantics: true,
      button: true,
      onTap: () => _open(places),
      child: SettingsButton(
        key: const ValueKey('settings-work-open'),
        look: look,
        label: 'Open',
        solid: true,
        onTap: () => _open(places),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Material(
        key: const ValueKey('settings-work-card'),
        color: tone.chipFill,
        shape: settingsShape(28),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(13, 10, 10, 10),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: ShapeDecoration(
                  color: tone.upperFill,
                  shape: settingsShape(14),
                ),
                child: Icon(
                  first.owner
                      ? HugeIconsStroke.store01
                      : HugeIconsStroke.briefcase01,
                  size: 20,
                  color: tone.upper.textPrimary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: stack
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [words, const SizedBox(height: 8), button],
                      )
                    : words,
              ),
              if (!stack) ...[const SizedBox(width: 10), button],
            ],
          ),
        ),
      ),
    );
  }
}
