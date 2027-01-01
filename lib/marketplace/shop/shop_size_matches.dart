part of 'shop_fit_notes.dart';

// Only an explicit choice exposes matching product names on shop shelves.
// The private profile is discarded on account change and after the last view.
final _savedFit = FutureProvider.autoDispose<Map<String, int>>((ref) async {
  final owner = ref.watch(_account);
  final session = ref.watch(_session);
  final local = !kIsWeb && !AppConfig.demoMode && (owner?.isNotEmpty ?? false);
  final data = local
      ? jsonDecode(
              await const FlutterSecureStorage().read(
                    key: 'shop_fit_v1_$owner',
                  ) ??
                  '{}',
            )
            as Map
      : session;
  if (data['discovery'] != 'yes' || data['unit'] != 'mm') return const {};
  return {
    for (final name in _guides.keys)
      if (int.tryParse('${data[name]}') case final int mm
          when mm > 0 && mm < 10000)
        name: mm,
  };
});

// Only product IDs and public availability are remembered for the session.
// Missing entries on a partial shelf are never interpreted as sold out.
final _visitedStock = Provider<Map<String, Map<String, StockState>>>((ref) {
  ref.watch(_account);
  return {};
});

bool soldOutSize(BusinessProduct product, String group, String name) {
  final counted = product.stock.choices;
  return product.soldOut ||
      product.stock.soldOut ||
      (counted != null && counted.group == group && counted.limits[name] == 0);
}

List<String> sizeMatches(BusinessProduct product, Map<String, int> mm) {
  if (!product.orderable || product.stock.soldOut || mm.isEmpty) return [];
  final points = {...mm};
  if (mm['Left foot'] case final int left) {
    if (mm['Right foot'] case final int right) {
      points['Longer foot'] = left > right ? left : right;
    }
  }
  return {
    for (final group in product.optionGroups)
      if (group.isVariant)
        for (final size in group.options)
          if (size.bodySize case final chart?
              when !soldOutSize(product, group.name, size.name) &&
                  chart.mm.isNotEmpty &&
                  chart.mm.entries.every((e) {
                    final value = points[_pointNames[e.key]];
                    return value != null &&
                        value >= e.value.$1 &&
                        value <= e.value.$2;
                  }))
            size.name,
  }.toList();
}

String? stockNotice(StockState? previous, StockState now) {
  if (previous == null) return 'New to you';
  if (previous == StockState.soldOut &&
      (now == StockState.inStock || now == StockState.low)) {
    return 'Product back in stock';
  }
  return null;
}

class ShopSizeMatches extends ConsumerWidget {
  const ShopSizeMatches({
    super.key,
    required this.business,
    required this.products,
    required this.onOpen,
  });
  final BusinessProfile business;
  final Iterable<BusinessProduct> products;
  final ValueChanged<BusinessProduct> onOpen;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (business.isSuspended || business.id.isEmpty) {
      return const SizedBox.shrink();
    }
    final mm = ref.watch(_savedFit).asData?.value;
    if (mm == null || mm.isEmpty) return const SizedBox.shrink();
    final history = ref.watch(_visitedStock);
    final items = {
      for (final p in products)
        if (p.id.isNotEmpty && p.businessProfileId == business.id && p.isActive)
          p.id: p,
    };
    if (items.isEmpty) return const SizedBox.shrink();
    return _Matches(
      key: ValueKey((history, business.id)),
      items: items,
      mm: mm,
      onOpen: onOpen,
      store: business.id,
      history: history,
    );
  }
}

class _Matches extends StatefulWidget {
  const _Matches({
    super.key,
    required this.items,
    required this.mm,
    required this.onOpen,
    required this.store,
    required this.history,
  });
  final Map<String, BusinessProduct> items;
  final Map<String, int> mm;
  final String store;
  final Map<String, Map<String, StockState>> history;
  final ValueChanged<BusinessProduct> onOpen;
  @override
  State<_Matches> createState() => _MatchesState();
}

class _MatchesState extends State<_Matches> {
  late final Map<String, StockState>? previous;
  @override
  void initState() {
    super.initState();
    previous = widget.history[widget.store];
    _remember();
  }

  @override
  void didUpdateWidget(_Matches old) {
    super.didUpdateWidget(old);
    _remember();
  }

  void _remember() {
    widget.history[widget.store] = {
      ...?widget.history[widget.store],
      for (final p in widget.items.values)
        p.id: p.soldOut ? StockState.soldOut : p.stock.state,
    };
  }

  @override
  Widget build(BuildContext context) {
    final matches =
        <({BusinessProduct product, List<String> labels, String? note})>[];
    for (final p in widget.items.values) {
      final names = sizeMatches(p, widget.mm);
      if (names.isEmpty) continue;
      final note = previous == null
          ? null
          : stockNotice(previous![p.id], p.stock.state);
      matches.add((product: p, labels: names, note: note));
    }
    if (matches.isEmpty) return const SizedBox.shrink();
    final updates = matches.where((x) => x.note != null).length;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: ExpansionTile(
        key: const Key('shop-private-matches'),
        tilePadding: EdgeInsets.zero,
        title: Text('Matches for my sizes (${matches.length})'),
        subtitle: Text(
          updates > 0
              ? '$updates ${updates == 1 ? 'update' : 'updates'} since your last visit'
              : 'Based on this shop’s measurement ranges',
        ),
        children: [
          const Text(
            'These ranges match your saved measurements. Confirm stock for your size with the shop.',
          ),
          for (final x in [
            ...matches.where((m) => m.note != null),
            ...matches.where((m) => m.note == null),
          ])
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(x.product.name),
              subtitle: Text(
                [if (x.note != null) x.note!, x.labels.join(', ')].join(' · '),
              ),
              trailing: const Icon(HugeIconsStroke.arrowRight01),
              onTap: () => widget.onOpen(x.product),
            ),
          TextButton(
            onPressed: () => showShopFitNotes(context),
            child: const Text('Edit my sizes'),
          ),
        ],
      ),
    );
  }
}
