import 'menu_lookup.dart';
import 'package:azaman/work/work_shell_screen.dart'
    show workShellWorkplaceProvider;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/marketplace_nav_focus.dart';
import 'package:azaman/router/app_router.dart';
import 'package:azaman/services/client_telemetry.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/contextual_nav_band.dart';
import 'assistant_actions.dart';
import 'package:azaman/marketplace/portholes/fuel_entrance_screen.dart';
import 'assistant_routes.dart';
import 'assistant_sheet.dart';

export 'assistant_sheet.dart' show AssistantButton;

String _screen() {
  final settings = assistantRoutes.top?.settings;
  if (settings?.name == 'fuel-directory') return '/fuel-directory';
  if (settings is! Page) {
    return settings?.name == 'work-mode' ? '/worker' : '/other';
  }
  final path = appRouter.state.uri.path;
  if (path != '/home') return appRouter.state.uri.toString();
  return switch (appShellBus.activeTab) {
    1 => '/friends',
    2 => '/business-market',
    _ => '/home',
  };
}

bool _presenting = false;

Future<void> openAssistant() async {
  final nav = rootNavigatorKey.currentState;
  if (nav == null || _presenting || !assistantRoutes.onPage) return;
  final container = ProviderScope.containerOf(nav.context, listen: false);
  String? account() => assistantAccount(container.read(authProvider).user?.id);
  final id = account();
  if (id == null) return;
  final source = assistantRoutes.top;
  final path = _screen();
  final station = assistantRoutes.workStation;
  final menu = assistantRoutes.menu;
  final store = station == 'Stock'
      ? container.read(workShellWorkplaceProvider)?.id
      : null;
  void count(TelemetryCount what) {
    if (nav.mounted && account() == id) {
      container.read(clientTelemetryProvider)?.record(what);
    }
  }

  _presenting = true;
  try {
    count(TelemetryCount.assistantOpened);
    final action = await showModalBottomSheet<Object>(
      context: nav.overlay!.context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      enableDrag: store == null,
      isDismissible: store == null,
      builder: (_) => AssistantSheet(
        page: station == null
            ? assistantPageFor(path)
            : workAssistantPage(station),
        accountId: id,
        stockStore: store,
        menu: menu,
      ),
    );
    if (action == null ||
        !nav.mounted ||
        account() != id ||
        assistantRoutes.top != source ||
        !assistantRoutes.onPage ||
        assistantRoutes.workStation != station ||
        _screen() != path) {
      if (action != null) count(TelemetryCount.assistantFailed);
      return;
    }
    if (action is MenuHit) {
      final current = assistantRoutes.menu;
      if (current != null && current.samePlace(menu)) {
        current.open(action);
        count(TelemetryCount.assistantAccepted);
      } else {
        count(TelemetryCount.assistantFailed);
      }
      return;
    }
    if (action is! AssistantAction) return;
    if (action.opensFuel) {
      if (path == '/fuel-directory') return;
      final context = nav.overlay!.context;
      if (!context.mounted) return;
      final dark = Theme.of(context).brightness == Brightness.dark;
      nav.push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'fuel-directory'),
          builder: (_) => FuelEntranceScreen(isDark: dark),
        ),
      );
      count(TelemetryCount.assistantAccepted);
      return;
    }
    if (action.path == path) return;
    if (action.path == '/home') {
      while (assistantRoutes.top?.settings is! Page) {
        final before = assistantRoutes.top;
        if (!nav.canPop() ||
            !await nav.maybePop() ||
            !nav.mounted ||
            account() != id ||
            assistantRoutes.top == before ||
            !assistantRoutes.onPage) {
          return;
        }
      }
      if (appRouter.state.uri.path == '/home' && appShellBus.engaged) {
        appShellBus.requestTab(0);
      } else {
        appRouter.go('/home');
      }
      count(TelemetryCount.assistantAccepted);
      return;
    }
    final tab = const {
      '/home': 0,
      '/messages': 1,
      '/friends': 1,
      '/business-market': 2,
    }[action.path];
    if (tab != null &&
        appShellBus.engaged &&
        appRouter.state.uri.path == '/home' &&
        source?.settings is Page) {
      appShellBus.requestTab(tab);
    } else {
      appRouter.push(action.path);
    }
    count(TelemetryCount.assistantAccepted);
  } finally {
    _presenting = false;
  }
}

bool showRaisedAssistant(String path, {required bool focusedMarket}) {
  if (path == '/home') return focusedMarket;
  return path != '/' &&
      path != '/marketplace/business/checkin' &&
      !path.startsWith('/marketplace/booking/checkin-qr/') &&
      !path.startsWith('/marketplace/transit/boarding/') &&
      !RegExp(
        r'^/(login|reset-password|reset-pin|approve-phone|intro|welcome|onboarding|force-update|verify-phone|presence|kyc|pin|unlock|story-camera|camera|scanner|send|withdraw|checkout|account/delete|request)(/|$)',
      ).hasMatch(path);
}

