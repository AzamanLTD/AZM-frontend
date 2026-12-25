// State of the picture feed under the Shop and Eat banner.
//
// The feed is an addition. Until the server has answered with things to show,
// `phase` is not [BrowsePhase.ready] and the page is the one it always was.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/marketplace/browse/browse_card.dart';
import 'package:azaman/marketplace/browse/browse_gateway.dart';

/// The categories that have a picture feed. Stay, Ride and Fuel are not
/// looked for by picture, and the server answers for these two only.
const browseCategories = {'FOOD_BEVERAGE', 'RETAIL'};

enum BrowsePhase {
  /// The first answer has not come yet.
  asking,

  /// There is a feed here. It may be empty for one subcategory or search.
  ready,

  /// Switched off, unreachable or without a single thing: the page keeps
  /// its ordinary list.
  none,
}

class BrowseState {
  const BrowseState({
    this.phase = BrowsePhase.asking,
    this.cards = const [],
    this.next,
    this.subcategory,
    this.query = '',
    this.savedOnly = false,
    this.loading = false,
    this.failed = false,
  });

  final BrowsePhase phase;
  final List<BrowseCard> cards;
  final String? next;
  final String? subcategory;
  final String query;
  final bool savedOnly;

  /// A request for the first page of a choice, or for the next page, is out.
  final bool loading;
  final bool failed;

  bool get narrowed => subcategory != null || query.isNotEmpty || savedOnly;

  BrowseState copyWith({
    BrowsePhase? phase,
    List<BrowseCard>? cards,
    String? Function()? next,
    bool? loading,
    bool? failed,
  }) => BrowseState(
    phase: phase ?? this.phase,
    cards: cards ?? this.cards,
    next: next == null ? this.next : next(),
    subcategory: subcategory,
    query: query,
    savedOnly: savedOnly,
    loading: loading ?? this.loading,
    failed: failed ?? this.failed,
  );
}

class BrowseNotifier extends StateNotifier<BrowseState> {
  BrowseNotifier(this._gateway, this._category) : super(const BrowseState()) {
    _start(const BrowseState());
  }

  final BrowseGateway _gateway;
  final String _category;

  /// Answers to an older choice are dropped.
  int _asked = 0;

  /// Pages one look may walk through when they hold nothing to show.
  static const _maxPages = 5;

  void showSubcategory(String? id) =>
      _start(BrowseState(subcategory: id, query: state.query));

  void showSaved() => _start(const BrowseState(savedOnly: true));

  void search(String query) {
    if (query == state.query) return;
    _start(BrowseState(subcategory: state.subcategory, query: query));
  }

  Future<void> refresh() => _start(
    BrowseState(
      subcategory: state.subcategory,
      query: state.query,
      savedOnly: state.savedOnly,
    ),
    keep: true,
  );

  /// [keep] leaves what is on the screen until the answer is here.
  Future<void> _start(BrowseState choice, {bool keep = false}) {
    final known = state.phase == BrowsePhase.ready;
    state = BrowseState(
      phase: known ? BrowsePhase.ready : BrowsePhase.asking,
      cards: keep ? state.cards : const [],
      subcategory: choice.subcategory,
      query: choice.query,
      savedOnly: choice.savedOnly,
      loading: true,
    );
    return _load(fresh: true);
  }

  Future<void> more() async {
    if (state.phase != BrowsePhase.ready ||
        state.loading ||
        state.next == null) {
      return;
    }
    state = state.copyWith(loading: true, failed: false);
    await _load();
  }

  Future<void> _load({bool fresh = false}) async {
    final asked = ++_asked;
    var cursor = fresh ? null : state.next;
    final cards = fresh ? <BrowseCard>[] : [...state.cards];
    final had = cards.length;
    final ids = {for (final c in cards) c.id};
    try {
      // A page may come back short, or empty after hidden things are left
      // out. Only a missing cursor is the end.
      for (var page = 0; page < _maxPages; page++) {
        final got = state.savedOnly
            ? await _gateway.saved(cursor: cursor)
            : await _gateway.feed(
                _category,
                subcategory: state.subcategory,
                query: state.query,
                cursor: cursor,
              );
        if (!mounted || asked != _asked) return;
        for (final card in got.cards) {
          final here = !state.savedOnly || card.businessCategory == _category;
          if (here && ids.add(card.id)) cards.add(card);
        }
        final stuck = got.next == cursor;
        cursor = stuck ? null : got.next;
        if (cursor == null || cards.length - had >= 6) break;
      }
      state = state.copyWith(
        phase: cards.isEmpty && !state.narrowed
            ? BrowsePhase.none
            : BrowsePhase.ready,
        cards: cards,
        next: () => cursor,
        loading: false,
        failed: false,
      );
    } on BrowseCursorException {
      if (!mounted || asked != _asked) return;
      await _start(state);
    } catch (_) {
      if (!mounted || asked != _asked) return;
      state = state.copyWith(
        phase: state.phase == BrowsePhase.ready ? null : BrowsePhase.none,
        loading: false,
        failed: true,
      );
    }
  }

