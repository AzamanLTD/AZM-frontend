// =============================================================================
// EAT PRESENTATION — the six ways a restaurant can lay out its menu.
//
//   dishbook  one large dish a page, turned by swipe or button, with contents
//   counter   menu-board rows under a strip of sections
//   tasting   a printed, numbered card with dotted leaders and no photos
//   combos    a tray: one main beside the things that go with it
//   cafe      a pastry case: photos standing on glass shelves
//   market    awnings, one stall per section, with a jump to each
//
// The presentation only arranges. Names, prices, options and stock come from
// the live products given to it. The restaurant's picks come first and every
// other active dish stays reachable; a dish that cannot be ordered now stays
// in place and says why. Tapping any dish hands it back through [onOpen].
//
// The widget is an ordinary box for a vertical scroll view and paints its own
// paper, so its words stay readable on whatever is behind it.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_dish_photo.dart'
    show eatPhotoOf;
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/shop/product_stock.dart';
import 'package:azaman/marketplace/store_price.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/widgets/azaman_network_image.dart';

import '../models/store_presentation.dart';

class EatPresentation extends StatefulWidget {
  const EatPresentation({
    super.key,
    required this.presentation,
    required this.products,
    required this.onOpen,
    required this.brand,
    required this.storeName,
    this.actionFor,
    this.unavailable = const {},
    this.sections = const {},
  });

  final StorePresentation presentation;

  /// The restaurant's live dishes, in menu order.
  final List<BusinessProduct> products;
  final ValueChanged<BusinessProduct> onOpen;
  final Widget Function(BusinessProduct)? actionFor;

  /// The restaurant's colour, used when the published palette is `brand`.
  final Color brand;
  final String storeName;

  /// Why a dish cannot be ordered right now ("From 16:00"), by product id.
  final Map<String, String> unavailable;

  /// The menu section a dish belongs to, by product id. A dish missing here
  /// falls back to its own category, then to "Menu".
  final Map<String, String> sections;

  @override
  State<EatPresentation> createState() => _EatPresentationState();
}

class _EatPresentationState extends State<EatPresentation> {
  /// Choices are held by id and name, never by position, so a price refresh
  /// or a dish leaving the menu cannot swap what the customer is looking at.
  String? _dishId;
  String? _section;
  bool _contentsOpen = false;
  bool _forward = true;
  final _top = GlobalKey();
  final Map<String, GlobalKey> _stalls = {};

  StorePresentation get _p => widget.presentation;

  @override
  void didUpdateWidget(EatPresentation old) {
    super.didUpdateWidget(old);
    if (old.presentation.template != _p.template ||
        !listEquals(old.presentation.selection, _p.selection)) {
      _dishId = null;
      _section = null;
      _contentsOpen = false;
    }
  }

  String _sectionOf(BusinessProduct p) {
    final given = widget.sections[p.id]?.trim() ?? '';
    if (given.isNotEmpty) return given;
    final own = p.category?.trim() ?? '';
    // The server's category is usually the kind of business, which says
    // nothing about the dish.
    if (own.isEmpty ||
        own.contains('_') ||
        BusinessCategories.values.any((c) => c.wire == own.toUpperCase())) {
      return 'Menu';
    }
    return own;
  }

