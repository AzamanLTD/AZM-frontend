// =============================================================================
// STAY STOREFRONT: the three designs a property can publish.
//
//   tower    a wall of floors with one window per room; a floor lists its rooms
//   villas   independent stays side by side, each with its own rate
//   retreat  one stay at a time over a large picture, changed with buttons or a
//            swipe
//
// Opening a room or stay leads to its own page: pictures, facts, dates and
// guests, the price, and "Continue" into the existing booking flow.
//
// The design only arranges. Rooms, rates and availability are the live ones:
// a chosen room that is no longer listed is skipped, and every other room can
// still be reached in every design. The colour, heading, order, picture shape,
// spacing and description switch come from the published design. An empty
// heading uses the design's own.
//
// Optional styling changes the details: where a rate sits, the heading's face,
// a label over each name and how the picture ends. It never changes the words
// of a rate, and the rate keeps its "a night" or "Total for" beside it.
//
// Tiers: Full slides a floor or stay in, Lite fades it, Still swaps it.
// =============================================================================

part of 'stay_room_explorer.dart';

// ── Look ───────────────────────────────────────────────────────────────────

const _stayTones = {
  'ink': Color(0xFF202330),
  'clay': Color(0xFF883619),
  'forest': Color(0xFF12483C),
  'plum': Color(0xFF64234D),
  'ocean': Color(0xFF174C72),
};

const _stayWashes = {
  'ink': Color(0xFFE4E4EB),
  'clay': Color(0xFFFAE4CF),
  'forest': Color(0xFFDFEDE6),
  'plum': Color(0xFFF5E3ED),
  'ocean': Color(0xFFE2EDF5),
};

double _contrastOf(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

/// [color] moved towards [end], only as far as it takes to read on [ground].
Color _readableOn(Color color, Color ground, Color end) {
  for (var i = 0; i < 20; i++) {
    final c = Color.lerp(color, end, i / 20)!;
    if (_contrastOf(c, ground) >= 4.5) return c;
  }
  return end;
}

/// The published settings as colours and sizes.
class _StayLook {
  const _StayLook._({
    required this.design,
    required this.colors,
    required this.tone,
    required this.wash,
  });

  factory _StayLook(
    StorePresentation design,
    BusinessProfile business,
    AzamanColors colors,
  ) {
    final brand = (business.storefrontAccent ?? colors.accent).withValues(
      alpha: 1,
    );
    final tone =
        _stayTones[design.palette] ??
        _readableOn(brand, Colors.white, Colors.black);
    return _StayLook._(
      design: design,
      colors: colors.copyWith(
        accent: colors.isDark
            ? _readableOn(tone, colors.background, Colors.white)
            : _readableOn(tone, colors.background, Colors.black),
      ),
      tone: tone,
      wash: colors.isDark
          ? Color.lerp(colors.background, tone, 0.4)!
          : _stayWashes[design.palette] ??
                Color.lerp(Colors.white, tone, 0.12)!,
    );
  }

  final StorePresentation design;

  /// The app's colours, with the design's as the accent.
  final AzamanColors colors;

  /// A dark ground that carries white words.
  final Color tone;

  /// A quiet ground that carries [AzamanColors.textPrimary].
  final Color wash;

  double get gap => design.density == 'compact' ? 9 : 16;
  double get ratio => switch (design.media) {
    'portrait' => 4 / 5,
    'landscape' => 4 / 3,
    _ => 1,
  };

  StoreStyling? get styling => design.styling;
  bool get aligned => styling?.price == 'aligned';
  bool get below => styling?.price == 'below';
  bool get soft => styling?.photo == 'soft';
  bool get noPhoto => styling?.photo == 'hidden';

  /// Soft edges fade the corners, so "Illustration" moves to the clear middle.
  Alignment markAt(Alignment usual) => soft ? const Alignment(0, 0.6) : usual;

  String get heading {
    final own = design.heading.trim();
    if (own.isNotEmpty) return own;
    return switch (design.template) {
      'tower' => 'Find your floor',
      'villas' => 'Pick your stay',
      _ => 'A quieter place',
    };
  }

  /// Only the tower has corridors; its rooms go by number.
  StayLayout get layout =>
      design.template == 'tower' ? StayLayout.building : StayLayout.gallery;

  List<HotelRoom> order(Iterable<HotelRoom> rooms) =>
      design.ordered(rooms, (r) => r.id);
}

bool _largeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) / 10 > 1.35;

