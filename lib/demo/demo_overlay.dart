// =============================================================================
// AZAMAN — DEVELOPER OPTIONS (demo builds only)
//
// While the app runs on demo data the settings drawer carries one extra row,
// "Developer options". Tapping it opens this sheet:
//
//   * Launch edition on or off (the glass locks, or the full app)
//   * Network: normal, slow, flaky or offline
//   * Fail the next change (to see every error path once, on demand)
//   * Jump to any screen in the app
//   * Recent requests the demo server answered
//   * Reset demo data (a fresh session, back at the start)
//
// Nothing here exists in the real product: when demo mode is off the overlay
// builds its child and the drawer shows no such row.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/config.dart';
import 'package:azaman/demo/demo_catalog.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/demo/demo_wallet.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/widgets/worker/workplace_switcher.dart';
import 'package:azaman/work/work_session.dart';
import 'package:azaman/router/app_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

/// Wraps the app's [ProviderScope] so "Reset demo data" can start every
/// provider again from nothing, and so the app can when an account leaves
/// (services/account_end.dart).
class DemoSessionHost extends StatefulWidget {
  const DemoSessionHost({super.key, required this.child});

  final Widget child;

  /// Bumped by [restart]; the scope below is rebuilt with a new key.
  static final ValueNotifier<int> epoch = ValueNotifier<int>(0);

  /// Drops every provider's state and starts the app from its first screen.
  /// [between] fills the one frame in which nothing is there.
  static void restart({Color? between}) {
    _between = between;
    epoch.value += 1;
  }

  static Color? _between;

  @override
  State<DemoSessionHost> createState() => _DemoSessionHostState();
}

class _DemoSessionHostState extends State<DemoSessionHost> {
  bool _gap = false;

  @override
  void initState() {
    super.initState();
    DemoSessionHost.epoch.addListener(_restarted);
  }

  @override
  void dispose() {
    DemoSessionHost.epoch.removeListener(_restarted);
    super.dispose();
  }

  /// The pages leave for one frame. The navigator has a global key, so without
  /// it they would move into the new scope, and a page on its way out would
  /// load its lists there for nobody.
  void _restarted() {
    if (!mounted) return;
    setState(() => _gap = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _gap = false);
    });
  }

  @override
  Widget build(BuildContext context) => _gap
      ? ColoredBox(color: DemoSessionHost._between ?? const Color(0x00000000))
      : ProviderScope(
          key: ValueKey<int>(DemoSessionHost.epoch.value),
          child: widget.child,
        );
}

/// Mounted once, above the navigator. It marks the session as live demo data
/// and otherwise only passes its child through; the way in to the developer
/// options is the row in the settings drawer ([openDeveloperOptions]).
class DemoOverlay extends StatefulWidget {
  const DemoOverlay({super.key, required this.child});

  final Widget child;

  @override
  State<DemoOverlay> createState() => _DemoOverlayState();
}

class _DemoOverlayState extends State<DemoOverlay> {
  @override
  void initState() {
    super.initState();
    AppConfig.demoModeListenable.addListener(_changed);
  }

  @override
  void dispose() {
    AppConfig.demoModeListenable.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (AppConfig.demoMode) DemoState.instance.liveSession = true;
    return widget.child;
  }
}

/// Opens the Developer options sheet over the app. A no-op outside demo mode.
void openDeveloperOptions() {
  if (!AppConfig.demoMode) return;
  final target = rootNavigatorKey.currentContext;
  if (target == null) return;
  unawaited(
    showModalBottomSheet<void>(
      context: target,
      isScrollControlled: true,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (_) => const DeveloperOptionsSheet(),
    ),
  );
}

/// Puts the launch edition in the state the demo server will report, now,
/// without waiting for the next sync.
void applyDemoLaunchEdition(WidgetRef ref, bool on) {
  DemoState.instance.launchEdition = on;
  ref.read(launchEditionServerProvider.notifier).state = on;
  ref.read(lockedFeaturesServerProvider.notifier).state = on
      ? LaunchFeature.values.toSet()
      : <LaunchFeature>{};
}

/// Turns the demo employee on or off and tells the app to ask again who the
/// member works for, so the Workplace rows and the hub appear or go at once.
void applyDemoWorkMode(WidgetRef ref, bool on) {
  DemoState.instance.workMode = on;
  ref.read(workSessionProvider.notifier).dismiss();
  // Back to the first job, then every worker screen asks again.
  ref.read(activeWorkplaceProvider.notifier).state = null;
  ref.invalidate(myWorkplacesProvider);
  refreshWorkerData(ref);
}