  String _heading(String fallback) {
    final own = _p.heading.trim();
    return own.isEmpty ? fallback : own;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final width = box.maxWidth.isFinite
          ? box.maxWidth
          : MediaQuery.sizeOf(context).width;
      final kit = _Kit(
        look: _Look.of(
          _p.palette,
          widget.brand,
          dark: Theme.of(context).brightness == Brightness.dark,
        ),
        width: width,
        large: MediaQuery.textScalerOf(context).scale(14) / 14 > 1.3,
        gap: _p.density == 'compact' ? 9 : 16,
        ratio: switch (_p.media) {
          'portrait' => 4 / 5,
          'landscape' => 4 / 3,
          _ => 1,
        },
        descriptions: _p.showDescription,
        unavailable: widget.unavailable,
        onOpen: widget.onOpen,
        actionFor: widget.actionFor,
      );
      final dishes = _p.ordered(
        widget.products.where((p) => p.isActive),
        (p) => p.id,
      );
      return Container(
        key: ValueKey('eat-${_p.template}'),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: kit.look.paper,
          borderRadius: BorderRadius.circular(26),
        ),
        child: dishes.isEmpty
            ? _empty(kit)
            : switch (_p.template) {
                'counter' => _counter(kit, dishes),
                'tasting' => _tasting(kit, dishes),
                'combos' => _combos(kit, dishes),
                'cafe' => _cafe(kit, dishes),
                'market' => _market(kit, dishes),
                _ => _dishbook(kit, dishes),
              },
      );
    },
  );

  Widget _empty(_Kit kit) => _Panel(
    kit: kit,
    children: [
      kit.heading(_heading('The menu')),
      SizedBox(height: kit.gap),
      kit.text('No dishes on the menu yet.', color: kit.look.quiet),
    ],
  );

  // ── Dishbook ───────────────────────────────────────────────────────────────

  Widget _dishbook(_Kit kit, List<BusinessProduct> dishes) {
    final at = _indexIn(dishes);
    final dish = dishes[at];
    void turn(int by) => _show(dishes[(at + by) % dishes.length], by > 0);

    final plate = Column(
      key: ValueKey('eat-plate-${dish.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _cover(kit, dish),
        Padding(
          padding: EdgeInsets.fromLTRB(kit.gap, kit.gap, kit.gap, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              kit.text(dish.name, size: 23, weight: FontWeight.w800),
              ...kit.about(dish),
              SizedBox(height: kit.gap),
              kit.tap(
                key: ValueKey('eat-see-${dish.id}'),
                dishAction: dish,
                onTap: () => widget.onOpen(dish),
                fill: kit.look.tone,
                radius: 14,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: kit.text(
                          'See dish · ${_Kit.price(dish)}',
                          weight: FontWeight.w700,
                          color: kit.look.onTone,
                        ),
                      ),
                      Icon(
                        HugeIconsStroke.arrowRight01,
                        size: 20,
                        color: kit.look.onTone,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );

    return GestureDetector(
      key: _top,
      excludeFromSemantics: true,
      onHorizontalDragEnd: dishes.length < 2
          ? null
          : (drag) {
              final speed = drag.primaryVelocity ?? 0;
              if (speed.abs() > 200) turn(speed < 0 ? 1 : -1);
            },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _turning(plate),
          Padding(
            padding: EdgeInsets.all(kit.gap),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    if (dishes.length > 1)
                      _arrow(
                        kit,
                        'Previous plate',
                        HugeIconsStroke.arrowLeft01,
                        () => turn(-1),
                      ),
                    Expanded(
                      child: Semantics(
                        liveRegion: true,
                        child: kit.text(
                          'Plate ${at + 1} of ${dishes.length}',
                          size: 12,
                          weight: FontWeight.w700,
                          color: kit.look.quiet,
                          align: TextAlign.center,
                        ),
                      ),
                    ),
                    if (dishes.length > 1)
                      _arrow(
                        kit,
                        'Next plate',
                        HugeIconsStroke.arrowRight01,
                        () => turn(1),
                      ),
                  ],
                ),
                if (dishes.length > 2) ...[
                  kit.tap(
                    key: const ValueKey('eat-contents'),
                    onTap: () => setState(() => _contentsOpen = !_contentsOpen),
                    expanded: _contentsOpen,
                    child: Row(
                      children: [
                        Expanded(
                          child: kit.text('Contents', weight: FontWeight.w700),
                        ),
                        Icon(
                          _contentsOpen
                              ? HugeIconsStroke.arrowUp01
                              : HugeIconsStroke.arrowDown01,
                          size: 20,
                          color: kit.look.ink,
                        ),
                      ],
                    ),
                  ),
                  if (_contentsOpen)
                    for (final (i, d) in dishes.indexed)
                      kit.tap(
                        key: ValueKey('eat-page-${d.id}'),
                        selected: d.id == dish.id,
                        onTap: () {
                          _show(d, i >= at);
                          _reveal(_top);
                        },
                        child: _leader(
                          kit,
                          '${i + 1}. ${d.name}',
                          _Kit.price(d),
                          weight: d.id == dish.id
                              ? FontWeight.w800
                              : FontWeight.w500,
                        ),
                      ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The dish's photo with the page's heading on it. The words set the least
  /// height, so large text makes the cover taller instead of spilling.
  Widget _cover(_Kit kit, BusinessProduct dish) => kit.tap(
    key: ValueKey('eat-cover-${dish.id}'),
    onTap: () => widget.onOpen(dish),
    radius: 0,
    child: Stack(
      children: [
        Positioned.fill(
          child: _Photo(dish: dish, kit: kit),
        ),
        Container(
          width: double.infinity,
          constraints: BoxConstraints(
            minHeight: math.min(kit.width / kit.ratio, 560),
          ),
          alignment: Alignment.bottomLeft,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(17, 72, 17, 17),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0, 0.35, 1],
                colors: [
                  Color(0x00000000),
                  Color(0xA6000000),
                  Color(0xE0000000),
                ],
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                kit.tag(widget.storeName, color: Colors.white),
                const SizedBox(height: 4),
                kit.heading(
                  _heading('Kitchen picks'),
                  size: 34,
                  serif: true,
                  color: Colors.white,
                ),
                ...kit.standing(dish, quiet: Colors.white),
              ],
            ),
          ),
        ),
      ],
    ),
  );

  // ── Counter ────────────────────────────────────────────────────────────────

  Widget _counter(_Kit kit, List<BusinessProduct> dishes) {
    final groups = _groups(dishes);
    final open = _openSection(groups);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Panel(
          kit: kit,
          fill: kit.look.wash,
          children: [
            kit.heading(_heading('Order at the counter')),
            ..._tabs(kit, groups.keys, open),
          ],
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: kit.gap),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final dish in groups[open]!) kit.row(dish),
              Padding(
                padding: EdgeInsets.symmetric(vertical: kit.gap),
                child: kit.text(
                  'Select a dish for choices and quantity.',
                  color: kit.look.quiet,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ── Tasting menu ───────────────────────────────────────────────────────────

  Widget _tasting(_Kit kit, List<BusinessProduct> dishes) {
    final digits = math.max(2, '${dishes.length}'.length);
    return Container(
      margin: EdgeInsets.all(kit.gap),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(border: Border.all(color: kit.look.accent)),
      child: Container(
        padding: EdgeInsets.all(kit.gap),
        decoration: BoxDecoration(
          border: Border.all(color: kit.look.accent, width: 0.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            kit.tag(widget.storeName, align: TextAlign.center),
            const SizedBox(height: 8),
            kit.heading(
              _heading('The menu'),
              size: 36,
              serif: true,
              align: TextAlign.center,
            ),
            SizedBox(height: kit.gap),
            for (final (i, dish) in dishes.indexed) ...[
              if (i > 0)
                CustomPaint(
                  size: const Size(double.infinity, 1),
                  painter: _Dashes(kit.look.line),
                ),
              kit.tap(
                key: ValueKey('eat-dish-${dish.id}'),
                dishAction: dish,
                onTap: () => widget.onOpen(dish),
                radius: 0,
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: kit.gap * 0.7),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _leader(
                        kit,
                        '${'${i + 1}'.padLeft(digits, '0')}  ${dish.name}',
                        _Kit.price(dish),
                        serif: true,
                        weight: FontWeight.w700,
                        size: 16,
                      ),
                      ...kit.about(dish),
                      ...kit.standing(dish),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ── Pairings ───────────────────────────────────────────────────────────────

  Widget _combos(_Kit kit, List<BusinessProduct> dishes) {
    final groups = _groups(dishes);
    // The restaurant's own first pick decides what a plate starts with. With
    // no pick, a section called mains does.
    final named = groups.keys
        .where((s) => RegExp(r'\bmains?\b', caseSensitive: false).hasMatch(s))
        .firstOrNull;
    final lead = _p.selection.contains(dishes.first.id)
        ? _sectionOf(dishes.first)
        : named ?? groups.keys.first;
    final mains = groups[lead]!;
    final at = _indexIn(mains);
    final main = mains[at];
    final sides = groups.length > 1
        ? [
            for (final g in groups.entries)
              if (g.key != lead) ...g.value,
          ]
        : [
            for (final d in dishes)
              if (d.id != main.id) d,
          ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Panel(
          kit: kit,
          fill: kit.look.tone,
          children: [
            kit.heading(_heading('Build a plate'), color: kit.look.onTone),
          ],
        ),
        Padding(
          padding: EdgeInsets.all(kit.gap),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: EdgeInsets.all(kit.gap),
                decoration: BoxDecoration(
                  color: kit.look.wash,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    kit.tag(lead == named ? 'Your main' : 'Start with'),
                    _turning(
                      KeyedSubtree(
                        key: ValueKey('eat-main-${main.id}'),
                        child: kit.row(main, ruled: false),
                      ),
                    ),
                    if (mains.length > 1)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: kit.tap(
                          key: const ValueKey('eat-next-main'),
                          onTap: () =>
                              _show(mains[(at + 1) % mains.length], true),
                          radius: 24,
                          border: kit.look.accent,
                          child: _chipBody(
                            kit,
                            'Next · ${at + 1} of ${mains.length}',
                            kit.look.accent,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (sides.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Icon(
                    HugeIconsStroke.add01,
                    size: 24,
                    color: kit.look.accent,
                  ),
                ),
                kit.heading('Pair with', size: 17),
                const SizedBox(height: 4),
                kit.text(
                  'Each item is priced on its own.',
                  size: 12,
                  color: kit.look.quiet,
                ),
                SizedBox(height: kit.gap),
                ..._shelves(kit, sides),
              ],
            ],
          ),
        ),
      ],
    );
  }

  // ── Café ───────────────────────────────────────────────────────────────────

  Widget _cafe(_Kit kit, List<BusinessProduct> dishes) {
    final groups = _groups(dishes);
    final open = _openSection(groups);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Panel(
          kit: kit,
          fill: kit.look.tone,
          children: [
            kit.heading(
              _heading('At the café'),
              size: 36,
              serif: true,
              color: kit.look.onTone,
            ),
            ..._tabs(kit, groups.keys, open, onTone: true),
          ],
        ),
        Padding(
          padding: EdgeInsets.all(kit.gap),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _shelves(kit, groups[open]!, glass: true),
          ),
        ),
      ],
    );
  }

  // ── Market stalls ──────────────────────────────────────────────────────────

  Widget _market(_Kit kit, List<BusinessProduct> dishes) {
    final groups = _groups(dishes);
    _stalls.removeWhere((name, _) => !groups.containsKey(name));
    final card = math.min(
      kit.large ? kit.width * 0.72 : math.max(kit.width * 0.44, 132.0),
      240.0,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Panel(
          kit: kit,
          fill: kit.look.wash,
          children: [
            kit.heading(_heading('The food hall')),
            if (groups.length > 1) ...[
              const SizedBox(height: 8),
              kit.strip([
                for (final name in groups.keys)
                  kit.tap(
                    key: ValueKey('eat-jump-$name'),
                    onTap: () => _reveal(_stalls[name]),
                    radius: 14,
                    border: kit.look.accent,
                    child: _chipBody(kit, name, kit.look.accent),
                  ),
              ]),
            ],
          ],
        ),
        for (final group in groups.entries)
          Padding(
            key: _stalls.putIfAbsent(group.key, GlobalKey.new),
            padding: EdgeInsets.only(top: kit.gap),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CustomPaint(
                  size: const Size(double.infinity, 22),
                  painter: _Awning(kit.look.tone, kit.look.wash),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(kit.gap, 10, kit.gap, 8),
                  child: kit.heading(group.key, size: 19),
                ),
                kit.strip(
                  [
                    for (final dish in group.value)
                      SizedBox(width: card, child: kit.card(dish)),
                  ],
                  padding: EdgeInsets.fromLTRB(kit.gap, 0, kit.gap, kit.gap),
                  gap: kit.gap,
                ),
              ],
            ),
          ),
      ],
    );
  }

  // ── Shared pieces ──────────────────────────────────────────────────────────

  Map<String, List<BusinessProduct>> _groups(List<BusinessProduct> dishes) {
    final out = <String, List<BusinessProduct>>{};
    for (final dish in dishes) {
      out.putIfAbsent(_sectionOf(dish), () => []).add(dish);
    }
    return out;
  }

  String _openSection(Map<String, List<BusinessProduct>> groups) =>
      groups.containsKey(_section) ? _section! : groups.keys.first;

  int _indexIn(List<BusinessProduct> dishes) =>
      math.max(0, dishes.indexWhere((d) => d.id == _dishId));

  void _show(BusinessProduct dish, bool forward) => setState(() {
    _dishId = dish.id;
    _forward = forward;
  });

  void _reveal(GlobalKey? key) {
    final target = key?.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      alignment: 0.12,
      duration: AzMotion.duration(context, MotionTokens.emphasized),
      curve: MotionTokens.enter,
    );
  }

  /// Slides the new page in from the side it was turned from. Still when the
  /// customer asked for less motion.
  Widget _turning(Widget page) {
    if (!AzMotion.of(context).travel) return page;
    return AnimatedSwitcher(
      duration: MotionTokens.standard,
      switchInCurve: MotionTokens.enter,
      switchOutCurve: MotionTokens.exit,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topCenter,
        children: [
          // A page on its way out is a picture only: not tappable, not read.
          for (final old in previous)
            Positioned(
              key: old.key,
              top: 0,
              left: 0,
              right: 0,
              child: IgnorePointer(child: ExcludeSemantics(child: old)),
            ),
          ?current,
        ],
      ),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween(
            begin: Offset(
              child.key == page.key ? (_forward ? 0.08 : -0.08) : 0,
              0,
            ),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
      child: page,
    );
  }

  /// No strip for one section: there is nothing to choose between.
  List<Widget> _tabs(
    _Kit kit,
    Iterable<String> names,
    String open, {
    bool onTone = false,
  }) {
    if (names.length < 2) return const [];
    final fill = onTone ? kit.look.onTone : kit.look.tone;
    final words = onTone ? kit.look.tone : kit.look.onTone;
    final rest = onTone ? kit.look.onTone : kit.look.accent;
    return [
      const SizedBox(height: 10),
      kit.strip([
        for (final name in names)
          kit.tap(
            key: ValueKey('eat-section-$name'),
            onTap: () => setState(() => _section = name),
            selected: name == open,
            fill: name == open ? fill : null,
            border: name == open ? fill : rest,
            radius: 14,
            child: _chipBody(kit, name, name == open ? words : rest),
          ),
      ]),
    ];
  }

  Widget _chipBody(_Kit kit, String label, Color color) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    child: Center(
      widthFactor: 1,
      heightFactor: 1,
      child: kit.text(label, weight: FontWeight.w700, color: color),
    ),
  );

  Widget _arrow(_Kit kit, String label, IconData icon, VoidCallback onTap) =>
      kit.tap(
        key: ValueKey('eat-${label.toLowerCase().replaceAll(' ', '-')}'),
        onTap: onTap,
        label: label,
        radius: 24,
        border: kit.look.accent,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Icon(icon, size: 20, color: kit.look.accent),
        ),
      );

  /// A name and its price. They share a line, or stack for large text.
  Widget _leader(
    _Kit kit,
    String name,
    String price, {
    FontWeight weight = FontWeight.w500,
    bool serif = false,
    double size = 14,
  }) {
    final title = kit.text(name, size: size, weight: weight, serif: serif);
    if (kit.large) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          title,
          kit.text(price, color: kit.look.accent),
        ],
      );
    }
    return Row(
      children: [
        Expanded(flex: 3, child: title),
        const SizedBox(width: 10),
        Expanded(
          flex: 2,
          child: kit.text(
            price,
            weight: FontWeight.w600,
            color: kit.look.accent,
            align: TextAlign.end,
          ),
        ),
      ],
    );
  }

  /// Photo cards in rows as tall as their words. [glass] stands each row on
  /// a shelf.
  List<Widget> _shelves(
    _Kit kit,
    List<BusinessProduct> dishes, {
    bool glass = false,
  }) {
    final columns = kit.large || kit.width < 250
        ? 1
        : (kit.width / 210).floor().clamp(2, 4);
    return [
      for (var start = 0; start < dishes.length; start += columns) ...[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = start; i < start + columns; i++) ...[
              if (i > start) SizedBox(width: kit.gap),
              Expanded(
                child: i < dishes.length
                    ? kit.card(dishes[i])
                    : const SizedBox.shrink(),
              ),
            ],
          ],
        ),
        if (glass)
          Container(
            height: 5,
            margin: const EdgeInsets.only(top: 6),
            decoration: BoxDecoration(
              color: kit.look.wash,
              border: Border(top: BorderSide(color: kit.look.accent)),
            ),
          ),
        SizedBox(height: kit.gap),
      ],
    ];
  }
}