/// "Deluxe · Sleeps 2 · King bed": what the property has said, and no more.
String _roomFacts(HotelRoom r, {required String name}) => [
  if (r.displayType != name) r.displayType,
  if (r.capacity > 0) 'Sleeps ${r.capacity}',
  if ((r.bedConfig ?? '').trim().isNotEmpty) r.bedConfig!.trim(),
].join(' · ');

/// A name with its price at the far edge, or under it when both do not fit.
Widget _nameAndPrice(Widget name, Widget price) => SizedBox(
  width: double.infinity,
  child: Wrap(
    alignment: WrapAlignment.spaceBetween,
    spacing: AzSpace.md,
    runSpacing: 2,
    children: [name, price],
  ),
);

/// Where the stay a retreat shows sits in [ordered]: the one the guest moved
/// to, or the first when that one is no longer listed.
int _leadAt(List<HotelRoom> ordered, String? leadId) =>
    math.max(0, ordered.indexWhere((r) => r.id == leadId));

/// The stay a retreat has on show, with its price in the same words.
typedef StayLeadOffer = ({
  HotelRoom room,
  String name,
  String amount,
  String per,
});

/// What the booking bar offers under [design]: the stay on show in a retreat.
/// Null when the bar speaks for the whole property: in every other design, and
/// while the stay on show is not open for booking. Call from build only.
StayLeadOffer? watchStayLeadOffer(
  WidgetRef ref, {
  required StorePresentation? design,
  required String bizId,
  required List<HotelRoom> rooms,
  required String? leadId,
}) {
  if (design == null || design.template != 'retreat' || rooms.isEmpty) {
    return null;
  }
  final ordered = design.ordered(rooms, (r) => r.id);
  final room = ordered[_leadAt(ordered, leadId)];
  if (!room.isBookable) return null;
  final plan = _watchStayPlan(ref, bizId, rooms);
  final light = plan.status[room.id]!.light;
  final asSold = room.sold(forDay: plan.forDay);
  final (amount, basis) = stayPriceWords(
    asSold,
    light: light,
    quote: plan.quoteOf(room),
    nights: plan.nights,
    layout: StayLayout.gallery,
  );
  return (
    room: room,
    name: stayRoomName(room, StayLayout.gallery),
    amount: amount,
    // The weekend rate stays with the stay itself; the bar is short.
    per: light == StayRoomLight.free
        ? basis
        : asSold.nightly?.isCedi == true
        ? asSold.per
        : '',
  );
}

// ── The storefront ─────────────────────────────────────────────────────────

class StayStorefront extends ConsumerStatefulWidget {
  const StayStorefront({
    super.key,
    required this.presentation,
    required this.business,
    required this.rooms,
    required this.colors,
    required this.onContinue,
    required this.onAboutType,
    this.initialRoomId,
    this.initialLeadId,
    this.onLead,
  });

  final StorePresentation presentation;
  final BusinessProfile business;

  /// The property's live rooms. Not empty.
  final List<HotelRoom> rooms;
  final AzamanColors colors;

  /// Takes a room that is free for the dates to the booking flow.
  final ValueChanged<HotelRoom> onContinue;
  final ValueChanged<HotelRoomTypeSummary> onAboutType;

  /// A shared room, opened once when the page appears.
  final String? initialRoomId;

  /// The stay a retreat starts on, when the page already knows it.
  final String? initialLeadId;

  /// Told when the guest moves a retreat to another stay.
  final ValueChanged<HotelRoom>? onLead;

  @override
  ConsumerState<StayStorefront> createState() => _StayStorefrontState();
}

