// =============================================================================
// AZAMAN — Story Editor Screen
//
// Post-capture editor with:
//   • Text (add, move, edit, remove)
//   • Sticker emojis (add, move, remove)
//   • Freehand drawing (each stroke keeps its own colour and brush size)
//   • Filter selection
//
// Photos are edited on a fixed 9:16 canvas that is scaled to fit the screen.
// Every position is stored in canvas units, so opening a tool or the keyboard
// never moves an edit against the photo, and the published picture is the
// same 1080 x 1920 on every phone. Videos are published as recorded.
// =============================================================================

import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:azaman/widgets/chat/chat_emoji.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http_parser/http_parser.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:image_picker/image_picker.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/story_sale.dart';
import 'package:azaman/providers/close_friends_provider.dart';
import 'package:azaman/providers/story_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/story_camera_screen.dart';
import 'package:azaman/screens/story_publish.dart';
import 'package:azaman/services/store_shelf.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/captured_media.dart';
import 'package:azaman/widgets/stories/store_sale_picker.dart';
import 'package:azaman/widgets/stories/story_audience.dart';
import 'package:azaman/widgets/stories/viewer/story_pending_note.dart';

/// The editing canvas. Exported at three times this size: 1080 x 1920.
const Size _canvasSize = Size(360, 640);
const double _exportScale = 3;
const int _historyLimit = 100;

// Available stickers
const _stickers = [
  '🔥',
  '⭐',
  '❤️',
  '🎉',
  '✨',
  '👏',
  '💯',
  '🚀',
  '😂',
  '😍',
  '🤩',
  '👍',
  '💰',
  '🏆',
  '🌟',
  '🎁',
];

// Text and brush colours, with the names read out by screen readers.
const _inkColors = <(Color, String)>[
  (Color(0xFFFFFFFF), 'White'),
  (Color(0xFF000000), 'Black'),
  (Color(0xFFFF0000), 'Red'),
  (Color(0xFF00FF00), 'Green'),
  (Color(0xFF00B4D8), 'Blue'),
  (Color(0xFFFFD700), 'Yellow'),
  (Color(0xFFFF00FF), 'Pink'),
  (Color(0xFF8B4513), 'Brown'),
];

enum EditMode { none, text, sticker, draw }

@immutable
class _OverlayItem {
  const _OverlayItem({
    required this.id,
    required this.center,
    this.text,
    this.sticker,
    this.color = Colors.white,
  });

  final int id;

  /// The middle of the item, in canvas units.
  final Offset center;
  final String? text;
  final String? sticker;
  final Color color;

  _OverlayItem copyWith({Offset? center, String? text, Color? color}) =>
      _OverlayItem(
        id: id,
        center: center ?? this.center,
        text: text ?? this.text,
        sticker: sticker,
        color: color ?? this.color,
      );
}

class _Stroke {
  _Stroke(this.color, this.width, this.points);
  final Color color;
  final double width;
  final List<Offset> points;
}

/// Everything the person has done to the photo. Never changed in place, so
/// undo is stepping back to the previous one.
@immutable
class _StoryEdit {
  const _StoryEdit({
    this.items = const [],
    this.strokes = const [],
    this.filter = StoryFilter.none,
  });

  final List<_OverlayItem> items;
  final List<_Stroke> strokes;
  final StoryFilter filter;

  _StoryEdit copyWith({
    List<_OverlayItem>? items,
    List<_Stroke>? strokes,
    StoryFilter? filter,
  }) => _StoryEdit(
    items: items ?? this.items,
    strokes: strokes ?? this.strokes,
    filter: filter ?? this.filter,
  );

  _StoryEdit replacing(int id, _OverlayItem Function(_OverlayItem) change) =>
      copyWith(
        items: [for (final item in items) item.id == id ? change(item) : item],
      );

  _StoryEdit without(int id) => copyWith(
    items: [
      for (final item in items)
        if (item.id != id) item,
    ],
  );
}

class StoryEditorScreen extends ConsumerStatefulWidget {
  final XFile mediaFile;
  final bool isVideo;
  final StoryFilter initialFilter;

  /// The server confirmed the story. Not called when [onSending] is set.
  final VoidCallback onPublish;

  /// The story is ready and on its way, but not confirmed. A host that sets
  /// this closes the editor here and leaves the rest to the member's own ring.
  final VoidCallback? onSending;

  const StoryEditorScreen({
    super.key,
    required this.mediaFile,
    this.isVideo = false,
    this.initialFilter = StoryFilter.none,
    required this.onPublish,
    this.onSending,
  });