// ── Colours ──────────────────────────────────────────────────────────────────

/// One palette worked out for the paper it sits on. Every pair used for words
/// is at least 4.5:1, whatever colour the restaurant chose.
class _Look {
  final Color paper, ink, quiet, line, tone, onTone, wash, accent;

  const _Look({
    required this.paper,
    required this.ink,
    required this.quiet,
    required this.line,
    required this.tone,
    required this.onTone,
    required this.wash,
    required this.accent,
  });

  factory _Look.of(String palette, Color brand, {required bool dark}) {
    final (base, light) = switch (palette) {
      'ink' => (const Color(0xFF202330), const Color(0xFFE4E4EB)),
      'clay' => (const Color(0xFF883619), const Color(0xFFFAE4CF)),
      'forest' => (const Color(0xFF12483C), const Color(0xFFDFEDE6)),
      'plum' => (const Color(0xFF64234D), const Color(0xFFF5E3ED)),
      'ocean' => (const Color(0xFF174C72), const Color(0xFFE2EDF5)),
      _ => (
        brand.withValues(alpha: 1),
        Color.alphaBlend(brand.withValues(alpha: 0.14), Colors.white),
      ),
    };
    final paper = dark ? const Color(0xFF17191C) : const Color(0xFFFAF9F6);
    final ink = dark ? const Color(0xFFF2F1EC) : const Color(0xFF20231F);
    final far = dark ? Colors.white : Colors.black;
    final wash = dark
        ? Color.alphaBlend(
            base.withValues(alpha: 0.22),
            const Color(0xFF22252A),
          )
        : light;
    final tone = _apart(base, [paper], 1.6, far);
    return _Look(
      paper: paper,
      ink: ink,
      quiet: _apart(
        dark ? const Color(0xFFB4B7B0) : const Color(0xFF5A5D57),
        [paper, wash],
        4.5,
        ink,
      ),
      line: ink.withValues(alpha: 0.22),
      tone: tone,
      onTone: _ratio(Colors.white, tone) >= _ratio(Colors.black, tone)
          ? Colors.white
          : Colors.black,
      wash: wash,
      accent: _apart(base, [paper, wash], 4.5, far),
    );
  }