/// Holds the member's plain staff role at every workplace (or the highest
/// role again) and reads the jobs afresh.
void applyDemoWorkRole(WidgetRef ref, bool staff) {
  DemoState.instance.workStaffRole = staff;
  ref.read(workSessionProvider.notifier).dismiss();
  ref.read(activeWorkplaceProvider.notifier).state = null;
  ref.invalidate(myWorkplacesProvider);
  refreshWorkerData(ref);
}

class DeveloperOptionsSheet extends ConsumerWidget {
  const DeveloperOptionsSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = DemoState.instance;
    final height = MediaQuery.of(context).size.height;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: height * 0.88),
      child: ListenableBuilder(
        listenable: state,
        builder: (context, _) {
          final text = Theme.of(context).textTheme;
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
            shrinkWrap: true,
            children: [
              Text('Developer options', style: text.titleLarge),
              const SizedBox(height: 4),
              Text(
                'Test the app with sample data. These controls do not change a real account.',
                style: text.bodySmall,
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Launch edition'),
                subtitle: Text(
                  state.launchEdition
                      ? 'Show launch features only. Payments stay external.'
                      : 'Preview later features. Payments still stay external.',
                ),
                value: state.launchEdition,
                onChanged: (v) => applyDemoLaunchEdition(ref, v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Work mode (employee)'),
                subtitle: Text(
                  state.workMode
                      ? 'Close this panel and tap Work or open Workplace in the drawer.'
                      : 'Turn on five sample workplaces to test employee screens.',
                ),
                value: state.workMode,
                onChanged: (v) => applyDemoWorkMode(ref, v),
              ),
              if (state.workMode) ...[
                Text('Preview as', style: text.titleSmall),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final staff in [false, true])
                      ChoiceChip(
                        key: ValueKey(staff ? 'demo-staff' : 'demo-manager'),
                        label: Text(staff ? 'Staff' : 'Manager'),
                        selected: state.workStaffRole == staff,
                        onSelected: (_) {
                          if (state.workStaffRole != staff) {
                            applyDemoWorkRole(ref, staff);
                          }
                        },
                      ),
                  ],
                ),
                Text(
                  state.workStaffRole
                      ? 'Today shows your tasks. Switch workplaces to try waiter, cashier, receptionist, counter clerk or pump attendant.'
                      : 'My Business shows the manager tools. Switch to On Shift to see daily tasks.',
                  style: text.bodySmall,
                ),
                const SizedBox(height: 12),
              ],
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('New member (no PIN yet)'),
                subtitle: Text(
                  state.unlockPin == null
                      ? 'On: your money is locked and has no PIN. The unlock '
                            'page asks you to create one.'
                      : 'Off: the demo member already has the PIN 1234.',
                ),
                value: state.unlockPin == null,
                onChanged: (v) {
                  state.unlockPin = v ? null : kDemoUnlockPin;
                  // Lock again, so the next money tap meets the page.
                  ref.read(moneyAccessProvider).lock();
                },
              ),
              const Divider(),
              const SizedBox(height: 4),
              Text('Network', style: text.titleSmall),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final n in DemoNetwork.values)
                    ChoiceChip(
                      label: Text(n.label),
                      selected: state.network == n,
                      onSelected: (_) => state.network = n,
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(state.network.hint, style: text.bodySmall),
              const Divider(),
              Text('Identity check', style: text.titleSmall),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final k in DemoKyc.values)
                    ChoiceChip(
                      label: Text(k.label),
                      selected: DemoWallet.current.kyc == k,
                      onSelected: (_) {
                        DemoWallet.current.kyc = k;
                        state.poke();
                      },
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Turn this off to preview the identity verification prompt.',
                style: text.bodySmall,
              ),
              Text('Fast-forward the clock', style: text.titleSmall),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final m in const [5, 15, 60])
                    ActionChip(
                      key: ValueKey('demo-ff-$m'),
                      label: Text(m == 60 ? '+1 hour' : '+$m min'),
                      onPressed: () => state.clockSkew += Duration(minutes: m),
                    ),
                  ActionChip(
                    key: const ValueKey('demo-ff-reset'),
                    label: const Text('Back to now'),
                    onPressed: () => state.clockSkew = Duration.zero,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                state.clockSkew == Duration.zero
                    ? 'Unpaid orders count down in real time.'
                    : 'Clock is ${state.clockSkew.inMinutes} min ahead. An '
                          'unpaid order past its time is cancelled and you '
                          'get a notification.',
                style: text.bodySmall,
              ),
              const Divider(),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Fail the next change'),
                subtitle: const Text(
                  'The next payment, order, booking or sign-up fails once, '
                  'then works on retry.',
                ),
                value: state.failNext,
                onChanged: (v) => state.failNext = v,
              ),
              const Divider(),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(HugeIconsStroke.globalSearch),
                title: const Text('Jump to a screen'),
                subtitle: Text('${demoCatalog.length} screens'),
                trailing: const Icon(HugeIconsStroke.arrowRight01),
                onTap: () => _openJump(context),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(HugeIconsStroke.refresh),
                title: const Text('Reset demo data'),
                subtitle: const Text(
                  'A fresh session: balances, orders, bookings and sign-ups '
                  'start again.',
                ),
                onTap: () => _reset(context),
              ),
              const Divider(),
              Text('Recent requests', style: text.titleSmall),
              const SizedBox(height: 6),
              if (state.log.isEmpty)
                Text('None yet.', style: text.bodySmall)
              else
                for (final r in state.log.take(8))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      '${r.method} ${r.path}  '
                      '${r.status == 0 ? "no answer" : r.status}  '
                      '${r.millis} ms',
                      style: text.bodySmall,
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }

  void _reset(BuildContext context) {
    Navigator.of(context).pop();
    DemoState.instance.reset();
    DemoSessionHost.restart();
    WidgetsBinding.instance.addPostFrameCallback((_) => appRouter.go('/'));
  }

  void _openJump(BuildContext context) {
    final nav = Navigator.of(context);
    nav.pop();
    final target = rootNavigatorKey.currentContext;
    if (target == null) return;
    unawaited(
      showModalBottomSheet<void>(
        context: target,
        isScrollControlled: true,
        useRootNavigator: true,
        showDragHandle: true,
        builder: (_) => const DemoJumpSheet(),
      ),
    );
  }
}