class _StayStorefrontState extends ConsumerState<StayStorefront>
    with _StayPlanning {
  /// The floor and the stay on show are kept by identity, so a refreshed
  /// inventory never moves the guest.
  String? _floor;
  late String? _leadId = widget.initialLeadId;

  /// The highest floor in view, once the guest has used the lift.
  int? _top;
  bool _all = false;

  @override
  String get _planBizId => widget.business.bizId;

  @override
  void initState() {
    super.initState();
    final id = widget.initialRoomId;
    if (id == null || id.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final room = widget.rooms
          .where((r) => r.id == id && r.businessProfileId == widget.business.id)
          .firstOrNull;
      if (room == null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(azMessage('This room is no longer listed.'));
        return;
      }
      _open(room);
    });
  }

  void _open(HotelRoom room) {
    AzamanHaptics.selection();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _StayPlacePage(
          presentation: widget.presentation,
          business: widget.business,
          rooms: widget.rooms,
          roomId: room.id,
          onContinue: widget.onContinue,
          onAboutType: widget.onAboutType,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final look = _StayLook(widget.presentation, widget.business, widget.colors);
    final plan = _plan(widget.rooms);
    final tier = azTierOf(context, ref);
    final rooms = look.order(widget.rooms);
    if (rooms.isEmpty) return const SizedBox.shrink();
    return Column(
      key: Key('stay-design-${widget.presentation.template}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: switch (widget.presentation.template) {
        'tower' => _tower(look, plan, tier, rooms),
        'villas' => _villas(look, plan, rooms),
        _ => _retreat(look, plan, tier, rooms),
      },
    );
  }

  Widget _heading(_StayLook look, Color ink) => Semantics(
    header: true,
    child: Text(
      look.heading,
      key: const Key('stay-design-heading'),
      style: storeHeading(AzText.display.copyWith(color: ink), look.styling),
    ),
  );

  /// The dates and, once chosen, what the server said about them.
  Widget _dates(_StayLook look, _StayPlan plan) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (plan.hours case final hours?) ...[
        StayKindSwitch(
          hours: hours,
          forDay: plan.forDay,
          colors: look.colors,
          onChanged: _setKind,
        ),
        const SizedBox(height: AzSpace.sm),
      ],
      _DateStrip(
        plan: plan,
        colors: look.colors,
        onDates: _pickDates,
        onClear: _clearDates,
      ),
      if (plan.dated) ...[
        const SizedBox(height: AzSpace.sm),
        _StatusLine(
          lights: [for (final s in plan.status.values) s.light],
          quote: plan.quote,
          guests: plan.guests,
          noun: look.layout.noun,
          colors: look.colors,
          onRetry: plan.retry,
          forDay: plan.forDay,
        ),
      ],
    ],
  );

  Widget _showAll(_StayLook look, int count) => TextButton(
    key: const Key('stay-design-all'),
    style: TextButton.styleFrom(
      foregroundColor: look.colors.textPrimary,
      minimumSize: const Size(48, 48),
    ),
    onPressed: () => setState(() => _all = true),
    child: Text('Show all $count ${look.layout.noun}s'),
  );

  // ── By floor ─────────────────────────────────────────────────────────────

  List<Widget> _tower(
    _StayLook look,
    _StayPlan plan,
    AzTier tier,
    List<HotelRoom> ordered,
  ) {
    final colors = look.colors;
    final floors = hotelFloors(widget.rooms);
    String idOf(HotelFloor f) => _StayRoomExplorerState._idOf(f);
    // The floor picked, else the floor of the room the property leads with.
    var at = floors.indexWhere((f) => idOf(f) == _floor);
    if (at < 0) {
      at = floors.indexWhere((f) => f.rooms.any((r) => r.id == ordered[0].id));
    }
    final floor = floors[at];
    final rooms = look.order(floor.rooms);
    final shown = _all ? rooms : rooms.take(_doorsShown).toList();

    final lift = floors.length > _floorsShown + 1;
    final maxTop = lift ? floors.length - _floorsShown : 0;
    final top = (_top ?? at - _floorsShown + 1).clamp(0, maxTop);
    final inView = lift ? floors.sublist(top, top + _floorsShown) : floors;
    final StayWallColors wall = (
      wall: look.tone,
      pane: Color.lerp(look.tone, Colors.white, 0.2)!,
      line: Color.lerp(look.tone, Colors.white, 0.8)!,
    );
    final deep = Color.lerp(look.tone, Colors.black, 0.25)!;
    void ride(int by) {
      AzamanHaptics.selection();
      setState(() => _top = (top + by).clamp(0, maxTop));
    }

    return [
      Material(
        key: const Key('stay-design-ground'),
        color: look.tone,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(20, look.gap + 8, 20, look.gap),
              child: _heading(look, Colors.white),
            ),
            if (lift)
              _LiftButton(
                key: const Key('stay-design-lift-up'),
                label: 'Higher floors',
                icon: HugeIconsStroke.arrowUp01,
                fill: deep,
                onTap: top > 0 ? () => ride(-_floorsShown) : null,
              ),
            for (final f in inView)
              _TowerFloor(
                key: ValueKey('stay-design-floor-${idOf(f)}'),
                floor: f,
                lights: [for (final r in f.rooms) plan.status[r.id]!.light],
                dated: plan.dated,
                selected: identical(f, floor),
                step: (inView.length - 1 - inView.indexOf(f)) * 4,
                wall: wall,
                gap: look.gap,
                tier: tier,
                onTap: () {
                  AzamanHaptics.selection();
                  setState(() {
                    _floor = idOf(f);
                    _all = false;
                  });
                },
              ),
            if (lift)
              _LiftButton(
                key: const Key('stay-design-lift-down'),
                label: 'Lower floors',
                icon: HugeIconsStroke.arrowDown01,
                fill: deep,
                onTap: top < maxTop ? () => ride(_floorsShown) : null,
              ),
          ],
        ),
      ),
      Padding(
        padding: EdgeInsets.fromLTRB(20, look.gap, 20, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _dates(look, plan),
            SizedBox(height: look.gap),
            Semantics(
              header: true,
              liveRegion: true,
              child: Text(
                stayFloorLabel(floor),
                key: const Key('stay-design-floor-name'),
                style: AzText.titleL.copyWith(color: colors.textPrimary),
              ),
            ),
            _PlaceEnter(
              key: ValueKey('stay-design-rooms-${idOf(floor)}'),
              tier: tier,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, r) in shown.indexed)
                    _RoomLine(
                      key: ValueKey('stay-design-room-${r.id}'),
                      index: i,
                      room: r,
                      look: look,
                      plan: plan,
                      onTap: () => _open(r),
                    ),
                ],
              ),
            ),
            if (shown.length < rooms.length) _showAll(look, rooms.length),
          ],
        ),
      ),
    ];
  }

  // ── Independent stays ────────────────────────────────────────────────────

  List<Widget> _villas(_StayLook look, _StayPlan plan, List<HotelRoom> rooms) {
    final shown = _all ? rooms : rooms.take(_doorsShown).toList();
    return [
      ColoredBox(
        key: const Key('stay-design-ground'),
        color: look.wash,
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, look.gap + 8, 20, look.gap + 8),
          child: _heading(look, look.colors.textPrimary),
        ),
      ),
      Padding(
        padding: EdgeInsets.fromLTRB(20, look.gap, 20, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _dates(look, plan),
            SizedBox(height: look.gap),
            LayoutBuilder(
              builder: (context, box) {
                final columns = _largeText(context) || box.maxWidth < 260
                    ? 1
                    : box.maxWidth >= 560
                    ? 3
                    : 2;
                final width =
                    ((box.maxWidth - look.gap * (columns - 1)) / columns)
                        .floorToDouble();
                return Wrap(
                  spacing: look.gap,
                  runSpacing: look.gap + 8,
                  children: [
                    for (final (i, r) in shown.indexed)
                      SizedBox(
                        width: width,
                        child: _StayCard(
                          key: ValueKey('stay-design-room-${r.id}'),
                          index: i,
                          room: r,
                          look: look,
                          plan: plan,
                          onTap: () => _open(r),
                        ),
                      ),
                  ],
                );
              },
            ),
            if (shown.length < rooms.length) _showAll(look, rooms.length),
          ],
        ),
      ),
    ];
  }

  // ── Retreat ──────────────────────────────────────────────────────────────

  List<Widget> _retreat(
    _StayLook look,
    _StayPlan plan,
    AzTier tier,
    List<HotelRoom> rooms,
  ) {
    final colors = look.colors;
    final at = _leadAt(rooms, _leadId);
    final room = rooms[at];
    final many = rooms.length > 1;
    final name = stayRoomName(room, look.layout);
    final facts = _roomFacts(room, name: name);
    final words = _TileWords(room, look, plan);
    final extras = [
      for (final a in room.amenities)
        if (a.trim().isNotEmpty) a.trim(),
    ].take(4).join(' · ');
    void go(int by) {
      AzamanHaptics.selection();
      final next = rooms[(at + by) % rooms.length];
      setState(() => _leadId = next.id);
      widget.onLead?.call(next);
    }

    final step = OutlinedButton.styleFrom(
      foregroundColor: colors.textPrimary,
      side: BorderSide(color: colors.textPrimary),
      minimumSize: const Size(48, 48),
      padding: const EdgeInsets.symmetric(horizontal: 14),
    );
    return [
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onHorizontalDragEnd: many
            ? (d) {
                final v = d.primaryVelocity ?? 0;
                if (v.abs() > 200) go(v < 0 ? 1 : -1);
              }
            : null,
        child: _RetreatHero(
          key: const Key('stay-design-hero'),
          room: room,
          name: name,
          hotel: widget.business.businessName,
          look: look,
          plan: plan,
          tier: tier,
          heading: _heading(
            look,
            look.soft ? colors.textPrimary : Colors.white,
          ),
          onTap: () => _open(room),
        ),
      ),
      Padding(
        padding: EdgeInsets.fromLTRB(20, look.gap, 20, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AzSpace.md,
              runSpacing: AzSpace.sm,
              children: [
                Semantics(
                  liveRegion: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      storeLabel(
                        styling: look.styling,
                        category: room.displayType,
                        index: at,
                        ink: colors.textPrimary,
                      ),
                      Text(
                        name,
                        key: const Key('stay-design-lead'),
                        style: AzText.titleL.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                      if (many)
                        Text(
                          '${at + 1} of ${rooms.length}',
                          key: const Key('stay-design-position'),
                          style: AzText.bodyS.copyWith(
                            color: colors.textSecondary,
                            fontFeatures: AzText.tabular,
                          ),
                        ),
                    ],
                  ),
                ),
                if (many)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _IconAction(
                        key: const Key('stay-design-previous'),
                        label: 'Previous place',
                        icon: HugeIconsStroke.arrowLeft01,
                        colors: colors,
                        onTap: () => go(-1),
                      ),
                      const SizedBox(width: AzSpace.xs),
                      OutlinedButton(
                        key: const Key('stay-design-next'),
                        style: step,
                        onPressed: () => go(1),
                        child: const Text('Next'),
                      ),
                    ],
                  ),
              ],
            ),
            if (look.design.showDescription) ...[
              const SizedBox(height: AzSpace.sm),
              for (final line in [facts, extras])
                if (line.isNotEmpty)
                  Text(
                    line,
                    style: AzText.bodyL.copyWith(color: colors.textSecondary),
                  ),
            ],
            const SizedBox(height: AzSpace.sm),
            if (look.below)
              Text(
                '${words.amount} ${words.per}'.trim(),
                key: const Key('stay-design-price'),
                style: AzText.bodyL.copyWith(
                  color: colors.accent,
                  fontWeight: FontWeight.w800,
                  fontFeatures: AzText.tabular,
                ),
              ),
            Text(
              plan.status[room.id]!.label,
              key: const Key('stay-design-status'),
              style: AzText.body.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
            SizedBox(height: look.gap),
            FilledButton(
              key: const Key('stay-design-explore'),
              onPressed: () => _open(room),
              style: FilledButton.styleFrom(
                backgroundColor: colors.accent,
                foregroundColor: colors.accent.computeLuminance() > .179
                    ? Colors.black
                    : Colors.white,
                minimumSize: const Size.fromHeight(52),
              ),
              child: const Text(
                'Explore this stay',
                textAlign: TextAlign.center,
              ),
            ),
            SizedBox(height: look.gap),
            _dates(look, plan),
          ],
        ),
      ),
    ];
  }
}