final assistantEnabledProvider = Provider<bool>((_) => false);

class AssistantHost extends ConsumerStatefulWidget {
  const AssistantHost({super.key});
  @override
  ConsumerState<AssistantHost> createState() => _AssistantHostState();
}

class _AssistantHostState extends ConsumerState<AssistantHost> {
  Offset? lastPosition;
  String? accountId;
  @override
  Widget build(BuildContext context) {
    if (!ref.watch(assistantEnabledProvider)) return const SizedBox.shrink();
    final id = ref.watch(authProvider.select((a) => a.user?.id));
    if (accountId != id) {
      accountId = id;
      lastPosition = null;
    }
    final focus = ref.watch(marketplaceNavFocusProvider);
    if (assistantAccount(id) == null ||
        MediaQuery.viewInsetsOf(context).bottom > 0) {
      return const SizedBox.shrink();
    }
    final tier = azTierOf(context, ref);
    return ListenableBuilder(
      listenable: Listenable.merge([
        assistantRoutes,
        appShellBus,
        routeDepthTracker,
      ]),
      builder: (context, _) {
        if (!assistantRoutes.onPage) return const SizedBox.shrink();
        final settings = assistantRoutes.top!.settings;
        final path = settings is Page ? appRouter.state.uri.path : _screen();
        if (!showRaisedAssistant(
          path,
          focusedMarket: focus && appShellBus.activeTab == 2,
        )) {
          return const SizedBox.shrink();
        }
        return Positioned.fill(
          child: AssistantDock(
            key: ValueKey(id),
            initialPosition: lastPosition,
            onMoved: (p) => lastPosition = p,
            inBand:
                settings is Page &&
                ContextualNavBand.isVisible(routeDepthTracker),
            tier: tier,
            onOpen: openAssistant,
          ),
        );
      },
    );
  }
}

class AssistantDock extends StatefulWidget {
  const AssistantDock({
    super.key,
    required this.inBand,
    this.initialPosition,
    this.onMoved,
    required this.tier,
    required this.onOpen,
  });
  final Offset? initialPosition;
  final ValueChanged<Offset>? onMoved;
  final bool inBand;
  final AzTier tier;
  final VoidCallback onOpen;
  @override
  State<AssistantDock> createState() => _AssistantDockState();
}

class _AssistantDockState extends State<AssistantDock> {
  late Offset? _position = widget.initialPosition;
  Offset? get position => _position;
  set position(Offset? p) {
    _position = p;
    if (p != null) widget.onMoved?.call(p);
  }

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context);
    final tier = MediaQuery.disableAnimationsOf(context)
        ? AzTier.still
        : widget.tier;
    return LayoutBuilder(
      builder: (context, bounds) {
        final left = safe.left + 12;
        final right = bounds.maxWidth - safe.right - 60;
        final top = safe.top + 8;
        final bottom =
            bounds.maxHeight - ContextualNavBand.heightFor(safe.bottom);
        if (right < left || bottom < top) return const SizedBox.shrink();
        Offset clamp(Offset p) =>
            Offset(p.dx.clamp(left, right), p.dy.clamp(top, bottom));
        final target = widget.inBand
            ? clamp(Offset(right, bottom - 8))
            : clamp(position ?? Offset(right, bottom - 92));
        return Stack(
          children: [
            Positioned(
              left: target.dx,
              top: target.dy,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.0, end: 1.0),
                duration: Duration(
                  milliseconds: switch (tier) {
                    AzTier.full => 240,
                    AzTier.lite => 110,
                    AzTier.still => 0,
                  },
                ),
                curve: Curves.easeOutCubic,
                builder: (context, t, child) => Transform.translate(
                  offset: Offset(
                    0,
                    tier == AzTier.full
                        ? (1 - t) * (bottom - target.dy).clamp(0, 92)
                        : 0,
                  ),
                  child: Opacity(opacity: t, child: child),
                ),
                child: GestureDetector(
                  excludeFromSemantics: true,
                  onPanUpdate: widget.inBand
                      ? null
                      : (d) => setState(
                          () =>
                              position = clamp((position ?? target) + d.delta),
                        ),
                  child: AssistantButton(
                    onOpen: widget.onOpen,
                    onMove: widget.inBand
                        ? null
                        : () => setState(
                            () => position = Offset(
                              target.dx > (left + right) / 2 ? left : right,
                              target.dy,
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
