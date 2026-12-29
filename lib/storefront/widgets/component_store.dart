import 'package:azaman/widgets/marketplace/product_banner.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_dish_photo.dart'
    show eatPhotoOf;
import 'package:azaman/marketplace/store_price.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/store_offer.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/glass/az_glass.dart' show AzArtworkBlur;
import '../models/store_presentation.dart';

/// A published arrangement of the current catalogue. Callers supply only
/// active, ordered entries, and retain ownership of every buying action.
class ComponentStore extends StatefulWidget {
  static Color background(StoreComponents style) =>
      style.sections?.paper != null
      ? Color(style.sections!.paper!)
      : switch (style['body']) {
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
  Color contrast(Color c) => c.computeLuminance() > .21 ? black : Colors.white;
  Color get ink => contrast(paper);
  Color get paper => ComponentStore.background(style);
  Color get quiet => ink.withValues(alpha: .75);
  Color get accent {
    final custom = style.sections?.accent;
    if (custom != null) {
      final c = Color(custom);
      return contrast(c) == black ? c : Color.lerp(c, Colors.white, .65)!;
    }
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
        color: style.sections?.iconFill != null
            ? Color(style.sections!.iconFill!)
            : style['icons'] == 'colour'
            ? fill
            : null,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Icon(
        style['icons'] == 'solid' ? solid : stroke,
        size: 21,
        color: style.sections?.iconFill != null
            ? contrast(Color(style.sections!.iconFill!))
            : style['icons'] == 'colour'
            ? black
            : ink,
      ),
    ),
  );
  Widget header() {
    final center = style['header'] == 'centered';
    final head = style.sections?.forms['masthead'];
    final nav = style.sections?.forms['navigation'];
    final separate = nav == 'strip' || nav == 'dock';
    final heading = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: center
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        text(
          widget.name,
          head == 'poster'
              ? 34
              : center
              ? 21
              : 18,
          weight: FontWeight.w800,
          title: center || head == 'poster',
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
    void toggleSearch() => setState(() {
      search = search == null ? '' : null;
      section = null;
      limit = 18;
    });
    final find = control(
      search == null ? 'Search products' : 'Close search',
      search == null ? HugeIconsStroke.search01 : HugeIconsStroke.cancel01,
      search == null ? HugeIconsSolid.search01 : HugeIconsSolid.cancel01,
      toggleSearch,
      const Color(0xffcbe8ce),
    );
    final bag = widget.onCart == null
        ? null
        : control(
            'Open cart',
            HugeIconsStroke.shoppingBag01,
            HugeIconsSolid.shoppingBag01,
            widget.onCart!,
            const Color(0xffffaa8c),
          );
    if (separate) {
      return Padding(
        key: const Key('components-header'),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          crossAxisAlignment: center
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.start,
          children: [
            heading,
            const SizedBox(height: 8),
            DecoratedBox(
              decoration: BoxDecoration(
                color: nav == 'dock' ? ink.withValues(alpha: .08) : null,
                border: head == 'rule' || nav == 'strip'
                    ? Border.all(color: ink)
                    : null,
                borderRadius: BorderRadius.circular(nav == 'dock' ? 32 : 8),
              ),
              child: Row(
                children: [
                  find,
                  Expanded(
                    child: InkWell(
                      onTap: toggleSearch,
                      child: Container(
                        alignment: Alignment.centerLeft,
                        constraints: const BoxConstraints(minHeight: 48),
                        child: text(
                          search == null ? 'Search products' : 'Close search',
                          14,
                        ),
                      ),
                    ),
                  ),
                  if (bag != null) bag,
                ],
              ),
            ),
          ],
        ),
      );
    }
    return Container(
      decoration: head == 'rule'
          ? BoxDecoration(
              border: Border(bottom: BorderSide(color: ink)),
            )
          : null,
      key: const Key('components-header'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(
        children: [
          if (center) find else const SizedBox(width: 6),
          Expanded(child: heading),
          if (!center) find,
          if (bag != null) bag,
        ],
      ),
    );
  }

  Widget banner(double width) {
    final mode = style.sections?.forms['hero'];
    if (mode == 'stories' || mode == 'pair') {
      final pair = mode == 'pair';
      final items = widget.products.take(pair ? 2 : 8);
      final side = pair ? (width - 44) / 2 : 110.0;
      return SingleChildScrollView(
        key: const Key('components-banner'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, p) in items.indexed)
              Padding(
                padding: EdgeInsets.only(left: i == 0 ? 0 : 12),
                child: SizedBox(
                  width: side,
                  child: Material(
                    color: i.isEven ? accent : ink.withValues(alpha: .08),
                    clipBehavior: Clip.antiAlias,
                    borderRadius: BorderRadius.circular(20),
                    child: InkWell(
                      onTap: () => widget.onOpen(p),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            height: pair ? 154 : 112,
                            child: photo(p, radius: 0),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(10),
                            child: text(
                              p.name,
                              pair ? 18 : 14,
                              color: i.isEven ? black : ink,
                              lines: 2,
                              weight: FontWeight.w700,
                            ),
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
    final flow = style.sections?.flow ?? 'rail';
    if (flow == 'capsules') {
      return Padding(
        key: const Key('components-categories'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Column(
          children: [
            for (final key in <String?>[null, ...groups.keys])
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Semantics(
                  button: true,
                  selected: key == current,
                  child: Material(
                    color: key == current ? accent : ink.withValues(alpha: .07),
                    borderRadius: BorderRadius.circular(60),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => setState(() {
                        section = key;
                        limit = 18;
                      }),
                      child: Row(
                        children: [
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(20, 12, 8, 12),
                              child: text(
                                key ?? 'All',
                                17,
                                weight: FontWeight.w700,
                                color: key == current ? black : ink,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 106,
                            height: 72,
                            child: key == null
                                ? Icon(
                                    widget.eat
                                        ? HugeIconsStroke.restaurant01
                                        : HugeIconsStroke.store01,
                                    color: current == null ? black : ink,
                                  )
                                : categoryPhoto(key, groups[key]!, 36),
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
    final plain = flow == 'text';
    final chips = plain || style['categories'] == 'chips';
    final options = <Widget>[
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
                    alignment: flow == "wrap"
                        ? null
                        : flow == "list" && chips
                        ? Alignment.centerLeft
                        : Alignment.center,
                    padding: EdgeInsets.all(chips ? 14 : 3),
                    decoration: BoxDecoration(
                      color: plain
                          ? Colors.transparent
                          : current == key
                          ? accent
                          : ink.withValues(alpha: .07),
                      borderRadius: BorderRadius.circular(
                        style['categories'] == 'tiles' ? 17 : 60,
                      ),
                    ),
                    child: chips
                        ? Align(
                            widthFactor: 1,
                            child: text(
                              key ?? 'All',
                              14,
                              color: !plain && current == key ? black : ink,
                              weight: plain && current == key
                                  ? FontWeight.w900
                                  : FontWeight.w600,
                            ),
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
                                : categoryPhoto(
                                    key,
                                    groups[key]!,
                                    style['categories'] == 'tiles' ? 14 : 50,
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
    ];
    const pad = EdgeInsets.fromLTRB(16, 14, 6, 8);
    const key = Key('components-categories');
    if (flow == 'wrap' || flow == 'list') {
      return Padding(
        key: key,
        padding: pad,
        child: flow == 'wrap'
            ? Wrap(runSpacing: 10, children: options)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final option in options)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: option,
                    ),
                ],
              ),
      );
    }
    return SingleChildScrollView(
      key: key,
      scrollDirection: Axis.horizontal,
      padding: pad,
      child: Row(children: options),
    );
  }

  Widget artLayer(
    Map<String, dynamic> a,
    BusinessProduct p,
    BoxConstraints box,
  ) {
    final side = box.maxWidth * (a['size'] as int) / 100;
    final blur = (a['blur'] as int).toDouble();
    Widget child = a['image'] != null
        ? AzamanNetworkImage(
            imageUrl: a['image'],
            fit: BoxFit.cover,
            placeholder: (_, _) => const SizedBox.shrink(),
            errorWidget: (_, _, _) => photo(p, radius: 0),
          )
        : a['text'] != null
        ? Center(
            child: Text(
              a['text'],
              textAlign: TextAlign.center,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: switch (a['face']) {
                  'poster' => 'Anton',
                  'serif' => 'DMSerifDisplay',
                  _ => 'Inter',
                },
                fontWeight: a['face'] == 'sans'
                    ? FontWeight.w700
                    : FontWeight.w400,
                fontSize: side * .14,
                height: 1.1,
                color: Color(StoreSections.rgb(a['ink'])!),
              ),
            ),
          )
        : a['sticker'] == null
        ? photo(p, radius: 0)
        : Image.asset(
            "assets/studio/fluent-v1/${a['sticker']}.png",
            fit: BoxFit.contain,
            excludeFromSemantics: true,
          );
    if (blur > 0) {
      child = AzArtworkBlur(sigma: blur, child: child);
    }
    return Positioned(
      left: box.maxWidth * (a['x'] as int) / 100 - side / 2,
      top: box.maxHeight * (a['y'] as int) / 100 - side / 2,
      width: side,
      height: side,
      child: Transform.rotate(
        angle: (a['rotation'] ?? 0) * math.pi / 180,
        child: Opacity(opacity: (a['opacity'] as int) / 100, child: child),
      ),
    );
  }

  Widget categoryPhoto(String key, BusinessProduct fallback, double radius) {
    final a = style.sections?.categoryArt[key];
    if (a == null) return photo(fallback, radius: radius);
    final item = widget.products
        .where((p) => p.id == a['productId'])
        .firstOrNull;
    if (item == null && a['sticker'] == null && a['image'] == null) {
      return photo(fallback, radius: radius);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: ColoredBox(
        color: Color(StoreSections.rgb(a['fill'])!),
        child: LayoutBuilder(
          builder: (_, box) =>
              Stack(children: [artLayer(a, item ?? fallback, box)]),
        ),
      ),
    );
  }

  Widget feature(Map<String, dynamic> b) {
    final p = widget.products.where((p) => p.id == b['productId']).firstOrNull;
    if (p == null || search != null) return const SizedBox.shrink();
    final fill = Color(StoreSections.rgb(b['fill'])!);
    final foreground = contrast(fill);
    final caption = Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 4, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          text(p.name, 23, title: true, color: foreground, lines: 3),
          const SizedBox(height: 12),
          text(
            widget.unavailable[p.id] ??
                (p.soldOut || p.stock.soldOut
                    ? 'Sold out'
                    : cataloguePriceLabel(p)),
            15,
            color: foreground,
          ),
          if (p.offerNow case final offer?
              when widget.unavailable[p.id] == null &&
                  !p.soldOut &&
                  !p.stock.soldOut)
            OfferNote(offer, color: foreground, fontSize: 13),
        ],
      ),
    );
    final art = SizedBox(
      height: 164,
      child: ClipRect(
        child: LayoutBuilder(
          builder: (_, bounds) {
            return Stack(
              children: [
                artLayer(b, p, bounds),
                for (final layer in (b['layers'] as List? ?? const []))
                  artLayer(layer, p, bounds),
              ],
            );
          },
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Material(
        key: ValueKey('feature-${b['id']}'),
        color: fill,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => widget.onOpen(p),
          child: b['composition'] == 'poster'
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [art, caption],
                )
              : Row(
                  textDirection: b['composition'] == 'reverse'
                      ? TextDirection.rtl
                      : TextDirection.ltr,
                  children: [
                    Expanded(child: caption),
                    Expanded(child: art),
                  ],
                ),
        ),
      ),
    );
  }

  Widget card(BusinessProduct p, double width, bool rows, int index) {
    final form = style.sections?.forms['card'];
    final diner = form == 'diner';
    final framed = form == 'framed';
    final reason =
        widget.unavailable[p.id] ??
        (p.soldOut || p.stock.soldOut ? 'Sold out' : null);
    final price = cataloguePriceLabel(p);
    final placement = style.sections?.price ?? 'below';
    final bar = style['action'] == 'bar' && placement == 'below';
    final visual = Opacity(
      opacity: reason == null ? 1 : .55,
      child: switch (diner ? 'round' : style.sections?.frame) {
        'square' => photo(p, radius: 0),
        'round' => ClipOval(child: photo(p, radius: 0)),
        _ => photo(p),
      },
    );
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (placement == 'above') text(price, 15),
        if (placement == 'ticket')
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: accent,
              borderRadius: BorderRadius.circular(24),
            ),
            child: text(price, 14, color: black),
          ),
        text(p.name, 16, weight: FontWeight.w700),
        if (widget.eat &&
            style.sections?.calories == true &&
            p.calorieCount != null)
          text('${p.calorieCount} kcal', 13, color: quiet),
        if (widget.design.showDescription &&
            p.description?.trim().isNotEmpty == true)
          text(p.description!, 13, color: quiet, lines: 2),
        if (p.offerNow case final offer? when reason == null)
          OfferNote(offer, color: quiet, fontSize: 13),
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
              if (!bar && placement == "below") text(price, 15),
              Container(
                key: ValueKey('product-action-${p.id}'),
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(
                    switch (style.sections?.forms['corners']) {
                      'square' => 4,
                      'soft' => 12,
                      'round' => 48,
                      _ => bar ? 12 : 48,
                    },
                  ),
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
        child: Container(
          key: ValueKey('card-${form ?? "classic"}-$index'),
          padding: diner || framed ? const EdgeInsets.all(8) : null,
          decoration: BoxDecoration(
            border: diner ? Border.all(color: ink) : null,
            color: framed
                ? accent.withValues(alpha: index.isOdd ? .26 : .13)
                : null,
            borderRadius: framed ? BorderRadius.circular(20) : null,
          ),
          child: rows
              ? Row(
                  textDirection: form == 'alternating' && index.isOdd
                      ? TextDirection.rtl
                      : TextDirection.ltr,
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
          final form = style.sections?.forms['card'] ?? 'classic';
          final rows =
              form == 'alternating' ||
              (form == 'classic' && style['cards'] == 'rows') ||
              large ||
              width < 275;
          final shelf = form == 'classic' && !rows && style['cards'] == 'shelf';
          final count = rows ? 1 : math.max(2, (width / 170).floor());
          final tile = shelf ? 160.0 : (width - 12 * (count - 1)) / count;
          final swipe = form == 'swipeStack' || form == 'swipeMosaic';
          final visible = results.take(limit).toList();
          Widget productGroup(int start) {
            final items = visible.skip(start).take(6).toList();
            if (items.length == 1) return card(items.first, width, true, start);
            final fill = Color.alphaBlend(accent.withValues(alpha: .18), paper);
            return SizedBox(
              width: width,
              child: ProductBanner(
                key: ValueKey('banner-${items.first.id}'),
                store: widget.name,
                fill: fill,
                ink: contrast(fill),
                mosaic: form == 'swipeMosaic',
                items: [
                  for (final p in items)
                    BannerProduct(
                      p.id,
                      p.name,
                      cataloguePriceLabel(p),
                      photo(p, radius: 0),
                      () => widget.onOpen(p),
                      status:
                          widget.unavailable[p.id] ??
                          (p.soldOut || p.stock.soldOut ? 'Sold out' : null),
                    ),
                ],
              ),
            );
          }

          final entries = swipe
              ? [for (int i = 0; i < visible.length; i += 6) productGroup(i)]
              : [
                  for (final (index, p) in results.take(limit).indexed)
                    card(p, tile, rows, index),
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
                ),
              if (style.sections != null && widget.ordering != null)
                widget.ordering!,
              for (final block
                  in style.sections?.blocks ?? StoreSections.base) ...[
                if (block['kind'] == 'feature') feature(block),
                if (block['kind'] == 'banner' &&
                    search == null &&
                    (style['banner'] != 'none' ||
                        const [
                          'pair',
                          'stories',
                        ].contains(style.sections?.forms['hero'])) &&
                    widget.products.isNotEmpty)
                  banner(box.maxWidth),
                if (style.sections == null &&
                    block['kind'] == 'banner' &&
                    widget.ordering != null)
                  widget.ordering!,
                if (block['kind'] == 'categories' &&
                    groups.isNotEmpty &&
                    (groups.length > 1 || groups.keys.single != "More"))
                  categories(groups, current),
                if (block['kind'] == 'products') ...[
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
              ],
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
