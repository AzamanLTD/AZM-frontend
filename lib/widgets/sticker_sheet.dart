import 'dart:async';
import 'package:azaman/config.dart';
import 'package:azaman/widgets/chat/message_input_style.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:azaman/services/sticker_delivery.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/sticker_history.dart';
import 'package:hugeicons_pro/hugeicons.dart';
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
    this.messageId,
    this.pickerTile = false,
    this.previewOnly = false,
  });
  final String? path;
  final double size;
  final bool loop;

  /// Cached grid neighbours show the bundled still until first visibility.
  final bool pickerTile;
  final bool previewOnly;

  /// Only chat messages own a playback budget. The picker handles its own taps.
  final Object? messageId;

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
    Widget preview() => Image.asset(
      asset.replaceFirst('/packs/', '/previews/').replaceFirst('.tgs', '.png'),
      fit: BoxFit.contain,
      errorBuilder: (_, __, ___) => Text(name),
    );

    if (previewOnly) return SizedBox.square(dimension: size, child: preview());

    final tier = azTierOf(context, ref);
    final moving =
        tier != AzTier.still && !MediaQuery.disableAnimationsOf(context);

    Widget artwork(
      bool play,
      Animation<double>? playback,
      ValueChanged<LottieComposition>? loaded,
      VoidCallback? replay,
    ) {
      return Semantics(
        image: true,
        label: '$name sticker',
        hint: replay == null ? null : 'Replay sticker',
        onTap: replay,
        excludeSemantics: true,
        child: GestureDetector(
          onTap: replay,
          child: SizedBox.square(
            dimension: size,
            child: animatedSticker(asset)
                ? LottieBuilder(
                    lottie: StickerFile(
                      asset,
                      bundle: ref.read(stickerFilesProvider),
                    ),
                    frameBuilder: (context, child, composition) =>
                        composition != null ? child : preview(),
                    frameRate: messageId != null && tier == AzTier.full
                        ? FrameRate.composition
                        : const FrameRate(30),
                    onLoaded: loaded,
                    controller:
                        playback ??
                        (moving
                            ? null
                            : const AlwaysStoppedAnimation<double>(.5)),
                    animate: play,
                    repeat: messageId == null && loop && tier == AzTier.full,
                    errorBuilder: (_, __, ___) => Text(name),
                  )
                : Image.asset(asset, errorBuilder: (_, __, ___) => Text(name)),
          ),
        ),
      );
    }

    return _ViewportMotion(
      key: ValueKey((asset, messageId)),
      enabled: moving,
      builder: (play, seen) {
        if (pickerTile && !seen && asset.endsWith('.tgs')) {
          return SizedBox.square(dimension: size, child: preview());
        }
        if (messageId == null || !moving || !animatedSticker(asset)) {
          return artwork(play, null, null, null);
        }
        return _MessagePlayback(
          identity: ('chat-sticker', messageId!, asset),
          play: play,
          passes: loop ? 2 : 1,
          artwork: artwork,
        );
      },
    );
  }
}

/// Keep the budget local to this route. Rebuilding or recycling a row must
/// not start a new pair of plays for a sticker already seen on this visit.
class _MessagePlayback extends StatefulWidget {
  const _MessagePlayback({
    required this.identity,
    required this.play,
    required this.passes,
    required this.artwork,
  });

  final Object identity;
  final bool play;
  final int passes;
  final Widget Function(
    bool,
    Animation<double>?,
    ValueChanged<LottieComposition>?,
    VoidCallback?,
  )
  artwork;

  @override
  State<_MessagePlayback> createState() => _MessagePlaybackState();
}

