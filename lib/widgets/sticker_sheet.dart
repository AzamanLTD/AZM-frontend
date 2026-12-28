import 'dart:async';
import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lottie/lottie.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/visual/az_tier.dart';

// Old messages retain their meaning without shipping the retired artwork.
const personalStickers = {
  'assets/stickers/static/wave.png': 'Hello',
  'assets/stickers/static/laugh.png': 'Laughing',
  'assets/stickers/static/cool.png': 'Cool',
  'assets/stickers/static/sad.png': 'Sad',
  'assets/stickers/static/thumbsup.png': 'Thumbs up',
  'assets/stickers/static/fire.png': 'Fire',
  'assets/stickers/animated/confetti.json': 'Celebrate',
  'assets/stickers/animated/clap.json': 'Applause',
  'assets/stickers/animated/heart.json': 'Love',
  'assets/stickers/animated/money.json': 'Cedi coin',
};

Map<String, String> _pack(String id, Map<int, String> names) => {
  for (final MapEntry(key: number, value: name) in names.entries)
    'assets/stickers/packs/$id-${number.toString().padLeft(2, '0')}.tgs': name,
};

bool animatedSticker(String path) =>
    path.endsWith('.json') || path.endsWith('.tgs');

/// The stickers a person can send, each named by what it shows, so a screen
/// reader says "Hug" and not "number 17". The missing numbers were taken out:
/// they showed self-harm, smoking, rude gestures, undress, politics or another
/// company's logo. One already sent reads "Sticker unavailable".
final stickerTabs = {
  'Boys Club': _pack('BoysClub', {
    1: 'Laughing till I cry',
    2: 'Big kiss',
    3: 'Thumbs up',
    4: 'Nervous',
    5: 'Having a drink',
    6: 'Listening',
    8: 'Love',
    9: 'Thinking',
    10: 'Time out',
    11: 'Good night',
    13: 'Not impressed',
    14: 'Oh really',
    15: 'Feeling sick',
    16: 'Crying',
    17: 'Hug',
    19: 'Rich',
    22: 'Asleep',
    23: 'Fainting',
    24: 'What',
    25: 'Adoring',
    26: 'Up to something',
    27: 'Working',
    28: 'Dressed up',
    29: 'Dizzy',
    30: 'Popcorn',
  }),
  'Resistance Dog': _pack('ResistanceDog', {
    1: 'Ha ha',
    2: 'Sending love',
    3: 'Like',
    4: 'Scream',
    5: 'Hey',
    6: 'Taking it easy',
    7: 'Heart',
    8: 'OK',
    10: 'Why so serious',
    11: 'This is fine',
    13: 'Good',
    14: 'Cheers',
    15: 'Travelling',
    16: 'Hmm',
    17: 'Do it',
    18: 'Not today',
    19: 'Call me',
    20: 'Feeling strong',
    21: 'Wow',
    23: 'Knock knock',
    24: "Let's go",
    25: 'Looking out',
  }),
};
final chatStickers = Map<String, String>.unmodifiable({
  for (final pack in stickerTabs.values) ...pack,
});

/// Only bundled artwork can be loaded. The sender cannot choose an arbitrary
/// file, a remote URL or the receiver's motion preference.
class PersonalSticker extends ConsumerWidget {
  const PersonalSticker(
    this.path, {
    super.key,
    this.size = 120,
    this.loop = true,
  });
  final String? path;
  final double size;
  final bool loop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asset = switch (path) {
      'assets/stickers/wave.png' ||
      'assets/stickers/wave.json' => 'assets/stickers/static/wave.png',
      _ => path,
    };
    final name = chatStickers[asset] ?? personalStickers[asset];
    if (asset == null || name == null) return const Text('Sticker unavailable');
    if (personalStickers.containsKey(asset)) return Text('$name sticker');
    final tier = azTierOf(context, ref);
    final moving =
        tier != AzTier.still && !MediaQuery.disableAnimationsOf(context);
    return Semantics(
      image: true,
      label: '$name sticker',
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: size,
        child: animatedSticker(asset)
            ? _ViewportMotion(
                key: ValueKey(asset),
                enabled: moving,
                builder: (play) => LottieBuilder(
                  lottie: StickerFile(asset),
                  frameRate: const FrameRate(30),
                  controller: moving
                      ? null
                      : const AlwaysStoppedAnimation<double>(.5),
                  animate: play,
                  repeat: loop && tier == AzTier.full,
                  errorBuilder: (_, __, ___) => Text(name),
                ),
              )
            : Image.asset(asset, errorBuilder: (_, __, ___) => Text(name)),
      ),
    );
  }
}

/// One animated sticker's file, unpacked away from the page's own thread.
///
/// A sticker is 10 to 60 KB packed and up to 900 KB once unpacked. Read on the
/// page's thread, a sheet of them froze the page at the tap. They are read
/// [_together] at a time, in the order the page asks (what is in view first),
/// so opening the sheet does not start twenty readers at once on a phone with
/// little memory. One read before is given back at once.
class StickerFile extends AssetLottie {
  StickerFile(super.assetName, {super.bundle})
    : super(
        backgroundLoading: true,
        decoder: assetName.endsWith('.tgs')
            ? LottieComposition.decodeGZip
            : null,
      );

