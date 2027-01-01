// =============================================================================
// AZAMAN V2 — APPLICATION BOOTSTRAP
//
// The consumer application is a native Android/iOS client. Riverpod is the
// sole state-management layer and ProviderScope is the composition root.
// =============================================================================

import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart'
    show ImagePickerPlatform;
import 'dart:async';
import 'dart:io' show HttpOverrides;

import 'package:azaman/services/sticker_delivery.dart';
import 'package:azaman/demo/demo_overlay.dart';
import 'package:azaman/launch/early_access_signup.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/launch/money_phase.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/marketplace/portholes/porthole_navigation.dart';
import 'package:azaman/launch/launch_edition_sync.dart';
import 'package:azaman/router/pending_deep_link.dart';
import 'package:azaman/router/push_taps.dart';

import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:azaman/services/after_opening.dart';
import 'package:azaman/services/api_client.dart';

import 'package:azaman/screens/home_screen.dart';
import 'package:azaman/widgets/home/home_plus_actions.dart';
import 'package:azaman/widgets/home/money_lock_lifecycle_guard.dart';
import 'package:azaman/widgets/home/plus_action_launcher.dart';

import 'package:azaman/screens/friends/friends_hub_screen.dart';
import 'package:azaman/widgets/settings_drawer.dart';
import 'package:azaman/widgets/settings/az_reveal_drawer.dart';
import 'package:azaman/widgets/liquid/liquid_launcher.dart';
import 'package:azaman/screens/settings/work_card.dart'
    show openWorkPlace, workEntriesProvider;
import 'package:azaman/widgets/chat/people_sheet.dart';
import 'package:azaman/widgets/marketplace/cart_sheet.dart';
import 'package:azaman/widgets/premium_bottom_nav.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/widgets/two_tone/tone_tide.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/widgets/worker/workplace_switcher.dart';
import 'package:azaman/widgets/shell_swipe_detector.dart';
import 'package:azaman/theme/nav_band_clearance.dart';
import 'package:azaman/widgets/contextual_nav_band.dart';
import 'package:azaman/assistant/assistant_host.dart';
import 'package:azaman/router/app_router.dart';
import 'package:azaman/widgets/security/second_factor.dart'
    show installSecondFactorPrompt;
import 'package:azaman/router/route_depth.dart';
import 'package:azaman/router/route_registry.dart';

import 'package:azaman/providers/auth_provider.dart' as auth_pkg;
import 'package:azaman/providers/trade_provider.dart' as trade_pkg;
import 'package:azaman/providers/theme_provider.dart' as theme_pkg;
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/providers/platform_config_provider.dart';
import 'package:azaman/providers/sensory_provider.dart';
import 'package:azaman/providers/text_size_provider.dart';
import 'package:azaman/providers/settings_provider.dart';
import 'package:azaman/providers/home_shell_active_provider.dart';
import 'package:azaman/providers/nav_page_focus.dart';
import 'package:azaman/services/account_end.dart';
import 'package:azaman/services/az_sound.dart';
import 'package:azaman/services/picture_cache.dart';
import 'package:azaman/services/push_notification_service.dart';
import 'package:azaman/widgets/chat/chat_preview.dart';
import 'package:azaman/services/chat_sounds.dart';

import 'package:azaman/services/socket_service.dart';
import 'package:azaman/services/webrtc_service.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/client_telemetry.dart';
import 'package:azaman/services/preferences_load.dart';
import 'package:azaman/services/session_reconfirm.dart';
import 'package:azaman/services/warm_connections.dart';
import 'package:azaman/services/startup_coordinator.dart';
import 'package:azaman/business_chats/business_unread.dart'
    show OpenBusinessChat;
import 'package:azaman/config.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/azaman_connectivity_banner.dart';
import 'package:azaman/widgets/az_error_surface.dart';
import 'package:azaman/widgets/themed_app_backdrop.dart';
import 'package:azaman/widgets/in_app_push_banner.dart';
import 'package:azaman/screens/marketplace/marketplace_home_screen.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_vertical_accent.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/theme/az_motion_host.dart';
import 'package:azaman/theme/az_opening.dart';
import 'package:azaman/providers/chat_outbox_sender.dart';
import 'package:azaman/services/chat_document_download.dart';
import 'package:azaman/providers/deposit_settlement_monitor.dart';
import 'package:azaman/router/back_layers.dart';
import 'package:azaman/services/screen_turning.dart';

class P2POrder {
  final String id;
  final String coin;
  final double rate;
  final double totalAmount;
  final String paymentMethod;
  final DateTime timestamp;
  final String status;
  bool isProofUploaded;

  P2POrder({
    required this.id,
    required this.coin,
    required this.rate,
    required this.totalAmount,
    required this.paymentMethod,
    required this.timestamp,
    required this.status,
    this.isProofUploaded = false,
  });
}

ValueNotifier<List<P2POrder>> openTransactionsNotifier =
    ValueNotifier<List<P2POrder>>([]);
ValueNotifier<List<P2POrder>> completedTransactionsNotifier =
    ValueNotifier<List<P2POrder>>([]);

const storage = FlutterSecureStorage();

Future<void> syncTradeHistory() async {
  try {
    final response = await apiClient.get('/trades/history');
    if (response.statusCode != 200) return;

    final Map<String, dynamic> data = json.decode(response.body);
    final List historyData = data['history'];

    completedTransactionsNotifier.value = historyData
        .where(
          (item) =>
              item['status'] == 'COMPLETED' || item['status'] == 'CANCELLED',
        )
        .map(
          (item) => P2POrder(
            id: item['id'].toString(),
            coin: item['crypto'] ?? 'USDT',
            rate: 0.0,
            totalAmount: (item['amountCrypto'] as num).toDouble(),
            paymentMethod: item['paymentMethod'] ?? 'Bank Transfer',
            timestamp: DateTime.parse(item['completedAt'] ?? item['createdAt']),
            status: item['status'] ?? 'COMPLETED',
          ),
        )
        .toList();

    openTransactionsNotifier.value = historyData
        .where(
          (item) =>
              item['status'] != 'COMPLETED' && item['status'] != 'CANCELLED',
        )
        .map(
          (item) => P2POrder(
            id: item['id'].toString(),
            coin: item['crypto'] ?? 'USDT',
            rate: 0.0,
            totalAmount: (item['amountCrypto'] as num).toDouble(),
            paymentMethod: item['paymentMethod'] ?? 'Bank Transfer',
            timestamp: DateTime.parse(item['createdAt']),
            status: item['status'] ?? 'PENDING',
          ),
        )
        .toList();
  } catch (e) {
    debugPrint('Error syncing trade history: $e');
  }
}