class _MessagePlaybackState extends State<_MessagePlayback>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this)
    ..addStatusListener(_status);
  PageStorageBucket? _bucket;
  int _completed = 0;
  bool _manual = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final storage = PageStorage.maybeOf(context);
    if (_bucket != storage) {
      _bucket = storage;
      _completed =
          storage?.readState(context, identifier: widget.identity) as int? ?? 0;
    }
    _sync();
  }

  @override
  void didUpdateWidget(_MessagePlayback oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _loaded(LottieComposition composition) {
    if (!mounted) return;
    _controller.duration = composition.duration;
    _sync();
  }

  void _sync() {
    if (!_manual && _completed >= widget.passes) {
      // The bundled stickers are checked for a visible midpoint.
      if (_controller.value != .5 || _controller.isAnimating) {
        _controller.value = .5;
      }
    } else if (!widget.play) {
      _controller.stop();
    } else if (_controller.duration != null && !_controller.isAnimating) {
      _controller.forward();
    }
  }

  void _status(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    if (!_manual) {
      _completed++;
      _bucket?.writeState(context, _completed, identifier: widget.identity);
    }
    _manual = false;
    // Never flash the first frame between the last pass and the resting pose.
    // A live second pass starts immediately at the original frame rate.
    if (_completed >= widget.passes) {
      _controller.value = .5;
    } else {
      _controller.reset();
      _sync();
    }
  }

  void _replay() {
    if (!widget.play ||
        _controller.duration == null ||
        _controller.isAnimating) {
      return;
    }
    _manual = true;
    _controller.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) =>
      widget.artwork(widget.play, _controller, _loaded, _replay);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}

/// One animated sticker's file, unpacked away from the page's own thread.
///
/// A sticker is 10 to 60 KB packed and up to 900 KB once unpacked. Read on the
/// page's thread, a sheet of them froze the page at the tap. They are read
/// [_together] at a time, in the order the page asks (what is in view first),
/// so opening the sheet does not start twenty readers at once on a phone with
/// little memory. Concurrent requests for the same file share one queue slot.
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
  static final _loading = <StickerFile, Future<LottieComposition>>{};

  @override
  Future<LottieComposition> load({BuildContext? context}) {
    // The page may be gone by the time its turn comes, so the bundle is taken
    // from it now.
    final files =
        bundle ??
        (context == null ? rootBundle : DefaultAssetBundle.of(context));
    final file = StickerFile(assetName, bundle: files);
    // AssetLottie keys include the bundle. An earlier read of the same name
    // does not guarantee that this bundle is cached, especially after eviction.
    return _loading.putIfAbsent(
      file,
      () => _inTurn(file).whenComplete(() {
        _loading.remove(file);
      }),
    );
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
      return await file._loadNow();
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
  final ValueChanged<String>? onInput;
  final ValueChanged<bool>? onSearch;
  final ValueChanged<bool>? onPreview;
  final VoidCallback? onSessionEnded;
  final bool allowTileMotion;
  const StickerSheet({
    super.key,
    required this.onStickerSelected,
    this.onInput,
    this.onSearch,
    this.onPreview,
    this.onSessionEnded,
    this.allowTileMotion = true,
  });

  @override
  ConsumerState<StickerSheet> createState() => _StickerSheetState();
}

final _history = Provider<StickerHistory>((ref) {
  final member = ref.watch(authProvider.select((a) => a.user?.id));
  final history = StickerHistory(member, chatStickers.keys.toSet());
  var disposed = false;
  ref.onDispose(() => disposed = true);
  unawaited(
    history.load().then((_) {
      if (!disposed) ref.notifyListeners();
    }),
  );
  return history;
});

class _StickerSheetState extends ConsumerState<StickerSheet> {
  bool sent = false;
  bool emoji = false;
  bool searching = false;
  String query = '';

  bool get docked => widget.onInput != null;

  void search(bool value) {
    if (!value) FocusScope.of(context).unfocus();
    setState(() {
      searching = value;
      emoji = false;
      query = '';
    });
    widget.onSearch?.call(value);
  }

