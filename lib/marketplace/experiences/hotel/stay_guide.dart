part of 'stay_room_explorer.dart';

const _pine = Color(0xff123e34);
const _linen = Color(0xfffffbf2);
const _sage = Color(0xffe8efe7);
const _title = TextStyle(
  fontFamily: 'DMSerifDisplay',
  fontSize: 30,
  height: 1.12,
  color: _pine,
);
const _priceStyle = TextStyle(
  fontFamily: 'Inter',
  fontSize: 22,
  fontWeight: FontWeight.w700,
  color: _pine,
);
const _label = TextStyle(
  fontSize: 12,
  letterSpacing: 1.2,
  fontWeight: FontWeight.w700,
  color: _pine,
);

/// A guided front door to the same decision and quote used by room booking.
class StayGuide extends ConsumerStatefulWidget {
  const StayGuide({
    super.key,
    required this.business,
    required this.rooms,
    required this.photos,
    required this.onInfo,
    required this.onReview,
    this.logoKey,
    this.hideMark,
  });
  final BusinessProfile business;
  final List<HotelRoom> rooms;
  final List<String> photos;
  final VoidCallback onInfo, onReview;
  final GlobalKey? logoKey;
  final ValueNotifier<bool>? hideMark;
  @override
  ConsumerState<StayGuide> createState() => _GuideState();
}

