// =============================================================================
// AZAMAN — DEMO INDICATOR AND MENU
//
// While the app runs on demo data a small "DEMO" pill floats on top of every
// screen. It can be dragged out of the way, and tapping it opens the demo menu:
//
//   * Launch edition on or off (the glass locks, or the full app)
//   * Network: normal, slow, flaky or offline
//   * Fail the next change (to see every error path once, on demand)
//   * Jump to any screen in the app
//   * Recent requests the demo server answered
//   * Reset demo data (a fresh session, back at the start)
//
// Nothing here exists in the real product: when demo mode is off the overlay
// builds its child and nothing else.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/config.dart';
import 'package:azaman/demo/demo_catalog.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/demo/demo_wallet.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/widgets/worker/workplace_switcher.dart';
import 'package:azaman/work/work_session.dart';
import 'package:azaman/router/app_router.dart';

/// Wraps the app's [ProviderScope] so "Reset demo data" can start every
/// provider again from nothing. Outside demo mode it is a plain pass-through.
class DemoSessionHost extends StatefulWidget {
  const DemoSessionHost({super.key, required this.child});

  final Widget child;

  /// Bumped by [restart]; the scope below is rebuilt with a new key.
  static final ValueNotifier<int> epoch = ValueNotifier<int>(0);

  /// Drops every provider's state and starts the app from its first screen.
  static void restart() => epoch.value += 1;

  @override
  State<DemoSessionHost> createState() => _DemoSessionHostState();
}

class _DemoSessionHostState extends State<DemoSessionHost> {
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: DemoSessionHost.epoch,
      builder: (context, epoch, _) =>
          ProviderScope(key: ValueKey<int>(epoch), child: widget.child),
    );
  }
}

/// Mounted once, above the navigator.
class DemoOverlay extends ConsumerStatefulWidget {
  const DemoOverlay({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<DemoOverlay> createState() => _DemoOverlayState();
}

class _DemoOverlayState extends ConsumerState<DemoOverlay> {
  /// Where the pill sits; kept for the whole run so it stays where it was put.
  static Offset? _pillAt;

  @override
  void initState() {
    super.initState();
    AppConfig.demoModeListenable.addListener(_changed);
    DemoState.instance.addListener(_changed);
  }

  @override
  void dispose() {
    AppConfig.demoModeListenable.removeListener(_changed);
    DemoState.instance.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (!AppConfig.demoMode) return widget.child;
    DemoState.instance.liveSession = true;
    final media = MediaQuery.of(context);
    final size = media.size;
    // Top edge, centred: clear of the header icons on both sides (it used to
    // sit on the search button).
    final start = Offset((size.width - 60) / 2, 1);
    final at = _clamp(_pillAt ?? start, size, media.padding);
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        Positioned(
          left: at.dx,
          top: at.dy,
          child: GestureDetector(
            onPanUpdate: (d) => setState(() {
              _pillAt = _clamp(at + d.delta, size, media.padding);
            }),
            onTap: () => _openMenu(context),
            child: _Pill(state: DemoState.instance),
          ),
        ),
      ],
    );
  }

  Offset _clamp(Offset o, Size size, EdgeInsets pad) => Offset(
    o.dx.clamp(4.0, size.width - 72),
    o.dy.clamp(2.0, size.height - pad.bottom - 30),
  );

  void _openMenu(BuildContext context) {
    final target = rootNavigatorKey.currentContext;
    if (target == null) return;
    unawaited(
      showModalBottomSheet<void>(
        context: target,
        isScrollControlled: true,
        useRootNavigator: true,
        showDragHandle: true,
        builder: (_) => const DemoMenuSheet(),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.state});

  final DemoState state;

  @override
  Widget build(BuildContext context) {
    final odd = state.network != DemoNetwork.normal || state.failNext;
    return Material(
      type: MaterialType.transparency,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: const Color(0xCC111111),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: odd ? const Color(0xFFFFB020) : const Color(0xFF3DDC84),
              ),
            ),
            const SizedBox(width: 5),
            const Text(
              'DEMO',
              style: TextStyle(
                color: Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
                decoration: TextDecoration.none,
              ),
            ),
          ],
        ),
      ),
    );
  }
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

class DemoMenuSheet extends ConsumerWidget {
  const DemoMenuSheet({super.key});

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
              Text('Demo mode', style: text.titleLarge),
              const SizedBox(height: 4),
              Text(
                'Everything here is made up. Nothing is saved to this phone '
                'or sent anywhere.',
                style: text.bodySmall,
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Launch edition'),
                subtitle: Text(
                  state.launchEdition
                      ? 'On: Save, Susu, Bills, Send and Wallet tools do not '
                            'appear anywhere in the app.'
                      : 'Off: the full app, every feature open.',
                ),
                value: state.launchEdition,
                onChanged: (v) => applyDemoLaunchEdition(ref, v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Work mode (employee)'),
                subtitle: Text(
                  state.workMode
                      ? 'On: you are a general manager at five places (Eat, Shop, Stay, Ride, Fuel). Workplace shows '
                            'in Settings and the drawer, and the worker hub '
                            'opens with shifts, pay, team and time off.'
                      : 'Off: you work nowhere, so there is no Work mode.',
                ),
                value: state.workMode,
                onChanged: (v) => applyDemoWorkMode(ref, v),
              ),
              if (state.workMode)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Work role: staff, not manager'),
                  subtitle: Text(
                    state.workStaffRole
                        ? 'On: Waiter, Cashier, Receptionist, Counter clerk '
                              'and Pump attendant. Work mode opens on Today.'
                        : 'Off: General manager everywhere. Work mode opens on '
                              'My Business, with On Shift one tap away.',
                  ),
                  value: state.workStaffRole,
                  onChanged: (v) => applyDemoWorkRole(ref, v),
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
                'Not verified: withdrawals and sends above '
                '${kDemoUnverifiedSendLimit.toStringAsFixed(0)} are refused, '
                'and the verify prompt appears.',
                style: text.bodySmall,
              ),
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
                leading: const Icon(Icons.travel_explore),
                title: const Text('Jump to a screen'),
                subtitle: Text('${demoCatalog.length} screens'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _openJump(context),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.restart_alt),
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
                  prefixIcon: const Icon(Icons.search),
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