void main() {
  // Binding initialisation and runApp must share the same error zone.
  runZonedGuarded<Future<void>>(_startAzaman, (Object error, StackTrace stack) {
    debugPrint('[AZM-ZONE] Uncaught async error: $error\n$stack');
    if (AppConfig.sentryEnabled) {
      unawaited(Sentry.captureException(error, stackTrace: stack));
    }
  });
}

Future<void> _startAzaman() async {
  AzWidgetsBinding.ensureInitialized();
  final picker = ImagePickerPlatform.instance;
  if (picker is ImagePickerAndroid) {
    picker.useAndroidPhotoPicker = true;
  }
  StartupCoordinator.registerBackgroundMessageHandler();

  if (AppConfig.sentryEnabled) {
    await SentryFlutter.init((options) {
      options.dsn = AppConfig.sentryDsn;
      options.release = AppConfig.appVersion;
      options.environment = AppConfig.environment;
      options.tracesSampleRate = AppConfig.isProduction ? 0.2 : 1.0;
      options.sendDefaultPii = false;
    }, appRunner: _bootstrap);
  } else {
    await _bootstrap();
  }
}

/// Testable core of the framework-error wiring: chains the app's local
/// error record onto whatever [FlutterError.onError] is ALREADY installed
/// (Sentry's capture+present handler when SENTRY_DSN is compiled in) —
/// instead of clobbering it. Previously this assignment REPLACED
/// Sentry's handler, so framework errors were only debugPrinted and
/// NEVER reported to Sentry. Verified by
/// test/router/framework_error_chain_test.dart.
@visibleForTesting
void installAzamanFrameworkErrorHooks({
  required void Function(Object error) recordFrameworkError,
  void Function(FlutterErrorDetails details)? chainedOnError,
}) {
  FlutterError.onError = (FlutterErrorDetails details) {
    // Chain FIRST: Sentry's handler both captures to Sentry and presents
    // the error to the console; the app's local record is additive.
    chainedOnError?.call(details);
    debugPrint('[AZM-FATAL] ${details.exception}');
    recordFrameworkError(details.exception);
  };
}

Future<void> _bootstrap() async {
  // DEFECT FIX (2026-10-28): chain onto the installed handler (Sentry's,
  // when enabled) instead of replacing it — framework errors must reach
  // BOTH the local record and the configured reporter.
  installAzamanFrameworkErrorHooks(
    recordFrameworkError: (error) => _lastFrameworkError.value = error,
    chainedOnError: FlutterError.onError,
  );

  if (!kIsWeb) {
    Isolate.current.addErrorListener(
      RawReceivePort((dynamic data) {
        final list = data as List;
        debugPrint('[AZM-ISOLATE] ${list[0]}: ${list[1]}');
        if (AppConfig.sentryEnabled) {
          unawaited(
            Sentry.captureException(
              list[0],
              stackTrace: StackTrace.fromString(list[1] as String),
            ),
          );
        }
      }).sendPort,
    );
  }

  if (!kIsWeb) HttpOverrides.global = WarmConnections();

  // A build failure is the ONE screen with nothing else on it — and the screen
  // a user sees when they are already frustrated. It is designed like the rest
  // of the app now: theme-derived colours, one human sentence, a way forward.
  // The old body hardcoded #1A1A2E and told the user to restart the app.
  //
  // Review correction (2026-09-30): there is no safe "re-run the failed build"
  // from inside ErrorWidget.builder — nudging a notifier from here cannot
  // re-execute the failed ancestor build and would duplicate root lifecycle
  // work if it tried. So the shell passes NO retry and the surface claims no
  // action it cannot perform. The truthful way out is the OS back gesture,
  // which is exactly what the hint copy says.
  ErrorWidget.builder = (FlutterErrorDetails details) {
    return AzErrorSurface.fromFramework();
  };

  // The one second-factor prompt. Money that leaves an account (withdrawals,
  // transfers, escrow, trades, vault and savings withdrawals) asks for the
  // password or authenticator code here when the server refuses it for one.
  installSecondFactorPrompt(rootNavigatorKey);

  // Sound ships silent until the shell says which backend is live (TASK-020).
  // Warm it off the critical path so the first real success is not late.
  AzSound.usePlatformSystemSounds();
  unawaited(AzSound.ensureReady());

  // Asked for, not waited for: the first frame does not depend on it.
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarContrastEnforced: false,
    ),
  );

  // Upright from the first frame on a phone; a tablet may turn. The opening
  // plays fully, unless this person chose less movement in the app.
  await Future.wait([ScreenTurning.apply(), AzOpening.prepare()]);

  unawaited(ChatDocumentDownloads.prepareMobileCache());
  runApp(const ScreenTurningHost(child: DemoSessionHost(child: AzamanApp())));
}

/// Nothing of the person who left stays for the next one.
void _forNextPerson({Color? between}) {
  openTransactionsNotifier.value = [];
  completedTransactionsNotifier.value = [];
  PushTaps.forget();
  unawaited(PushNotificationService.clearTray());
  unawaited(
    clearSavedPictures().catchError((Object e) {
      debugPrint('[Session] saved pictures not cleared: $e');
      return 0;
    }),
  );
  DemoSessionHost.restart(between: between);
}

final ValueNotifier<Object?> _lastFrameworkError = ValueNotifier<Object?>(null);

