import 'package:azaman/marketplace/portholes/entrance_fold.dart';
import 'package:azaman/storefront/widgets/store_entry.dart';
import 'package:azaman/theme/print_field.dart';
import 'package:azaman/router/top_route_observer.dart';
import 'package:azaman/theme/nav_band_clearance.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/marketplace/fuel/pump_note_page.dart';
import 'package:azaman/widgets/two_tone/tone_tide.dart';
import 'package:azaman/screens/marketplace/storefront_frame.dart'
    show StoreCrest, StoreWaterline;
import 'package:azaman/marketplace/portholes/category_art.dart';
import 'package:azaman/marketplace/portholes/porthole_vertical.dart';
import 'package:azaman/screens/marketplace/business_profile_screen.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/nearby_location_resolver.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/fuel_board.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/marketplace/category_merchant_card.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/visual/az_tier.dart';

const _gold = Color(0xffffd36a);
const _ink = Color(0xff103739);

/// Manual station selection and optional nearby lookup both retain the branch.
class FuelEntranceScreen extends StatefulWidget {
  const FuelEntranceScreen({
    super.key,
    required this.isDark,
    this.tier = AzTier.lite,
    this.resolver = const PlatformNearbyLocationResolver(),
  });
  final bool isDark;
  final AzTier tier;
  final NearbyLocationResolver resolver;
  @override
  State<FuelEntranceScreen> createState() => _FuelEntranceScreenState();
}

class _FuelEntranceScreenState extends State<FuelEntranceScreen> {
  final search = TextEditingController();
  final focus = FocusNode();
  final scroll = ScrollController();
  bool active = false;
  bool nearby = false;
  int revision = 0;

  /// How far the header can fold. Short screens, and tall ones while the
  /// keyboard is up, give that room to the results instead.
  double foldExtent = 0;

  void start(bool near) {
    if (near) {
      focus.unfocus();
      search.clear();
    }
    setState(() {
      active = true;
      nearby = near;
      revision++;
    });
  }

  /// The pills stay pinned, so they can be pressed from deep in a list. The
  /// new results then begin directly under the folded header.
  void choose(bool near) {
    focus.unfocus();
    search.clear();
    if (scroll.hasClients && scroll.offset > foldExtent) {
      scroll.jumpTo(foldExtent);
    }
    start(near);
  }

