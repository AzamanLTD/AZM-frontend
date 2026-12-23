import 'dart:async';
import 'menu_lookup.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/client_telemetry.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/work/work_shell_screen.dart'
    show workShellWorkplaceProvider;
import 'package:azaman/work/shop/shop_data.dart';
import 'package:azaman/work/shop/work_shop_tab.dart';
import 'package:azaman/work/shop/work_stock_tab.dart' show lowStockProvider;
import 'stock_notebook.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/widgets/az_logo_mark.dart';
import 'package:azaman/visual/az_tier.dart';
import 'assistant_actions.dart';
import 'package:azaman/config.dart';
import 'package:azaman/services/ride_service.dart';

String? assistantAccount(String? id) =>
    id ?? (AppConfig.demoMode ? 'local-preview' : null);

class AssistantButton extends StatelessWidget {
  const AssistantButton({super.key, required this.onOpen, this.onMove});
  final VoidCallback onOpen;
  final VoidCallback? onMove;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Open assistant',
      hint: onMove == null ? null : 'Drag to reposition',
      button: true,
      customSemanticsActions: {
        if (onMove != null)
          const CustomSemanticsAction(label: 'Switch sides'): onMove!,
      },
      child: Material(
        color: colors.primary,
        shape: const CircleBorder(),
        elevation: 2,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onOpen,
          onLongPress: onOpen,
          child: SizedBox.square(
            dimension: 48,
            child: Center(
              child: AzLogoMark(
                outlineColor: colors.onPrimary,
                fillColor: colors.onPrimary,
                size: const Size.square(26),
                fill1: 1,
                fill2: 1,
                fill3: 1,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AssistantSheet extends ConsumerWidget {
  const AssistantSheet({
    super.key,
    required this.page,
    required this.accountId,
    this.stockStore,
    this.menu,
  });
  final AssistantPage page;
  final String accountId;
  final String? stockStore;
  final MenuTarget? menu;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(authProvider.select((a) => a.user?.id));
    if (assistantAccount(current) != accountId) {
      final route = ModalRoute.of(context);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (route != null && route.isActive) {
          route.navigator?.removeRoute(route);
        }
      });
      return const SizedBox.shrink();
    }
    final store = stockStore;
    final scope = ProviderScope.containerOf(context, listen: false);
    final job = store == null ? null : ref.watch(workShellWorkplaceProvider);
    final access = store == null
        ? null
        : ref.watch(staffAccessProvider).valueOrNull;
    bool authorized({bool display = false}) {
      final staff = display
          ? access
          : ref.read(staffAccessProvider).asData?.value;
      return !AppConfig.demoMode &&
          store != null &&
          RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(store) &&
          ref.read(authProvider).user?.id == accountId &&
          ref.read(workShellWorkplaceProvider)?.id == store &&
          staff != null &&
          staff.business.id == store &&
          staff.canViewStock &&
          staff.canCountStock;
    }

    void count(TelemetryCount what) {
      if (assistantAccount(ref.read(authProvider).user?.id) == accountId) {
        ref.read(clientTelemetryProvider)?.record(what);
      }
    }

    return AssistantPanel(
      onSuggested: () => count(TelemetryCount.assistantSuggested),
      onFailed: () => count(TelemetryCount.assistantFailed),
      notebook:
          job != null &&
              job.vertical.toLowerCase() == 'shop' &&
              access != null &&
              authorized(display: true)
          ? StockNotebook(
              key: ValueKey(store),
              store: job.businessName,
              service: ref.watch(tillServiceProvider(store)),
              authorized: authorized,
              refresh: () {
                if (context.mounted && authorized()) {
                  refreshShopWork(context, access);
                } else if (scope.exists(lowStockProvider(store))) {
                  scope.invalidate(lowStockProvider(store));
                }
              },
            )
          : null,
      menuLabel: menu?.label,
      loadMenu: menu == null
          ? null
          : () => menu!.read(ref.read(apiClientProvider)),
      page: page,
      tier: azTierOf(context, ref),
      loadPlaces: () async {
        final rows = await ref.read(rideServiceProvider).places();
        return rows.map((p) => p.name);
      },
    );
  }
}

class AssistantPanel extends StatefulWidget {
  const AssistantPanel({
    super.key,
    required this.page,
    required this.tier,
    this.loadPlaces,
    this.notebook,
    this.menuLabel,
    this.loadMenu,
    this.onSuggested,
    this.onFailed,
  });
  final Future<Iterable<String>> Function()? loadPlaces;
  final AssistantPage page;
  final AzTier tier;
  final Widget? notebook;
  final String? menuLabel;
  final Future<List<MenuHit>> Function()? loadMenu;

  /// A typed request was answered with a match. Carries no detail on purpose.
  final VoidCallback? onSuggested;

  /// A typed request had no match, or a lookup it needed failed.
  final VoidCallback? onFailed;
  @override
  State<AssistantPanel> createState() => _AssistantPanelState();
}

class _AssistantPanelState extends State<AssistantPanel>
    with WidgetsBindingObserver {
  Timer? _menuTimer;
  bool _refreshing = false;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final wasActive = _foreground;
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground && !wasActive && _menuTimer != null) {
      _refreshMenu();
    }
  }

