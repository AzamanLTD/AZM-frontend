import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart' show GoRouterHelper;
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/employee_models.dart' show EmployeeStatus;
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
  final jobs = ref.watch(myWorkplacesProvider).asData?.value ?? const [];
  final employee = ref.watch(myEmployeeProvider).asData?.value;
  return [
    if (business != null) WorkEntry(name: business.businessName, owner: true),
    if (jobs.isNotEmpty)
      for (final job in jobs)
        WorkEntry(name: job.businessName, owner: false, workplaceId: job.id)
    else if (employee != null && employee.status == EmployeeStatus.active)
      WorkEntry(name: employee.businessName ?? 'Workplace', owner: false),
  ];
});

/// True once it is known that this person has no business of their own.
final mayOpenBusinessProvider = Provider<bool>((ref) {
  final business = ref.watch(myBusinessProvider);
  return business.hasLoaded &&
      !business.isLoading &&
      business.error == null &&
      business.profile == null;
});

/// Opens where this person works: their own business, or the job. With more
/// than one of them it asks first.
Future<void> openWorkPlace(
  BuildContext context,
  WidgetRef ref,
  List<WorkEntry> places,
  AzTwoTone tone,
) async {
  void go(WorkEntry place) {
    if (place.owner) {
      context.push(AzRoutes.businessMarketDashboard);
      return;
    }
    if (place.workplaceId != null) {
      ref.read(activeWorkplaceProvider.notifier).state = place.workplaceId;
    }
    openWorkMode(context);
  }

  if (places.length == 1) return go(places.single);
  final look = SettingsLook.of(tone);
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
                color: tone.upper.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          SettingsCard(
            tone: tone,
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
  if (picked != null && context.mounted) go(picked);
}

/// The person's work, one tap away, and the way to open a business for anyone
/// who has none. Nothing is drawn until it is known which of the two it is.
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

  Future<void> _open(List<WorkEntry> places) =>
      openWorkPlace(context, ref, places, widget.tone);

  @override
  Widget build(BuildContext context) {
    final places = ref.watch(workEntriesProvider);
    return Column(
      children: [
        if (places.isNotEmpty) _places(places),
        if (ref.watch(mayOpenBusinessProvider))
          _card(
            key: const ValueKey('settings-open-business'),
            icon: HugeIconsStroke.store01,
            name: 'Sell on Azaman',
            what: 'Open your shop, kitchen, hotel or transport business',
            action: 'Start',
            says: 'Open a business on Azaman',
            onTap: () => context.push(AzRoutes.businessRegister),
          ),
      ],
    );
  }

  Widget _places(List<WorkEntry> places) {
    final current = ref.watch(currentWorkplaceProvider);
    final first = places.firstWhere(
      (p) => p.owner || p.workplaceId == current?.id,
      orElse: () => places.first,
    );
    final more = places.length - 1;
    final what = first.owner ? 'Your business' : 'Your work';
    return _card(
      key: const ValueKey('settings-work-card'),
      buttonKey: const ValueKey('settings-work-open'),
      icon: first.owner ? HugeIconsStroke.store01 : HugeIconsStroke.briefcase01,
      name: first.name,
      what: more == 0
          ? what
          : '$what, and $more more ${more == 1 ? 'place' : 'places'}',
      action: 'Open',
      says: 'Open ${first.name}',
      onTap: () => _open(places),
    );
  }

  Widget _card({
    required Key key,
    Key? buttonKey,
    required IconData icon,
    required String name,
    required String what,
    required String action,
    required String says,
    required VoidCallback onTap,
  }) {
    final tone = widget.tone;
    final look = SettingsLook.of(tone);
    final stack = settingsStacks(context);
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          name,
          style: TextStyle(
            color: tone.upper.textPrimary,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          what,
          style: TextStyle(
            color: look.upperQuietInk,
            fontSize: 12.5,
            height: 1.35,
          ),
        ),
      ],
    );
    final button = Semantics(
      label: says,
      excludeSemantics: true,
      button: true,
      onTap: onTap,
      child: SettingsButton(
        key: buttonKey,
        look: look,
        label: action,
        solid: true,
        onTap: onTap,
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Material(
        key: key,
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
                child: Icon(icon, size: 20, color: tone.upper.textPrimary),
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
