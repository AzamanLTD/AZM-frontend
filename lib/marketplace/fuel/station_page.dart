// lib/marketplace/fuel/station_page.dart
// =============================================================================
// ONE FUEL STATION, for somebody on the road: is it open, until when, how to
// get there, how to call, what else they do, and what people say. The request
// for the attendant is a row of its own, further down.
//
// What it has and what a litre costs are the station's own words, always with
// their age. Where the station said nothing, that is what the page says.
// =============================================================================

import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:azaman/storefront/widgets/business_tide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/screens/marketplace/storefront_frame.dart'
    show StoreIdentityPill, StoreCrest, StoreWaterline;
import 'package:azaman/theme/merchant_identity.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/visual/az_vertical_art.dart';
import 'package:azaman/widgets/az_squircle.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/marketplace/store_price.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/fuel_board.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/marketplace/testing_tag.dart';
import 'package:azaman/widgets/review_parts.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/work/fuel/fuel_station_data.dart';

const _dayNames = {
  'mon': 'Monday',
  'tue': 'Tuesday',
  'wed': 'Wednesday',
  'thu': 'Thursday',
  'fri': 'Friday',
  'sat': 'Saturday',
  'sun': 'Sunday',
};

class StationPage extends ConsumerStatefulWidget {
  const StationPage({
    super.key,
    required this.business,
    required this.stations,
    required this.onOpen,
    required this.onReviews,
    required this.onPump,
    required this.onShare,
    required this.onReport,
    required this.onRetry,
    this.failed = false,
    this.logoLeft = false,
    this.landingKey,
    this.hideMark,
    this.stationId,
    this.clock = DateTime.now,
  });

  final BusinessProfile business;
  final bool logoLeft;
  final GlobalKey? landingKey;
  final ValueListenable<bool>? hideMark;
  final List<StationDetails> stations;

  /// The stations did not come, which is not the same as having none.
  final bool failed;

  /// The one to show first.
  final String? stationId;

  /// Opens directions or a call outside the app.
  final ValueChanged<String> onOpen;
  final VoidCallback onReviews;
  final ValueChanged<StationDetails> onPump;
  final VoidCallback onShare;
  final VoidCallback onReport;
  final Future<void> Function() onRetry;
  final DateTime Function() clock;

  @override
  ConsumerState<StationPage> createState() => _StationPageState();
}

/// The selected station supplies the photo. The business mark keeps its
/// identity as the station controls scroll underneath it.
class _StationHeader extends SliverPersistentHeaderDelegate {
  const _StationHeader({
    required this.page,
    required this.station,
    required this.controller,
    required this.tier,
    required this.top,
    required this.width,
  });

  final StationPage page;
  final StationDetails? station;
  final ScrollController controller;
  final AzTier tier;
  final double top, width;

  @override
  double get minExtent => top + 56;
  @override
  double get maxExtent => top + (width * .62).clamp(226.0, 274.0) + 24;

  Widget _banner() {
    final business = page.business;
    final picture =
        station?.place.galleryUrls
            .where((u) => u.trim().isNotEmpty)
            .firstOrNull ??
        business.coverImageUrl;
    final local = AzVerticalArt(
      vertical: portholeVerticalForWire('FUEL'),
      seed: artSeedOf(business.bizId) % 6,
      livery: business.storefrontAccent,
    );
    return picture == null ||
            picture.trim().isEmpty ||
            picture == business.logoUrl ||
            isArtUrl(picture)
        ? local
        : AzamanNetworkImage(
            imageUrl: picture,
            fit: BoxFit.cover,
            placeholder: (_, _) => local,
            errorWidget: (_, _, _) => local,
          );
  }