// ── Pieces ─────────────────────────────────────────────────────────────────

/// One quiet row that opens the calendar. Guests are changed on a room's page.
class _DateStrip extends StatelessWidget {
  const _DateStrip({
    required this.plan,
    required this.colors,
    required this.onDates,
    required this.onClear,
  });

  final _StayPlan plan;
  final AzamanColors colors;
  final VoidCallback onDates;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final guests = '${plan.guests} ${plan.guests == 1 ? 'guest' : 'guests'}';
    return Material(
      color: colors.softSurface,
      borderRadius: AzRadius.brLg,
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              child: InkWell(
                key: const Key('stay-design-dates'),
                onTap: onDates,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 52),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          HugeIconsStroke.calendar03,
                          size: 20,
                          color: colors.textPrimary,
                        ),
                        const SizedBox(width: AzSpace.md),
                        Expanded(
                          child: Text(
                            '${_datesText(plan.decision)} · $guests',
                            style: AzText.body.copyWith(
                              color: colors.textPrimary,
                              fontWeight: FontWeight.w700,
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
          if (plan.dated)
            _IconAction(
              key: const Key('stay-design-clear-dates'),
              label: 'Clear dates',
              icon: HugeIconsStroke.cancel01,
              colors: colors,
              onTap: onClear,
            ),
        ],
      ),
    );
  }
}