  void _stopMenu() {
    _menuTimer?.cancel();
    _menuTimer = null;
    term = null;
  }

  Future<void> _refreshMenu() async {
    final query = term;
    final load = widget.loadMenu;
    if (!_foreground ||
        checking ||
        leaving ||
        _refreshing ||
        query == null ||
        load == null ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final current = revision;
    _refreshing = true;
    try {
      final hits = searchDishes(await load(), query);
      if (!mounted || leaving || current != revision) return;
      final old = dishes;
      if (old != null &&
          old.length == hits.length &&
          Iterable<int>.generate(hits.length).every(
            (i) =>
                old[i].item.id == hits[i].item.id &&
                old[i].item.name == hits[i].item.name &&
                old[i].details == hits[i].details,
          )) {
        return;
      }
      setState(() {
        dishes = hits;
        note = hits.isEmpty
            ? 'No matching dish listed here. Try another name.'
            : 'Menu updated. Review the latest details before ordering.';
      });
    } catch (_) {
      if (!mounted || leaving || current != revision) return;
      setState(() {
        dishes = null;
        note = 'Could not refresh this menu. Try again.';
      });
    } finally {
      _refreshing = false;
    }
  }

  final question = TextEditingController();
  AssistantAction? match;
  bool counting = false;
  bool searched = false;
  bool leaving = false;
  @override
  void dispose() {
    _stopMenu();
    WidgetsBinding.instance.removeObserver(this);
    question.dispose();
    super.dispose();
  }

  int revision = 0;
  bool checking = false;
  String? note;
  List<MenuHit>? dishes;
  String? term;

  Future<void> checkMenu(String query, int current, {MenuHit? selected}) async {
    setState(() {
      _stopMenu();
      term = query;
      searched = true;
      checking = true;
      dishes = const [];
      match = null;
      note = null;
    });
    try {
      final hits = searchDishes(await widget.loadMenu!(), query);
      if (!mounted || current != revision) return;
      if (selected != null &&
          hits.any(selected.unchanged) &&
          ModalRoute.of(context)?.isCurrent == true) {
        leaving = true;
        Navigator.pop(context, selected);
        return;
      }
      _menuTimer = Timer.periodic(
        const Duration(seconds: 30),
        (_) => _refreshMenu(),
      );
      setState(() {
        dishes = hits;
        note = selected != null
            ? 'The menu changed. Check the latest details below.'
            : hits.isEmpty
            ? 'No matching dish listed here. Try another name.'
            : 'Menu checked. Review your choice before ordering.';
      });
      // A re-check of a chosen dish belongs to the request already counted.
      if (selected == null) {
        (hits.isEmpty ? widget.onFailed : widget.onSuggested)?.call();
      }
    } catch (_) {
      if (!mounted || current != revision) return;
      setState(() => note = 'Could not check this menu. Try again.');
      widget.onFailed?.call();
    } finally {
      if (mounted && current == revision) setState(() => checking = false);
    }
  }

  Future<void> find() async {
    if (checking) return;
    _stopMenu();
    final current = ++revision;
    final input = question.text;
    final result = matchAssistantAction(input, widget.page);
    final load = widget.loadPlaces;
    FocusScope.of(context).unfocus();
    if (widget.loadMenu != null && dietaryQuestion(input)) {
      setState(() {
        dishes = const [];
        searched = true;
        checking = false;
        note =
            'Dish names cannot confirm ingredients or allergies. Check with the restaurant before ordering.';
      });
      return;
    }
    if (widget.loadMenu != null && result == null) {
      final query = dishQuery(input, bare: true);
      if (query != null) return checkMenu(query, current);
    }
    dishes = null;
    setState(() {
      searched = question.text.trim().isNotEmpty;
      checking =
          widget.page.actions.isNotEmpty &&
          load != null &&
          wantsRidePair(input, result);
      match = checking ? null : result;
      note = null;
    });
    if (!checking || load == null) {
      if (searched) {
        (result == null ? widget.onFailed : widget.onSuggested)?.call();
      }
      return;
    }
    AssistantAction? route;
    String? hint;
    var lookupFailed = false;
    try {
      route = rideFromPlaces(
        input,
        await load().timeout(const Duration(seconds: 8)),
      );
      if (route == null) {
        if (result != null) {
          hint = 'I could not match both towns. Choose them in Ride.';
        }
      }
    } catch (_) {
      hint = 'Towns unavailable. Open Ride to try again.';
      lookupFailed = true;
    }
    if (!mounted || revision != current) return;
    setState(() {
      checking = false;
      match = route ?? result;
      note = hint;
    });
    // An unavailable town list still offers Ride: count both facts.
    if (match != null) widget.onSuggested?.call();
    if (lookupFailed || match == null) widget.onFailed?.call();
  }

  void choose(AssistantAction action) {
    if (leaving || ModalRoute.of(context)?.isCurrent != true) return;
    leaving = true;
    Navigator.pop(context, action);
  }

  @override
  Widget build(BuildContext context) {
    final page = widget.page;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final reduced =
        MediaQuery.disableAnimationsOf(context) || widget.tier == AzTier.still;
    final actions = match == null ? page.actions : [match!];
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  SizedBox.square(
                    dimension: 44,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        if (checking)
                          Positioned.fill(
                            child: ExcludeSemantics(
                              child: TweenAnimationBuilder<double>(
                                tween: Tween(begin: 0.0, end: 1.0),
                                duration: Duration(
                                  milliseconds: reduced
                                      ? 0
                                      : widget.tier == AzTier.lite
                                      ? 140
                                      : 1400,
                                ),
                                curve: Curves.easeOutCubic,
                                builder: (context, t, child) =>
                                    Transform.rotate(
                                      angle:
                                          reduced || widget.tier != AzTier.full
                                          ? 0
                                          : t * 6.283185,
                                      child: child,
                                    ),
                                child: CircularProgressIndicator(
                                  value: 0.68,
                                  strokeWidth: 2,
                                  color: colors.primary,
                                  strokeCap: StrokeCap.round,
                                ),
                              ),
                            ),
                          ),
                        ValueListenableBuilder(
                          valueListenable: question,
                          builder: (context, value, _) =>
                              TweenAnimationBuilder<double>(
                                tween: Tween(
                                  end: searched
                                      ? 3
                                      : value.text.isEmpty
                                      ? 1
                                      : 2,
                                ),
                                duration: Duration(
                                  milliseconds: reduced
                                      ? 0
                                      : widget.tier == AzTier.full
                                      ? 280
                                      : 110,
                                ),
                                builder: (context, t, _) => AzLogoMark(
                                  outlineColor: colors.primary,
                                  fillColor: colors.primary,
                                  size: const Size.square(32),
                                  fill3: 1,
                                  fill2: (t - 1).clamp(0, 1),
                                  fill1: (t - 2).clamp(0, 1),
                                ),
                              ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Assistant - ${page.title}',
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close assistant',
                    onPressed: () => Navigator.maybePop(context),
                    icon: const Icon(HugeIconsStroke.cancel01),
                  ),
                ],
              ),
              Text(
                widget.menuLabel == null
                    ? page.guidance
                    : 'Ask about a dish at ${widget.menuLabel}, or find a screen.',
              ),

              if (widget.notebook != null && !counting)
                OutlinedButton(
                  onPressed: () => setState(() => counting = true),
                  child: const Text('Count low-stock items'),
                ),
              if (counting && widget.notebook != null)
                widget.notebook!
              else if (page.actions.isNotEmpty) ...[
                const SizedBox(height: 16),
                TextField(
                  controller: question,
                  enableIMEPersonalizedLearning: false,
                  enableSuggestions: false,
                  autocorrect: false,
                  maxLength: 180,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => find(),
                  onChanged: (_) {
                    if (searched) {
                      setState(() {
                        _stopMenu();
                        revision++;
                        dishes = null;
                        checking = false;
                        note = null;
                        searched = false;
                        match = null;
                      });
                    }
                  },
                  decoration: InputDecoration(
                    labelText: widget.loadMenu == null
                        ? 'Where do you want to go?'
                        : 'Do they have fried rice?',
                    helperText: widget.loadMenu == null
                        ? 'Matched on this device'
                        : 'Dish names stay on this device',
                    counterText: '',
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      tooltip: widget.loadMenu == null
                          ? 'Find a screen'
                          : 'Check menu or find a screen',
                      onPressed: checking ? null : find,
                      icon: const Icon(HugeIconsStroke.search01),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    checking
                        ? (dishes == null
                              ? 'Checking towns...'
                              : 'Checking the menu...')
                        : note ??
                              (searched
                                  ? match == null
                                        ? 'No clear match. Choose a suggestion below.'
                                        : 'Open ${match!.label}?'
                                  : 'Suggested screens'),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                if (!checking && dishes != null)
                  for (final dish in dishes!)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(dish.item.name),
                      subtitle: Text(
                        dish.canReview
                            ? '${dish.details}\nReview dish'
                            : dish.details,
                      ),
                      trailing: dish.canReview
                          ? const Icon(HugeIconsStroke.arrowRight01)
                          : null,
                      onTap: !dish.canReview
                          ? null
                          : () {
                              if (!checking &&
                                  !leaving &&
                                  dishes?.contains(dish) == true) {
                                checkMenu(term!, ++revision, selected: dish);
                              }
                            },
                    ),
                if (!checking && dishes == null && _menuTimer == null)
                  for (final action in actions)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(action.label),
                      subtitle: Text(action.description),
                      trailing: const Icon(HugeIconsStroke.arrowRight01),
                      onTap: () => choose(action),
                    ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