  Widget tools(AzamanColors colors) {
    if (searching) {
      return Row(
        children: [
          Expanded(
            child: TextField(
              autofocus: true,
              autocorrect: false,
              enableSuggestions: false,
              enableIMEPersonalizedLearning: false,
              decoration: messageInputDecoration(
                hint: 'Search both packs',
                hintColor: colors.textSecondary,
              ),
              style: messageInputStyle(colors.textPrimary),
              onChanged: (s) => setState(() => query = s.trim().toLowerCase()),
            ),
          ),
          IconButton(
            tooltip: 'Close sticker search',
            icon: const Icon(HugeIconsStroke.cancel01),
            onPressed: () => search(false),
          ),
        ],
      );
    }
    Widget tool(
      String label,
      IconData icon,
      VoidCallback action, [
      bool selected = false,
    ]) => IconButton(
      tooltip: label,
      constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
      color: selected ? colors.accent : colors.textSecondary,
      icon: Icon(icon, size: 22),
      onPressed: action,
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        tool(
          'Emoji',
          HugeIconsStroke.smile,
          () => setState(() => emoji = true),
          emoji,
        ),
        tool(
          'Stickers',
          HugeIconsStroke.image01,
          () => setState(() => emoji = false),
          !emoji,
        ),
        tool('Search stickers', HugeIconsStroke.search01, () => search(true)),
        tool(
          'Backspace',
          HugeIconsStroke.eraser,
          () => widget.onInput?.call(''),
        ),
      ],
    );
  }

  Widget emojiGrid() => GridView.extent(
    maxCrossAxisExtent: 60,
    padding: const EdgeInsets.symmetric(horizontal: 6),
    children: [
      for (final glyph in const [
        '😀',
        '😂',
        '🥹',
        '🤣',
        '😍',
        '🥰',
        '😘',
        '😎',
        '🙌',
        '👏',
        '🙏',
        '🤝',
        '👍',
        '💪',
        '❤️',
        '💕',
        '💔',
        '🔥',
        '🎉',
        '💯',
        '😅',
        '🤔',
        '😉',
        '😜',
        '😭',
        '😢',
        '😤',
        '🥳',
        '🤗',
        '👋',
        '🤞',
        '🤩',
        '🫶',
        '🥲',
        '😋',
        '😇',
        '💛',
        '💚',
        '🖤',
        '💙',
        '👀',
        '🇬🇭',
      ])
        InkWell(
          onTap: () => widget.onInput?.call(glyph),
          child: Center(
            child: Text(glyph, style: const TextStyle(fontSize: 26)),
          ),
        ),
    ],
  );

  bool sessionEnded = false;

  bool get activeSession =>
      !sessionEnded && ref.read(authProvider).user?.id == member;

  late final String? member;

  @override
  void initState() {
    super.initState();
    member = ref.read(authProvider).user?.id;
    // The callback belongs to the chat that opened this sheet. Never let a
    // replacement account use it or inherit a preview from the old account.
    ref.listenManual(authProvider.select((a) => a.user?.id), (_, next) {
      if (next == member || sessionEnded) return;
      setState(() {
        sessionEnded = true;
        preview = null;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (docked) {
          widget.onSessionEnded?.call();
          return;
        }
        final route = ModalRoute.of(context);
        if (route is ModalBottomSheetRoute && route.isActive) {
          Navigator.of(context).removeRoute(route);
        }
      });
    });
  }

  final portal = OverlayPortalController();
  String? preview;
  final cells = <String, GlobalKey>{};

  void show(String path) {
    if (!activeSession || preview == path) return;
    setState(() => preview = path);
    widget.onPreview?.call(true);
    portal.show();
  }

  void dismiss() {
    widget.onPreview?.call(false);
    portal.hide();
    setState(() => preview = null);
  }

  void slide(String tab, Offset point) {
    for (final cell in cells.entries) {
      if (!cell.key.startsWith('$tab/')) continue;
      final box = cell.value.currentContext?.findRenderObject() as RenderBox?;
      if (box != null &&
          box.attached &&
          box.hasSize &&
          box.size.contains(box.globalToLocal(point))) {
        show(cell.key.substring(tab.length + 1));
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    if (!activeSession) return const SizedBox.shrink();
    final history = ref.watch(_history);
    final storage =
        !searching && !kIsWeb && member != null && !AppConfig.demoMode;
    final tabs = searching
        ? {
            'Results': {
              for (final entry in chatStickers.entries)
                if (entry.value.toLowerCase().contains(query))
                  entry.key: entry.value,
            },
          }
        : {
            if (!docked) ...stickerTabs,
            for (final entry in {
              'Favourites': history.favourites,
              'Recent': history.recent,
            }.entries)
              entry.key: {
                for (final path in entry.value) path: chatStickers[path]!,
              },
            if (docked) ...stickerTabs,
          };
    final bar = TabBar(
      labelColor: colors.textPrimary,
      unselectedLabelColor: colors.textSecondary,
      indicatorColor: colors.accent,
      isScrollable: true,
      tabAlignment: TabAlignment.start,
      labelPadding: EdgeInsets.symmetric(horizontal: docked ? 8 : 16),
      tabs: [
        for (final title in tabs.keys)
          if (!docked)
            Tab(height: 52, text: title)
          else if (title == 'Recent' || title == 'Favourites')
            Tab(
              height: 48,
              child: Tooltip(
                message: title,
                child: SizedBox(
                  width: 34,
                  child: Icon(
                    title == 'Recent'
                        ? HugeIconsStroke.clock01
                        : HugeIconsStroke.star,
                    size: 20,
                  ),
                ),
              ),
            )
          else
            Tab(
              height: 48,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Image.asset(
                    tabs[title]!.keys.first
                        .replaceFirst('/packs/', '/previews/')
                        .replaceFirst('.tgs', '.png'),
                    width: 26,
                    height: 26,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                  ),
                  const SizedBox(width: 4),
                  Text(title),
                ],
              ),
            ),
        if (storage)
          docked
              ? const Tab(
                  height: 48,
                  child: Tooltip(
                    message: 'Manage stickers',
                    child: SizedBox(
                      width: 34,
                      child: Icon(HugeIconsStroke.settings02, size: 20),
                    ),
                  ),
                )
              : const Tab(height: 52, text: 'Storage'),
      ],
    );
    final path = preview;
    final saved = history.favourites.contains(path);
    return PopScope(
      canPop: path == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && preview != null) dismiss();
      },
      child: OverlayPortal(
        controller: portal,
        overlayChildBuilder: (context) => path == null
            ? const SizedBox.shrink()
            : Stack(
                children: [
                  Positioned.fill(
                    child: ModalBarrier(
                      color: Colors.black38,
                      onDismiss: dismiss,
                      semanticsLabel: 'Close preview',
                    ),
                  ),
                  SafeArea(
                    child: Align(
                      alignment: const Alignment(0, -.65),
                      child: Material(
                        borderRadius: BorderRadius.circular(28),
                        color: colors.surface,
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Padding(
                                padding: const EdgeInsets.all(12),
                                child: PersonalSticker(path, size: 160),
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: saved
                                        ? 'Remove from favourites'
                                        : 'Add to favourites',
                                    onPressed: () {
                                      if (!activeSession) return;
                                      unawaited(history.toggle(path));
                                      dismiss();
                                    },
                                    icon: Icon(
                                      saved
                                          ? HugeIconsSolid.star
                                          : HugeIconsStroke.star,
                                      color: colors.textPrimary,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Close preview',
                                    onPressed: dismiss,
                                    icon: Icon(
                                      HugeIconsStroke.cancel01,
                                      color: colors.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
        child: TickerMode(
          enabled: path == null,
          child: SafeArea(
            top: false,
            child: DefaultTabController(
              key: ValueKey(searching),
              // Keep a populated pack open on first use, even with no history.
              initialIndex: docked && !searching ? 2 : 0,
              length: tabs.length + (storage ? 1 : 0),
              child: Container(
                height: docked ? null : 330,
                color: colors.surface,
                child: Column(
                  children: [
                    if (docked) tools(colors) else bar,
                    Expanded(
                      child: emoji
                          ? emojiGrid()
                          : TabBarView(
                              children: [
                                for (final tab in tabs.entries)
                                  if (tab.value.isEmpty)
                                    Center(
                                      child: Padding(
                                        padding: const EdgeInsets.all(16),
                                        child: Text(
                                          searching
                                              ? 'No matching stickers'
                                              : tab.key == 'Recent'
                                              ? 'Stickers you choose will appear here.'
                                              : 'Hold a sticker to add it to favourites.',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            color: colors.textSecondary,
                                          ),
                                        ),
                                      ),
                                    )
                                  else
                                    _StickerGrid(
                                      key: ValueKey(tab.key),
                                      docked: docked,
                                      allowTileMotion: widget.allowTileMotion,
                                      items: tab.value.entries.toList(
                                        growable: false,
                                      ),
                                      buildTile: (entry, play) => GestureDetector(
                                        key: cells.putIfAbsent(
                                          '${tab.key}/${entry.key}',
                                          () => GlobalKey(),
                                        ),
                                        onLongPressStart: (_) =>
                                            show(entry.key),
                                        onLongPressMoveUpdate: (event) => slide(
                                          tab.key,
                                          event.globalPosition,
                                        ),
                                        onLongPressCancel: () {
                                          if (preview != null) dismiss();
                                        },
                                        child: TooltipTheme(
                                          data: TooltipTheme.of(context)
                                              .copyWith(
                                                triggerMode:
                                                    TooltipTriggerMode.manual,
                                              ),
                                          child: IconButton(
                                            tooltip:
                                                'Send ${entry.value} sticker',
                                            icon: ExcludeSemantics(
                                              child: PersonalSticker(
                                                entry.key,
                                                size: 72,
                                                pickerTile: true,
                                                previewOnly: !play,
                                              ),
                                            ),
                                            onPressed: () {
                                              if (sent || preview != null) {
                                                return;
                                              }
                                              if (!activeSession) return;
                                              sent = true;
                                              unawaited(
                                                history.remember(entry.key),
                                              );
                                              if (!docked) {
                                                Navigator.pop(context);
                                              }
                                              widget.onStickerSelected(
                                                entry.key,
                                                animatedSticker(entry.key),
                                              );
                                            },
                                          ),
                                        ),
                                      ),
                                    ),
                                if (storage) const StickerStorage(),
                              ],
                            ),
                    ),
                    if (docked && !searching && !emoji) bar,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Only the first few visible stickers need animated thumbnails. All others
/// use the pack's small still and can still play in full on a long press.
class _StickerGrid extends StatefulWidget {
  const _StickerGrid({
    super.key,
    required this.docked,
    required this.allowTileMotion,
    required this.items,
    required this.buildTile,
  });

  final bool docked;
  final bool allowTileMotion;
  final List<MapEntry<String, String>> items;
  final Widget Function(MapEntry<String, String>, bool) buildTile;

  @override
  State<_StickerGrid> createState() => _StickerGridState();
}

class _StickerGridState extends State<_StickerGrid> {
  int first = 0;

  @override
  Widget build(BuildContext context) {
    final padding = widget.docked ? 4.0 : 12.0;
    final extent = widget.docked ? 76.0 : 100.0;
    return LayoutBuilder(
      builder: (context, bounds) {
        final width = bounds.maxWidth - padding * 2;
        final columns = width > 0 ? (width / extent).ceil() : 1;
        return NotificationListener<ScrollEndNotification>(
          onNotification: (notification) {
            if (!widget.docked || notification.depth != 0 || width <= 0) {
              return false;
            }
            final y = notification.metrics.pixels - padding;
            final row = (y / (width / columns)).round();
            final next = row < 0 ? 0 : row * columns;
            if (first != next) setState(() => first = next);
            return false;
          },
          child: GridView.builder(
            scrollCacheExtent: const ScrollCacheExtent.pixels(76),
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: extent,
            ),
            padding: EdgeInsets.all(padding),
            itemCount: widget.items.length,
            itemBuilder: (context, index) => widget.buildTile(
              widget.items[index],
              widget.allowTileMotion &&
                  (!widget.docked || (index >= first && index < first + 4)),
            ),
          ),
        );
      },
    );
  }
}

class StickerStorage extends ConsumerStatefulWidget {
  const StickerStorage({super.key, this.inline = false});

  final bool inline;

  @override
  ConsumerState<StickerStorage> createState() => _StickerStorageState();
}

class _StickerStorageState extends ConsumerState<StickerStorage> {
  bool saving = false;
  bool failed = false;

  Future<void> change(bool allow, {String? packId}) async {
    if (saving) return;
    setState(() {
      saving = true;
      failed = false;
    });
    final ok = await ref
        .read(stickerDownloadsProvider)
        .configure(allow, packId: packId);
    if (!mounted) return;
    ref.invalidate(stickerPackStorageProvider);
    setState(() {
      saving = false;
      failed = !ok;
    });
  }

  String _size(int? bytes) =>
      bytes == null ? '—' : '${(bytes / 1024).ceil()} KB';

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final state = ref.watch(stickerStorageInfoProvider);
    final packs = ref.watch(stickerPackStorageProvider);
    final info = state.asData?.value;
    final installed = ref.watch(installChatStickersProvider);
    final bytes = info?.bytes;
    final paused = info?.enabled == false;
    final remove = !paused || bytes != 0;
    final busy = saving || state.isLoading;
    final button = TextButton.styleFrom(
      foregroundColor: colors.textPrimary,
      minimumSize: const Size(48, 48),
    );
    final children = <Widget>[
      Text(
        'Sticker downloads · ${_size(bytes)}',
        style: TextStyle(
          fontWeight: FontWeight.bold,
          color: colors.textPrimary,
        ),
      ),
      const SizedBox(height: 6),
      Text(
        'Removing a download pauses its updates for everyone on this device. '
        'Both packs still work offline. Chats and favourites stay.',
        style: TextStyle(color: colors.textSecondary),
      ),
      if (!busy && (failed || info?.enabled == null || bytes == null))
        const Text('Could not verify storage. Try again.')
      else if (!busy && paused)
        const Text('Downloads paused.')
      else if (!busy && installed.isLoading)
        const Text('Checking sticker packs…')
      else if (!busy && installed.asData?.value != true)
        const Text('Update incomplete. Your built-in stickers still work.'),
      for (final entry
          in (packs.asData?.value ?? const <String, StickerStorageInfo>{})
              .entries)
        _packRow(
          entry.key,
          entry.value,
          button,
          colors.textPrimary,
          busy || packs.isLoading,
        ),
      if (remove)
        TextButton(
          style: button,
          onPressed: busy ? null : () => change(false),
          child: const Text('Remove downloads'),
        ),
      TextButton(
        style: button,
        onPressed: busy || installed.isLoading || info?.enabled == null
            ? null
            : paused
            ? () => change(true)
            : () {
                setState(() => failed = false);
                ref.read(stickerDownloadsProvider).checkForUpdates();
              },
        child: Text(paused ? 'Resume downloads' : 'Check for updates'),
      ),
    ];
    const padding = EdgeInsets.all(16);
    if (!widget.inline) return ListView(padding: padding, children: children);
    return Padding(
      padding: padding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  Widget _packRow(
    String id,
    StickerStorageInfo info,
    ButtonStyle button,
    Color color,
    bool busy,
  ) {
    final name = switch (id) {
      'boys-club' => 'Boys Club',
      'resistance-dog' => 'Resistance Dog',
      _ => id,
    };
    Widget action(bool allow) {
      final label = allow ? 'Resume' : 'Remove';
      return TextButton(
        key: ValueKey('sticker-${label.toLowerCase()}-$id'),
        style: button,
        onPressed: busy || info.enabled == null
            ? null
            : () => change(allow, packId: id),
        child: Text(label, semanticsLabel: '$label $name download'),
      );
    }

    return Row(
      children: [
        Expanded(
          child: Text(
            '$name · ${_size(info.bytes)}',
            style: TextStyle(color: color),
          ),
        ),
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (info.enabled != false || info.bytes != 0) action(false),
            if (info.enabled == false) action(true),
          ],
        ),
      ],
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
  final Widget Function(bool play, bool seen) builder;
  @override
  State<_ViewportMotion> createState() => _ViewportMotionState();
}

class _ViewportMotionState extends State<_ViewportMotion>
    with WidgetsBindingObserver {
  final _scrolls = <ScrollableState>[];
  final _positions = <ScrollPosition>[];
  bool visible = false, pending = false, seen = false;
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
        setState(() {
          visible = !rect.isEmpty;
          // Keep a decoded composition mounted across drags. Only a new
          // offscreen tile waits for the viewport to settle.
          if (visible) seen = true;
        });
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
    return widget.builder(enabled && visible, seen);
  }
}