/// A floor in the tower's wall: its name, how many can be had, its windows.
class _TowerFloor extends StatelessWidget {
  const _TowerFloor({
    super.key,
    required this.floor,
    required this.lights,
    required this.dated,
    required this.selected,
    required this.step,
    required this.wall,
    required this.gap,
    required this.tier,
    required this.onTap,
  });

  final HotelFloor floor;
  final List<StayRoomLight> lights;
  final bool dated;
  final bool selected;
  final int step;
  final StayWallColors wall;
  final double gap;
  final AzTier tier;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = stayFloorLabel(floor);
    final count = stayFloorCount(lights, dated: dated);
    final extra = lights.length - _windowsShown;
    // The chosen floor is a step darker, so white words still read on it.
    final ground = selected
        ? Color.lerp(wall.wall, Colors.black, 0.35)!
        : wall.wall;
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: AzText.bodyL.copyWith(
            color: Colors.white,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
        Text(
          extra > 0 ? '$count · $_windowsShown windows drawn' : count,
          style: AzText.bodyS.copyWith(
            color: Colors.white,
            fontFeatures: AzText.tabular,
          ),
        ),
      ],
    );
    return Semantics(
      button: true,
      selected: selected,
      label: '$label, $count',
      hint: 'Shows its rooms below',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: ground,
        shape: Border(
          top: BorderSide(color: wall.pane),
          left: BorderSide(color: selected ? _lamp : ground, width: 5),
        ),
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: EdgeInsets.fromLTRB(15, gap / 2 + 2, 20, gap / 2 + 2),
              child: LayoutBuilder(
                builder: (context, box) {
                  final stacked =
                      lights.length > 6 ||
                      _largeText(context) ||
                      box.maxWidth < 270;
                  final windows = _FloorWindows(
                    lights: lights,
                    selected: -1,
                    alignEnd: !stacked,
                    step: step,
                    tier: tier,
                    wall: (wall: ground, pane: wall.pane, line: wall.line),
                  );
                  return stacked
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisSize: MainAxisSize.min,
                          children: [words, windows],
                        )
                      : Row(
                          children: [
                            Expanded(child: words),
                            const SizedBox(width: AzSpace.md),
                            Expanded(child: windows),
                          ],
                        );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The words on a room in a list or a grid, and the sentence it is read as.
class _TileWords {
  _TileWords(HotelRoom room, _StayLook look, _StayPlan plan)
    : name = stayRoomName(room, look.layout),
      kind = room.displayType,
      status = plan.status[room.id]! {
    facts = _roomFacts(room, name: name);
    final asSold = room.sold(forDay: plan.forDay);
    final (a, p) = stayPriceWords(
      asSold,
      light: status.light,
      quote: plan.quoteOf(room),
      nights: plan.nights,
      layout: look.layout,
    );
    amount = a;
    // "Price unavailable" is the whole answer on a tile.
    per =
        asSold.nightly?.isCedi == true ||
            asSold.byDay ||
            status.light == StayRoomLight.free
        ? p
        : '';
  }

  final String name, kind;
  final StayRoomStatus status;
  late final String facts, amount, per;

  String get state => status.light == StayRoomLight.unknown
      ? 'Not confirmed'
      : status.light.word;

  String get spoken => [
    name,
    if (facts.isNotEmpty) facts,
    '$amount $per'.trim(),
    status.label,
  ].join(', ');
}

Widget _tileWordsColumn(_TileWords w, _StayLook look, int index) {
  final colors = look.colors;
  final small = AzText.bodyS.copyWith(color: colors.textSecondary);
  final name = Text(
    w.name,
    style: AzText.bodyL.copyWith(
      color: colors.textPrimary,
      fontWeight: FontWeight.w800,
    ),
  );
  // The amount and what it is for are one piece, wherever they sit.
  final price = [
    Text(
      w.amount,
      style: AzText.bodyL.copyWith(
        color: colors.accent,
        fontWeight: FontWeight.w800,
        fontFeatures: AzText.tabular,
      ),
    ),
    if (w.per.isNotEmpty) Text(w.per, style: small),
  ];
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      storeLabel(
        styling: look.styling,
        category: w.kind,
        index: index,
        ink: colors.textPrimary,
      ),
      if (look.aligned)
        _nameAndPrice(
          name,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: price,
          ),
        )
      else
        name,
      if (look.design.showDescription && w.facts.isNotEmpty)
        Text(w.facts, style: small),
      const SizedBox(height: AzSpace.xs),
      if (!look.aligned) ...price,
      Text(
        w.state,
        style: small.copyWith(
          color: w.status.light.isLit
              ? colors.textPrimary
              : colors.textSecondary,
          fontWeight: FontWeight.w700,
        ),
      ),
    ],
  );
}