class _GuideState extends ConsumerState<StayGuide>
    with _StayPlanning<StayGuide> {
  @override
  String get _planBizId => widget.business.bizId;
  int step = 0;
  int displayLimit = 4;
  StayNeeds needs = const StayNeeds();
  String? selected;
  final scroll = ScrollController();
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void move(int to, {String? room}) {
    AzamanHaptics.selection();
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() {
      step = to;
      displayLimit = 4;
      selected = room;
    });
  }

  @override
  Widget build(BuildContext context) {
    final plan = _plan(widget.rooms);
    final tier = azTierOf(context, ref);
    final colors = ref
        .watch(themeProvider)
        .colors
        .copyWith(
          isDark: false,
          background: _linen,
          card: _linen,
          surface: _linen,
          softSurface: _sage,
          accent: _pine,
          textPrimary: _pine,
          textSecondary: const Color(0xff47645b),
        );
    final result = plan.quote;
    final quote =
        result != null &&
            !result.isLoading &&
            !result.hasError &&
            result.asData?.value.nights == (plan.forDay ? 0 : plan.nights)
        ? result.asData?.value
        : null;
    final fees =
        !ref.watch(payDirectOnlyProvider) &&
        !plan.forDay &&
        quote?.payInApp == true;
    final rooms = [for (final r in widget.rooms) r.sold(forDay: plan.forDay)];
    final matches = quote == null
        ? <HotelRoom>[]
        : needs.matching(rooms, quote, plan.guests, includeFees: fees);
    final totals = {
      for (final r in matches)
        r.id: stayTotalPesewas(quote!.rooms[r.id]!, includeFees: fees)!,
    };
    int price(HotelRoom r) => totals[r.id]!;
    matches.sort((a, b) {
      final diff = price(a).compareTo(price(b));
      return diff == 0 ? a.roomNumber.compareTo(b.roomNumber) : diff;
    });
    final room = matches.where((r) => r.id == selected).firstOrNull;
    final range = matches.isEmpty
        ? ''
        : price(matches.first) == price(matches.last)
        ? stayBudgetLabel(price(matches.first))
        : '${stayBudgetLabel(price(matches.first))} – ${stayBudgetLabel(price(matches.last))}';
    final count =
        '${matches.length} matching ${matches.length == 1 ? 'room' : 'rooms'}';
    final start = plan.decision.checkIn;
    final end = plan.decision.checkOut;
    final month = DateFormat.MMMd();
    final dates = plan.forDay || start == null || end == null
        ? _datesText(plan.decision)
        : '${month.format(start)} – ${month.format(end)}';
    final party = '${plan.guests} ${plan.guests == 1 ? 'guest' : 'guests'}';
    final stay = plan.forDay
        ? 'Day stay'
        : '${plan.nights} ${plan.nights == 1 ? 'night' : 'nights'}';
    final duration = switch (tier) {
      AzTier.full => const Duration(milliseconds: 460),
      AzTier.lite => const Duration(milliseconds: 180),
      AzTier.still => Duration.zero,
    };
    final hero =
        room?.imageUrls.where((p) => p.trim().isNotEmpty).toList() ??
        widget.photos;
    final logo = widget.business.logoUrl?.trim() ?? '';
    final brand = ClipRRect(
      borderRadius: AzRadius.brMd,
      child: SizedBox.square(
        dimension: 36,
        child: logo.isEmpty
            ? const ColoredBox(
                color: _sage,
                child: Icon(HugeIconsStroke.bedDouble, color: _pine),
              )
            : AzamanNetworkImage(imageUrl: logo, fit: BoxFit.cover),
      ),
    );
    return PopScope(
      canPop: step == 0,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && step > 0) move(step - 1);
      },
      child: Scaffold(
        backgroundColor: _linen,
        body: DefaultTextStyle(
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 15,
            height: 1.35,
            color: _pine,
          ),
          child: SingleChildScrollView(
            controller: scroll,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ColoredBox(
                  color: _pine,
                  child: Stack(
                    children: [
                      if (room == null && hero.isNotEmpty)
                        Positioned.fill(
                          child: AzamanNetworkImage(
                            imageUrl: hero.first,
                            fit: BoxFit.cover,
                          ),
                        ),
                      if (room == null)
                        const Positioned.fill(
                          child: ColoredBox(color: Color(0x9506211b)),
                        ),
                      SafeArea(
                        bottom: false,
                        child: Column(
                          children: [
                            Row(
                              children: [
                                IconButton(
                                  tooltip: 'Back',
                                  onPressed: () => step == 0
                                      ? Navigator.maybePop(context)
                                      : move(step - 1),
                                  icon: const Icon(
                                    HugeIconsStroke.arrowLeft01,
                                    color: Colors.white,
                                  ),
                                ),
                                SizedBox(
                                  key: widget.logoKey,
                                  child: widget.hideMark == null
                                      ? brand
                                      : ValueListenableBuilder<bool>(
                                          valueListenable: widget.hideMark!,
                                          builder: (_, hidden, child) =>
                                              Opacity(
                                                opacity: hidden ? 0 : 1,
                                                child: child,
                                              ),
                                          child: brand,
                                        ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    widget.business.businessName,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: _title.copyWith(
                                      color: Colors.white,
                                      fontSize: 21,
                                    ),
                                  ),
                                ),
                                TextButton(
                                  onPressed: widget.onInfo,
                                  style: TextButton.styleFrom(
                                    foregroundColor: Colors.white,
                                    minimumSize: const Size(56, 48),
                                  ),
                                  child: const Text('Info'),
                                ),
                              ],
                            ),
                            if (step > 0)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  18,
                                  8,
                                  18,
                                  12,
                                ),
                                child: TextButton.icon(
                                  style: TextButton.styleFrom(
                                    backgroundColor: _linen,
                                    foregroundColor: _pine,
                                    minimumSize: const Size(48, 48),
                                  ),
                                  onPressed: () => move(0),
                                  icon: const Icon(
                                    HugeIconsStroke.calendar03,
                                    size: 18,
                                  ),
                                  label: Text(
                                    '$dates · $party',
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ),
                            if (room != null)
                              ColoredBox(
                                color: _linen,
                                child: hero.isEmpty
                                    ? StayRoomPreview(
                                        roomType: room.roomType,
                                        bed: room.bedConfig,
                                        textColor: _pine,
                                        mutedColor: colors.textSecondary,
                                        note:
                                            'Illustration · No room photo provided',
                                      )
                                    : _RoomPhotos(
                                        key: ValueKey(room.id),
                                        photos: hero,
                                        shore: TweenAnimationBuilder<double>(
                                          tween: Tween(begin: 0, end: 1),
                                          duration: duration,
                                          builder: (_, t, child) => CustomPaint(
                                            size: const Size.fromHeight(34),
                                            painter: _Shore(
                                              tier == AzTier.full ? t : 1,
                                            ),
                                          ),
                                        ),
                                        room: room,
                                        named: room.displayType,
                                        tier: tier,
                                        colors: colors,
                                      ),
                              )
                            else
                              SizedBox(
                                height: step == 0 && hero.isNotEmpty ? 128 : 48,
                              ),
                          ],
                        ),
                      ),
                      if (room == null)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: TweenAnimationBuilder<double>(
                            key: ValueKey(step),
                            tween: Tween(begin: 0, end: 1),
                            duration: duration,
                            builder: (_, t, child) => CustomPaint(
                              size: const Size.fromHeight(34),
                              painter: _Shore(tier == AzTier.full ? t : 1),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 25),
                    child: TweenAnimationBuilder<double>(
                      key: ValueKey((step, selected)),
                      tween: Tween(begin: 0, end: 1),
                      duration: duration,
                      curve: Curves.easeOutCubic,
                      builder: (_, t, child) => Opacity(
                        opacity: t,
                        child: Transform.translate(
                          offset: Offset(
                            0,
                            tier == AzTier.full ? 12 * (1 - t) : 0,
                          ),
                          child: child,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              for (int i = 0; i < 3; i++)
                                if (i < step)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 5),
                                    child: TweenAnimationBuilder<double>(
                                      key: ValueKey(('complete', i)),
                                      duration: duration,
                                      tween: Tween(
                                        begin: tier == AzTier.full ? .6 : 1,
                                        end: 1,
                                      ),
                                      curve: Curves.easeOutBack,
                                      builder: (_, value, child) =>
                                          Transform.scale(
                                            scale: value,
                                            child: child,
                                          ),
                                      child: Icon(
                                        HugeIconsStroke.checkmarkCircle02,
                                        size: 18,
                                        color: _pine,
                                        semanticLabel: [
                                          'Stay dates selected',
                                          'Room preferences reviewed',
                                        ][i],
                                      ),
                                    ),
                                  )
                                else
                                  Container(
                                    width: i == step ? 24 : 7,
                                    height: 7,
                                    margin: const EdgeInsets.only(right: 5),
                                    decoration: BoxDecoration(
                                      color: i <= step
                                          ? _pine
                                          : const Color(0xffcad6cd),
                                      borderRadius: AzRadius.brMd,
                                    ),
                                  ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  [
                                    '01   YOUR STAY',
                                    '02   ROOM NEEDS',
                                    '03   YOUR MATCHES',
                                  ][step],
                                  style: _label,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          if (step == 0) ...[
                            const Text('When are you staying?', style: _title),
                            const SizedBox(height: 16),
                            _StayInputs(
                              decision: plan.decision,
                              guests: plan.guests,
                              maxGuests: plan.maxGuests,
                              hours: plan.hours,
                              colors: colors,
                              onKind: _setKind,
                              onDates: _pickDates,
                              onClear: _clearDates,
                              onGuests: _setGuests,
                            ),
                          ] else if (step == 1) ...[
                            const Text('What matters to you?', style: _title),
                            const SizedBox(height: 14),
                            if (quote != null)
                              StayNeedsPanel(
                                rooms: rooms,
                                quote: quote,
                                guests: plan.guests,
                                needs: needs,
                                onChanged: (v) => setState(() => needs = v),
                                includeFees: fees,
                              ),
                          ],
                          const SizedBox(height: 16),
                          if (result == null)
                            _button('Choose dates', _pickDates)
                          else if (result.isLoading)
                            Semantics(
                              liveRegion: true,
                              child: const Text('Checking availability…'),
                            )
                          else if (quote == null) ...[
                            const Text('We couldn’t check these dates.'),
                            _button('Try again', plan.retry),
                          ] else if (step == 0) ...[
                            if (matches.isNotEmpty) ...[
                              Semantics(
                                liveRegion: true,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        const Icon(
                                          HugeIconsStroke.checkmarkCircle02,
                                          size: 20,
                                          color: _pine,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            count,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    Text(range, style: _priceStyle),
                                    Text('Total for $stay · $party'),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 18),
                            ] else ...[
                              const Text(
                                'No matching rooms. Adjust your dates or room needs.',
                              ),
                              const SizedBox(height: 12),
                            ],
                            _button('Choose room needs', () => move(1)),
                          ] else if (matches.isEmpty ||
                              step == 2 && room == null) ...[
                            Text(
                              matches.isEmpty
                                  ? 'No available rooms match this stay.'
                                  : 'That room is no longer available.',
                            ),
                            if (step == 2)
                              _button('See room needs', () => move(1))
                            else if (needs.essentials.isNotEmpty ||
                                needs.budgetPesewas != null)
                              _button(
                                'Clear preferences',
                                () => setState(() => needs = const StayNeeds()),
                              )
                            else
                              _button('Change stay', () => move(0)),
                          ] else if (step == 1) ...[
                            Text(
                              'Total for $stay · $party',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(range, style: _priceStyle),
                            const SizedBox(height: 12),
                            _footer(
                              count,
                              'See rooms',
                              () => move(2, room: matches.first.id),
                            ),
                            if (matches.length > 1) ...[
                              const Divider(height: 32),
                              Text(
                                'Choose a room to explore',
                                style: _title.copyWith(fontSize: 22),
                              ),
                              const Text(
                                'Lowest total first. You can compare before booking.',
                              ),
                              for (final option in matches.take(displayLimit))
                                _compare(
                                  option,
                                  null,
                                  price(option),
                                  reference: matches.first,
                                ),
                              if (matches.length > displayLimit) _more(),
                            ],
                          ] else if (room != null) ...[
                            Text('$count · $party'),
                            const SizedBox(height: 6),
                            Text(room.displayType, style: _title),
                            Text(stayRoomName(room, StayLayout.building)),
                            const SizedBox(height: 15),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final fact in stayRoomFeatures(room))
                                  DecoratedBox(
                                    decoration: const BoxDecoration(
                                      color: _sage,
                                      borderRadius: AzRadius.brLg,
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 13,
                                        vertical: 9,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            stayFeatureIcon(fact),
                                            size: 17,
                                            color: _pine,
                                          ),
                                          const SizedBox(width: 6),
                                          Flexible(child: Text(fact)),
                                        ],
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            Row(
                              children: [
                                const Icon(
                                  HugeIconsStroke.checkmarkCircle02,
                                  color: _pine,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Why this room',
                                    style: _title.copyWith(fontSize: 22),
                                  ),
                                ),
                              ],
                            ),
                            Text(
                              needs.essentials.isEmpty
                                  ? 'Available for $party for the full stay.'
                                  : 'Includes ${needs.essentials.join(', ')} for $party.',
                            ),
                            const SizedBox(height: 16),
                            if (needs.budgetPesewas != null &&
                                needs.budgetPesewas! > price(room))
                              Text(
                                '${stayBudgetLabel(needs.budgetPesewas! - price(room))} below your budget.',
                              ),
                            _footer(
                              '${stayBudgetLabel(price(room))}\n$stay',
                              'Review stay',
                              () {
                                _decision.state = plan.decision.copyWith(
                                  guests: plan.guests,
                                  roomId: room.id,
                                );
                                widget.onReview();
                              },
                            ),
                            if (matches.length > 1) ...[
                              const Divider(height: 32),
                              Text(
                                'Compare rooms',
                                style: _title.copyWith(fontSize: 22),
                              ),
                              for (final other
                                  in matches
                                      .where((r) => r.id != room.id)
                                      .take(displayLimit))
                                _compare(
                                  other,
                                  room,
                                  price(other) - price(room),
                                ),
                              if (matches.length - 1 > displayLimit) _more(),
                            ],
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _more() => TextButton(
    style: TextButton.styleFrom(
      minimumSize: const Size(48, 48),
      foregroundColor: _pine,
    ),
    onPressed: () => setState(() => displayLimit += 8),
    child: const Text('Show more rooms'),
  );
  Widget _compare(
    HotelRoom other,
    HotelRoom? current,
    int delta, {
    HotelRoom? reference,
  }) {
    final photo = other.imageUrls
        .where((url) => url.trim().isNotEmpty)
        .firstOrNull;
    final listed = current == null
        ? needs
        : StayNeeds(essentials: stayRoomFeatures(current).toSet());
    final facts = stayRoomFeatures(
      other,
    ).where((fact) => !listed.includes(fact)).toList();
    final baseline = reference == null
        ? null
        : StayNeeds(essentials: stayRoomFeatures(reference).toSet());
    // Surface what a higher quote adds before the facilities every room has.
    final extra = baseline == null
        ? facts
        : [
            ...facts.where((f) => !baseline.includes(f)),
            ...facts.where(baseline.includes),
          ];
    final cost = current == null
        ? stayBudgetLabel(delta)
        : delta == 0
        ? 'Same total'
        : '${stayBudgetLabel(delta.abs())} ${delta > 0 ? 'more' : 'less'}';
    return TextButton(
      key: ValueKey('inspect-room-${other.id}'),
      onPressed: () => move(2, room: other.id),
      style: TextButton.styleFrom(
        foregroundColor: _pine,
        minimumSize: const Size(48, 64),
        alignment: Alignment.centerLeft,
      ),
      child: Row(
        children: [
          if (photo != null) ...[
            ClipRRect(
              borderRadius: AzRadius.brMd,
              child: SizedBox(
                width: 62,
                height: 60,
                child: AzamanNetworkImage(imageUrl: photo, fit: BoxFit.cover),
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Text(
              '${other.displayType} · ${stayRoomName(other, StayLayout.building)} · Sleeps ${other.capacity}\n$cost${extra.isEmpty ? '' : ' · ${extra.take(3).join(', ')}'}',
            ),
          ),
          const Icon(HugeIconsStroke.arrowRight01),
        ],
      ),
    );
  }

  Widget _button(String label, VoidCallback tap) => FilledButton(
    style: FilledButton.styleFrom(
      minimumSize: const Size(48, 54),
      backgroundColor: _pine,
      foregroundColor: Colors.white,
    ),
    onPressed: tap,
    child: Text(label),
  );
  Widget _footer(String summary, String label, VoidCallback tap) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    runSpacing: 10,
    spacing: 12,
    children: [
      Text(
        summary,
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: _pine,
        ),
      ),
      _button(label, tap),
    ],
  );
}

class _Shore extends CustomPainter {
  const _Shore(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    final tide = TideFrame.flat(0).towards(0, t, 1);
    void layer(List<double> heights, Color color, double sign) {
      final path = Path()..moveTo(0, size.height);
      for (int i = 0; i < heights.length; i++) {
        final u = i / (heights.length - 1);
        path.lineTo(
          size.width * u,
          17 +
              sign * 8 * math.cos(u * math.pi * 1.35) +
              heights[i].clamp(-7, 7),
        );
      }
      canvas.drawPath(
        path
          ..lineTo(size.width, size.height)
          ..close(),
        Paint()..color = color,
      );
    }

    layer(tide.back, const Color(0xffc8d6bc), -1);
    layer(tide.front, _linen, 1);
  }

  @override
  bool shouldRepaint(_Shore old) => old.t != t;
}
