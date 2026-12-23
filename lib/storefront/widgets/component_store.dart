import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_dish_photo.dart'
    show eatPhotoOf;
import 'package:azaman/marketplace/store_price.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import '../models/store_presentation.dart';

/// A published arrangement of the current catalogue. Callers supply only
/// active, ordered entries, and retain ownership of every buying action.
class ComponentStore extends StatefulWidget {
  static Color background(StoreComponents style) => switch (style['body']) {
    'midnight' => const Color(0xff161716),
    'cream' => const Color(0xfffff6e7),
    _ => Colors.white,
  };
  const ComponentStore({
    super.key,
    required this.design,
    required this.products,
    required this.name,
    required this.category,
    required this.onOpen,
    required this.eat,
    this.onCart,
    this.branch,
    this.componentBrand,
    this.unavailable = const {},
    this.actionFor,
    this.ordering,
  });
  final StorePresentation design;
  final List<BusinessProduct> products;
  final String name;
  final String? branch;
  final Color? componentBrand;
  final String? Function(BusinessProduct) category;
  final ValueChanged<BusinessProduct> onOpen;
  final bool eat;
  final VoidCallback? onCart;
  final Map<String, String> unavailable;
  final Widget? ordering;
  final Widget Function(BusinessProduct)? actionFor;
  @override
  State<ComponentStore> createState() => _ComponentStoreState();
}

class _ComponentStoreState extends State<ComponentStore> {
  String? section;
  String? search;
  int limit = 18;
  StoreComponents get style => widget.design.components!;
  static const black = Color(0xff171914);
  Color get ink => style['body'] == 'midnight' ? Colors.white : black;
  Color get paper => ComponentStore.background(style);
  Color get quiet => ink.withValues(alpha: .75);
  Color get accent {
    final tone = switch (widget.design.palette) {
      'ink' => const Color(0xff202330),
      'clay' => const Color(0xff883619),
      'forest' => const Color(0xff12483c),
      'plum' => const Color(0xff64234d),
      'ocean' => const Color(0xff174c72),
      _ => widget.componentBrand,
    };
    if (tone == null) {
      return widget.eat ? const Color(0xffffcc57) : const Color(0xffafd4ff);
    }
    return Color.lerp(tone, Colors.white, .65)!;
  }

  Widget text(
    String value,
    double size, {
    Color? color,
    FontWeight weight = FontWeight.w600,
    int? lines,
    bool title = false,
  }) {
    final serif = title && style['type'] == 'editorial',
        bold = title && style['type'] == 'bold';
    return Text(
      bold ? value.toUpperCase() : value,
      maxLines: lines,
      overflow: lines == null ? null : TextOverflow.ellipsis,
      style: TextStyle(
        color: color ?? ink,
        fontFamily: serif
            ? 'DMSerifDisplay'
            : bold
            ? 'Anton'
            : 'Inter',
        fontFamilyFallback: serif ? const ['serif'] : null,
        fontWeight: bold || serif ? FontWeight.w400 : weight,
        fontSize: size,
        height: 1.15,
        letterSpacing: bold ? .2 : -.25,
      ),
    );
  }

  Widget photo(BusinessProduct p, {double radius = 16}) {
    final info = eatPhotoOf(p);
    final blank = ColoredBox(
      color: Color.alphaBlend(ink.withValues(alpha: .07), paper),
      child: Center(child: Icon(HugeIconsStroke.image01, color: quiet)),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: info.url == null
          ? blank
          : ColoredBox(
              color: paper,
              child: AzamanNetworkImage(
                imageUrl: info.url,
                fit: info.cutout || widget.design.styling?.photo == 'whole'
                    ? BoxFit.contain
                    : BoxFit.cover,
                placeholder: (_, _) => blank,
                errorWidget: (_, _, _) => blank,
              ),
            ),
    );
  }