/// A room in the tower's list.
class _RoomLine extends StatelessWidget {
  const _RoomLine({
    super.key,
    required this.index,
    required this.room,
    required this.look,
    required this.plan,
    required this.onTap,
  });

  /// Its place in the list, from zero.
  final int index;
  final HotelRoom room;
  final _StayLook look;
  final _StayPlan plan;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final w = _TileWords(room, look, plan);
    return Semantics(
      button: true,
      label: w.spoken,
      hint: 'Opens this room',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        shape: Border(bottom: BorderSide(color: look.colors.divider)),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: look.gap),
            child: Row(
              children: [
                if (!look.noPhoto) ...[
                  SizedBox(
                    width: _largeText(context) ? 72 : 104,
                    child: storePhoto(
                      styling: look.styling,
                      paper: look.colors.background,
                      child: ClipRRect(
                        borderRadius: AzRadius.brMd,
                        child: _PlaceThumb(
                          room: room,
                          colors: look.colors,
                          ratio: look.ratio,
                          markAt: look.markAt(Alignment.bottomLeft),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: AzSpace.md),
                ],
                Expanded(child: _tileWordsColumn(w, look, index)),
                const SizedBox(width: AzSpace.sm),
                Icon(
                  HugeIconsStroke.arrowRight01,
                  size: 18,
                  color: look.colors.textSecondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// An independent stay in the grid.
class _StayCard extends StatelessWidget {
  const _StayCard({
    super.key,
    required this.index,
    required this.room,
    required this.look,
    required this.plan,
    required this.onTap,
  });

  /// Its place in the grid, from zero.
  final int index;
  final HotelRoom room;
  final _StayLook look;
  final _StayPlan plan;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final w = _TileWords(room, look, plan);
    return Semantics(
      button: true,
      label: w.spoken,
      hint: 'Opens this place',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: AzRadius.brLg,
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!look.noPhoto) ...[
                storePhoto(
                  styling: look.styling,
                  paper: look.colors.background,
                  child: ClipRRect(
                    borderRadius: AzRadius.brLg,
                    child: _PlaceThumb(
                      room: room,
                      colors: look.colors,
                      ratio: look.ratio,
                      markAt: look.markAt(Alignment.bottomLeft),
                    ),
                  ),
                ),
                const SizedBox(height: AzSpace.sm),
              ],
              _tileWordsColumn(w, look, index),
            ],
          ),
        ),
      ),
    );
  }
}

/// The large picture a retreat leads with. The words set its least height, so
/// large text makes it taller and is never cut. A picture with soft edges
/// cannot carry white words, so they go under it; with no picture they stand on
/// the design's colour.
class _RetreatHero extends StatelessWidget {
  const _RetreatHero({
    super.key,
    required this.room,
    required this.name,
    required this.hotel,
    required this.look,
    required this.plan,
    required this.tier,
    required this.heading,
    required this.onTap,
  });

