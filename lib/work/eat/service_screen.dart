// lib/work/eat/service_screen.dart
// =============================================================================
// TABLES AND KITCHEN, opened by the owner or a manager from the business's own
// page: the same floor, kitchen, bookings and till their staff work in, for the
// business they stand in and without starting a shift.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/worker/floor/floor_controller.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/work/eat/bookings_sheets.dart';
import 'package:azaman/work/eat/kitchen_data.dart';
import 'package:azaman/work/eat/service_place.dart';
import 'package:azaman/work/eat/service_scene.dart';
import 'package:azaman/work/eat/work_eat_tab.dart';
import 'package:azaman/work/work_ui.dart';

/// What this person may do in one business: an owner everything, a manager
/// what the owner gave them.
final serviceAccessProvider = FutureProvider.autoDispose
    .family<StaffAccess, String>((ref, business) async {
      final me = await BusinessApi(
        ref.watch(apiClientProvider),
        business,
      ).read('/business/me');
      final access = readMap(me['access']);
      return StaffAccess(
        business: BusinessProfile.fromJson(readMap(me['business'])),
        permissions: access['isOwner'] == true
            ? const {'*'}
            : readTexts(access['permissions']).toSet(),
      );
    });

class ServiceScreen extends ConsumerStatefulWidget {
  const ServiceScreen({super.key, required this.businessId});
  final String businessId;

  @override
  ConsumerState<ServiceScreen> createState() => _ServiceScreenState();
}

class _ServiceScreenState extends ConsumerState<ServiceScreen> {
  late final StateController<String?> _open;

  @override
  void initState() {
    super.initState();
    _open = ref.read(serviceOpenProvider.notifier);
    Future.microtask(() {
      if (mounted) _open.state = widget.businessId;
    });
  }

  @override
  void dispose() {
    final (open, business) = (_open, widget.businessId);
    Future.microtask(() {
      if (open.mounted && open.state == business) open.state = null;
    });
    super.dispose();
  }

  Future<void> _again() async {
    readBookingsAgain(ref);
    await Future.wait([
      if (ref.exists(floorControllerProvider))
        ref.read(floorControllerProvider.notifier).refresh(),
      if (ref.exists(kitchenBoardProvider))
        ref.read(kitchenBoardProvider.notifier).refresh(),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(serviceAccessProvider(widget.businessId));
    // The pages ask for this business only once it is the open one.
    final ready = ref.watch(serviceOpenProvider) == widget.businessId;
    return SettingsPage(
      title: 'Tables and kitchen',
      onRefresh: _again,
      lower: (context, tone, look) => Padding(
        padding: const EdgeInsets.only(top: 16),
        child: switch (access) {
          AsyncValue(:final value?) when ready => _work(value),
          AsyncValue(:final error?) => Column(
            children: [
              WorkNote(
                key: const ValueKey('service-problem'),
                kind: WorkNoteKind.warning,
                icon: HugeIconsStroke.wifiDisconnected01,
                text: plainError(error),
              ),
              const SizedBox(height: 10),
              WorkButton(
                label: 'Try again',
                kind: WorkButtonKind.quiet,
                onTap: () =>
                    ref.invalidate(serviceAccessProvider(widget.businessId)),
              ),
            ],
          ),
          _ => const AzLoadingRows(rows: 4),
        },
      ),
    );
  }

  Widget _work(StaffAccess access) {
    final view = eatViewOf(access, ref);
    if (view == null) {
      return const WorkNote(
        key: ValueKey('service-none'),
        kind: WorkNoteKind.info,
        icon: HugeIconsStroke.lock,
        text: 'Your role here has no tables, kitchen or bookings.',
      );
    }
    return WorkEatSection(
      access: access,
      tone: eatTone(kitchen: view == EatView.kitchen),
    );
  }
}