  Widget control(
    String label,
    IconData stroke,
    IconData solid,
    VoidCallback tap,
    Color fill,
  ) => IconButton(
    tooltip: label,
    onPressed: tap,
    style: IconButton.styleFrom(
      minimumSize: const Size.square(48),
      padding: EdgeInsets.zero,
    ),
    icon: Container(
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: style['icons'] == 'colour' ? fill : null,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Icon(
        style['icons'] == 'solid' ? solid : stroke,
        size: 21,
        color: style['icons'] == 'colour' ? black : ink,
      ),
    ),
  );
  Widget header() {
    final center = style['header'] == 'centered';
    final heading = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: center
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        text(
          widget.name,
          center ? 21 : 18,
          weight: FontWeight.w800,
          title: center,
        ),
        if (style['header'] == 'split')
          text(
            widget.branch?.trim().isNotEmpty == true
                ? widget.branch!
                : widget.eat
                ? 'Menu'
                : 'Shop',
            13,
            color: quiet,
          ),
      ],
    );
    final find = control(
      search == null ? 'Search products' : 'Close search',
      search == null ? HugeIconsStroke.search01 : HugeIconsStroke.cancel01,
      search == null ? HugeIconsSolid.search01 : HugeIconsSolid.cancel01,
      () => setState(() {
        search = search == null ? '' : null;
        section = null;
        limit = 18;
      }),
      const Color(0xffcbe8ce),
    );
    return Padding(
      key: const Key('components-header'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(
        children: [
          if (center) find else const SizedBox(width: 6),
          Expanded(child: heading),
          if (!center) find,
          if (widget.onCart != null)
            control(
              'Open cart',
              HugeIconsStroke.shoppingBag01,
              HugeIconsSolid.shoppingBag01,
              widget.onCart!,
              const Color(0xffffaa8c),
            ),
        ],
      ),
    );
  }

  Widget banner(double width) {
    final lead = widget.products.first;
    final headline = widget.design.heading.trim().isEmpty
        ? lead.name
        : widget.design.heading.trim();
    final poster = style['banner'] == 'poster',
        collage = style['banner'] == 'collage';
    final tall = MediaQuery.textScalerOf(context).scale(16) > 21 || width < 350;
    final label = widget.eat ? 'View dish' : 'View item';
    final feature = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        text(
          headline,
          poster ? 39 : 29,
          color: collage ? black : Colors.white,
          weight: FontWeight.w800,
          title: true,
          lines: 3,
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 15),
          decoration: BoxDecoration(
            color: collage ? black : accent,
            borderRadius: BorderRadius.circular(50),
          ),
          child: text('$label  →', 14, color: collage ? Colors.white : black),
        ),
      ],
    );
    final stack = Stack(
      children: [
        if (!collage) Positioned.fill(child: photo(lead, radius: 0)),
        if (!collage)
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: poster ? Alignment.bottomCenter : Alignment.centerLeft,
                  end: poster ? Alignment.topCenter : Alignment.centerRight,
                  colors: const [
                    Color(0xf5100c08),
                    Color(0x99100c08),
                    Color(0x33100c08),
                  ],
                ),
              ),
            ),
          ),
        if (collage)
          Positioned(
            right: 0,
            top: 18,
            width: tall ? width : width * .52,
            height: 146,
            child: Stack(
              alignment: Alignment.center,
              children: [
                for (final i in [1, 2, 0])
                  if (widget.products.length > i)
                    Align(
                      alignment: [
                        Alignment.center,
                        Alignment.centerLeft,
                        Alignment.centerRight,
                      ][i],
                      child: Transform.rotate(
                        angle: [-.04, -.15, .17][i],
                        child: Container(
                          width: math.min(108, width * .27),
                          height: 119,
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(17),
                          ),
                          child: photo(widget.products[i], radius: 14),
                        ),
                      ),
                    ),
              ],
            ),
          ),
        Container(
          constraints: BoxConstraints(
            minHeight: poster
                ? 350
                : collage
                ? 200
                : 176,
          ),
          padding: EdgeInsets.fromLTRB(
            18,
            tall && collage ? 176 : 20,
            collage && !tall ? width * .52 : 20,
            36,
          ),
          alignment: poster ? Alignment.bottomLeft : Alignment.centerLeft,
          child: feature,
        ),
      ],
    );
    return Semantics(
      button: true,
      label: '$label, ${lead.name}',
      excludeSemantics: true,
      child: InkWell(
        key: const Key('components-banner'),
        onTap: () => widget.onOpen(lead),
        child: ClipPath(
          clipper: _Edge(style['edge']),
          child: ColoredBox(color: accent, child: stack),
        ),
      ),
    );
  }

  Widget categories(Map<String, BusinessProduct> groups, String? current) {
    final chips = style['categories'] == 'chips';
    return SingleChildScrollView(
      key: const Key('components-categories'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 14, 6, 8),
      child: Row(
        children: [
          for (final key in <String?>[null, ...groups.keys])
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Semantics(
                button: true,
                selected: key == current,
                child: InkWell(
                  onTap: () => setState(() {
                    section = key;
                    limit = 18;
                  }),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        constraints: const BoxConstraints(
                          minHeight: 48,
                          minWidth: 48,
                        ),
                        alignment: Alignment.center,
                        padding: EdgeInsets.all(chips ? 14 : 3),
                        decoration: BoxDecoration(
                          color: current == key
                              ? accent
                              : ink.withValues(alpha: .07),
                          borderRadius: BorderRadius.circular(
                            style['categories'] == 'tiles' ? 17 : 60,
                          ),
                        ),
                        child: chips
                            ? text(
                                key ?? 'All',
                                14,
                                color: current == key ? black : ink,
                              )
                            : SizedBox(
                                width: style['categories'] == 'tiles' ? 72 : 54,
                                height: 54,
                                child: key == null
                                    ? Icon(
                                        widget.eat
                                            ? HugeIconsStroke.restaurant01
                                            : HugeIconsStroke.store01,
                                        size: 26,
                                        color: current == null ? black : ink,
                                      )
                                    : photo(
                                        groups[key]!,
                                        radius: style['categories'] == 'tiles'
                                            ? 14
                                            : 50,
                                      ),
                              ),
                      ),
                      if (!chips)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 130),
                            child: text(key ?? 'All', 13, lines: 2),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget card(BusinessProduct p, double width, bool rows) {
    final reason =
        widget.unavailable[p.id] ??
        (p.soldOut || p.stock.soldOut ? 'Sold out' : null);
    final price = cataloguePriceLabel(p);
    final bar = style['action'] == 'bar';
    final visual = Opacity(opacity: reason == null ? 1 : .55, child: photo(p));
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        text(p.name, 16, weight: FontWeight.w700),
        if (widget.design.showDescription &&
            p.description?.trim().isNotEmpty == true)
          text(p.description!, 13, color: quiet, lines: 2),
        if (reason != null || p.stock.shelfNote != null)
          text(reason ?? p.stock.shelfNote!, 13, color: quiet),
        const SizedBox(height: 6),
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (!bar) text(price, 15),
              Container(
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(bar ? 12 : 48),
                ),
                padding: const EdgeInsets.all(10),
                child: bar
                    ? Row(
                        children: [
                          Expanded(child: text(price, 15, color: black)),
                          const Icon(
                            HugeIconsStroke.arrowRight01,
                            color: black,
                            size: 20,
                          ),
                        ],
                      )
                    : style['action'] == 'pill'
                    ? text('View', 14, color: black)
                    : const Icon(
                        HugeIconsStroke.arrowRight01,
                        color: black,
                        size: 20,
                      ),
              ),
            ],
          ),
        ),
        if (reason == null && widget.actionFor != null)
          TextButtonTheme(
            data: TextButtonThemeData(
              style: TextButton.styleFrom(
                foregroundColor: ink,
                minimumSize: const Size(48, 48),
              ),
            ),
            child: widget.actionFor!(p),
          ),
      ],
    );
    return SizedBox(
      width: width,
      child: InkWell(
        key: ValueKey('component-item-${p.id}'),
        onTap: () => widget.onOpen(p),
        child: rows
            ? Row(
                children: [
                  SizedBox.square(dimension: 82, child: visual),
                  const SizedBox(width: 12),
                  Expanded(child: details),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  AspectRatio(aspectRatio: 1.14, child: visual),
                  const SizedBox(height: 8),
                  details,
                ],
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final groups = <String, BusinessProduct>{};
    for (final item in widget.products) {
      final key = widget.category(item)?.trim();
      if (key != null &&
          key.isNotEmpty &&
          key != 'RETAIL' &&
          key != 'FOOD_BEVERAGE') {
        groups.putIfAbsent(key, () => item);
      }
    }
    final current = groups.containsKey(section) ? section : null;
    final query = search?.trim().toLowerCase() ?? '';
    final results = widget.products
        .where(
          (p) =>
              (current == null || widget.category(p)?.trim() == current) &&
              p.name.toLowerCase().contains(query),
        )
        .toList();
    return Material(
      color: paper,
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth - 32;
          final large = MediaQuery.textScalerOf(context).scale(16) > 22;
          final rows = style['cards'] == 'rows' || large || width < 275;
          final shelf = !rows && style['cards'] == 'shelf';
          final count = rows ? 1 : math.max(2, (width / 170).floor());
          final tile = shelf ? 160.0 : (width - 12 * (count - 1)) / count;
          final entries = [
            for (final p in results.take(limit)) card(p, tile, rows),
          ];
          final more = TextButton(
            onPressed: () => setState(() => limit += 18),
            style: TextButton.styleFrom(
              foregroundColor: ink,
              minimumSize: const Size(100, 48),
            ),
            child: const Text('Show more'),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              header(),
              if (search != null)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: TextField(
                    autofocus: true,
                    style: TextStyle(color: ink),
                    decoration: InputDecoration(
                      hintText: 'Search products',
                      hintStyle: TextStyle(color: quiet),
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (v) => setState(() {
                      search = v;
                      limit = 18;
                    }),
                  ),
                )
              else if (style['banner'] != 'none' && widget.products.isNotEmpty)
                banner(box.maxWidth),
              if (widget.ordering != null) widget.ordering!,
              if (groups.isNotEmpty &&
                  (groups.length > 1 || groups.keys.single != "More"))
                categories(groups, current),
              Padding(
                key: const Key('components-title'),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: text(
                  current ??
                      (query.isNotEmpty
                          ? 'Search results'
                          : widget.eat
                          ? 'Menu'
                          : 'The collection'),
                  style['type'] == 'bold'
                      ? 30
                      : style['type'] == 'editorial'
                      ? 25
                      : 23,
                  title: true,
                  weight: FontWeight.w800,
                ),
              ),
              if (entries.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: text('No matching items', 16),
                ),
              Padding(
                key: const Key('components-cards'),
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: shelf
                    ? SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final e in entries)
                              Padding(
                                padding: const EdgeInsets.only(right: 12),
                                child: e,
                              ),
                            if (limit < results.length) more,
                          ],
                        ),
                      )
                    : Wrap(spacing: 12, runSpacing: 16, children: entries),
              ),
              if (!shelf && limit < results.length) more,
            ],
          );
        },
      ),
    );
  }
}

class _Edge extends CustomClipper<Path> {
  const _Edge(this.kind);
  final String kind;
  @override
  Path getClip(Size size) {
    final w = size.width, h = size.height;
    if (kind == 'wave') {
      return Path()
        ..lineTo(0, h - 14)
        ..quadraticBezierTo(w * .24, h + 10, w * .5, h - 14)
        ..quadraticBezierTo(w * .75, h - 38, w, h - 14)
        ..lineTo(w, 0)
        ..close();
    }
    return Path()..addRRect(
      BorderRadius.vertical(
        bottom: Radius.circular(kind == 'round' ? 36 : 0),
      ).toRRect(Offset.zero & size),
    );
  }

  @override
  bool shouldReclip(_Edge old) => kind != old.kind;
}