  final HotelRoom room;
  final String name;
  final String hotel;
  final _StayLook look;
  final _StayPlan plan;
  final AzTier tier;
  final Widget heading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final w = _TileWords(room, look, plan);
    final ink = look.soft ? look.colors.textPrimary : Colors.white;
    final picture = AnimatedSwitcher(
      duration: Duration(
        milliseconds: switch (tier) {
          AzTier.full => 360,
          AzTier.lite => 200,
          AzTier.still => 0,
        },
      ),
      layoutBuilder: (current, previous) =>
          Stack(fit: StackFit.expand, children: [...previous, ?current]),
      child: _PlaceThumb(
        key: ValueKey('stay-design-picture-${room.id}'),
        room: room,
        colors: look.colors,
        ratio: look.ratio,
        markAt: look.markAt(Alignment.topRight),
      ),
    );
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(hotel.toUpperCase(), style: AzText.eyebrow.copyWith(color: ink)),
        const SizedBox(height: AzSpace.xs),
        heading,
        // Styled "below", the rate stands with the stay's facts instead.
        if (!look.below) ...[
          const SizedBox(height: AzSpace.sm),
          Text(
            '$name · ${'${w.amount} ${w.per}'.trim()}',
            key: const Key('stay-design-price'),
            style: AzText.bodyL.copyWith(
              color: ink,
              fontWeight: FontWeight.w700,
              fontFeatures: AzText.tabular,
            ),
          ),
        ],
      ],
    );
    Widget press(Widget child) => Semantics(
      button: true,
      label: '${look.heading}. ${w.spoken}',
      hint: 'Opens this place',
      onTap: onTap,
      excludeSemantics: true,
      child: child,
    );
    if (look.soft || look.noPhoto) {
      return LayoutBuilder(
        builder: (context, box) => press(
          Material(
            color: look.noPhoto ? look.tone : look.colors.background,
            child: InkWell(
              onTap: onTap,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!look.noPhoto)
                    SizedBox(
                      height: math.min(box.maxWidth / look.ratio, 560),
                      child: storePhoto(
                        styling: look.styling,
                        paper: look.colors.background,
                        child: picture,
                      ),
                    ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      20,
                      look.gap + 8,
                      20,
                      look.noPhoto ? look.gap + 8 : 0,
                    ),
                    child: words,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, box) => Stack(
        children: [
          Positioned.fill(child: ExcludeSemantics(child: picture)),
          press(
            Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: onTap,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: box.maxWidth,
                    minHeight: math.min(box.maxWidth / look.ratio, 560),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Ink(
                        padding: const EdgeInsets.fromLTRB(20, 72, 20, 20),
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: [0, 0.4, 1],
                            colors: [
                              Color(0x00000000),
                              Color(0xA6000000),
                              Color(0xD9000000),
                            ],
                          ),
                        ),
                        child: words,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── One room's own page ────────────────────────────────────────────────────

class _StayPlacePage extends ConsumerStatefulWidget {
  const _StayPlacePage({
    required this.presentation,
    required this.business,
    required this.rooms,
    required this.roomId,
    required this.onContinue,
    required this.onAboutType,
  });

  final StorePresentation presentation;
  final BusinessProfile business;

  /// The rooms when the page opened; the live list replaces them.
  final List<HotelRoom> rooms;
  final String roomId;
  final ValueChanged<HotelRoom> onContinue;
  final ValueChanged<HotelRoomTypeSummary> onAboutType;

  @override
  ConsumerState<_StayPlacePage> createState() => _StayPlacePageState();
}

class _StayPlacePageState extends ConsumerState<_StayPlacePage>
    with _StayPlanning {
  late String _id = widget.roomId;
  final _scroll = ScrollController();

  @override
  String get _planBizId => widget.business.bizId;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _show(HotelRoom room, {bool fromTop = false}) {
    AzamanHaptics.selection();
    setState(() => _id = room.id);
    if (fromTop && _scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final look = _StayLook(
      widget.presentation,
      widget.business,
      ref.watch(themeProvider).colors,
    );
    final colors = look.colors;
    final rooms =
        ref
            .watch(storefrontHotelRoomsProvider(widget.business.bizId))
            .valueOrNull ??
        widget.rooms;
    final plan = _plan(rooms);
    final room = rooms.where((r) => r.id == _id).firstOrNull;
    return Scaffold(
      key: const Key('stay-place-page'),
      backgroundColor: colors.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('stay-place-back'),
                style: TextButton.styleFrom(
                  foregroundColor: colors.textPrimary,
                  minimumSize: const Size(48, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(HugeIconsStroke.arrowLeft01, size: 20),
                label: Text('All ${look.layout.noun}s'),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                controller: _scroll,
                padding: EdgeInsets.fromLTRB(
                  20,
                  AzSpace.sm,
                  20,
                  24 + StorefrontFrame.bandClearance(context),
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: room == null
                        ? Semantics(
                            liveRegion: true,
                            child: Text(
                              'This ${look.layout.noun} is no longer listed.',
                              key: const Key('stay-place-gone'),
                              style: AzText.bodyL.copyWith(
                                color: colors.textPrimary,
                              ),
                            ),
                          )
                        : _room(room, rooms, look, plan),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _room(
    HotelRoom room,
    List<HotelRoom> rooms,
    _StayLook look,
    _StayPlan plan,
  ) {
    final tower = look.layout == StayLayout.building;
    final floor = hotelFloors(
      rooms,
    ).firstWhere((f) => f.rooms.any((r) => r.id == room.id));
    // Previous and next stay on the floor in a tower.
    final near = look.order(tower ? floor.rooms : rooms);
    final at = near.indexWhere((r) => r.id == room.id);
    final place = '${at + 1} of ${near.length}';
    return _RoomView(
      key: ValueKey('stay-look-${room.id}'),
      share: _shareOf(widget.business, room),
      planner: _StayInputs(
        decision: plan.decision,
        guests: plan.guests,
        maxGuests: plan.maxGuests,
        hours: plan.hours,
        colors: look.colors,
        onKind: _setKind,
        onDates: _pickDates,
        onClear: _clearDates,
        onGuests: _setGuests,
      ),
      room: room.sold(forDay: plan.forDay),
      dated: plan.dated,
      layout: look.layout,
      position: !tower
          ? place
          : floor.floor == null
          ? '$place, floor not listed'
          : '$place on this floor',
      floorLabel: tower
          ? stayFloorLabel(floor)
          : floor.floor == null
          ? null
          : floor.label,
      status: plan.status[room.id]!,
      quote: plan.quoteOf(room),
      nights: plan.nights,
      tier: azTierOf(context, ref),
      colors: look.colors,
      onPrevious: at > 0 ? () => _show(near[at - 1]) : null,
      onNext: at < near.length - 1 ? () => _show(near[at + 1]) : null,
      onDates: _pickDates,
      onRetry: plan.retry,
      onContinue: () => widget.onContinue(room),
      alternative: _alternativeTo(room, rooms, plan.status),
      onAlternative: (r) => _show(r, fromTop: true),
      onAboutType: () => widget.onAboutType(
        hotelRoomTypes(rooms).firstWhere((t) => t.type == room.displayType),
      ),
    );
  }
}