  static double _ratio(Color a, Color b) {
    final x = a.computeLuminance(), y = b.computeLuminance();
    return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
  }

  /// [color] moved toward [far] only as far as [least] contrast needs.
  static Color _apart(Color color, List<Color> on, double least, Color far) {
    for (var step = 0; step < 20; step++) {
      final now = Color.lerp(color, far, step / 20)!;
      if (on.every((c) => _ratio(now, c) >= least)) return now;
    }
    return far;
  }
}

// ── Building blocks ──────────────────────────────────────────────────────────

/// The words, taps and dish pieces every layout is made from.
class _Kit {
  final _Look look;
  final double width, gap, ratio;
  final bool large, descriptions;
  final Map<String, String> unavailable;
  final ValueChanged<BusinessProduct> onOpen;
  final Widget Function(BusinessProduct)? actionFor;

  const _Kit({
    required this.look,
    required this.width,
    required this.large,
    required this.gap,
    required this.ratio,
    required this.descriptions,
    required this.unavailable,
    required this.actionFor,
    required this.onOpen,
  });

  static String price(BusinessProduct dish) =>
      StorePrice.of(dish).label(from: dish.hasOptions);

  /// Why [dish] cannot be ordered now, or null when it can.
  String? reason(BusinessProduct dish) {
    final given = unavailable[dish.id]?.trim() ?? '';
    if (given.isNotEmpty) return given;
    if (!dish.soldOut && !dish.stock.soldOut) return null;
    final note = dish.stock.shelfNote;
    return dish.stock.soldOut && note != null && note != 'Sold out'
        ? 'Sold out · $note'
        : 'Sold out';
  }