class AzamanApp extends ConsumerWidget {
  const AzamanApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // TASK-025: the shell resolves the theme through the active accent —
    // a Marketplace vertical's session accent while one is active, otherwise
    // the user's saved identity. Applied HERE (not per-screen) so nav,
    // sheets, Material framework widgets and the status bar all follow the
    // same accent; leaving the vertical clears the override and the saved
    // identity returns automatically.
    final vertical = ref.watch(verticalAccentProvider);
    final themeData = ref.watch(
      theme_pkg.themeProvider.select(
        (t) => theme_pkg.ThemeProvider.getThemeData(
          t.currentTheme,
          // The applied balance card IS the brand identity; a Marketplace
          // vertical may borrow the accent for its session only.
          variant: t.cardVariant,
          material: t.walletMaterial,
          accentOverride: vertical,
        ),
      ),
    );
    final colors = ref.watch(resolvedAzamanColorsProvider);

    // TASK-026: eager root watch. SensoryProvider's async _load() runs at app
    // startup, so a force-quit/relaunch restores persisted sensory values
    // (haptics, sound, ambient motion, reduce-motion) into the AzSensory
    // static sink BEFORE any screen fires a haptic — not only after the user
    // opens Settings. Provider is single-instantiated by the root ProviderScope;
    // no second provider or sink is created here.
    ref.watch(sensoryProvider);