  @override
  ConsumerState<StoryEditorScreen> createState() => _StoryEditorScreenState();
}

class _StoryEditorScreenState extends ConsumerState<StoryEditorScreen> {
  final _canvasKey = GlobalKey();
  final _textController = PersonNameController();
  final List<_StoryEdit> _history = [];
  late _StoryEdit _edit;

  /// The edit as it was before the drag now under the finger.
  _StoryEdit? _dragFrom;
  _Stroke? _liveStroke;

  EditMode _mode = EditMode.none;
  int? _selectedId;
  int? _editingId;
  int _nextId = 0;
  Color _drawColor = Colors.white;
  double _brushSize = 4;
  Color _textColor = Colors.white;

  bool _ready = false;
  bool _posting = false;
  bool _posted = false;
  bool _mayBePosted = false;
  bool _asking = false;
  String? _notice;

  /// The story as the outbox knows it, once handed over.
  String? _pendingId;

  bool get _dirty =>
      _history.isNotEmpty ||
      _dragFrom != null ||
      _liveStroke != null ||
      (_mode == EditMode.text && _textController.text.trim().isNotEmpty);

  @override
  void initState() {
    super.initState();
    // A video is sent as recorded, so it must not be previewed with a filter
    // that would not be published.
    _edit = _StoryEdit(
      filter: widget.isVideo ? StoryFilter.none : widget.initialFilter,
    );
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  // ── Edits and undo ──
  // The helpers here change state without calling setState; callers wrap them.

  void _remember(_StoryEdit previous) {
    _history.add(previous);
    if (_history.length > _historyLimit) _history.removeAt(0);
  }

  /// Turns a drag or stroke still in progress into one finished step.
  void _settle() {
    final from = _dragFrom;
    _dragFrom = null;
    if (from != null && !identical(from, _edit)) _remember(from);
    final stroke = _liveStroke;
    _liveStroke = null;
    if (stroke != null) {
      _remember(_edit);
      _edit = _edit.copyWith(strokes: [..._edit.strokes, stroke]);
    }
  }

  void _apply(_StoryEdit next) {
    _settle();
    _remember(_edit);
    _edit = next;
  }

  void _commitText() {
    final text = _textController.text.trim();
    final existing = _itemWith(_editingId);
    if (existing != null) {
      if (text.isEmpty) {
        _apply(_edit.without(existing.id));
        _selectedId = null;
      } else if (text != existing.text || _textColor != existing.color) {
        _apply(
          _edit.replacing(
            existing.id,
            (item) => item.copyWith(text: text, color: _textColor),
          ),
        );
      }
    } else if (text.isNotEmpty) {
      _addItem(text: text, color: _textColor);
      AzamanHaptics.commit();
    }
    _textController.clear();
    _editingId = null;
  }

  void _addItem({String? text, String? sticker, Color color = Colors.white}) {
    // Each new item lands a little lower, so it never hides the last one.
    final step = _edit.items.length % 6;
    final item = _OverlayItem(
      id: _nextId++,
      center: Offset(_canvasSize.width / 2, 200.0 + step * 28),
      text: text,
      sticker: sticker,
      color: color,
    );
    _apply(_edit.copyWith(items: [..._edit.items, item]));
  }

  _OverlayItem? _itemWith(int? id) {
    for (final item in _edit.items) {
      if (item.id == id) return item;
    }
    return null;
  }

  // ── Actions ──

  void _undo() {
    if (_posting || _asking) return;
    setState(() {
      _settle();
      if (_history.isNotEmpty) _edit = _history.removeLast();
      if (_itemWith(_selectedId) == null) _selectedId = null;
    });
    AzamanHaptics.nav();
  }

  void _openText([_OverlayItem? item]) {
    setState(() {
      _editingId = item?.id;
      _textController.text = item?.text ?? '';
      if (item != null) _textColor = item.color;
      _mode = EditMode.text;
    });
  }

  /// Closes the open tool, keeping what was typed.
  void _finishTool() {
    setState(() {
      _settle();
      if (_mode == EditMode.text) _commitText();
      _mode = EditMode.none;
    });
  }

  void _addSticker(String sticker) {
    setState(() => _addItem(sticker: sticker));
    AzamanHaptics.toggle();
  }

  void _removeSelected() {
    final id = _selectedId;
    if (id == null) return;
    setState(() {
      _apply(_edit.without(id));
      _selectedId = null;
    });
    AzamanHaptics.toggle();
  }

  void _moveItem(int id, Offset delta) {
    setState(() {
      _edit = _edit.replacing(id, (item) {
        // The middle stays on the canvas, so an item can always be caught
        // again.
        final to = item.center + delta;
        return item.copyWith(
          center: Offset(
            to.dx.clamp(0.0, _canvasSize.width),
            to.dy.clamp(0.0, _canvasSize.height),
          ),
        );
      });
    });
  }

  // ── Leaving ──

  Future<void> _onBack() async {
    if (_posting) {
      setState(() => _notice = 'Your story is being made ready. One moment.');
      return;
    }
    if (_mode != EditMode.none) {
      _finishTool();
      return;
    }
    await _leave();
  }

  Future<void> _leave() async {
    if (_posting || _asking) return;
    if (_dirty || _mayBePosted) {
      _asking = true;
      final leave = await AzamanConfirmSheet.show(
        context,
        title: 'Discard this story?',
        message: _mayBePosted
            ? 'The last attempt was not confirmed, so it may already be posted. This copy will be lost.'
            : 'Your edits will be lost.',
        confirmLabel: 'Discard',
        cancelLabel: 'Keep editing',
        destructive: true,
      );
      _asking = false;
      if (leave != true) return;
    }
    if (!mounted) return;
    // pop, not maybePop: PopScope would send maybePop back here.
    Navigator.of(context).pop();
  }

  // ── Selling ──

  /// What a shop's owner sells from this story, and the shop. Choosing
  /// something posts the story in the shop's name.
  List<StorySaleItem> _selling = const [];
  BusinessProfile? _seller;

  /// Kept for close friends. A story that sells is for everyone.
  bool _closeOnly = false;

  Future<void> _chooseSale(BusinessProfile seller) async {
    final chosen = await pickStorySale(
      context,
      business: seller,
      chosen: _selling,
    );
    if (chosen == null || !mounted) return;
    setState(() {
      _selling = chosen;
      _seller = seller;
    });
  }

  // ── Publishing ──

  Future<void> _publish() async {
    if (!_ready || _posting || _asking) return;
    if (_mayBePosted) {
      _asking = true;
      final again = await confirmPostStoryAgain(context);
      _asking = false;
      if (!again || !mounted) return;
    }
    setState(() {
      _settle();
      _posting = true;
      _notice = null;
      _selectedId = null;
      _mode = EditMode.none;
    });
    final seller = _selling.isEmpty ? null : _seller;
    final Future<StoryPublishFailure?> outcome;
    try {
      final upload = widget.isVideo
          ? await readStoryMedia(widget.mediaFile, video: true)
          : await _exportPhoto();
      if (!mounted) return;
      final sent = ref
          .read(storyOutboxProvider)
          .post(
            upload.meant(
              sale: seller == null ? null : StorySale.of(seller.id, _selling),
              closeFriends: _closeOnly,
            ),
            video: widget.isVideo,
            path: widget.isVideo ? widget.mediaFile.path : null,
            replacing: _pendingId,
          );
      _pendingId = sent.id;
      outcome = sent.outcome;
    } on StoryPublishFailure catch (failure) {
      _publishFailed(failure);
      return;
    } catch (_) {
      // Only preparing the file can end up here; the outbox reports what
      // became of the upload.
      _publishFailed(
        const StoryPublishFailure(
          'Your story could not be prepared, so nothing was sent.',
        ),
      );
      return;
    }
    // The outbox owns the story now, shows it in the member's own ring and
    // says there what became of it. _posting stays true: Publish must not come
    // back to life while the screen is closing.
    final leave = widget.onSending;
    if (leave != null) return leave();
    final failure = await outcome;
    if (failure != null) return _publishFailed(failure);
    if (!mounted) return;
    AzamanHaptics.confirm();
    setState(() => _posted = true);
    widget.onPublish();
  }

  void _publishFailed(StoryPublishFailure failure) {
    if (!mounted) return;
    setState(() {
      _posting = false;
      // A later refusal does not settle an earlier attempt that was never
      // confirmed.
      _mayBePosted = _mayBePosted || failure.mayBePosted;
      _notice = '${failure.message} Your work is still here.';
    });
  }

  Future<StoryUpload> _exportPhoto() async {
    // Let the selection frame leave the canvas before it is captured.
    await WidgetsBinding.instance.endOfFrame;
    final boundary =
        _canvasKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final frame = await boundary.toImage(pixelRatio: _exportScale);
    try {
      final data = await frame.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('The story could not be encoded.');
      return StoryUpload(
        bytes: data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        name: 'story.png',
        type: MediaType('image', 'png'),
      );
    } finally {
      frame.dispose();
    }
  }

  // ── Build ──

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final onAccent = colors.accent.computeLuminance() > .179
        ? Colors.black
        : Colors.white;
    final selected = _itemWith(_selectedId);
    final notice = _notice;
    final seller = ref.watch(storySellerProvider);
    final audience = ref.watch(storyAudienceOfferedProvider);

    return PopScope<Object?>(
      canPop:
          _posted ||
          (!_posting && _mode == EditMode.none && !_dirty && !_mayBePosted),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: AbsorbPointer(
        absorbing: _posting,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: SafeArea(
            child: Column(
              children: [
                // ── Top bar ──
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Close editor',
                        icon: const Icon(
                          HugeIconsStroke.cancel01,
                          color: Colors.white,
                        ),
                        onPressed: _leave,
                      ),
                      if (!widget.isVideo)
                        IconButton(
                          tooltip: 'Undo',
                          color: Colors.white,
                          disabledColor: Colors.white30,
                          icon: const Icon(HugeIconsStroke.undo02),
                          onPressed: _history.isEmpty ? null : _undo,
                        ),
                      const Spacer(),
                      if (_mode != EditMode.none)
                        TextButton(
                          onPressed: _finishTool,
                          style: TextButton.styleFrom(
                            foregroundColor: Colors.white,
                            minimumSize: const Size(68, 48),
                          ),
                          child: const Text('Done'),
                        )
                      else
                        FilledButton(
                          onPressed: _ready && !_posting ? _publish : null,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(100, 48),
                            backgroundColor: colors.accent,
                            foregroundColor: onAccent,
                            disabledBackgroundColor: Colors.white24,
                            disabledForegroundColor: Colors.white70,
                          ),
                          child: Text(
                            _posted
                                ? 'Posted'
                                : _posting
                                ? 'Posting...'
                                : 'Publish',
                          ),
                        ),
                    ],
                  ),
                ),

                if (audience && _selling.isEmpty && _mode == EditMode.none)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: StoryAudiencePill(
                      closeOnly: _closeOnly,
                      onChanged: (on) => setState(() => _closeOnly = on),
                    ),
                  ),