  Widget text(
    String words, {
    double size = 14,
    FontWeight weight = FontWeight.w400,
    Color? color,
    bool serif = false,
    TextAlign? align,
  }) => Text(
    words,
    textAlign: align,
    style: TextStyle(
      fontSize: size,
      fontWeight: weight,
      color: color ?? look.ink,
      height: size > 22 ? 1.1 : 1.35,
      fontFamily: serif ? 'Georgia' : null,
      fontFamilyFallback: serif ? const ['Noto Serif', 'serif'] : null,
    ),
  );

  Widget heading(
    String words, {
    double size = 23,
    bool serif = false,
    Color? color,
    TextAlign? align,
  }) => Semantics(
    header: true,
    child: text(
      words,
      size: size,
      serif: serif,
      color: color,
      align: align,
      weight: serif ? FontWeight.w400 : FontWeight.w800,
    ),
  );

  Widget tag(String words, {Color? color, TextAlign? align}) => text(
    words,
    size: 12,
    weight: FontWeight.w700,
    color: color ?? look.quiet,
    align: align,
  );

  /// The dish's own description, when the restaurant shows them.
  List<Widget> about(BusinessProduct dish) {
    final words = dish.description?.trim() ?? '';
    if (!descriptions || words.isEmpty) return const [];
    return [
      const SizedBox(height: 4),
      text(words, size: 13, color: look.quiet),
    ];
  }

