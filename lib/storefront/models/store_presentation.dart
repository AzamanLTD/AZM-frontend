/// The server publishes presentation separately from prices and inventory.
/// Unknown versions and invalid designs leave the existing shop usable.
class StorePresentation {
  static const templates = {
    "RETAIL": [
      "lookbook",
      "aisles",
      "drop",
      "catalogue",
      "spotlight",
      "boutique",
    ],
    "FOOD_BEVERAGE": [
      "dishbook",
      "counter",
      "tasting",
      "combos",
      "cafe",
      "market",
    ],
    "HOSPITALITY": ["tower", "villas", "retreat"],
    "LOGISTICS": ["departures", "route", "fleet"],
    "FUEL": ["station", "services", "finder", "pump_board", "pump_ticket"],
  };
  static const palettes = ['brand', 'ink', 'clay', 'forest', 'plum', 'ocean'];
  static const shapes = ['square', 'portrait', 'landscape'];
  static const _fields = {
    'version',
    'template',
    'palette',
    'heading',
    'selection',
    'media',
    'density',
    'showDescription',
  };
  static final _unsafe = RegExp(
    r'[\p{Cc}\p{Cs}\p{Zl}\p{Zp}\u202A-\u202E\u2066-\u2069]',
    unicode: true,
  );
  static final _id = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$');

  final String template, palette, heading, media, density;
  final StoreStyling? styling;
  final StoreComponents? components;
  final bool showDescription;
  final List<String> selection;
  const StorePresentation._(
    this.template,
    this.palette,
    this.heading,
    this.media,
    this.density,
    this.showDescription,
    this.selection,
    this.styling,
    this.components,
  );

  static StorePresentation? fromExperience(
    Object? experience,
    String? category,
  ) {
    if (experience is! Map) return null;
    final p = experience['presentation'];
    if (p is! Map ||
        p.length != _fields.length ||
        !_fields.every(p.containsKey) ||
        p['version'] != 1) {
      return null;
    }
    final ids = p['selection'], heading = p['heading'];
    if (!(templates[category]?.contains(p['template']) ?? false) ||
        !palettes.contains(p['palette']) ||
        !shapes.contains(p['media']) ||
        !const ['airy', 'compact'].contains(p['density']) ||
        p['showDescription'] is! bool ||
        heading is! String ||
        heading.length > 60 ||
        _unsafe.hasMatch(heading) ||
        ids is! List ||
        ids.length > 12 ||
        ids.any((x) => x is! String || !_id.hasMatch(x)) ||
        ids.toSet().length != ids.length) {
      return null;
    }
    return StorePresentation._(
      p['template'],
      p['palette'],
      heading,
      p['media'],
      p['density'],
      p['showDescription'],
      List<String>.unmodifiable(ids),
      StoreStyling.read(experience['styling'], p['template']),
      StoreComponents.read(
        experience['components'],
        category,
        experience['sections'],
      ),
    );
  }

  /// Prioritise only records found in this store. Keep the rest discoverable.
  List<T> ordered<T extends Object>(Iterable<T> live, String Function(T) key) {
    final records = <String, T>{for (final item in live) key(item): item};
    return [
      for (final id in selection)
        if (records.remove(id) case final item?) item,
      ...records.values,
    ];
  }
}

/// An optional sibling so a newer detail style never invalidates the layout.
class StoreStyling {
  final String price, heading, label, photo;
  const StoreStyling._(this.price, this.heading, this.label, this.photo);

  static StoreStyling? read(Object? raw, String template) {
    if (raw is! Map || raw.length != 5 || raw['version'] != 1) return null;
    final price = raw['price'],
        heading = raw['heading'],
        label = raw['label'],
        photo = raw['photo'];
    if (!const ['editorial', 'clean', 'bold'].contains(heading) ||
        !const ['plain', 'category', 'numbered'].contains(label) ||
        !const ['original', 'soft', 'whole', 'hidden'].contains(photo) ||
        !const ['aligned', 'below', 'tag', 'overlay'].contains(price)) {
      return null;
    }
    if (photo == 'whole' &&
        !StorePresentation.templates['RETAIL']!.contains(template)) {
      return null;
    }
    if (photo != 'original' &&
        const [
          'tasting',
          'departures',
          'route',
          'station',
          'services',
          'finder',
          'pump_board',
          'pump_ticket',
        ].contains(template)) {
      return null;
    }
    if ((price == 'tag' || price == 'overlay') &&
        (photo == 'hidden' ||
            photo == 'whole' ||
            !const [
              'lookbook',
              'drop',
              'spotlight',
              'boutique',
              'dishbook',
              'cafe',
            ].contains(template))) {
      return null;
    }
    return StoreStyling._(price, heading, label, photo);
  }
}