  static const _together = 3;
  static int _reading = 0;
  static final _waiting = Queue<Completer<void>>();
  static final _read = <String>{};

  @override
  Future<LottieComposition> load({BuildContext? context}) {
    // The page may be gone by the time its turn comes, so the bundle is taken
    // from it now.
    final files =
        bundle ??
        (context == null ? rootBundle : DefaultAssetBundle.of(context));
    final file = StickerFile(assetName, bundle: files);
    if (_read.contains(assetName)) return file._loadNow();
    return _inTurn(file);
  }

  Future<LottieComposition> _loadNow() => super.load();

  static Future<LottieComposition> _inTurn(StickerFile file) async {
    if (_reading >= _together) {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future; // the place is handed over, not given up
    } else {
      _reading++;
    }
    try {
      final sticker = await file._loadNow();
      _read.add(file.assetName);
      return sticker;
    } finally {
      if (_waiting.isEmpty) {
        _reading--;
      } else {
        _waiting.removeFirst().complete();
      }
    }
  }
}

class StickerSheet extends ConsumerStatefulWidget {
  final void Function(String assetPath, bool isAnimated) onStickerSelected;
  const StickerSheet({super.key, required this.onStickerSelected});

  @override
  ConsumerState<StickerSheet> createState() => _StickerSheetState();
}

class _StickerSheetState extends ConsumerState<StickerSheet> {
  bool sent = false;
  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    return SafeArea(
      top: false,
      child: DefaultTabController(
        length: stickerTabs.length,
        child: Container(
          height: 330,
          color: colors.surface,
          child: Column(
            children: [
              TabBar(
                labelColor: colors.textPrimary,
                unselectedLabelColor: colors.textSecondary,
                indicatorColor: colors.accent,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [
                  for (final title in stickerTabs.keys)
                    Tab(height: 52, text: title),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    for (final pack in stickerTabs.values)
                      GridView.extent(
                        // Prepare one neighbouring row, not several screens of vectors.
                        scrollCacheExtent: const ScrollCacheExtent.pixels(100),
                        maxCrossAxisExtent: 100,
                        padding: const EdgeInsets.all(12),
                        children: [
                          for (final entry in pack.entries)
                            IconButton(
                              tooltip: 'Send ${entry.value} sticker',
                              icon: ExcludeSemantics(
                                child: PersonalSticker(entry.key, size: 72),
                              ),
                              onPressed: () {
                                if (sent) return;
                                sent = true;
                                Navigator.pop(context);
                                widget.onStickerSelected(
                                  entry.key,
                                  animatedSticker(entry.key),
                                );
                              },
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A sliver keeps neighbours mounted. Only play when the sticker intersects
/// every enclosing viewport, including the picker's horizontal page.
class _ViewportMotion extends StatefulWidget {
  const _ViewportMotion({
    super.key,
    required this.enabled,
    required this.builder,
  });
  final bool enabled;
  final Widget Function(bool) builder;
  @override
  State<_ViewportMotion> createState() => _ViewportMotionState();
}

class _ViewportMotionState extends State<_ViewportMotion>
    with WidgetsBindingObserver {
  final _scrolls = <ScrollableState>[];
  final _positions = <ScrollPosition>[];
  bool visible = false, pending = false;
  bool active =
      WidgetsBinding.instance.lifecycleState == null ||
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  void _detach() {
    for (final p in _positions) {
      p.removeListener(_onOffset);
      p.isScrollingNotifier.removeListener(_schedule);
    }
    _positions.clear();
    _scrolls.clear();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _detach();
    for (final axis in Axis.values) {
      final scroll = Scrollable.maybeOf(context, axis: axis);
      if (scroll != null) {
        _scrolls.add(scroll);
        _positions.add(scroll.position..addListener(_onOffset));
        scroll.position.isScrollingNotifier.addListener(_schedule);
      }
    }
    _schedule();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    setState(() => active = state == AppLifecycleState.resumed);
    _schedule();
  }

  @override
  void didChangeMetrics() => _schedule();

  bool get _scrolling => _positions.any((p) => p.isScrollingNotifier.value);

  // Measure once after the scroll settles. Direct jumps still need an update.
  void _onOffset() {
    if (!_scrolling) _schedule();
  }

  void _schedule() {
    if (pending) return;
    pending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      pending = false;
      if (!mounted) return;
      if (_scrolling) {
        if (visible) setState(() => visible = false);
        return;
      }
      final box = context.findRenderObject() as RenderBox?;
      if (box == null || !box.attached || !box.hasSize) return;
      var rect = box.localToGlobal(Offset.zero) & box.size;
      for (final scroll in _scrolls) {
        if (!scroll.mounted) return;
        final view = scroll.context.findRenderObject() as RenderBox?;
        if (view == null || !view.attached || !view.hasSize) return;
        rect = rect.intersect(view.localToGlobal(Offset.zero) & view.size);
      }
      if (visible != !rect.isEmpty) {
        setState(() => visible = !rect.isEmpty);
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _schedule();
    final enabled =
        widget.enabled &&
        active &&
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    return widget.builder(enabled && visible);
  }
}