  /// The heart follows the finger and goes back if the server refuses.
  Future<bool> setSaved(BrowseCard card, bool on) async {
    _replace(card.id, (c) => c.withSaved(on));
    try {
      await _gateway.setSaved(card.id, on);
      return true;
    } catch (_) {
      if (mounted) _replace(card.id, (c) => c.withSaved(!on));
      return false;
    }
  }

  /// Takes it out of the feed once the server has kept the wish.
  Future<bool> hide(BrowseCard card) async {
    try {
      await _gateway.setHidden(card.id, true);
    } catch (_) {
      return false;
    }
    if (mounted) {
      state = state.copyWith(
        cards: [
          for (final c in state.cards)
            if (c.id != card.id) c,
        ],
      );
    }
    return true;
  }

  Future<bool> unhide(BrowseCard card, int index) async {
    try {
      await _gateway.setHidden(card.id, false);
    } catch (_) {
      return false;
    }
    if (mounted && !state.cards.any((c) => c.id == card.id)) {
      state = state.copyWith(
        cards: [...state.cards]
          ..insert(math.min(index, state.cards.length), card),
      );
    }
    return true;
  }

  void _replace(String id, BrowseCard Function(BrowseCard) change) {
    state = state.copyWith(
      cards: [for (final c in state.cards) c.id == id ? change(c) : c],
    );
  }
}

final browseFeedProvider = StateNotifierProvider.autoDispose
    .family<BrowseNotifier, BrowseState, String>(
      (ref, category) =>
          BrowseNotifier(ref.watch(browseGatewayProvider), category),
    );

/// The categories that had a feed since the app was opened: their pages wait
/// a moment for it instead of showing another list first.
final browseKnownProvider = Provider<Set<String>>((_) => {});

/// The pictures of the banner; empty when there are too few to turn. Kept
/// after the page closes, so the next visit opens with them.
final browseCarouselProvider = FutureProvider.family<List<BrowseCard>, String>((
  ref,
  category,
) async {
  try {
    final cards = await ref.watch(browseGatewayProvider).carousel(category);
    final shown = [
      for (final c in cards)
        if (c.picture != null && c.canBuy) c,
    ];
    return shown.length < 3 ? const [] : shown;
  } catch (_) {
    return const [];
  }
});

/// What goes between the pictures of the feed, without the things that already
/// turn at the top of the page.
final browseBannersProvider = FutureProvider.family<List<BrowseBanner>, String>(
  (ref, category) async {
    try {
      final (banners, top) = await (
        ref.watch(browseGatewayProvider).banners(category),
        ref.watch(browseCarouselProvider(category).future),
      ).wait;
      final shown = {for (final c in top) c.id};
      return [for (final b in banners) ?b.without(shown)];
    } catch (_) {
      return const [];
    }
  },
);

final browseSubcategoriesProvider = FutureProvider.autoDispose
    .family<List<BrowseSubcategory>, String>((ref, category) async {
      try {
        return await ref.watch(browseGatewayProvider).subcategories(category);
      } catch (_) {
        return const [];
      }
    });

/// What a person saw and opened, so the next feed can be better. Collected
/// and sent a few at a time; a batch that does not arrive is tried once more
/// under the same name, so nothing is counted twice.
class BrowseSignals {
  BrowseSignals(this._gateway);
  final BrowseGateway _gateway;

  final _seen = <String>{};
  final _waiting = <({String id, String kind})>[];
  ({String name, List<({String id, String kind})> events})? _unsent;
  bool _off = false;
  bool _sending = false;

  static const _batch = 20;
  static final _random = math.Random();

  void seen(String id) {
    if (_seen.add(id)) _add(id, 'SEEN');
  }

  void opened(String id) {
    _add(id, 'OPENED');
    flush();
  }

  void _add(String id, String kind) {
    if (_off) return;
    _waiting.add((id: id, kind: kind));
    if (_waiting.length >= _batch) flush();
  }

  Future<void> flush() async {
    if (_off || _sending || (_unsent == null && _waiting.isEmpty)) return;
    _sending = true;
    final again = _unsent != null;
    if (!again) {
      final events = _waiting.take(100).toList();
      _waiting.removeRange(0, events.length);
      final name =
          '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-'
          '${_random.nextInt(1 << 30).toRadixString(36)}';
      _unsent = (name: name, events: events);
    }
    try {
      _off = !await _gateway.signals(_unsent!.name, _unsent!.events);
      _unsent = null;
    } catch (_) {
      // Only a hint for the feed: after the second try it is let go.
      if (again) _unsent = null;
    } finally {
      _sending = false;
    }
  }
}

/// Lives as long as a feed is open, so one account's looks are never sent as
/// another's.
final browseSignalsProvider = Provider.autoDispose<BrowseSignals>((ref) {
  final signals = BrowseSignals(ref.watch(browseGatewayProvider));
  ref.onDispose(signals.flush);
  return signals;
});