  @override
  void dispose() {
    scroll.dispose();
    focus.dispose();
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = widget.isDark;
    final tier = MediaQuery.disableAnimationsOf(context)
        ? AzTier.still
        : widget.tier;
    final visibleHeight =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom;
    foldExtent = (visibleHeight - 400).clamp(0.0, _FuelHeader.fullFold);
    topRouteObserver.labelMarketRoute(ModalRoute.of(context), 'Fuel');
    final variant = Theme.of(context).extension<PrintTheme>()?.variant;
    final surface = variant != null
        ? homeLowerFill(dark, variant)
        : dark
        ? const Color(0xff101c20)
        : const Color(0xfff6f5ef);
    final ink = dark ? Colors.white : _ink;
    final panel = dark ? const Color(0xff223338) : Colors.white;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // The upper tone is light in both modes, so the status icons are dark.
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        key: const ValueKey('fuel-entrance'),
        backgroundColor: surface,
        body: _FuelGround(
          surface: surface,
          child: SafeArea(
            top: false,
            child: EntranceFold(
              controller: scroll,
              extent: foldExtent,
              tier: tier,
              child: CustomScrollView(
                controller: scroll,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverPersistentHeader(
                    pinned: true,
                    delegate: _FuelHeader(
                      topInset: MediaQuery.paddingOf(context).top,
                      pillHeight: math.max(
                        52.0,
                        MediaQuery.textScalerOf(context).scale(15) * 1.3 + 24,
                      ),
                      fold: foldExtent,
                      surface: surface,
                      tier: tier,
                      selection: active ? (nearby ? 1 : 0) : null,
                      onChoose: choose,
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      4,
                      16,
                      32 + navBandClearance(context),
                    ),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Material(
                            color: panel,
                            elevation: 3,
                            shadowColor: Colors.black26,
                            borderRadius: BorderRadius.circular(22),
                            child: TextField(
                              controller: search,
                              focusNode: focus,
                              style: TextStyle(color: ink),
                              textInputAction: TextInputAction.search,
                              onTap: () {
                                if (!active || nearby) start(false);
                              },
                              onChanged: (_) => setState(() {
                                active = true;
                                nearby = false;
                              }),
                              onSubmitted: (_) => start(false),
                              decoration: InputDecoration(
                                hintText: 'Find a station',
                                hintStyle: TextStyle(
                                  color: ink.withValues(alpha: .75),
                                ),
                                prefixIcon: Icon(
                                  HugeIconsStroke.search01,
                                  color: ink,
                                ),
                                suffixIcon: search.text.isEmpty
                                    ? null
                                    : IconButton(
                                        tooltip: 'Clear search',
                                        onPressed: () {
                                          search.clear();
                                          start(false);
                                        },
                                        icon: Icon(
                                          HugeIconsStroke.cancel01,
                                          color: ink,
                                        ),
                                      ),
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                filled: false,
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 18,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 22),
                          if (active)
                            _Directory(
                              resolver: widget.resolver,
                              nearby: nearby,
                              term: search.text.trim(),
                              revision: revision,
                              ink: ink,
                              panel: panel,
                              onClear: () {
                                search.clear();
                                start(false);
                              },
                            )
                          else ...[
                            Text(
                              'At the pump?',
                              style: TextStyle(
                                color: ink,
                                fontSize: 23,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Choose your station and fuel, then enter an amount in cedis for the attendant. Near me uses your location once.',
                              style: TextStyle(
                                color: ink.withValues(alpha: .81),
                                height: 1.5,
                                fontSize: 15,
                              ),
                            ),
                          ],
                          const SizedBox(height: 22),
                          Divider(color: ink.withValues(alpha: .14)),
                          const SizedBox(height: 8),
                          Text(
                            'Each station says its own prices.',
                            style: TextStyle(
                              color: ink,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            'In-app fuel payments are not open yet.',
                            style: TextStyle(color: ink.withValues(alpha: .76)),
                          ),
                        ],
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

class _FuelGround extends StatelessWidget {
  const _FuelGround({required this.surface, required this.child});
  final Color surface;
  final Widget child;
  @override
  Widget build(BuildContext context) => PrintField(
    child: Stack(
      fit: StackFit.expand,
      children: [
        ToneTide.backdrop(upper: _gold, lower: surface),
        child,
      ],
    ),
  );
}

/// The golden upper tone. Scrolling folds the title beside Back and clears the
/// artwork; Back and the two station pills never leave the screen.
class _FuelHeader extends SliverPersistentHeaderDelegate {
  const _FuelHeader({
    required this.topInset,
    required this.pillHeight,
    required this.fold,
    required this.surface,
    required this.tier,
    required this.selection,
    required this.onChoose,
  });

  static const fullFold = 150.0;
  static const _lip = 22.0;
  static const _gap = 12.0;

  final double topInset, pillHeight, fold;
  final Color surface;
  final AzTier tier;

  /// 0 for all stations, 1 for nearby, null until the customer picks one.
  final int? selection;
  final ValueChanged<bool> onChoose;

  @override
  double get minExtent => topInset + 8 + 48 + _gap + pillHeight + _gap + _lip;

  @override
  double get maxExtent => minExtent + fold;

  @override
  bool shouldRebuild(_FuelHeader old) =>
      topInset != old.topInset ||
      pillHeight != old.pillHeight ||
      fold != old.fold ||
      surface != old.surface ||
      tier != old.tier ||
      selection != old.selection ||
      onChoose != old.onChoose;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) {
    final open = ((fold - shrinkOffset) / fullFold).clamp(0.0, 1.0);
    final fade = (open / .4).clamp(0.0, 1.0);
    final row = topInset + 8;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return ColoredBox(
          key: const ValueKey('entrance-hero-fuel'),
          color: _gold,
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: _lip,
                child: StoreCrest(
                  paintKey: const ValueKey('marketplace-sheet-crest'),
                  painter: StoreWaterline.entrance(
                    upper: _gold,
                    lower: surface,
                    progress: fold <= 0 ? 0 : shrinkOffset / fold,
                    tier: tier,
                  ),
                ),
              ),
              Positioned.fill(
                child: ToneTide(
                  upper: _gold,
                  lower: surface,
                  fromBottom: _lip / 2,
                  anchor: true,
                ),
              ),
              if (fade > 0) ...[
                Positioned(
                  right: 8,
                  bottom: _lip + _gap + pillHeight + 6,
                  width: math.min(width * .48, 260),
                  height: 48 + fullFold * open,
                  child: ExcludeSemantics(
                    child: Opacity(
                      opacity: fade,
                      // The artwork carries its own stars and dashed line.
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(
                          begin: switch (tier) {
                            AzTier.full => 48,
                            AzTier.lite => 16,
                            AzTier.still => 0,
                          },
                          end: 0,
                        ),
                        duration: Duration(
                          milliseconds: switch (tier) {
                            AzTier.full => 600,
                            AzTier.lite => 240,
                            AzTier.still => 0,
                          },
                        ),
                        curve: Curves.easeOutCubic,
                        builder: (_, dx, child) => Transform.translate(
                          offset: Offset(dx, 0),
                          child: child,
                        ),
                        child: const CategoryArt(
                          vertical: PortholeVertical.fuel,
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 24,
                  top: row + lerpDouble(41, 140, open)!,
                  width: width * .4,
                  height: 22,
                  child: Opacity(
                    opacity: fade,
                    child: const FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Station finder',
                        style: TextStyle(
                          color: _ink,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
              Positioned(
                left: lerpDouble(76, 24, open),
                top: row + lerpDouble(7, 62, open)!,
                width: width * .42,
                height: lerpDouble(34, 74, open),
                child: Semantics(
                  header: true,
                  child: const FittedBox(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Fuel',
                      style: TextStyle(
                        color: _ink,
                        fontSize: 60,
                        height: 1.15,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -2,
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 16,
                top: row,
                child: Semantics(
                  button: true,
                  label: 'Back to the marketplace',
                  child: IconButton(
                    constraints: const BoxConstraints.tightFor(
                      width: 48,
                      height: 48,
                    ),
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.white54,
                      foregroundColor: _ink,
                    ),
                    onPressed: () => Navigator.maybePop(context),
                    icon: const Icon(HugeIconsStroke.arrowLeft01),
                  ),
                ),
              ),
              Positioned(
                left: 16,
                right: 16,
                bottom: _lip + _gap,
                height: pillHeight,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _Pill(
                        label: 'All stations',
                        icon: HugeIconsStroke.fuelStation,
                        selected: selection == 0,
                        onTap: () => onChoose(false),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _Pill(
                        label: 'Near me',
                        icon: HugeIconsStroke.location01,
                        selected: selection == 1,
                        onTap: () => onChoose(true),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final color = selected ? Colors.white : _ink;
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected ? _ink : Colors.white54,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 20, color: color),
                      const SizedBox(width: 8),
                      Text(
                        label,
                        style: TextStyle(
                          color: color,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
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

class _Directory extends ConsumerStatefulWidget {
  const _Directory({
    required this.resolver,
    required this.nearby,
    required this.term,
    required this.revision,
    required this.ink,
    required this.panel,
    required this.onClear,
  });
  final NearbyLocationResolver resolver;
  final bool nearby;
  final String term;
  final int revision;
  final Color ink, panel;
  final VoidCallback onClear;
  @override
  ConsumerState<_Directory> createState() => _DirectoryState();
}

class _DirectoryState extends ConsumerState<_Directory> {
  final stations = <String, BusinessProfile>{};
  final branches = <String, BusinessLocation>{};
  Timer? debounce;
  int generation = 0;
  String? cursor;
  int? next;
  ({double lat, double lng})? origin;
  bool loading = false;
  String? error;

  // What the driver needs now. Kept while more stations load.
  bool openNow = false;
  _Need? need;

  List<BusinessLocation> get shown {
    final now = DateTime.now();
    return [
      for (final b in branches.values)
        if ((!openNow || b.openStateWire == 'open') &&
            (need == null || need!.metBy(b, now)))
          b,
    ];
  }

  bool get more => widget.nearby ? next != null : cursor != null;
  @override
  void initState() {
    super.initState();
    _reset(false);
  }

  @override
  void didUpdateWidget(_Directory old) {
    super.didUpdateWidget(old);
    if (widget.revision != old.revision ||
        widget.term != old.term ||
        widget.nearby != old.nearby) {
      _reset(widget.revision == old.revision && widget.term.isNotEmpty);
    }
  }

  @override
  void dispose() {
    debounce?.cancel();
    super.dispose();
  }

  void _reset(bool delay) {
    generation++;
    debounce?.cancel();
    stations.clear();
    branches.clear();
    cursor = null;
    next = null;
    origin = null;
    error = null;
    loading = true;
    if (delay) {
      debounce = Timer(const Duration(milliseconds: 300), _load);
    } else {
      _load();
    }
  }

  Future<void> _load() async {
    final id = ++generation;
    final api = ref.read(businessServiceProvider);
    bool current() => mounted && generation == id;
    if (!loading) {
      setState(() {
        loading = true;
        error = null;
      });
    }
    try {
      if (widget.nearby) {
        if (origin == null) {
          final pos = await widget.resolver.resolve().timeout(
            const Duration(seconds: 15),
          );
          if (!current()) return;
          origin = (lat: pos.latitude, lng: pos.longitude);
        }
        final page = next ?? 0;
        final result = await api.searchNearby(
          lat: origin!.lat,
          lng: origin!.lng,
          category: 'FUEL',
          verified: true,
          page: page,
          radiusKm: 10,
        );
        if (!current()) return;
        for (final b in result.locations) {
          final km = b.distanceKmOrNull;
          if (b.isActive &&
              _knownId(b.id) &&
              _knownId(b.businessProfileId) &&
              b.businessCategory == 'FUEL' &&
              (b.businessVerified == true || b.businessTesting) &&
              km != null &&
              km >= 0 &&
              km <= 10) {
            branches[b.id] = b;
          }
        }
        next = result.hasMore && (result.nextPage ?? 0) > page
            ? result.nextPage
            : null;
      } else {
        final result = await api.searchBusinesses(
          q: widget.term,
          category: 'FUEL',
          verified: true,
          cursor: cursor,
        );
        if (!current()) return;
        for (final b in result.businesses) {
          if (b.category == 'FUEL' &&
              (b.isVerified || b.isTesting) &&
              !b.isSuspended &&
              b.bizId.isNotEmpty &&
              _knownId(b.id)) {
            stations[b.bizId] = b;
          }
        }
        cursor = result.hasMore && result.nextCursor != cursor
            ? result.nextCursor
            : null;
      }
    } catch (_) {
      if (current()) {
        error = widget.nearby && origin == null
            ? 'Location unavailable. Check location access or search by name.'
            : 'Could not load stations.';
      }
    } finally {
      if (current()) setState(() => loading = false);
    }
  }

  Widget _needs() {
    Widget chip(String label, bool on, VoidCallback tap) => Semantics(
      button: true,
      selected: on,
      child: Material(
        color: on ? _gold : widget.panel,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('fuel-need-$label'),
          onTap: () {
            AzamanHaptics.toggle();
            setState(tap);
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Center(
                widthFactor: 1,
                child: Text(
                  label,
                  style: TextStyle(
                    color: on ? _ink : widget.ink,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        chip('Open now', openNow, () => openNow = !openNow),
        // Only where the server sends what a station has.
        if (branches.values.any((b) => b.fuel != null))
          for (final n in _Need.values)
            chip(n.label, need == n, () => need = need == n ? null : n),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final empty = branches.isEmpty && stations.isEmpty;
    final link = TextButton.styleFrom(
      foregroundColor: widget.ink,
      minimumSize: const Size(48, 48),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.nearby ? 'Stations within 10 km' : 'Verified stations',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: widget.ink,
          ),
        ),
        const SizedBox(height: 12),
        if (widget.nearby && branches.isNotEmpty) ...[
          _needs(),
          const SizedBox(height: 14),
        ],
        for (final (i, b) in stations.values.indexed)
          _Stop(
            key: ValueKey(b.bizId),
            station: b,
            alternate: i.isOdd,
            ink: widget.ink,
            panel: widget.panel,
          ),
        for (final (i, b) in shown.indexed)
          _NearbyStop(
            key: ValueKey(b.id),
            stop: b,
            alternate: i.isOdd,
            ink: widget.ink,
            panel: widget.panel,
          ),
        if (branches.isNotEmpty && shown.isEmpty && !loading)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              need == null
                  ? 'None of these stations is open now, as far as we know.'
                  : 'None of these stations has said in the last '
                        '$kFuelWordHours hours that it has ${need!.spoken}. '
                        'Call one before you go.',
              key: const ValueKey('fuel-need-none'),
              style: TextStyle(color: widget.ink, height: 1.45),
            ),
          ),
        if (loading)
          const _Loading(label: 'Loading stations')
        else if (error != null) ...[
          Text(error!, style: TextStyle(color: widget.ink)),
          TextButton(style: link, onPressed: _load, child: const Text('Retry')),
        ] else if (more)
          TextButton(
            style: link,
            onPressed: _load,
            child: const Text('More stations'),
          )
        else if (empty)
          Text(
            widget.nearby
                ? 'No verified branches mapped within 10 km.'
                : widget.term.isEmpty
                ? 'No verified stations listed yet.'
                : 'No verified station matched that name.',
            style: TextStyle(color: widget.ink, height: 1.45),
          ),
        if (widget.nearby || widget.term.isNotEmpty)
          TextButton(
            style: link,
            onPressed: widget.onClear,
            child: const Text('Show all stations'),
          ),
      ],
    );
  }
}

/// What somebody on the road looks for.
enum _Need {
  petrol('Petrol', 'petrol', {'PETROL', 'PREMIUM'}),
  diesel('Diesel', 'diesel', {'DIESEL'}),
  gas('Gas', 'gas', {'LPG'});

  const _Need(this.label, this.spoken, this.grades);
  final String label, spoken;
  final Set<String> grades;

  /// Only a word that still counts. An old one is not an answer.
  bool metBy(BusinessLocation b, DateTime now) =>
      b.fuel?.any(
        (l) =>
            grades.contains(l.grade) && l.stateAt(now) == FuelState.available,
      ) ??
      false;
}

/// What the station says it has, in short. The page of the station says more.
class _HasNow extends StatelessWidget {
  const _HasNow({required this.board, required this.ink});
  final List<FuelLine> board;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final known = [
      for (final l in board)
        if (l.stateAt(now) != FuelState.notConfirmed) l,
    ];
    if (known.isEmpty) {
      return Text(
        'Fuel not confirmed',
        style: TextStyle(color: ink.withValues(alpha: .8), height: 1.4),
      );
    }
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final l in known)
          if (l.stateAt(now) == FuelState.available)
            _piece([l.label, ?l.priceText].join(' '), true)
          else
            _piece('${l.label} finished', false),
      ],
    );
  }

  Widget _piece(String text, bool has) => DecoratedBox(
    decoration: ShapeDecoration(
      color: has ? _gold : null,
      shape: StadiumBorder(
        side: has
            ? BorderSide.none
            : BorderSide(color: ink.withValues(alpha: .35)),
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
      child: Text(
        text,
        style: TextStyle(
          color: has ? _ink : ink,
          fontSize: 13.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}

class _Loading extends StatelessWidget {
  const _Loading({required this.label});
  final String label;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: LinearProgressIndicator(
      semanticsLabel: label,
      color: const Color(0xffb97a00),
      backgroundColor: _gold.withValues(alpha: .35),
    ),
  );
}

/// The lower half of a station: its branches, on the plain panel colour.
class _BranchPanel extends StatelessWidget {
  const _BranchPanel({required this.color, required this.child});
  final Color color;
  final Widget child;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Material(
      color: color,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: child,
    ),
  );
}

class _Stop extends ConsumerStatefulWidget {
  const _Stop({
    super.key,
    required this.station,
    required this.alternate,
    required this.ink,
    required this.panel,
  });
  final BusinessProfile station;
  final bool alternate;
  final Color ink, panel;
  @override
  ConsumerState<_Stop> createState() => _StopState();
}

class _StopState extends ConsumerState<_Stop> {
  Future<List<BusinessLocation>>? locations;
  bool open = false;
  void load() {
    final request = ref
        .read(businessServiceProvider)
        .getPublicLocations(widget.station.bizId);
    setState(() {
      locations = request;
    });
  }

  void toggle() {
    setState(() => open = !open);
    if (open && locations == null) load();
  }

  @override
  Widget build(BuildContext context) {
    final station = widget.station;
    final about = station.description?.trim() ?? '';
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CategoryMerchantCard(
            title: station.businessName,
            description: about.isEmpty ? 'Fuel station' : about,
            eyebrow: station.isTesting ? '' : 'Verified',
            testing: station.isTesting,
            coverUrl: station.coverImageUrl,
            logoUrl: station.logoUrl,
            vertical: PortholeVertical.fuel,
            alternate: widget.alternate,
            onTap: _knownId(station.bizId)
                ? () => _seeStation(context, station.bizId)
                : toggle,
          ),
          MergeSemantics(
            child: Semantics(
              expanded: open,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: widget.ink,
                  minimumSize: const Size(48, 48),
                ),
                onPressed: toggle,
                iconAlignment: IconAlignment.end,
                icon: Icon(
                  open
                      ? HugeIconsStroke.arrowUp01
                      : HugeIconsStroke.arrowDown01,
                  size: 20,
                ),
                label: Text(open ? 'Hide branches' : 'View branches'),
              ),
            ),
          ),
          if (open)
            _BranchPanel(
              color: widget.panel,
              child: FutureBuilder<List<BusinessLocation>>(
                future: locations,
                builder: (context, snapshot) {
                  // A retry keeps the old error in the snapshot until it ends.
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      child: _Loading(label: 'Loading branches'),
                    );
                  }
                  if (snapshot.hasError) {
                    return TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: widget.ink,
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: load,
                      child: const Text('Retry locations'),
                    );
                  }
                  final stops =
                      snapshot.requireData
                          .where(
                            // The public list does not repeat whose they are.
                            (s) =>
                                s.isActive &&
                                _knownId(s.id) &&
                                (s.businessProfileId.isEmpty ||
                                    s.businessProfileId == station.id),
                          )
                          .toList()
                        ..sort(
                          (a, b) => a.isPrimary == b.isPrimary
                              ? a.label.compareTo(b.label)
                              : a.isPrimary
                              ? -1
                              : 1,
                        );
                  if (stops.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'No public outlets listed.',
                        style: TextStyle(color: widget.ink),
                      ),
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final stop in stops)
                        _Branch(stop: stop, ink: widget.ink, business: station),
                    ],
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

bool _knownId(String value) =>
    value.trim().isNotEmpty && value.trim() != 'null';

/// A nearby row already identifies one branch.
class _NearbyStop extends StatelessWidget {
  const _NearbyStop({
    super.key,
    required this.stop,
    required this.alternate,
    required this.ink,
    required this.panel,
  });
  final BusinessLocation stop;
  final bool alternate;
  final Color ink, panel;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CategoryMerchantCard(
          title: stop.businessName ?? '\u2014',
          description: 'Fuel station',
          eyebrow: stop.businessTesting ? '' : 'Verified',
          testing: stop.businessTesting,
          coverUrl: null,
          logoUrl: stop.businessLogoUrl,
          vertical: PortholeVertical.fuel,
          alternate: alternate,
          onTap: () {
            final code = stop.bizId;
            if (code != null && _knownId(code)) {
              _seeStation(context, code, stop);
            } else {
              _openStation(context, stop);
            }
          },
        ),
        _BranchPanel(
          color: panel,
          child: _Branch(stop: stop, ink: ink, near: true),
        ),
      ],
    ),
  );
}

void _openStation(
  BuildContext context,
  BusinessLocation stop, {
  BusinessProfile? business,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => PumpNotePage(
      // Public branch rows may omit the business profile. The directory
      // has its internal id as well as the public code used for lookup.
      businessId: business?.id ?? stop.businessProfileId,
      bizId: business?.bizId ?? stop.bizId,
      station: stop,
      title: business?.businessName ?? stop.businessName ?? stop.label,
      isTesting: stop.businessTesting || (business?.isTesting ?? false),
      brand: business?.storefrontAccent,
    ),
  ),
);

/// Merchant taps enter the published storefront. A nearby choice also
/// carries the exact branch through the welcome and into the request.
void _seeStation(
  BuildContext context,
  String bizId, [
  BusinessLocation? stop,
]) => pushStoreEntry(
  context,
  BusinessProfileScreen(bizId: bizId.trim(), initialStationId: stop?.id),
);

class _Branch extends StatelessWidget {
  const _Branch({
    required this.stop,
    required this.ink,
    this.near = false,
    this.business,
  });
  final BusinessProfile? business;
  String? get bizId => business?.bizId ?? stop.bizId;
  final Color ink;
  final BusinessLocation stop;
  final bool near;
  @override
  Widget build(BuildContext context) {
    final address = {
      stop.address.trim(),
      stop.city?.trim() ?? '',
      stop.region?.trim() ?? '',
    }.where((s) => s.isNotEmpty).join(', ');
    final detail = TextStyle(color: ink.withValues(alpha: .8), height: 1.4);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            stop.label.isEmpty ? '\u2014' : stop.label,
            style: TextStyle(
              color: ink,
              fontWeight: FontWeight.w600,
              fontSize: 16,
            ),
          ),
          if (near)
            Text(
              '${stop.distanceKmOrNull!.toStringAsFixed(1)} km away',
              style: detail,
            ),
          if (address.isNotEmpty) Text(address, style: detail),
          if (switch (stop.openStateWire) {
                'open' => 'Open now',
                'closed' => 'Closed now',
                _ => null,
              }
              case final state?)
            Text(
              state,
              style: detail.copyWith(color: ink, fontWeight: FontWeight.w700),
            ),
          if (stop.fuel case final board? when board.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: _HasNow(board: board, ink: ink),
            ),
          const SizedBox(height: 8),
          if (bizId case final id? when _knownId(id))
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: _gold,
                foregroundColor: _ink,
                minimumSize: const Size(48, 52),
              ),
              icon: const Icon(HugeIconsStroke.location01),
              label: const Text('See the station'),
              onPressed: () => _seeStation(context, id, stop),
            ),
          TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: ink,
              minimumSize: const Size(48, 48),
            ),
            icon: const Icon(HugeIconsStroke.fuelStation, size: 20),
            label: const Text('Request fuel'),
            onPressed: () => _openStation(context, stop, business: business),
          ),
        ],
      ),
    );
  }
}