  /// What the customer should know before opening the dish.
  List<Widget> standing(BusinessProduct dish, {Color? quiet}) {
    final why = reason(dish);
    return [
      if (why != null) ...[
        const SizedBox(height: 4),
        text(
          why,
          size: 12,
          weight: FontWeight.w700,
          color: quiet ?? look.quiet,
        ),
      ] else if (dish.stock.shelfNote != null) ...[
        const SizedBox(height: 4),
        StockNote(stock: dish.stock, quietColor: quiet ?? look.quiet),
      ],
      if (dish.hasOptions && why == null) ...[
        const SizedBox(height: 4),
        text('Choices available', size: 12, color: quiet ?? look.quiet),
      ],
    ];
  }

  /// One button: a single spoken item, at least 48 by 48.
  Widget tap({
    Key? key,
    BusinessProduct? dishAction,
    required VoidCallback onTap,
    required Widget child,
    double radius = 12,
    Color? fill,
    Color? border,
    bool? selected,
    bool? expanded,
    String? label,
  }) {
    final details = MergeSemantics(
      key: key,
      child: Semantics(
        button: true,
        selected: selected,
        expanded: expanded,
        label: label,
        child: Material(
          color: fill ?? Colors.transparent,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius),
            side: border == null ? BorderSide.none : BorderSide(color: border),
          ),
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              child: child,
            ),
          ),
        ),
      ),
    );

    if (dishAction == null || actionFor == null || reason(dishAction) != null) {
      return details;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        details,
        TextButtonTheme(
          data: TextButtonThemeData(
            style: TextButton.styleFrom(
              foregroundColor: look.accent,
              minimumSize: const Size(48, 48),
            ),
          ),
          child: DefaultTextStyle.merge(
            style: TextStyle(color: look.accent),
            child: actionFor!(dishAction),
          ),
        ),
      ],
    );
  }

  /// A sideways strip as tall as its tallest child.
  Widget strip(
    List<Widget> children, {
    EdgeInsets padding = EdgeInsets.zero,
    double gap = 8,
  }) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: padding,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, child) in children.indexed) ...[
          if (i > 0) SizedBox(width: gap),
          child,
        ],
      ],
    ),
  );

  Widget card(BusinessProduct dish) => tap(
    key: ValueKey('eat-dish-${dish.id}'),
    dishAction: dish,
    onTap: () => onOpen(dish),
    radius: 14,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: AspectRatio(
            aspectRatio: ratio,
            child: _Photo(dish: dish, kit: this),
          ),
        ),
        const SizedBox(height: 6),
        text(dish.name, weight: FontWeight.w700),
        ...about(dish),
        const SizedBox(height: 4),
        text(
          price(dish),
          size: 13,
          weight: FontWeight.w600,
          color: look.accent,
        ),
        ...standing(dish),
      ],
    ),
  );

  Widget row(BusinessProduct dish, {bool ruled = true}) {
    final cost = text(
      price(dish),
      size: 13,
      weight: FontWeight.w600,
      color: look.accent,
      align: large ? TextAlign.start : TextAlign.end,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        border: ruled ? Border(bottom: BorderSide(color: look.line)) : null,
      ),
      child: tap(
        key: ValueKey('eat-dish-${dish.id}'),
        dishAction: dish,
        onTap: () => onOpen(dish),
        radius: 0,
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: gap),
          child: Row(
            children: [
              SizedBox(
                width: (width * 0.23).clamp(56.0, 104.0),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: AspectRatio(
                    aspectRatio: ratio,
                    child: _Photo(dish: dish, kit: this),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    text(dish.name, size: 15, weight: FontWeight.w700),
                    ...about(dish),
                    if (large) ...[const SizedBox(height: 4), cost],
                    ...standing(dish),
                  ],
                ),
              ),
              if (!large) ...[
                const SizedBox(width: 8),
                Expanded(flex: 2, child: cost),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The dish's photo filling its box, or a plate on the palette's wash when
/// there is none. The name beside it is what gets read out.
class _Photo extends StatelessWidget {
  final BusinessProduct dish;
  final _Kit kit;

  const _Photo({required this.dish, required this.kit});

  @override
  Widget build(BuildContext context) {
    final blank = ColoredBox(
      color: kit.look.wash,
      child: Center(
        child: Icon(HugeIconsStroke.dish01, size: 28, color: kit.look.accent),
      ),
    );
    final photo = eatPhotoOf(dish);
    final url = photo.url?.trim() ?? '';
    return ExcludeSemantics(
      child: SizedBox.expand(
        child: Opacity(
          opacity: kit.reason(dish) == null ? 1 : 0.5,
          child: url.isEmpty
              ? blank
              : AzamanNetworkImage(
                  imageUrl: url,
                  fit: photo.cutout ? BoxFit.contain : BoxFit.cover,
                  placeholder: (_, _) => ColoredBox(color: kit.look.wash),
                  errorWidget: (_, _, _) => blank,
                ),
        ),
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  final _Kit kit;
  final Color? fill;
  final List<Widget> children;

  const _Panel({required this.kit, required this.children, this.fill});

  @override
  Widget build(BuildContext context) => Container(
    color: fill,
    padding: EdgeInsets.all(kit.gap),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

class _Dashes extends CustomPainter {
  final Color color;

  const _Dashes(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (var x = 0.0; x < size.width; x += 7) {
      canvas.drawRect(Rect.fromLTWH(x, 0, 4, 1), paint);
    }
  }

  @override
  bool shouldRepaint(_Dashes old) => old.color != color;
}

/// A stall's striped awning with a scalloped edge.
class _Awning extends CustomPainter {
  final Color first, second;

  const _Awning(this.first, this.second);

  @override
  void paint(Canvas canvas, Size size) {
    final stripes = math.max(1, (size.width / 26).round());
    final wide = size.width / stripes;
    final drop = size.height * 0.45;
    for (var i = 0; i < stripes; i++) {
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(i * wide, 0, wide, size.height),
          bottomLeft: Radius.elliptical(wide / 2, drop),
          bottomRight: Radius.elliptical(wide / 2, drop),
        ),
        Paint()..color = i.isEven ? first : second,
      );
    }
  }

  @override
  bool shouldRepaint(_Awning old) => old.first != first || old.second != second;
}