  Widget _mark(AzTwoTone tone, double size) {
    final business = page.business;
    final surface = business.storefrontAccent ?? tone.upper.card;
    final url = business.logoUrl?.trim() ?? '';
    final fallback = FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        storefrontInitials(business.businessName),
        style: TextStyle(
          color: merchantInk(surface),
          fontSize: size * .4,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
    final face = AzSquircle(
      side: size,
      color: surface,
      child: url.isEmpty
          ? fallback
          : AzamanNetworkImage(
              imageUrl: url,
              requestWidth: storefrontLogoRequestWidth,
              fit: BoxFit.contain,
              width: size,
              height: size,
              placeholder: (_, _) => fallback,
              errorWidget: (_, _, _) => fallback,
            ),
    );
    final hidden = page.hideMark;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          key: page.landingKey,
          child: KeyedSubtree(
            key: const ValueKey('business-header-mark'),
            child: hidden == null
                ? face
                : ValueListenableBuilder<bool>(
                    valueListenable: hidden,
                    child: face,
                    builder: (_, hide, child) =>
                        Opacity(opacity: hide ? 0 : 1, child: child),
                  ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final tone = AzTwoToneScope.maybeOf(context)!;
    final business = page.business;
    final c = (shrinkOffset / (maxExtent - minExtent)).clamp(0.0, 1.0);
    final full = tier == AzTier.full;
    final pin = tier == AzTier.still
        ? (c < .62 ? 0.0 : 1.0)
        : Curves.easeInOut.transform(c);
    final pill = tier == AzTier.still
        ? pin
        : Curves.easeInOut.transform(((c - .62) / .33).clamp(0.0, 1.0));
    final side = (width * .2).clamp(64.0, 78.0);
    final size = side + (36 - side) * pin;
    final startX = page.logoLeft ? 25.0 : (width - side) / 2;
    final pillWidth = math.min(212.0, width - 160);
    final pillLeft = (width - 48 - pillWidth) / 2;
    final city = station?.place.city?.trim();
    return ColoredBox(
      color: tone.upperFill,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (pill < 1) ...[
            Positioned(
              left: 0,
              right: 0,
              top: full ? -shrinkOffset * .26 : 0,
              height: maxExtent,
              child: ExcludeSemantics(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _banner(),
                    const ColoredBox(color: Color(0x93000000)),
                  ],
                ),
              ),
            ),
            if ((tier == AzTier.still ? pin : c) < .62)
              Positioned(
                left: 25,
                right: 25,
                top: top + 70 + side - (full ? shrinkOffset * .6 : 0),
                child: Opacity(
                  opacity: tier == AzTier.still
                      ? 1
                      : 1 -
                            Curves.easeInOut.transform(
                              (c / .62).clamp(0.0, 1.0),
                            ),
                  child: Column(
                    crossAxisAlignment: page.logoLeft
                        ? CrossAxisAlignment.start
                        : CrossAxisAlignment.center,
                    children: [
                      Semantics(
                        header: true,
                        child: SizedBox(
                          height: 42,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              business.businessName,
                              style: const TextStyle(
                                fontFamily: 'DMSerifDisplay',
                                fontSize: 36,
                                color: Colors.white,
                                height: 1.05,
                                letterSpacing: -1.2,
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (city != null &&
                          city.isNotEmpty &&
                          city != business.businessName)
                        Text(
                          city.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            letterSpacing: 1.35,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 44,
              child: StoreCrest(
                paintKey: const ValueKey('station-water'),
                painter: StoreWaterline(
                  settle: tier == AzTier.full,
                  front: tone.upperFill,
                  rear: Color.lerp(
                    tone.upperFill,
                    business.storefrontAccent ?? tone.upper.textSecondary,
                    .24,
                  )!,
                  swell: full ? math.sin(c * math.pi) : 0,
                  travel: tier == AzTier.still ? 0 : c * (full ? 1 : .35),
                ),
              ),
            ),
          ],
          if (pill > 0)
            ColoredBox(color: tone.upperFill.withValues(alpha: pill)),
          if (pill > 0)
            Positioned(
              left: pillLeft,
              width: pillWidth,
              top: top + 4,
              height: 48,
              child: Opacity(
                opacity: pill,
                child: StoreIdentityPill(
                  reservePortrait: true,
                  business: business,
                  colors: tone.upper,
                  controller: controller,
                ),
              ),
            ),
          Positioned(
            left: 8,
            right: 8,
            top: top + 4,
            child: Row(
              children: [
                if (ModalRoute.of(context)?.canPop ?? false)
                  AzFrameIconButton(
                    key: const ValueKey('two_tone_back'),
                    icon: HugeIconsStroke.arrowLeft01,
                    label: 'Back',
                    onTap: () => Navigator.of(context).maybePop(),
                  ),
                const Spacer(),
                AzFrameIconButton(
                  icon: HugeIconsStroke.share01,
                  label: 'Share station',
                  onTap: page.onShare,
                ),
                AzFrameIconButton(
                  icon: HugeIconsStroke.flag01,
                  label: 'Report station',
                  onTap: page.onReport,
                ),
              ],
            ),
          ),
          Positioned(
            key: const ValueKey('station-mark-position'),
            left: startX + (pillLeft + 7 - startX) * pin,
            top: top + 56 - 46 * pin,
            width: size,
            height: size,
            child: _mark(tone, size),
          ),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(_StationHeader old) =>
      old.page != page ||
      old.station != station ||
      old.tier != tier ||
      old.top != top ||
      old.width != width ||
      old.controller != controller;
}

class _StationPageState extends ConsumerState<StationPage>
    with WidgetsBindingObserver {
  Timer? _clockTimer;

  // The selected outlet and the other branches share this clock. Recheck
  // at minute boundaries without fetching again or resetting the selection.
  void _scheduleMinute() {
    _clockTimer?.cancel();
    final now = widget.clock().toUtc();
    final next = DateTime.utc(
      now.year,
      now.month,
      now.day,
      now.hour,
      now.minute + 1,
    );
    _clockTimer = Timer(next.difference(now), () {
      if (!mounted) return;
      setState(() {});
      _scheduleMinute();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      setState(() {});
      _scheduleMinute();
    } else {
      _clockTimer?.cancel();
    }
  }

  String? _at;
  bool _week = false;
  final _scroll = ScrollController();

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clockTimer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  List<StationDetails> get _all => [
    for (final s in widget.stations)
      if (s.place.isActive &&
          s.place.id.trim().isNotEmpty &&
          s.place.id != 'null' &&
          (s.place.bizId == null || s.place.bizId == widget.business.bizId) &&
          (s.place.businessProfileId.isEmpty ||
              s.place.businessProfileId == widget.business.id))
        s,
  ];

  void _selectInitial() {
    final all = _all;
    _at =
        widget.stationId ??
        (all.where((s) => s.place.isPrimary).firstOrNull ?? all.firstOrNull)
            ?.place
            .id;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleMinute();
    _selectInitial();
  }

  @override
  void didUpdateWidget(StationPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_at == null ||
        widget.business.id != oldWidget.business.id ||
        widget.stationId != oldWidget.stationId) {
      _week = false;
      _selectInitial();
    }
  }

  // A refresh that removes a branch must never send its driver to another
  // outlet silently. A new branch requires an explicit choice.
  StationDetails? get _station =>
      _all.where((s) => s.place.id == _at).firstOrNull;

  String _name(StationDetails s) {
    final label = s.place.label.trim();
    return label.isEmpty ? widget.business.businessName : label;
  }

  /// Whether it is open, in words, and only what is known.
  String _status(StationDetails s) {
    final says = s.statusAt(widget.clock(), current: !widget.failed);
    return says.text.endsWith('—')
        ? 'They have not said their hours'
        : says.text;
  }

  void _go(String? to) {
    if (to == null) return;
    AzamanHaptics.nav();
    widget.onOpen(to);
  }

  @override
  Widget build(BuildContext context) {
    final business = widget.business;
    final station = _station;
    final tier = MediaQuery.disableAnimationsOf(context)
        ? AzTier.still
        : azTierOf(context, ref);
    return PrimaryScrollController(
      controller: _scroll,
      child: AzTwoToneFrame(
        title: business.businessName,
        doodles: DoodlePage.marketplace,
        onRefresh: widget.onRetry,
        headerSliver: SliverPersistentHeader(
          pinned: true,
          delegate: _StationHeader(
            page: widget,
            station: station,
            controller: _scroll,
            tier: tier,
            top: MediaQuery.paddingOf(context).top,
            width: MediaQuery.sizeOf(context).width,
          ),
        ),
        upper: (context, tone) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
          child: station == null
              ? const SizedBox(width: double.infinity)
              : _top(tone, SettingsLook.of(tone), station),
        ),
        lower: (context, tone) {
          final look = SettingsLook.of(tone);
          return Padding(
            key: BusinessTide.sheetKeyOf(context),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: station == null
                  ? [
                      widget.failed
                          ? SettingsProblem(
                              tone: tone,
                              text: 'The station did not load.',
                              onRetry: widget.onRetry,
                            )
                          : SettingsNote(
                              _at == null
                                  ? 'They have not said where they are yet.'
                                  : 'This station is no longer available.',
                              look: look,
                            ),
                      if (!widget.failed) ..._otherStations(tone, look, _all),
                      const SizedBox(height: 12),
                      SettingsCard(tone: tone, children: [_reviews(look)]),
                    ]
                  : _below(tone, look, station),
            ),
          );
        },
      ),
    );
  }

  Widget _top(AzTwoTone tone, SettingsLook look, StationDetails s) {
    final open = s.statusAt(widget.clock(), current: !widget.failed).open;
    final ink = tone.upper.textPrimary;
    final quiet = look.upperQuietInk;
    final directions = s.place.directionsUrl;
    final dial = s.dial?.toString();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.business.isTesting) const TestingTag(),
              Text(
                _status(s),
                key: const ValueKey('station-status'),
                style: TextStyle(
                  color: open == false ? look.danger : ink,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                  height: 1.2,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                [
                  if (s.place.label.trim().isNotEmpty &&
                      _name(s) != widget.business.businessName)
                    _name(s),
                  if (s.address.isNotEmpty) s.address,
                ].join(', '),
                style: TextStyle(color: quiet, fontSize: 14.5),
              ),
            ],
          ),
        ),
        if (directions != null || dial != null) ...[
          const SizedBox(height: 16),
          if (directions != null)
            SettingsButton(
              key: const ValueKey('station-directions'),
              look: look,
              solid: true,
              icon: HugeIconsStroke.navigation03,
              label: 'Take me there',
              onTap: () => _go(directions),
            ),
          if (directions != null && dial != null) const SizedBox(height: 10),
          if (dial != null)
            SettingsButton(
              key: const ValueKey('station-call'),
              look: look,
              // The one thing to do when there is no pin to go to.
              solid: directions == null,
              icon: HugeIconsStroke.call,
              label: 'Call the station',
              onTap: () => _go(dial),
            ),
        ],
      ],
    );
  }

  List<Widget> _below(AzTwoTone tone, SettingsLook look, StationDetails s) {
    final others = [
      for (final o in _all)
        if (o.place.id != s.place.id) o,
    ];
    final services = _services(s);
    return [
      ..._fuel(tone, look, s),
      SettingsCard(
        tone: tone,
        children: [
          if (s.hasWeek || (s.specialDays ?? const []).isNotEmpty) ...[
            SettingsRow(
              key: const ValueKey('station-hours'),
              look: look,
              icon: HugeIconsStroke.clock01,
              title: 'Opening hours',
              trailing: Icon(
                _week ? HugeIconsStroke.arrowUp01 : HugeIconsStroke.arrowDown01,
                size: 16,
                color: look.quietInk,
              ),
              onTap: () => setState(() => _week = !_week),
            ),
            if (_week) _hours(look, s),
          ],
          _reviews(look),
          SettingsRow(
            key: const ValueKey('station-pump'),
            look: look,
            icon: HugeIconsStroke.fuelStation,
            title: 'Request fuel',
            subtitle:
                'Tell the attendant which fuel and how much. Pay at the station.',
            onTap: () {
              AzamanHaptics.nav();
              widget.onPump(s);
            },
          ),
        ],
      ),
      if (services.isNotEmpty) ...[
        SettingsGroupTitle('What else they do', look: look),
        SettingsCard(
          tone: tone,
          children: [
            for (final p in services)
              SettingsRow(
                key: ValueKey('station-service-${p.id}'),
                look: look,
                icon: HugeIconsStroke.wrench01,
                title: p.name,
                subtitle: StorePrice.of(p).isKnown
                    ? cataloguePriceLabel(p)
                    : null,
              ),
          ],
        ),
      ],
      ..._otherStations(tone, look, others),
    ];
  }

  List<Widget> _otherStations(
    AzTwoTone tone,
    SettingsLook look,
    List<StationDetails> others,
  ) {
    return [
      if (others.isNotEmpty) ...[
        SettingsGroupTitle('Their other stations', look: look),
        SettingsCard(
          tone: tone,
          children: [
            for (final o in others)
              SettingsRow(
                key: ValueKey('station-other-${o.place.id}'),
                look: look,
                icon: HugeIconsStroke.location01,
                title: _name(o),
                subtitle: _status(o),
                onTap: () {
                  AzamanHaptics.selection();
                  setState(() {
                    _at = o.place.id;
                    _week = false;
                  });
                },
              ),
          ],
        ),
      ],
    ];
  }

  /// What they say they have. Nothing at all from a server that does not know.
  List<Widget> _fuel(AzTwoTone tone, SettingsLook look, StationDetails s) {
    final board = s.place.fuel;
    if (board == null) return const [];
    final now = widget.clock();
    return [
      SettingsCard(
        key: const ValueKey('station-fuel'),
        tone: tone,
        children: board.isEmpty
            ? [
                SettingsRow(
                  look: look,
                  icon: HugeIconsStroke.fuelStation,
                  title: 'They have not said what fuel they have',
                  subtitle: s.dial == null ? null : 'Call before you go.',
                ),
              ]
            : [for (final line in board) _fuelLine(look, line, now)],
      ),
      if (board.any((l) => l.price != null))
        SettingsNote(
          'The station says this itself. Look at the pump before you pay.',
          look: look,
        ),
      const SizedBox(height: 14),
    ];
  }

  Widget _fuelLine(SettingsLook look, FuelLine line, DateTime now) {
    final state = line.stateAt(now);
    final price = line.priceText;
    return SettingsRow(
      key: ValueKey('station-fuel-${line.grade}'),
      look: look,
      icon: switch (state) {
        FuelState.available => HugeIconsStroke.tick02,
        FuelState.finished => HugeIconsStroke.cancel01,
        FuelState.notConfirmed => HugeIconsStroke.helpCircle,
      },
      danger: state == FuelState.finished,
      title: line.label,
      subtitle: line.wordsAt(now),
      trailing: price == null
          ? null
          : ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 130),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    price,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      color: look.ink,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    line.priceNoteAt(now),
                    textAlign: TextAlign.end,
                    style: TextStyle(color: look.quietInk, fontSize: 12),
                  ),
                ],
              ),
            ),
    );
  }

  /// What the business put on this station, or on all of them.
  List<BusinessProduct> _services(StationDetails s) => [
    for (final p
        in ref
                .watch(businessProductsProvider(widget.business.bizId))
                .valueOrNull
                ?.products ??
            const <BusinessProduct>[])
      if (p.isActive &&
          !p.stock.soldOut &&
          p.name.trim().isNotEmpty &&
          ((p.locationId ?? '').isEmpty || p.locationId == s.place.id))
        p,
  ];

  Widget _reviews(SettingsLook look) {
    final b = widget.business;
    final none = b.reviewCount == 0;
    return SettingsRow(
      key: const ValueKey('station-reviews'),
      look: look,
      icon: HugeIconsStroke.star,
      title: none ? 'No reviews yet' : 'Reviews',
      subtitle: none
          ? null
          : '${b.averageRating.toStringAsFixed(1)} of 5, from '
                '${b.reviewCount == 1 ? '1 review' : '${b.reviewCount} reviews'}',
      trailing: none
          ? null
          : ExcludeSemantics(
              child: ReviewStars(
                stars: b.averageRating.round(),
                ink: look.ink,
                size: 13,
              ),
            ),
      onTap: none
          ? null
          : () {
              AzamanHaptics.nav();
              widget.onReviews();
            },
    );
  }

  Widget _hours(SettingsLook look, StationDetails s) {
    Widget line(String day, String hours) => MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        // Beside each other, or the hours under the day in large text.
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 12,
          children: [
            Text(day, style: TextStyle(color: look.quietInk, fontSize: 14.5)),
            Text(
              hours,
              semanticsLabel: hours == '—' ? 'Not said' : null,
              style: TextStyle(
                color: look.ink,
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
    return Padding(
      key: const ValueKey('station-week'),
      padding: const EdgeInsets.fromLTRB(18, 2, 18, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final day in kStationDays)
            line(_dayNames[day]!, s.usual(day).text),
          for (final d in s.specialDays ?? const <StationSpecialDay>[])
            line(d.label, d.hours.text),
        ],
      ),
    );
  }
}