                // Only for somebody with a shop, on a server that takes it.
                if (seller != null && _mode == EditMode.none)
                  TextButton.icon(
                    key: const ValueKey('story-sell'),
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white,
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: () => _chooseSale(seller),
                    icon: const Icon(HugeIconsStroke.shoppingBag01, size: 18),
                    label: Text(
                      _selling.isEmpty
                          ? 'Sell something from ${seller.businessName}'
                          : 'Selling ${_selling.length} as '
                                '${seller.businessName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),

                // Stays until the next attempt, unlike a snack bar.
                if (notice != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        notice,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ),

                // ── Media preview with overlays ──
                Expanded(
                  key: const ValueKey('story-preview'),
                  child: SizedBox.expand(child: _preview(colors)),
                ),

                // ── Text input (when in text mode) ──
                if (_mode == EditMode.text) ...[
                  _InkRow(
                    value: _textColor,
                    accent: colors.accent,
                    onChanged: (c) => setState(() => _textColor = c),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            textCapitalization: TextCapitalization.sentences,
                            controller: _textController,
                            autofocus: true,
                            maxLength: 200,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                            ),
                            decoration: InputDecoration(
                              hintText: 'Type something...',
                              counterText: '',
                              hintStyle: TextStyle(
                                color: Colors.white.withValues(alpha: 0.6),
                              ),
                              filled: true,
                              fillColor: Colors.white.withValues(alpha: 0.1),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(24),
                                borderSide: BorderSide.none,
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                            ),
                            onSubmitted: (_) => _finishTool(),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: _editingId == null
                              ? 'Add text'
                              : 'Save text',
                          onPressed: _finishTool,
                          style: IconButton.styleFrom(
                            minimumSize: const Size(48, 48),
                            backgroundColor: colors.accent,
                            foregroundColor: onAccent,
                          ),
                          icon: Icon(
                            _editingId == null
                                ? HugeIconsStroke.add01
                                : HugeIconsStroke.tick02,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                // ── Sticker picker ──
                if (_mode == EditMode.sticker)
                  SizedBox(
                    height: 80,
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: _stickers.length,
                      itemBuilder: (context, index) {
                        return GestureDetector(
                          onTap: () => _addSticker(_stickers[index]),
                          child: Container(
                            width: 56,
                            height: 56,
                            margin: const EdgeInsets.symmetric(horizontal: 4),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Center(
                              child: Text(
                                _stickers[index],
                                style: nativeEmojiStyle.copyWith(fontSize: 28),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),

                // ── Draw tools ──
                if (_mode == EditMode.draw) ...[
                  _InkRow(
                    value: _drawColor,
                    accent: colors.accent,
                    onChanged: (c) => setState(() => _drawColor = c),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Slider(
                      value: _brushSize,
                      min: 1,
                      max: 12,
                      activeColor: colors.accent,
                      semanticFormatterCallback: (v) =>
                          'Brush size ${v.round()}',
                      onChanged: (v) => setState(() => _brushSize = v),
                    ),
                  ),
                ],

                // ── Bottom toolbar ──
                if (_mode == EditMode.none && !widget.isVideo)
                  Padding(
                    padding: const EdgeInsets.only(top: 8, bottom: 16),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: selected != null
                          ? [
                              if (selected.text != null)
                                _ToolButton(
                                  icon: HugeIconsStroke.pencilEdit02,
                                  label: 'Edit text',
                                  onTap: () => _openText(selected),
                                ),
                              _ToolButton(
                                icon: HugeIconsStroke.delete02,
                                label: 'Remove',
                                onTap: _removeSelected,
                              ),
                            ]
                          : [
                              _ToolButton(
                                icon: HugeIconsSolid.text,
                                label: 'Text',
                                onTap: _openText,
                              ),
                              _ToolButton(
                                icon: HugeIconsSolid.star,
                                label: 'Sticker',
                                onTap: () =>
                                    setState(() => _mode = EditMode.sticker),
                              ),
                              _ToolButton(
                                icon: HugeIconsStroke.paintBrush01,
                                label: 'Draw',
                                onTap: () =>
                                    setState(() => _mode = EditMode.draw),
                              ),
                              _ToolButton(
                                icon: HugeIconsStroke.paintBoard,
                                label: 'Filter',
                                onTap: () => _showFilterSheet(colors),
                              ),
                            ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _preview(AzamanColors colors) {
    final media = CapturedMedia(
      file: widget.mediaFile,
      video: widget.isVideo,
      onReady: () {
        if (mounted) setState(() => _ready = true);
      },
    );
    if (widget.isVideo) {
      return ClipRRect(borderRadius: BorderRadius.circular(16), child: media);
    }
    final drawing = _mode == EditMode.draw;
    final live = _liveStroke;
    return FittedBox(
      child: SizedBox.fromSize(
        key: const ValueKey('story-canvas'),
        size: _canvasSize,
        // The rounded corners and hairline are the editor's, not the story's,
        // so they sit outside the captured area.
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(16)),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white24),
          ),
          child: GestureDetector(
            // A line starts where the finger landed.
            dragStartBehavior: DragStartBehavior.down,
            onTapUp: (details) {
              if (!drawing) {
                _finishTool();
                setState(() => _selectedId = null);
                return;
              }
              setState(() {
                _settle();
                _liveStroke = _Stroke(_drawColor, _brushSize, [
                  details.localPosition,
                ]);
                _settle();
              });
            },
            onPanStart: !drawing
                ? null
                : (details) => setState(() {
                    _settle();
                    _liveStroke = _Stroke(_drawColor, _brushSize, [
                      details.localPosition,
                    ]);
                  }),
            onPanUpdate: !drawing
                ? null
                : (details) => setState(
                    () => _liveStroke?.points.add(details.localPosition),
                  ),
            onPanEnd: !drawing ? null : (_) => setState(_settle),
            child: RepaintBoundary(
              key: _canvasKey,
              // The phone's text size must not change what is published.
              child: MediaQuery.withNoTextScaling(
                child: ColoredBox(
                  color: Colors.black,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColorFiltered(
                        colorFilter: _edit.filter.colorFilter,
                        child: media,
                      ),
                      if (_edit.strokes.isNotEmpty || live != null)
                        CustomPaint(
                          key: const ValueKey('story-doodle'),
                          painter: _DoodlePainter([..._edit.strokes, ?live]),
                        ),
                      for (final item in _edit.items)
                        _overlay(item, colors, drawing),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _overlay(_OverlayItem item, AzamanColors colors, bool drawing) {
    final text = item.text;
    return Positioned(
      key: ValueKey('story-item-${item.id}'),
      left: item.center.dx,
      top: item.center.dy,
      child: FractionalTranslation(
        translation: const Offset(-0.5, -0.5),
        // While drawing, a line may start on top of an item.
        child: IgnorePointer(
          ignoring: drawing,
          child: GestureDetector(
            onTap: () {
              _finishTool();
              setState(() => _selectedId = item.id);
            },
            onPanStart: (_) => setState(() {
              _settle();
              _dragFrom = _edit;
              _selectedId = item.id;
            }),
            onPanUpdate: (details) => _moveItem(item.id, details.delta),
            onPanEnd: (_) => setState(_settle),
            child: Container(
              constraints: BoxConstraints(maxWidth: _canvasSize.width - 32),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              // Drawn over the item, so selecting never shifts it.
              foregroundDecoration: item.id == _selectedId
                  ? BoxDecoration(
                      border: Border.all(color: colors.accent, width: 1.5),
                      borderRadius: BorderRadius.circular(8),
                    )
                  : null,
              child: text != null
                  ? Text.rich(
                      chatGlyphs(text),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: item.color,
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        shadows: const [
                          Shadow(
                            color: Colors.black54,
                            blurRadius: 4,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                    )
                  : Text(
                      item.sticker!,
                      style: nativeEmojiStyle.copyWith(fontSize: 80),
                    ),
            ),
          ),
        ),
      ),
    );
  }

  void _showFilterSheet(AzamanColors colors) {
    // NEW-B: Whisper weight — a single-row, tap-to-pick strip with no commit
    // row and a fixed 80px body, comfortably under the 45% ceiling. classify()
    // agrees (not scrollable vertically, bounded height).
    //
    // The old call hardcoded `Colors.black87` for the surface and
    // `Colors.white` / `Colors.white70` for the labels, so this sheet was the
    // one place in the story editor that ignored the palette. The Whisper
    // surface supplies surface, radius, safe-area and scrim; the labels now
    // read `colors` like the rest of the screen.
    AzamanSheet.showWhisper<void>(
      context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        child: AzStaggeredColumn(
          children: [
            Text(
              'Filters',
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 80,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: StoryFilter.values.length,
                itemBuilder: (context, index) {
                  final filter = StoryFilter.values[index];
                  final isSelected = filter == _edit.filter;
                  return GestureDetector(
                    onTap: () {
                      AzamanHaptics.nav();
                      if (!isSelected) {
                        setState(() => _apply(_edit.copyWith(filter: filter)));
                      }
                      Navigator.pop(ctx);
                    },
                    child: Container(
                      width: 64,
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      child: Column(
                        children: [
                          Container(
                            width: 56,
                            height: 56,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: isSelected
                                    ? colors.accent
                                    : Colors.transparent,
                                width: 2,
                              ),
                              color: filter.thumbTint,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            filter.label,
                            style: TextStyle(
                              color: isSelected
                                  ? colors.accent
                                  : colors.textTertiary,
                              fontSize: 10,
                              fontWeight: isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A scrolling row of colours with full-size touch targets.
class _InkRow extends StatelessWidget {
  const _InkRow({
    required this.value,
    required this.accent,
    required this.onChanged,
  });

  final Color value;
  final Color accent;
  final ValueChanged<Color> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          for (final (color, name) in _inkColors)
            Semantics(
              button: true,
              selected: color == value,
              label: name,
              child: GestureDetector(
                key: ValueKey('story-ink-$name'),
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(color),
                child: SizedBox.square(
                  dimension: 48,
                  child: Center(
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: color == value ? accent : Colors.white24,
                          width: color == value ? 3 : 1,
                        ),
                      ),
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

class _ToolButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _ToolButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tile = Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Icon(icon, color: Colors.white, size: 22),
    );
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (MediaQuery.disableAnimationsOf(context))
              tile
            else
              tile.animate().fadeIn(duration: 200.ms),
            const SizedBox(height: 4),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DoodlePainter extends CustomPainter {
  _DoodlePainter(this.strokes);

  final List<_Stroke> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    for (final stroke in strokes) {
      final paint = Paint()..color = stroke.color;
      if (stroke.points.length == 1) {
        canvas.drawCircle(stroke.points.first, stroke.width / 2, paint);
        continue;
      }
      paint
        ..strokeWidth = stroke.width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      canvas.drawPath(Path()..addPolygon(stroke.points, false), paint);
    }
  }

  // The stroke under the finger grows in place.
  @override
  bool shouldRepaint(covariant _DoodlePainter oldDelegate) => true;
}