/// Optional component overrides. A malformed choice never disables a valid
/// published template or changes inventory, ordering or permissions.
class StoreComponents {
  static const choices = {
    'header': ['compact', 'centered', 'split'],
    'banner': ['none', 'panorama', 'poster', 'collage'],
    'edge': ['straight', 'round', 'wave'],
    'body': ['paper', 'cream', 'midnight'],
    'type': ['modern', 'editorial', 'bold'],
    'categories': ['chips', 'photos', 'tiles'],
    'icons': ['outline', 'solid', 'colour'],
    'cards': ['rows', 'grid', 'shelf'],
    'action': ['circle', 'pill', 'bar'],
  };
  final Map<String, String> _values;
  final StoreSections? sections;
  const StoreComponents._(this._values, this.sections);
  String operator [](String key) => _values[key]!;
  static StoreComponents? read(
    Object? raw,
    String? category, [
    Object? sections,
  ]) {
    if ((category != 'RETAIL' && category != 'FOOD_BEVERAGE') ||
        raw is! Map ||
        raw['version'] != 1 ||
        raw.length != choices.length + 1) {
      return null;
    }
    for (final entry in choices.entries) {
      if (!entry.value.contains(raw[entry.key])) return null;
    }
    return StoreComponents._({
      for (final key in choices.keys) key: raw[key] as String,
    }, StoreSections.read(sections));
  }
}

/// A separate optional extension keeps the original nine component choices
/// readable by older app versions. An invalid extension falls back as a unit.
class StoreSections {
  final String flow, price;
  final int? paper, accent, iconFill;
  final bool calories;
  final String frame;
  final Map<String, String> forms;
  static const choices = {
    "corners": ["classic", "soft", "square", "round"],
    "masthead": ["classic", "poster", "rule"],
    "hero": ["classic", "stories", "pair"],
    "detail": ["classic", "editorial", "poster"],
    "navigation": ["classic", "dock", "strip"],
    "card": [
      "classic",
      "alternating",
      "diner",
      "framed",
      "swipeStack",
      "swipeMosaic",
    ],
    "basket": ["classic", "ruled", "tray"],
    "checkout": ["classic", "ledger", "panel"],
    "receipt": ["classic", "ticket", "note"],
    "discovery": ["classic", "portrait", "landscape", "square"],
  };
  final Map<String, Map<String, dynamic>> categoryArt;
  final List<Map<String, dynamic>> blocks;
  const StoreSections._(
    this.flow,
    this.price,
    this.paper,
    this.accent,
    this.iconFill,
    this.calories,
    this.frame,
    this.forms,
    this.categoryArt,
    this.blocks,
  );
  static const base = [
    {'kind': 'banner', 'id': 'banner'},
    {'kind': 'categories', 'id': 'categories'},
    {'kind': 'products', 'id': 'products'},
  ];
  static const stickers = <String>{
    'avocado',
    'beverage_box',
    'croissant',
    'doughnut',
    'fire',
    'french_fries',
    'green_salad',
    'hamburger',
    'handbag',
    'hot_beverage',
    'hot_pepper',
    'jeans',
    'mango',
    'pizza',
    'running_shoe',
    'sandwich',
    'shopping_bags',
    'soft_ice_cream',
    'steaming_bowl',
    'strawberry',
    'sunglasses',
    't-shirt',
    'taco',
    'watch',
  };
  static int? rgb(Object? s) =>
      s is String && RegExp(r'^#[a-fA-F0-9]{6}$').hasMatch(s)
      ? int.parse('ff${s.substring(1)}', radix: 16)
      : null;
  static bool validArt(Object? raw, {bool category = false}) {
    if (raw is! Map<String, dynamic>) return false;
    const keys = ['sticker', 'x', 'y', 'size', 'opacity', 'blur', 'rotation'];
    bool range(String key, int lo, int hi) {
      final n = raw[key];
      return n is int && n >= lo && n <= hi;
    }

    final uploaded = raw.containsKey('image');
    if (uploaded) {
      final url = raw['image'];
      if (raw['sticker'] != null ||
          raw.containsKey('text') ||
          url is! String ||
          !RegExp(
            r'^https://res\.cloudinary\.com/[a-zA-Z0-9_-]+/image/upload/v\d+/azaman/storefronts/[a-zA-Z0-9_-]+/[a-f0-9-]{36}\.webp$',
          ).hasMatch(url)) {
        return false;
      }
    }
    final lettering = !category && raw.containsKey('text');
    if (lettering) {
      final value = raw['text'];
      if (raw['sticker'] != null ||
          value is! String ||
          value.trim().isEmpty ||
          value.length > 48 ||
          RegExp(r'[\x00-\x1f\x7f]').hasMatch(value) ||
          rgb(raw['ink']) == null ||
          !['sans', 'serif', 'poster'].contains(raw['face'])) {
        return false;
      }
    }
    if (raw.length != (category || lettering ? 10 : 7) + (uploaded ? 1 : 0) ||
        !keys.every(raw.containsKey)) {
      return false;
    }
    if (category) {
      final name = raw['name'], product = raw['productId'];
      if (name is! String ||
          name.trim().isEmpty ||
          name.length > 120 ||
          product is! String ||
          !RegExp(r'^[a-zA-Z0-9_-]{1,80}$').hasMatch(product) ||
          rgb(raw['fill']) == null) {
        return false;
      }
    }
    return (raw['sticker'] == null || stickers.contains(raw['sticker'])) &&
        range('x', 0, 100) &&
        range('y', 0, 100) &&
        range('size', 30, 250) &&
        range('opacity', 0, 100) &&
        range('blur', 0, 10) &&
        range('rotation', -180, 180);
  }