    // Launch edition: keep the router's plain flag in step with the provider.
    // Written during build on purpose, so it is already right for the first
    // link the router sees after this frame.
    LaunchEdition.active = ref.watch(launchEditionProvider);
    LaunchEdition.serverLocked = ref.watch(lockedFeaturesServerProvider);
    MoneyPhase.current = ref.watch(moneyPhaseProvider);
    // Reads the server's launch-edition setting (cached on the phone), and the
    // early-access lists the signed-in member already joined.
    ref.watch(launchEditionSyncProvider);
    ref.read(earlyAccessSignupProvider);
    // Null, and does nothing, unless the build turns client telemetry on.
    ref.read(clientTelemetryProvider);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: colors.isDark
            ? Brightness.light
            : Brightness.dark,
        statusBarBrightness: colors.isDark ? Brightness.dark : Brightness.light,
        systemNavigationBarColor: colors.surface,
        systemNavigationBarIconBrightness: colors.isDark
            ? Brightness.light
            : Brightness.dark,
      ),
      child: MaterialApp.router(
        title: 'Azaman',
        debugShowCheckedModeBanner: false,
        theme: themeData,
        routerConfig: appRouter,
        // NEW-A (Step 4): enables Flutter's restoration system for the
        // router's page stack and any widget that opts in via
        // restorationId / RestorationMixin (scroll offsets, page state).
        restorationScopeId: 'root',
        builder: (context, child) => AzTextSizeScope(
          child: DemoOverlay(
            child: RouteDepthTrackerHost(
              tracker: routeDepthTracker,
              child: AzMotionHost(
                child: ThemedAppBackdrop(
                  child: AzamanConnectivityBanner(
                    // NEW-C: the depth-aware contextual nav band mounts ABOVE
                    // the navigator so it can own the bottom edge while a
                    // pushed route owns the screen (the shell's own pill is
                    // covered by any router push). The band hides itself at
                    // depth 0, when no shell is engaged, and whenever an
                    // imperative route covers the top router page.
                    child: NavBandChrome(
                      overlays: [
                        const AssistantHost(),
                        // App-wide money privacy gate: relocks when the app
                        // leaves the foreground. Paints nothing itself.
                        const MoneyLockLifecycleGuard(child: SizedBox.shrink()),
                        AccountEndWatch(
                          router: appRouter,
                          startAgain: _forNextPerson,
                        ),
                      ],
                      // Pushed pages see the band's footprint in their
                      // MediaQuery, so nothing ends up underneath it.
                      child: Consumer(
                        builder: (context, ref, content) => ToneTideHost(
                          enabled:
                              AzMotion.of(context).travel &&
                              azTierOf(context, ref) == AzTier.full,
                          child: content!,
                        ),
                        child: child ?? const SizedBox.shrink(),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// TASK-010b — Market-tab long-press vertical launcher
//
// A deliberate long-press on the Market tab opens the vertical launcher
// sheet; picking a vertical lands on the marketplace with that vertical
// already selected (the TASK-011 `initialCategory` contract). A normal tap
// is unchanged — this is purely an additive gesture seam. TASK-018 will
// replace the sheet's body with the unified radial launcher; the seam below
// ([openVerticalLauncherForTab] + the nav's `onTabLongPress`) is what stays.
//
// WEIGHT NOTE (deviation from the brief's "Whisper-weight sheet"): five
// fixed rows plus a header (~430 logical px) exceed the grammar's whisper
// ceiling (45% of the viewport) on phone heights, and the sheet grammar's
// own rule (I.10.2) routes content that cannot fit the whisper band to the
// Panel weight. The launcher therefore ships as an AzamanSheet Panel — the
// same compact single-column list the brief intended, but bounded: it opens
// at the 45% detent, scrolls its rows, and can never extend into an
// unusable region at any screen size.
// ═════════════════════════════════════════════════════════════════════════════

/// The Marketplace tab's index in the shell (Home 0 · Chat 1 · Marketplace 2)
/// — NEW-HOME §15: P2P left the primary nav; it is reachable via the Home
/// P2P module and its canonical routes.
const int kMarketTabIndex = AppShellBus.marketplaceTab;

/// The launcher's five targets — exactly the wires TASK-011's launch allowlist
/// guards (`MarketplaceHomeScreen._launchableCategoryWires`), so a launcher
/// landing can never offer a wire the marketplace would reject or guess at.
///
/// Order mirrors the in-app category dial (Restaurants, Hotels, Transit,
/// Retail). The app carries two hotel wire variants (F-029): the dial's
/// `REAL_ESTATE` entry and the model-canonical `HOSPITALITY` wire that backend
/// records are tagged with — the launcher surfaces both as distinct targets,
/// labelled distinctly. Icons follow F-035 (only Hugeicons names verified
/// in-repo).
const List<({String wire, String label, IconData icon, String subtitle})>
kVerticalLauncherEntries = [
  (
    wire: 'FOOD_BEVERAGE',
    label: 'Restaurants',
    icon: HugeIconsSolid.store01,
    subtitle: 'Menus & tables',
  ),
  (
    wire: 'REAL_ESTATE',
    label: 'Hotels',
    icon: HugeIconsSolid.bank,
    subtitle: 'Rooms & floors',
  ),
  (
    wire: 'LOGISTICS',
    label: 'Transit',
    icon: HugeIconsSolid.arrowDataTransferHorizontal,
    subtitle: 'Trips & seats',
  ),
  (
    wire: 'RETAIL',
    label: 'Retail',
    icon: HugeIconsStroke.shoppingBag01,
    subtitle: 'Shop the shelf',
  ),
  (
    wire: 'HOSPITALITY',
    label: 'Hospitality',
    icon: HugeIconsSolid.bank,
    subtitle: 'Book rooms & check availability',
  ),
];

/// Opens the vertical launcher for a nav-tab long-press.
///
/// The gating contract lives HERE, not in the shell: only the Market tab
/// ([kMarketTabIndex]) owns a launcher, so a long-press on any other tab
/// returns `false` and nothing happens. The launcher is a single
/// Panel-weight [AzamanSheet.showPanel] route — that route is the one
/// authoritative lifecycle. There are no task-owned OverlayEntries or
/// animation controllers to leak: a cancelled/interrupted long-press simply
/// never opens the sheet, and the modal barrier makes a concurrent duplicate
/// open impossible.
///
/// On a target pick the sheet is popped exactly once, [selectTab] selects the
/// Market tab underneath, and the already-filtered marketplace is pushed as a
/// new route — back returns to the unfiltered marketplace tab.
bool openVerticalLauncherForTab(
  int index,
  BuildContext context, {
  required void Function(int index) selectTab,
}) {
  if (index != kMarketTabIndex) return false;
  AzamanSheet.showPanel<void>(
    context,
    builder: (sheetContext, scrollController) => VerticalLauncherSheet(
      scrollController: scrollController,
      onLaunch: (wire) {
        // Close the launcher exactly once: pop the SHEET route with its own
        // context, then navigate with the still-mounted shell context.
        // (TASK-018/F-051: navigation() removed — the launcher's satellite
        // already fired the pick's single confirm(); two haptics per pick is
        // the double-fire class this task removes.)
        Navigator.pop(sheetContext);
        selectTab(kMarketTabIndex);
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => MarketplaceHomeScreen(
              categoriesInNavigation: true,
              initialCategory: wire,
            ),
          ),
        );
      },
    ),
  );
  return true;
}

/// The launcher's Panel body: a pinned "Explore the market" header + the
/// radial vertical launcher (TASK-018). Satellites burst from the body's
/// centre with the shared liquid vocabulary — kPopSpring launch, goo-rim
/// merging, one confirm() haptic per pick. The sheet surface
/// (colour, scrim, blur, handle, safe-area, detents) is owned by
/// `AzSheetSurface`; the burst is fixed-height, and the sheet surface owns
/// the detent drag.
class VerticalLauncherSheet extends ConsumerWidget {
  const VerticalLauncherSheet({
    super.key,
    required this.scrollController,
    required this.onLaunch,
  });

  /// The DraggableScrollableSheet's own controller — the one that moves the
  /// detent when the rows are dragged.
  final ScrollController scrollController;

  /// Invoked exactly once with the picked target's wire.
  final void Function(String wire) onLaunch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(theme_pkg.themeProvider).colors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AzSpace.lg,
            AzSpace.sm,
            AzSpace.lg,
            0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Explore the market',
                style: AzText.title.copyWith(color: colors.textPrimary),
              ),
              const SizedBox(height: AzSpace.xxs),
              Text(
                'Jump straight into a vertical',
                style: AzText.bodyS.copyWith(color: colors.textTertiary),
              ),
            ],
          ),
        ),
        // TASK-018: the radial burst replaces the five-row list. The launcher
        // solves its own satellite geometry inside this box (bounded
        // constraints are part of its contract) and fires exactly one
        // confirm() haptic per pick — no extra haptic here or in the entry
        // point (3e). scrollController stays in the constructor
        // contract (AzamanSheet.showPanel provides it); the fixed-height
        // burst needs no scrollable, and the sheet surface still owns the
        // detent drag.
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 190),
            child: LiquidLauncher(
              semanticLabel: 'Market verticals',
              items: [
                for (final entry in kVerticalLauncherEntries)
                  LiquidLauncherItem(
                    icon: entry.icon,
                    label: entry.label,
                    onTap: () => onLaunch(entry.wire),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class MainWrapper extends ConsumerStatefulWidget {
  const MainWrapper({super.key});
  @override
  ConsumerState<MainWrapper> createState() => _MainWrapperState();
}

class _MainWrapperState extends ConsumerState<MainWrapper>
    with TickerProviderStateMixin, RestorationMixin {
  int _selectedIndex = 0;
  final _savedTab = RestorableInt(0);
  String? _restoringUser;

  @override
  String? get restorationId => 'main-tabs';

  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) {
    final auth = ref.read(auth_pkg.authProvider);
    final user = auth.isAuthenticated ? auth.user?.id : null;
    _restoringUser = user;
    registerForRestoration(_savedTab, 'tab-${user ?? "guest"}');
    final tab = _savedTab.value;
    // Never restore a transaction or an individual conversation. Explicit
    // navigation and a change of account both take precedence over this hint.
    if (user == null ||
        user.isEmpty ||
        (tab != 1 && tab != 2) ||
        PendingDeepLink.hasPendingLocation ||
        PushTaps.hasPendingTap) {
      _savedTab.value = 0;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _selectedIndex != 0 ||
          _savedTab.value != tab ||
          _restoringUser != user ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      final session = ref.read(auth_pkg.authProvider);
      if (session.isAuthenticated && session.user?.id == user) {
        _onNavItemSelected(tab);
      }
    });
  }

  /// GlobalKeys for the shell pages (see _pageFor). Kept alive for the
  /// State's lifetime so element reparenting preserves page state.
  final _pageKeys = <int, GlobalKey>{};

  /// The + launcher open/close state, shared between the trigger (in the
  /// nav band) and the overlay (in the body stack).
  final PlusLauncherController _plus = PlusLauncherController();

  /// The settings drawer lives UNDER the app: opening slides the whole
  /// shell (page + nav) aside to reveal it (AzRevealDrawer).
  final AzRevealDrawerController _drawer = AzRevealDrawerController();
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  late final List<Widget?> _pages;
  late final AnimationController _transitionCtrl;

  /// NEW-C: the tap-active-tab contract (scroll-to-top with the house
  /// spring + the already-here lift) and the shell's engagement on the
  /// app shell bus.
  late final NavRetapController _retap;
  // Cached in initState: `ref` is unusable from dispose() (riverpod asserts),
  // and deactivate() can fire for temporary removals that later re-insert the
  // State — deregistering there could drop listeners that are never reregistered.
  late final SocketService _shellSocketService;
  StreamSubscription<void>? _workAccess;
  StreamSubscription<Map<String, dynamic>>? _previews;

  /// Checks a session that start-up opened without the server.
  late final SessionReconfirm _sessionReconfirm = SessionReconfirm(
    ref: ref,
    onConfirmed: () {
      if (!mounted) return;
      unawaited(
        loadPreferences(
          ref.read(apiClientProvider),
          ref.read(theme_pkg.themeProvider),
          ref.read(settingsProvider),
        ),
      );
      unawaited(ref.read(platformConfigProvider.notifier).refresh());
    },
    onRefused: () {
      if (!mounted) return;
      final reason = ref.read(auth_pkg.authProvider).error;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(reason ?? 'Please sign in again.')),
      );
      appRouter.go(AzRoutes.login);
    },
  );

  /// The arriving page's short directional glide. The tapped page is fully
  /// on screen from the first frame; this only moves it the last few pixels.
  Animation<Offset> _arrival = const AlwaysStoppedAnimation(Offset.zero);

  /// What every page that is not arriving sits on: no travel at all. One
  /// instance, so the page wrappers never change type and the pages are
  /// never re-parented on a switch.
  static const Animation<Offset> _atRest = AlwaysStoppedAnimation(Offset.zero);

  /// How far (fraction of the width) the arriving page glides in from the
  /// side of the tab it came from.
  static const double _arrivalTravel = 0.009;
  static const _settled = AlwaysStoppedAnimation<double>(1);
  Animation<double> _riseFromBand = _settled;

  @override
  void initState() {
    super.initState();
    _shellSocketService = ref.read(socketServiceProvider);

    // 2026-10-12 Home refresh: Home's profile button opens the EXISTING
    // settings end drawer through an explicit callback — the shell owns the
    // Scaffold, so openEndDrawer is wired here at the widget boundary.
    // PR-B: home also goes through _pageFor so it gets its GlobalKey
    // (state preservation — see _pageFor).
    _pages = [_pageFor(0), null, null];

    _retap = NavRetapController(vsync: this);
    // NEW-C: publish the shell's presence + active tab to the contextual
    // nav band; tab requests route through the shell's OWN handler so the
    // whole switch contract (launcher close, home-active signal,
    // compression reset, ticker budget) applies unchanged.
    appShellBus.engage(
      onTabRequest: _onNavItemSelected,
      initialTab: _selectedIndex,
    );

    _transitionCtrl = AnimationController(
      vsync: this,
      duration: MotionTokens.standard,
      value: 1.0,
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      AzOpening.endAtHome();
      _initUnifiedSocket();
      // A notification tapped before the shell was up (PushTaps).
      PushTaps.shellReady();
      _sessionReconfirm.start();
      // A shared link that arrived before sign-in (PendingDeepLink).
      final held = PendingDeepLink.take();
      if (held != null && mounted) appRouter.push(held);
      // Firebase, push and the business profile: nothing on Home waits for
      // them, so they do not share a frame with the card's arrival.
      afterOpening(() {
        if (mounted) _initPostFrameStartup();
      });
    });
  }

  // PR-B state preservation: each page keeps a GlobalKey so its element
  // tree survives any re-parenting. The page stack now wraps every page
  // the same way on every frame (see _buildPage), so a switch does not
  // re-parent at all; the key stays as the guarantee that a page's scroll
  // offsets, text fields and filters are never wiped by a tab switch.
  Widget _pageFor(int index) {
    switch (index) {
      case 1:
        return KeyedSubtree(
          key: _pageKeys[1] ??= GlobalKey(debugLabel: 'shell-page-chat'),
          // Touching the chats brings Chat's own bar back, as Marketplace does.
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) {
              if (_selectedIndex == 1 && !ref.read(navPageFocusProvider)) {
                ref.read(navPageFocusProvider.notifier).state = true;
              }
            },
            child: const FriendsHubScreen(inShell: true),
          ),
        );
      case 2:
        return KeyedSubtree(
          key: _pageKeys[2] ??= GlobalKey(debugLabel: 'shell-page-market'),
          child: const MarketplaceHomeScreen(categoriesInNavigation: true),
        );
      default:
        return KeyedSubtree(
          key: _pageKeys[0] ??= GlobalKey(debugLabel: 'shell-page-home'),
          child: AzamanHomePage(onOpenSettings: _drawer.open),
        );
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A change to system or in-app motion settings also applies to the
    // current arrival. Finish both transforms without replacing the page.
    if (!AzMotion.of(context).travel && _transitionCtrl.isAnimating) {
      _transitionCtrl.value = 1;
    }
  }

  void _onNavItemSelected(int i) {
    if (_restoringUser != null &&
        ref.read(auth_pkg.authProvider).user?.id == _restoringUser) {
      _savedTab.value = i;
    }
    if (i == _selectedIndex) return;
    // NEW-HOME audit §3: switching shell tabs CLOSES the + launcher. The
    // overlay belongs to the tab that opened it — an open launcher over
    // a mid-flight page transition would strand a modal on an unrelated
    // page, and the trigger sits in the nav band, not in the page, so
    // nothing else would ever close it.
    if (_plus.isOpen) _plus.close();
    // NEW-HOME audit §7: Home-local security state (unlocked card
    // details) and Home-local machines (the typewriter) must know when
    // Home stops being the displayed tab — pages stay MOUNTED, so only
    // this explicit signal separates "mounted" from "active".
    ref.read(homeShellActiveProvider.notifier).state = i == 0;
    // Chat and Marketplace each have a bar of their own; Home has the full
    // one. (Back in that bar and touching the page change it without
    // navigating.)
    ref.read(navPageFocusProvider.notifier).state = i != 0;
    final page = _pages[i] ?? _pageFor(i);
    // TASK-010: compression tracks the CURRENT page's offset. The incoming
    // page starts at its top, so the pill must start at rest — otherwise a
    // compressed state from the outgoing page would linger until the new page
    // scrolls.
    if (navScrollCompression.value != 0) navScrollCompression.value = 0;
    final direction =
        shellTabOrder.indexOf(i) > shellTabOrder.indexOf(_selectedIndex)
        ? 1
        : -1;

    // The tapped page owns the screen from the very next frame. The page
    // being left goes offstage in the SAME frame — it is never faded out
    // over the new one. (The old transition faded EVERY mounted page that
    // was not selected out from full opacity, so Home, mounted underneath
    // from launch, painted through every switch — even Chat → Marketplace
    // — and the new page only faded in from nothing over 350ms.)
    final tier = AzMotion.of(context).travel
        ? ref.read(azBaseTierProvider)
        : AzTier.still;
    ToneTideHost.switchTab(context, direction);
    setState(() {
      _pages[i] = page;
      _selectedIndex = i;
      // The bottom-centred scale moves the edges too. With two curves
      // the left edge of Chat moves away before it glides back in.
      _arrival = tier == AzTier.full
          ? _transitionCtrl.drive(
              Tween<Offset>(
                begin: Offset(_arrivalTravel * direction, 0),
                end: Offset.zero,
              ).chain(CurveTween(curve: MotionTokens.decelerate)),
            )
          // Reduced motion: the page simply is there.
          : _atRest;
    });
    if (tier == AzTier.full) {
      _riseFromBand = _transitionCtrl.drive(
        Tween<double>(
          begin: .993,
          end: 1,
        ).chain(CurveTween(curve: MotionTokens.decelerate)),
      );
      _transitionCtrl.forward(from: 0);
    } else {
      _transitionCtrl.value = 1;
      _riseFromBand = _settled;
    }

    // NEW-C: the contextual band's reopened pill mirrors the live tab.
    appShellBus.setActiveTab(i);
  }

  /// NEW-C (§2.3): a tap on the already-active tab springs the page's
  /// outermost scrollable to the top with `kHouseSpring`, or lifts the
  /// content (1.0 → 0.985 → 1.0) when it is already there.
  void _onActiveTabRetap() {
    if (_selectedIndex != 0 && !ref.read(navPageFocusProvider)) {
      ref.read(navPageFocusProvider.notifier).state = true;
      return;
    }
    if (_selectedIndex == kMarketTabIndex) {
      showMarketplaceCategories(context, ref);
      return;
    }
    _retap.handleRetap(
      tab: _selectedIndex,
      registry: TabScrollRegistry.instance,
      context: context,
    );
  }

  // ═════════════════════════════════════════════════════════════════
  // PR-B — swipe between the three primary destinations (Home ↔ Chat ↔
  // Marketplace). The recognizer + thresholds live in
  // [ShellSwipeDetector]; this seam only maps a committed direction to
  // the shell's own selection contract (no wrap, retap untouched,
  // launcher-safe), so tapping the bottom nav and swiping the shell
  // are the SAME navigation.
  void _onShellSwipe(int direction) {
    if (_plus.isOpen) return; // the launcher owns the screen
    final target = shellTabOrder.indexOf(_selectedIndex) + direction;
    if (target < 0 || target >= shellTabOrder.length) return; // no wrap
    _onNavItemSelected(shellTabOrder[target]);
  }

  /// One shell page in the stack. Every mounted page gets the SAME
  /// wrappers on every frame (Offstage → TickerMode → SlideTransition), so
  /// a switch only flips values — no page is re-parented or rebuilt.
  ///
  /// * Offstage: only the selected page paints, hit-tests and is in the
  ///   semantics tree. A page that is not selected is never drawn, not even
  ///   for one frame of a switch.
  /// * TickerMode — the ticker budget (milestone 2026-09-30): exactly one
  ///   page, the selected one, keeps its tickers. Every previously visited,
  ///   still-mounted page stops consuming animation cycles. Page state is
  ///   preserved: nothing unmounts.
  /// * SlideTransition: the selected page's short arrival glide; every
  ///   other page sits at rest.
  Widget _buildPage(int index) {
    final selected = index == _selectedIndex;
    return Offstage(
      // Keyed by slot: a page visited for the first time joins the stack
      // without shifting the slots of the pages already in it.
      key: ValueKey<int>(index),
      offstage: !selected,
      child: TickerMode(
        enabled: selected,
        child: SlideTransition(
          position: selected ? _arrival : _atRest,
          // A search left open on another tab never answers Back here.
          child: ScaleTransition(
            key: ValueKey('shell-arrival-$index'),
            scale: selected ? _riseFromBand : _settled,
            alignment: Alignment.bottomCenter,
            child: AzBackLayerTab(shown: selected, child: _pages[index]!),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    // Deregister the shell's socket callbacks via the cached service — no
    // ref.read here (riverpod asserts once the element is disposed), and no
    // deactivate() deregistration (deactivation can be temporary).
    _savedTab.dispose();
    _workAccess?.cancel();
    _previews?.cancel();
    ChatPreviews.clear();
    _shellSocketService.removeNewTradeRequestListener();
    _shellSocketService.removeBizNotificationListener();
    _shellSocketService.removeBizNotificationsUpdatedListener();
    _transitionCtrl.dispose();
    _sessionReconfirm.stop();
    _retap.dispose();
    _drawer.dispose();
    appShellBus.disengage();
    super.dispose();
  }

  void _initPostFrameStartup() {
    StartupCoordinator.instance.start(
      onNotificationTap: PushTaps.tapped,
      // The push service keeps these for the life of the app, so they must
      // not depend on this State: the shell is rebuilt at every sign-in.
      onForegroundMessage: (message) {
        final notification = message.notification;
        final ctx = rootNavigatorKey.currentContext;
        if (notification == null ||
            ctx == null ||
            OpenBusinessChat.isAbout(message.data)) {
          return;
        }
        if (ChatPreviews.isChat(message.data)) {
          ChatPreviews.show(
            ctx,
            intendedFor: message.data['recipientId'],
            data: message.data,
            title: notification.title ?? '',
            body: notification.body ?? '',
          );
          return;
        }
        if (ChatPreviews.replying) return;
        InAppPushBanner.show(
          ctx,
          title: notification.title ?? '',
          body: notification.body ?? '',
          onTap: () => PushTaps.tapped(Map<String, dynamic>.of(message.data)),
        );
      },
    );
    StartupCoordinator.instance.hydrateBusinessState(
      loadBusiness: () => ref.read(myBusinessProvider.notifier).loadOnce(),
      loadUnreadCount: () async {
        final biz = ref.read(myBusinessProvider).profile;
        if (biz == null || !mounted) return;
        try {
          final count = await BusinessService().getUnreadCount();
          if (mounted) {
            ref.read(bizUnreadCountProvider.notifier).state = count;
          }
        } catch (e) {
          debugPrint('[Startup] business unread count failed: $e');
        }
      },
      isMounted: () => mounted,
    );
  }

  void _showSocketNotificationBanner({
    required Map<String, dynamic> data,
    required String title,
    required String body,
  }) {
    if (!mounted) return;
    final ctx = rootNavigatorKey.currentContext ?? context;
    if (!ctx.mounted || ChatPreviews.replying) return;

    // The socket sends the notification itself: what it opens is inside its
    // actionPayload.
    final payload = data['actionPayload'];
    InAppPushBanner.show(
      ctx,
      title: title,
      body: body,
      onTap: () => PushTaps.tapped(
        payload is Map ? Map<String, dynamic>.from(payload) : data,
      ),
    );
  }

  void _initUnifiedSocket() {
    final socketService = _shellSocketService;
    socketService.init(ref);
    final webrtcService = ref.read(webrtcServiceProvider);
    webrtcService.initialize();
    webrtcService.setSocket(socketService);

    final auth = ref.read(auth_pkg.authProvider);
    if (auth.user != null) {
      socketService.joinUserRoom(auth.user!.id.toString());
      ref.read(trade_pkg.tradeProvider).syncRoleFromAuth(auth.user!.role);
    }

    _previews ??= socketService.chatPreviews.listen((notice) {
      if (!mounted) return;
      final ctx = rootNavigatorKey.currentContext;
      final data = notice['data'];
      if (ctx == null || !ctx.mounted || data is! Map) return;
      ChatPreviews.show(
        ctx,
        intendedFor: notice['userId'],
        data: data,
        title: notice['title']?.toString() ?? '',
        body: notice['body']?.toString() ?? '',
      );
    });

    socketService.onNewNotification((data) {
      if (!mounted || OpenBusinessChat.isAbout(data['actionPayload'])) return;
      final payload = data['actionPayload'];
      if (payload is Map &&
          (payload['type'] == 'STORE_MESSAGE' ||
              payload['opens'] == 'CUSTOMER_CHAT')) {
        final business = payload['businessId'];
        ChatSounds.incoming(
          messageId: payload['messageId']?.toString(),
          threadKey: business == null ? null : 'business:$business',
        );
      }
      HapticFeedback.lightImpact();
      ref.read(trade_pkg.tradeProvider).incrementNotificationCount();
      _showSocketNotificationBanner(
        data: Map<String, dynamic>.from(data),
        title: data['title']?.toString() ?? 'New Message',
        body: data['body']?.toString() ?? '',
      );
    });
    // Rights given or taken while the app is open count at once: the jobs and
    // every page of the job on screen are read again.
    _workAccess ??= socketService.workAccessChanges.listen((_) {
      if (!mounted) return;
      ref.invalidate(myWorkplacesProvider);
      refreshWorkerData(ref);
    });
    socketService.onNewTradeRequest((data) {
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      ref.read(trade_pkg.tradeProvider).incrementNotificationCount();
      final buyer = data['buyerName']?.toString() ?? 'Buyer';
      final amount = data['amount']?.toString() ?? '';
      _showSocketNotificationBanner(
        data: Map<String, dynamic>.from(data),
        title: 'New Trade Request',
        body: '\u{1F514} $buyer wants to trade \$$amount USD',
      );
    });
    socketService.onBizNotification((data) {
      if (!mounted) return;
      ref.read(bizUnreadCountProvider.notifier).state++;
    });
    socketService.onBizNotificationsUpdated((count) {
      if (!mounted) return;
      ref.read(bizUnreadCountProvider.notifier).state = count;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(theme_pkg.themeProvider.select((t) => t.colors));
    // LAST REVIEW (PR #202) — the app shell keeps the deposit settlement
    // monitor alive for the whole session: a Moolre instruction has no
    // cancellation contract, so its settlement must resolve the active
    // user's stored continuation for the EXACT event reference no matter
    // which surface is on screen (or none of them).
    ref.watch(depositSettlementMonitorProvider);
    ref.listen(azBaseTierProvider, (_, tier) {
      if (tier != AzTier.full && _transitionCtrl.isAnimating) {
        _transitionCtrl.value = 1;
      }
    });
    // Sends chat messages that waited for the connection.
    ref.watch(chatOutboxSenderProvider);
    ref.watch(installChatStickersProvider);
    final enabled = ref.watch(assistantEnabledProvider);
    void assist() {
      _plus.close();
      openAssistant();
    }

    final moneyActions = buildHomePlusActions(
      context,
      externalRecords: LaunchEdition.externalRecords,
      isWaiting: (f) => ref.watch(featureLockedProvider(f)),
    );
    final plusActions = [
      ...moneyActions,
      // The assistant used to open on a hold. The hold is the actions now, so
      // it is one of them.
      if (enabled && moneyActions.isNotEmpty)
        PlusLauncherAction(
          icon: HugeIconsSolid.aiChat01,
          label: 'Ask Azaman',
          onTap: assist,
        ),
    ];
    // Back closes what is open (drawer, launcher, search), then returns to
    // the first tab, and only from there leaves the app.
    return AzBackLayer(
      active: _selectedIndex != 0,
      priority: AzBackPriority.page,
      onBack: () => _onNavItemSelected(0),
      child: _shell(colors, plusActions, assist, enabled),
    );
  }

  /// The first action in a word: "send". One word keeps the line clear of the
  /// Recent pill on a narrow phone.
  static String? _holdFor(List<PlusLauncherAction> actions) {
    for (final a in actions) {
      if (a.prominent) return a.label.toLowerCase();
    }
    return null;
  }

  Widget _shell(
    theme_pkg.AzamanColors colors,
    List<PlusLauncherAction> plusActions,
    VoidCallback assist,
    bool enabled,
  ) {
    final work = ref.watch(workEntriesProvider);
    final surface = AzTwoTone.of(ref.watch(theme_pkg.themeProvider));
    return NavBandInsetExempt(
      child: AzRevealDrawer(
        controller: _drawer,
        // The + launcher owns the screen while open: no drawer edge-drag.
        enabled: !_plus.isOpen,
        transferPortrait: _selectedIndex == 0,
        drawer: const SettingsDrawer(),
        child: Scaffold(
          key: _scaffoldKey,
          backgroundColor: _selectedIndex == kMarketTabIndex
              ? homeLowerFill(
                  colors.isDark,
                  ref.watch(theme_pkg.themeProvider).cardVariant,
                )
              : colors.surface,
          extendBody: _selectedIndex != kMarketTabIndex,
          bottomNavigationBar: PremiumBottomNav(
            // The launcher is the Home button in the middle of the bar; a
            // hold opens the actions. With none on offer the hold is the
            // assistant's, where there is one.
            launcher: plusActions.isEmpty ? null : _plus,
            holdFor: _holdFor(plusActions),
            onHoldWithoutActions: enabled ? assist : null,
            onWork: work.isEmpty
                ? null
                : () => openWorkPlace(
                    context,
                    ref,
                    work,
                    AzTwoTone.of(ref.read(theme_pkg.themeProvider)),
                  ),
            onCart: () => showCartSheet(context),
            onPeople: () => showPeopleSheet(context),
            selectedIndex: _selectedIndex,
            onItemSelected: _onNavItemSelected,
            // NEW-C (§2.3): tap on the already-active tab springs the page to
            // the top (or lifts it when already there) — closes F-025.
            onActiveTabRetap: _onActiveTabRetap,
            onTabLongPress: (index) {
              if (index != kMarketTabIndex) return;
              _onNavItemSelected(index);
              showMarketplaceCategories(context, ref);
            },
          ),
          // TASK-010: the nav pill compresses while the page scrolls. ONE
          // listener above the whole shell catches every ScrollNotification
          // bubbled from every scrollable in every page, so no page needs a
          // scroll controller threaded through it. All of the policy (vertical
          // axis guard, pull-to-refresh overscroll guard, 10-step quantisation)
          // lives in `NavScrollCompression.applyTo`, which is unit-tested in
          // test/widgets/nav_scroll_compression_test.dart.
          //
          // The value tracks the page's ABSOLUTE offset, so stopping mid-page
          // keeps the pill compressed (it does not pop back on ScrollEnd) and
          // returning to the top restores it. Reduced motion is honoured by the
          // reader in the nav, not here.
          body: ShellSwipeDetector(
            onAdjacentSwipe: _onShellSwipe,
            // The + launcher owns the screen while open: swipes are not
            // tab switches there.
            enabled: !_plus.isOpen,
            child: NotificationListener<ScrollNotification>(
              // TASK-010 compression + NEW-C per-tab scroll recording share this
              // one listener above every page. The registry keeps each tab's
              // OUTERMOST vertical scrollable so the retap contract can spring
              // the page to the top without any page owning a controller seam.
              onNotification: (n) {
                NavScrollCompression.applyTo(n);
                TabScrollRegistry.instance.record(_selectedIndex, n);
                return false;
              },
              child: ScaleTransition(
                // NEW-C: the already-here lift — a subtle 1.0 → 0.985 → 1.0
                // scale of the whole content, driven by the retap controller.
                // Rests at 1.0 and never plays under reduced motion.
                scale: _retap.lift,
                child: Stack(
                  children: [
                    Stack(
                      fit: StackFit.expand,
                      children: [
                        // The small directional cue must never uncover the
                        // scaffold colour along the top or sides.
                        ToneTide.backdrop(
                          upper: surface.upperFill,
                          lower: surface.lowerFill,
                        ),
                        for (var index = 0; index < _pages.length; index++)
                          if (_pages[index] != null) _buildPage(index),
                      ],
                    ),
                    // No edge hint is mounted: the vendor pull tab was taken out
                    // (owner, 16 Dec 2026) and so was the drawer peek hint (owner,
                    // 16 Dec 2026). The swipe from the
                    // right edge opens the settings drawer.
                    // NEW-HOME §8: the floating + action launcher, topmost in the
                    // shell stack. It means "things I can DO" (Recent Activity is
                    // "things that HAPPENED"). The + sits beside the bottom nav;
                    // opening de-emphasizes the content and the actions appear
                    // directly on screen — never inside a boxed modal.
                    Positioned.fill(
                      child: ListenableBuilder(
                        listenable: _plus,
                        builder: (context, launcher) => AzBackLayer(
                          active: _plus.isOpen,
                          priority: AzBackPriority.menu,
                          onBack: _plus.close,
                          child: launcher!,
                        ),
                        child: PlusActionLauncher(
                          controller: _plus,
                          actions: plusActions,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class MainNavigationWrapper extends StatelessWidget {
  const MainNavigationWrapper({super.key});
  @override
  Widget build(BuildContext context) => const MainWrapper();
}