/// Opens [screen] on top of whatever is showing.
Future<void> openDemoScreen(DemoScreen screen) async {
  final location = screen.location;
  if (location != null) {
    final replace =
        screen.depth == DemoDepth.shell ||
        location == '/home' ||
        location == '/';
    if (replace) {
      appRouter.go(location);
    } else {
      unawaited(appRouter.push(location, extra: await screen.extra?.call()));
    }
    return;
  }
  final builder = screen.builder;
  final ctx = rootNavigatorKey.currentContext;
  if (builder == null || ctx == null) return;
  unawaited(
    Navigator.of(
      ctx,
      rootNavigator: true,
    ).push(MaterialPageRoute<void>(builder: builder)),
  );
}

class DemoJumpSheet extends StatefulWidget {
  const DemoJumpSheet({super.key});

  @override
  State<DemoJumpSheet> createState() => _DemoJumpSheetState();
}

class _DemoJumpSheetState extends State<DemoJumpSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final shown = [
      for (final s in demoCatalog)
        if (q.isEmpty ||
            s.title.toLowerCase().contains(q) ||
            s.group.toLowerCase().contains(q) ||
            (s.location ?? '').toLowerCase().contains(q))
          s,
    ];
    final text = Theme.of(context).textTheme;
    final height = MediaQuery.of(context).size.height;
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SizedBox(
        height: height * 0.86,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: TextField(
                autofocus: false,
                decoration: InputDecoration(
                  hintText: 'Search ${demoCatalog.length} screens',
                  prefixIcon: const Icon(HugeIconsStroke.search01),
                  isDense: true,
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  for (final group in DemoGroups.order)
                    ..._section(
                      context,
                      text,
                      group,
                      shown.where((s) => s.group == group).toList(),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _section(
    BuildContext context,
    TextTheme text,
    String group,
    List<DemoScreen> items,
  ) {
    if (items.isEmpty) return const [];
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
        child: Text(group.toUpperCase(), style: text.labelSmall),
      ),
      for (final s in items)
        ListTile(
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          title: Text(s.title),
          subtitle: s.hint == null ? null : Text(s.hint!),
          trailing: Text(switch (s.depth) {
            DemoDepth.live => 'live',
            DemoDepth.seeded => 'seeded',
            DemoDepth.shell => 'system',
          }, style: text.labelSmall),
          onTap: () {
            Navigator.of(context).pop();
            openDemoScreen(s);
          },
        ),
    ];
  }
}