  static StoreSections? read(Object? v) {
    if (v is! Map ||
        v.keys.any(
          (key) => !const {
            'version',
            'flow',
            'price',
            'paper',
            'accent',
            'blocks',
            'iconFill',
            'calories',
            'frame',
            'forms',
            'categoryArt',
          }.contains(key),
        ) ||
        (v.containsKey('calories') && v['calories'] is! bool) ||
        (v.containsKey('frame') &&
            !['default', 'square', 'round'].contains(v['frame'])) ||
        (v['iconFill'] != null && rgb(v['iconFill']) == null) ||
        v['version'] != 1 ||
        !v.containsKey('paper') ||
        !v.containsKey('accent') ||
        !['rail', 'wrap', 'list', 'text', 'capsules'].contains(v['flow']) ||
        !['below', 'above', 'ticket'].contains(v['price']) ||
        (v['paper'] != null && rgb(v['paper']) == null) ||
        (v['accent'] != null && rgb(v['accent']) == null)) {
      return null;
    }
    final forms = v.containsKey('forms') ? v['forms'] : const {};
    if (forms is! Map ||
        forms.entries.any((e) => choices[e.key]?.contains(e.value) != true)) {
      return null;
    }
    final pictures = <String, Map<String, dynamic>>{};
    if (v.containsKey('categoryArt')) {
      final entries = v['categoryArt'];
      if (entries is! List || entries.length > 40) return null;
      for (final a in entries) {
        if (!validArt(a, category: true) || pictures.containsKey(a['name'])) {
          return null;
        }
        pictures[a['name']] = Map<String, dynamic>.unmodifiable(a);
      }
    }
    final list = v['blocks'];
    if (list is! List || list.length < 3 || list.length > 11) return null;
    final ids = <String>{};
    final fixed = base.map((e) => e['kind']).toSet();
    bool id(Object? x) =>
        x is String && RegExp(r'^[a-zA-Z0-9_-]{1,80}$').hasMatch(x);
    bool range(Object? n, int min, int max) => n is int && n >= min && n <= max;
    for (final b in list) {
      if (b is! Map<String, dynamic> || !id(b['id']) || !ids.add(b['id'])) {
        return null;
      }
      if (fixed.contains(b['kind'])) {
        if (b.length != 2 || b['id'] != b['kind']) return null;
      } else if (b['kind'] != 'feature' ||
          fixed.contains(b['id']) ||
          b.length !=
              (b.containsKey('layers') ? 11 : 10) +
                  (b.containsKey('composition') ? 1 : 0) ||
          (b.containsKey('composition') &&
              !['split', 'reverse', 'poster'].contains(b['composition'])) ||
          (b.containsKey('layers') &&
              (b['layers'] is! List ||
                  (b['layers'] as List).length > 5 ||
                  !(b['layers'] as List).every(validArt))) ||
          !id(b['productId']) ||
          rgb(b['fill']) == null ||
          !b.containsKey('sticker') ||
          (b['sticker'] != null && !stickers.contains(b['sticker'])) ||
          !range(b['x'], 0, 100) ||
          !range(b['y'], 0, 100) ||
          !range(b['size'], 30, 160) ||
          !range(b['opacity'], 0, 100) ||
          !range(b['blur'], 0, 10)) {
        return null;
      }
    }
    if (!fixed.every(ids.contains)) return null;
    return StoreSections._(
      v['flow'],
      v['price'],
      rgb(v['paper']),
      rgb(v['accent']),
      rgb(v['iconFill']),
      v['calories'] ?? false,
      v['frame'] ?? 'default',
      Map<String, String>.unmodifiable(forms),
      Map.unmodifiable(pictures),
      List.unmodifiable(list.map((b) => Map<String, dynamic>.unmodifiable(b))),
    );
  }
}
