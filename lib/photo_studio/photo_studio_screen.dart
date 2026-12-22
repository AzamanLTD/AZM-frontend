// lib/photo_studio/photo_studio_screen.dart
// =============================================================================
// Product Photo Studio: the editor.
//
// One screen, six tools, in the order the work is done:
//   Cut out     find the product; smooth its edge
//   Brush       erase what should go, restore what should stay
//   Background  white, a colour, nothing, or the business's own photo
//   Shadow      set the product down on a surface, or lift it
//   Adjust      light and colour
//   Frame       square, menu or tall; move, resize and turn the product
//
// Undo and redo cover everything. Hold the eye to see the photo as taken.
// Done draws the picture at full size and hands it to [onSave]; the editor
// only closes when saving worked, so a dropped connection never costs the
// edit.
// =============================================================================

import 'package:azaman/assistant/assistant_routes.dart';
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import 'cutout_engine.dart';
import 'garment_alignment.dart';
import 'cutout_engine_subject.dart';
import 'studio_backdrops.dart';
import 'studio_canvas.dart';
import 'studio_controller.dart';
import 'studio_export.dart';
import 'studio_models.dart';

/// Saves the exported files (an upload, usually) and returns what the editor
/// should hand back to whoever opened it. Throw [StudioSaveFailure] with a
/// sentence for staff when it did not work.
typedef StudioSave = Future<Object?> Function(StudioOutput output);

/// Lets staff take or choose a picture; returns its path, or null.
typedef StudioPickPhoto = Future<String?> Function(ImageSource source);

class StudioSaveFailure implements Exception {
  const StudioSaveFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The engines the studio offers, best first.
List<CutoutEngine> defaultStudioEngines() => [
  SubjectCutoutEngine(),
  const PlainBackgroundEngine(),
  const ManualCutoutEngine(),
];

/// Takes or chooses a picture at a size the studio works with comfortably on
/// any phone.
Future<String?> pickStudioPhoto(ImageSource source) async {
  final picked = await ImagePicker().pickImage(
    source: source,
    maxWidth: 2400,
    maxHeight: 2400,
    imageQuality: 95,
    preferredCameraDevice: CameraDevice.rear,
  );
  return picked?.path;
}

enum StudioTool {
  cutOut('Cut out', Icons.auto_fix_high_rounded),
  brush('Brush', Icons.brush_rounded),
  background('Background', Icons.wallpaper_rounded),
  shadow('Shadow', Icons.blur_on_rounded),
  adjust('Adjust', Icons.tune_rounded),
  frame('Frame', Icons.crop_rounded);

  const StudioTool(this.label, this.icon);
  final String label;
  final IconData icon;
}

class PhotoStudioScreen extends StatefulWidget {
  const PhotoStudioScreen({
    super.key,
    this.photoPath,
    this.controller,
    this.onSave,
    this.engines,
    this.backdrops,
    this.pickPhoto = pickStudioPhoto,
    this.exportDirectory,
    this.accent = const Color(0xFF34D399),
    this.title = 'Photo Studio',
    this.initialTool = StudioTool.cutOut,
  }) : assert(photoPath != null || controller != null);

  /// The photo to edit. Not needed when [controller] already holds one.
  final String? photoPath;

  /// A controller that already holds a photo (the caller keeps ownership).
  final PhotoStudioController? controller;

  final StudioSave? onSave;
  final List<CutoutEngine>? engines;
  final StudioBackdropStore? backdrops;
  final StudioPickPhoto pickPhoto;

  /// Where exported files are written. A temporary folder by default.
  final Directory? exportDirectory;
  final Color accent;
  final String title;
  final StudioTool initialTool;

  @override
  State<PhotoStudioScreen> createState() => _PhotoStudioScreenState();
}

class _PhotoStudioScreenState extends State<PhotoStudioScreen>
    with HideAssistant<PhotoStudioScreen> {
  late final PhotoStudioController _controller;
  late final bool _ownsController;
  late final StudioBackdropStore _backdropStore;
  final GlobalKey<StudioBrushViewState> _brushKey =
      GlobalKey<StudioBrushViewState>();

  late StudioTool _tool;
  MaskStrokeMode _brushMode = MaskStrokeMode.erase;
  double _brushSize = 46;
  double _brushSoftness = 0.3;
  bool _brushZoomed = false;
  bool _comparing = false;
  bool _saving = false;

  /// Counts tries at saving, so one that was stopped cannot close the editor
  /// or report an error when it answers late.
  int _saveAttempt = 0;
  bool _picking = false;

  /// True while a background just picked is being kept on this phone. Done
  /// and the tools wait for it, or the picture could be saved without it.
  bool _addingBackdrop = false;
  String? _saveError;
  List<StudioBackdrop> _backdrops = const [];
  bool _customColour = false;
  HSLColor _custom = const HSLColor.fromAHSL(1, 150, 0.35, 0.88);

  @override
  void initState() {
    super.initState();
    _tool = widget.initialTool;
    _ownsController = widget.controller == null;
    _controller =
        widget.controller ??
        PhotoStudioController(
          engines: widget.engines ?? defaultStudioEngines(),
        );
    _backdropStore = widget.backdrops ?? StudioBackdropStore();
    final path = widget.photoPath;
    if (_ownsController && path != null) unawaited(_controller.open(path));
    unawaited(_loadBackdrops());
  }

  @override
  void dispose() {
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  Future<void> _loadBackdrops() async {
    final list = await _backdropStore.list();
    if (mounted) setState(() => _backdrops = list);
  }

  // ── Leaving and saving ────────────────────────────────────────────────────

  Future<void> _close() async {
    if (_saving) {
      _stopSaving();
      return;
    }
    _controller.finishLive();
    if (!_controller.isDirty) {
      // pop, not maybePop: this screen's PopScope sends every "maybe" back
      // here, and asking again would go round for ever.
      Navigator.of(context).pop();
      return;
    }
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: StudioPalette.panel,
        title: const Text(
          'Leave without saving?',
          style: TextStyle(color: StudioPalette.text),
        ),
        content: const Text(
          'The changes to this photo will be lost.',
          style: TextStyle(color: StudioPalette.textDim),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text('Keep editing', style: TextStyle(color: widget.accent)),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(
              'Leave',
              style: TextStyle(color: StudioPalette.erase),
            ),
          ),
        ],
      ),
    );
    if (leave == true && mounted) Navigator.of(context).pop();
  }

  /// Gives the editor back while a save is still going, on a connection that
  /// has stalled for example. Whatever that save answers later is ignored.
  void _stopSaving() {
    if (!_saving) return;
    setState(() {
      _saveAttempt++;
      _saving = false;
      _saveError = 'Saving was stopped. Your edit is still here.';
    });
  }

  Future<void> _finish() async {
    if (_saving ||
        _addingBackdrop ||
        _controller.busy ||
        !_controller.hasPhoto) {
      return;
    }
    final attempt = ++_saveAttempt;
    bool current() => mounted && attempt == _saveAttempt;
    void fail(String message) {
      if (!current()) return;
      setState(() {
        _saving = false;
        _saveError = message;
      });
    }

    setState(() {
      _saving = true;
      _comparing = false;
      _saveError = null;
    });
    // A stroke just finished may not have been measured yet, and what is left
    // of the product decides whether and how it is saved.
    _controller.finishLive();
    if (_controller.isSettling) await _controller.settle();
    if (!current()) return;
    final scene = _controller.scene, snapshot = _controller.snapshot;
    if (scene == null || snapshot == null || snapshot.isEmpty) {
      fail(
        'Nothing is left of the product. Paint it back with Restore, or tap Undo.',
      );
      return;
    }
    final StudioOutput output;
    try {
      final directory =
          widget.exportDirectory ??
          Directory(
            '${(await getTemporaryDirectory()).path}${Platform.pathSeparator}photo_studio',
          );
      output = await exportStudio(
        scene,
        directory: directory,
        engineId: snapshot.engineId,
      );
    } catch (_) {
      fail(
        'The picture could not be made on this phone. Free some space and tap Done again. Your edit is still here.',
      );
      return;
    }
    if (!current()) {
      unawaited(output.deleteFiles());
      return;
    }
    try {
      final save = widget.onSave;
      final result = save == null ? output : await save(output);
      if (!mounted || attempt != _saveAttempt) return;
      Navigator.of(context).pop(result);
    } on StudioSaveFailure catch (e) {
      fail(e.message);
    } catch (_) {
      fail(
        'Your photo could not be saved. Check your connection and tap Done again. Your edit is still here.',
      );
    }
  }

  // ── Backgrounds ───────────────────────────────────────────────────────────

  Future<void> _addBackdrop(ImageSource source) async {
    // A second tap while the camera or gallery is opening would be refused by
    // the phone and read as "not allowed".
    if (_picking) return;
    _picking = true;
    final String? path;
    try {
      path = await widget.pickPhoto(source);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saveError = source == ImageSource.camera
              ? 'The camera could not be opened. Allow camera access for Azaman in this phone\'s settings.'
              : 'Your photos could not be opened. Allow photo access for Azaman in this phone\'s settings.';
        });
      }
      return;
    } finally {
      _picking = false;
    }
    if (path == null || !mounted) return;
    setState(() => _addingBackdrop = true);
    final bool ok;
    try {
      StudioBackdrop backdrop;
      try {
        backdrop = await _backdropStore.add(path);
      } catch (_) {
        // The store could not keep it; it can still be used for this photo.
        backdrop = StudioBackdrop(path);
      }
      if (!mounted) return;
      ok = await _controller.useBackgroundFile(backdrop.path);
    } finally {
      if (mounted) setState(() => _addingBackdrop = false);
    }
    if (!mounted) return;
    if (!ok) {
      setState(
        () => _saveError = 'That picture could not be opened. Try another one.',
      );
      return;
    }
    setState(() => _customColour = false);
    await _loadBackdrops();
  }

  Future<void> _removeBackdrop(StudioBackdrop backdrop) async {
    if (_controller.doc.background.photoId == backdrop.id) {
      _controller.apply(
        (d) => d.copyWith(
          background: const StudioBackground.solid(Color(0xFFFFFFFF)),
        ),
      );
    }
    await _backdropStore.remove(backdrop);
    await _loadBackdrops();
  }

  void _setBackground(StudioBackground background) {
    setState(() => _customColour = false);
    _controller.apply((d) => d.copyWith(background: background));
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) unawaited(_close());
        },
        child: Scaffold(
          backgroundColor: StudioPalette.surround,
          body: SafeArea(
            child: ListenableBuilder(
              listenable: _controller,
              builder: (context, _) => Column(
                children: [
                  _topBar(),
                  Expanded(child: _stage()),
                  if (_controller.hasPhoto) ...[_panel(), _toolBar()],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _topBar() {
    final ready = _controller.hasPhoto && !_saving;
    Widget iconButton(
      String key,
      String tooltip,
      IconData icon,
      VoidCallback? onPressed,
    ) => IconButton(
      key: ValueKey(key),
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon),
      color: StudioPalette.text,
      disabledColor: StudioPalette.textFaint,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 48, height: 48),
    );
    return SizedBox(
      height: 52,
      child: Row(
        children: [
          const SizedBox(width: 4),
          iconButton(
            'studio-close',
            'Close',
            Icons.close_rounded,
            _saving ? null : _close,
          ),
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.fade,
                softWrap: false,
                style: const TextStyle(
                  color: StudioPalette.text,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          iconButton(
            'studio-undo',
            'Undo',
            Icons.undo_rounded,
            ready && _controller.canUndo ? _controller.undo : null,
          ),
          iconButton(
            'studio-redo',
            'Redo',
            Icons.redo_rounded,
            ready && _controller.canRedo ? _controller.redo : null,
          ),
          Tooltip(
            message: 'Hold to see the photo as taken',
            // A Listener, not a tap: the original shows the moment the
            // finger lands, with no wait to rule out other gestures.
            excludeFromSemantics: true,
            // A screen reader cannot hold, so for it the eye is a switch.
            child: Semantics(
              container: true,
              button: true,
              enabled: ready,
              toggled: _comparing,
              label: 'Show the photo as taken',
              onTap: ready
                  ? () => setState(() => _comparing = !_comparing)
                  : null,
              child: Listener(
                key: const ValueKey('studio-compare'),
                behavior: HitTestBehavior.opaque,
                onPointerDown: ready
                    ? (_) => setState(() => _comparing = true)
                    : null,
                onPointerUp: (_) => setState(() => _comparing = false),
                onPointerCancel: (_) => setState(() => _comparing = false),
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: Icon(
                    _comparing
                        ? Icons.visibility_rounded
                        : Icons.visibility_outlined,
                    color: ready ? StudioPalette.text : StudioPalette.textFaint,
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 4, right: 12),
            child: FilledButton(
              key: const ValueKey('studio-done'),
              onPressed: ready && !_addingBackdrop && !_controller.busy
                  ? _finish
                  : null,
              style: FilledButton.styleFrom(
                backgroundColor: widget.accent,
                foregroundColor: const Color(0xFF06140E),
                disabledBackgroundColor: StudioPalette.raised,
                disabledForegroundColor: StudioPalette.textFaint,
                padding: const EdgeInsets.symmetric(horizontal: 18),
                minimumSize: const Size(0, 38),
                shape: const StadiumBorder(),
              ),
              // The weight is set on the label, not the button's text style,
              // so the label keeps the app's own typeface.
              child: const Text(
                'Done',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _stage() {
    final photo = _controller.photo;
    if (!_controller.hasPhoto || photo == null) {
      final error = _controller.loadError;
      return Center(
        child: error == null
            ? _Busy(
                label: _controller.busyLabel ?? 'Opening the photo',
                accent: widget.accent,
              )
            : Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  error,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: StudioPalette.textDim,
                    fontSize: 15,
                    height: 1.4,
                  ),
                ),
              ),
      );
    }
    final Widget canvas;
    if (_tool == StudioTool.brush) {
      canvas = StudioBrushView(
        key: _brushKey,
        controller: _controller,
        mode: _brushMode,
        brushDiameter: _brushSize,
        hardness: 1 - _brushSoftness,
        onZoomChanged: (zoomed) => setState(() => _brushZoomed = zoomed),
      );
    } else {
      canvas = StudioComposedView(
        controller: _controller,
        accent: widget.accent,
        interactive: !_saving,
      );
    }
    final notice = _saveError ?? _controller.notice;
    return Stack(
      fit: StackFit.expand,
      children: [
        canvas,
        // Over the canvas, not instead of it: the brush keeps its zoom.
        if (_comparing)
          ColoredBox(
            color: StudioPalette.surround,
            child: StudioOriginalView(photo: photo),
          ),
        if (notice != null && !_comparing)
          Positioned(
            left: 12,
            right: 12,
            top: 8,
            child: _Notice(
              text: notice,
              isError: _saveError != null,
              onClose: () {
                if (_saveError != null) {
                  setState(() => _saveError = null);
                } else {
                  _controller.dismissNotice();
                }
              },
            ),
          ),
        if (_tool == StudioTool.brush && _brushZoomed && !_comparing)
          Positioned(
            right: 12,
            bottom: 12,
            child: _Pill(
              key: const ValueKey('studio-fit-view'),
              icon: Icons.fit_screen_rounded,
              label: 'Whole photo',
              onTap: () => _brushKey.currentState?.resetView(),
            ),
          ),
        if (_comparing)
          const Positioned(
            left: 0,
            right: 0,
            bottom: 14,
            child: Center(child: _Tag(text: 'As taken')),
          ),
        if (_controller.busy || _saving)
          Positioned.fill(
            child: ColoredBox(
              color: const Color(0xB30D0E11),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _Busy(
                      label: _saving
                          ? 'Saving your photo'
                          : (_controller.busyLabel ?? 'Working'),
                      accent: widget.accent,
                    ),
                    if (_saving)
                      TextButton(
                        key: const ValueKey('studio-stop-saving'),
                        onPressed: _stopSaving,
                        style: TextButton.styleFrom(
                          foregroundColor: StudioPalette.text,
                          minimumSize: const Size(88, 48),
                        ),
                        child: const Text('Stop and keep editing'),
                      ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _toolBar() {
    return Container(
      decoration: const BoxDecoration(
        color: StudioPalette.panel,
        border: Border(top: BorderSide(color: StudioPalette.line)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      child: Row(
        children: [
          for (final tool in StudioTool.values)
            Expanded(
              child: _Selectable(
                selected: tool == _tool,
                child: InkWell(
                  key: ValueKey('studio-tool-${tool.name}'),
                  borderRadius: BorderRadius.circular(12),
                  onTap: _saving
                      ? null
                      : () {
                          _controller.finishLive();
                          setState(() {
                            _tool = tool;
                            _brushZoomed = false;
                          });
                        },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          tool.icon,
                          size: 22,
                          color: tool == _tool
                              ? widget.accent
                              : StudioPalette.textDim,
                        ),
                        const SizedBox(height: 3),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            tool.label,
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: tool == _tool
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: tool == _tool
                                  ? widget.accent
                                  : StudioPalette.textDim,
                            ),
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

  Widget _panel() {
    final Widget body = switch (_tool) {
      StudioTool.cutOut => _cutOutPanel(),
      StudioTool.brush => _brushPanel(),
      StudioTool.background => _backgroundPanel(),
      StudioTool.shadow => _shadowPanel(),
      StudioTool.adjust => _adjustPanel(),
      StudioTool.frame => _framePanel(),
    };
    final panel = Container(
      width: double.infinity,
      constraints: BoxConstraints(
        maxHeight: math.min(276, MediaQuery.sizeOf(context).height * 0.36),
      ),
      color: StudioPalette.panel,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
        child: IgnorePointer(
          ignoring: _saving || _addingBackdrop || _controller.busy,
          child: body,
        ),
      ),
    );
    if (MediaQuery.disableAnimationsOf(context)) return panel;
    return AnimatedSize(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      alignment: Alignment.bottomCenter,
      child: panel,
    );
  }

  // ── Cut out ───────────────────────────────────────────────────────────────

  /// "in 35" trims the edge by that much; "out 20" grows it.
  static String _trimLabel(double v) {
    final amount = (v.abs() * 100).round();
    if (amount == 0) return '0';
    return v < 0 ? 'in $amount' : 'out $amount';
  }

  Widget _cutOutPanel() {
    final engines = _controller.availableEngines;
    final current = engines
        .where((e) => e.id == _controller.engineId)
        .firstOrNull;
    final edge = _controller.doc.edge;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _ChipRow(
          children: [
            for (final engine in engines)
              _Choice(
                key: ValueKey('studio-engine-${engine.id}'),
                label: engine.label,
                selected: engine.id == _controller.engineId,
                accent: widget.accent,
                onTap: () => unawaited(_controller.cutOutWith(engine)),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          current?.hint ??
              'Choose how the product is found. Tap one again to redo it.',
          style: const TextStyle(
            color: StudioPalette.textDim,
            fontSize: 12,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 4),
        _StudioSlider(
          sliderKey: const ValueKey('studio-edge-feather'),
          label: 'Soft edge',
          value: edge.feather,
          accent: widget.accent,
          onChanged: (v) => _controller.preview(
            (d) => d.copyWith(edge: d.edge.copyWith(feather: v)),
          ),
          onChangeEnd: (_) => _controller.commitPreview(remeasure: true),
        ),
        _StudioSlider(
          sliderKey: const ValueKey('studio-edge-shift'),
          label: 'Trim edge',
          display: _trimLabel,
          value: edge.shift,
          min: -1,
          accent: widget.accent,
          centred: true,
          onChanged: (v) => _controller.preview(
            (d) => d.copyWith(edge: d.edge.copyWith(shift: v)),
          ),
          onChangeEnd: (_) => _controller.commitPreview(remeasure: true),
        ),
      ],
    );
  }

  // ── Brush ─────────────────────────────────────────────────────────────────

  Widget _brushPanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _Segmented<MaskStrokeMode>(
          value: _brushMode,
          accent: widget.accent,
          onChanged: (m) => setState(() => _brushMode = m),
          options: const [
            (
              MaskStrokeMode.erase,
              'Erase',
              Icons.remove_circle_outline_rounded,
            ),
            (
              MaskStrokeMode.restore,
              'Restore',
              Icons.add_circle_outline_rounded,
            ),
          ],
          keyPrefix: 'studio-brush',
        ),
        const SizedBox(height: 4),
        _StudioSlider(
          sliderKey: const ValueKey('studio-brush-size'),
          label: 'Size',
          value: _brushSize,
          min: 10,
          max: 140,
          accent: widget.accent,
          display: (v) => v.round().toString(),
          onChanged: (v) => setState(() => _brushSize = v),
        ),
        _StudioSlider(
          sliderKey: const ValueKey('studio-brush-softness'),
          label: 'Soft edge',
          value: _brushSoftness,
          accent: widget.accent,
          onChanged: (v) => setState(() => _brushSoftness = v),
        ),
        const Text(
          'One finger paints. Two fingers zoom in and move, for the fine parts.',
          style: TextStyle(
            color: StudioPalette.textDim,
            fontSize: 12,
            height: 1.35,
          ),
        ),
      ],
    );
  }

  // ── Background ────────────────────────────────────────────────────────────

  static const List<(String, Color)> _colours = [
    ('White', Color(0xFFFFFFFF)),
    ('Warm white', Color(0xFFF6F1E7)),
    ('Light grey', Color(0xFFECEEF1)),
    ('Blush', Color(0xFFF9E4E4)),
    ('Mint', Color(0xFFDDF3E4)),
    ('Sky', Color(0xFFDCEBFA)),
    ('Butter', Color(0xFFFBF0C9)),
    ('Charcoal', Color(0xFF1F2228)),
    ('Black', Color(0xFF000000)),
  ];

  static const List<(String, Color, Color)> _gradients = [
    ('Studio', Color(0xFFFFFFFF), Color(0xFFDFE2E8)),
    ('Sunrise', Color(0xFFFFE9D2), Color(0xFFF8C8D8)),
    ('Fresh', Color(0xFFD9F5E3), Color(0xFFD5E9FB)),
    ('Night', Color(0xFF3A3F4B), Color(0xFF0F1115)),
  ];

  Widget _backgroundPanel() {
    final bg = _controller.doc.background;
    bool isSolid(Color c) =>
        !_customColour &&
        bg.kind == StudioBackgroundKind.solid &&
        bg.color == c;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 50,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              _Swatch(
                key: const ValueKey('studio-bg-transparent'),
                tooltip: 'No background',
                selected: bg.isTransparent,
                accent: widget.accent,
                onTap: () =>
                    _setBackground(const StudioBackground.transparent()),
                child: const CustomPaint(painter: _CheckerSwatchPainter()),
              ),
              for (final (name, colour) in _colours)
                _Swatch(
                  key: ValueKey(
                    'studio-bg-${name.toLowerCase().replaceAll(' ', '-')}',
                  ),
                  tooltip: name,
                  selected: isSolid(colour),
                  accent: widget.accent,
                  onTap: () => _setBackground(StudioBackground.solid(colour)),
                  child: ColoredBox(color: colour),
                ),
              for (final (name, from, to) in _gradients)
                _Swatch(
                  key: ValueKey('studio-bg-gradient-${name.toLowerCase()}'),
                  tooltip: name,
                  selected:
                      bg.kind == StudioBackgroundKind.gradient &&
                      bg.color == from &&
                      bg.colorB == to,
                  accent: widget.accent,
                  onTap: () =>
                      _setBackground(StudioBackground.gradient(from, to)),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [from, to],
                      ),
                    ),
                  ),
                ),
              _Swatch(
                key: const ValueKey('studio-bg-custom'),
                tooltip: 'Your own colour',
                selected: _customColour,
                accent: widget.accent,
                onTap: () {
                  setState(() => _customColour = true);
                  _controller.apply(
                    (d) => d.copyWith(
                      background: StudioBackground.solid(_custom.toColor()),
                    ),
                  );
                },
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: SweepGradient(
                      colors: [
                        Color(0xFFFF5A5A),
                        Color(0xFFFFD25A),
                        Color(0xFF5AFF8F),
                        Color(0xFF5AC8FF),
                        Color(0xFFB45AFF),
                        Color(0xFFFF5A5A),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_customColour) ...[
          _colourSlider(
            'Colour',
            _custom.hue,
            0,
            360,
            (v) => _custom.withHue(v),
          ),
          _colourSlider(
            'Strength',
            _custom.saturation,
            0,
            1,
            (v) => _custom.withSaturation(v),
          ),
          _colourSlider(
            'Light',
            _custom.lightness,
            0,
            1,
            (v) => _custom.withLightness(v),
          ),
        ],
        const SizedBox(height: 10),
        const Text(
          'Your own backgrounds',
          style: TextStyle(
            color: StudioPalette.text,
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 58,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              _AddTile(
                key: const ValueKey('studio-bg-camera'),
                icon: Icons.photo_camera_rounded,
                label: 'Take',
                spoken: 'Take a photo for a background',
                onTap: () => unawaited(_addBackdrop(ImageSource.camera)),
              ),
              _AddTile(
                key: const ValueKey('studio-bg-gallery'),
                icon: Icons.photo_library_rounded,
                label: 'Choose',
                spoken: 'Choose a photo for a background',
                onTap: () => unawaited(_addBackdrop(ImageSource.gallery)),
              ),
              for (final (i, backdrop) in _backdrops.indexed)
                _BackdropTile(
                  number: i + 1,
                  backdrop: backdrop,
                  selected:
                      bg.kind == StudioBackgroundKind.photo &&
                      bg.photoId == backdrop.id,
                  accent: widget.accent,
                  onTap: () async {
                    setState(() => _customColour = false);
                    final ok = await _controller.useBackgroundFile(
                      backdrop.path,
                    );
                    if (!ok && mounted) {
                      setState(
                        () => _saveError = 'That picture could not be opened.',
                      );
                    }
                  },
                  onRemove: () => unawaited(_removeBackdrop(backdrop)),
                ),
            ],
          ),
        ),
        if (bg.kind == StudioBackgroundKind.photo) ...[
          _StudioSlider(
            sliderKey: const ValueKey('studio-bg-blur'),
            label: 'Blur',
            value: bg.blur,
            accent: widget.accent,
            onChanged: (v) => _controller.preview(
              (d) =>
                  d.copyWith(background: d.background.withPhotoLook(blur: v)),
            ),
            onChangeEnd: (_) => _controller.commitPreview(),
          ),
          _StudioSlider(
            sliderKey: const ValueKey('studio-bg-dim'),
            label: 'Darken',
            value: bg.dim,
            accent: widget.accent,
            onChanged: (v) => _controller.preview(
              (d) => d.copyWith(background: d.background.withPhotoLook(dim: v)),
            ),
            onChangeEnd: (_) => _controller.commitPreview(),
          ),
        ] else if (_backdrops.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              'Take a picture of your counter, shelf or cloth once, and use it behind every product.',
              style: TextStyle(
                color: StudioPalette.textDim,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          ),
      ],
    );
  }

  Widget _colourSlider(
    String label,
    double value,
    double min,
    double max,
    HSLColor Function(double v) change,
  ) => _StudioSlider(
    sliderKey: ValueKey('studio-bg-custom-${label.toLowerCase()}'),
    label: label,
    value: value,
    min: min,
    max: max,
    accent: widget.accent,
    display: (v) => max > 1 ? '${v.round()}°' : '${(v * 100).round()}',
    onChanged: (v) {
      setState(() => _custom = change(v));
      _controller.preview(
        (d) =>
            d.copyWith(background: StudioBackground.solid(_custom.toColor())),
      );
    },
    onChangeEnd: (_) => _controller.commitPreview(),
  );

  // ── Shadow ────────────────────────────────────────────────────────────────

  Widget _shadowPanel() {
    final shadow = _controller.doc.shadow;
    final wholePhoto = _controller.snapshot?.keepsWholePhoto ?? false;
    void live(StudioShadow Function(StudioShadow s) change) =>
        _controller.preview((d) => d.copyWith(shadow: change(d.shadow)));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _Segmented<StudioShadowKind>(
          value: shadow.kind,
          accent: widget.accent,
          onChanged: (k) => _controller.apply(
            (d) => d.copyWith(shadow: d.shadow.copyWith(kind: k)),
          ),
          options: const [
            (StudioShadowKind.none, 'None', Icons.block_rounded),
            (
              StudioShadowKind.contact,
              'On a surface',
              Icons.horizontal_rule_rounded,
            ),
            (StudioShadowKind.drop, 'Lifted', Icons.layers_rounded),
          ],
          keyPrefix: 'studio-shadow',
        ),
        if (wholePhoto)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: Text(
              'A shadow shows once the background has been cut away.',
              style: TextStyle(
                color: StudioPalette.textDim,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          )
        else if (shadow.kind != StudioShadowKind.none) ...[
          const SizedBox(height: 4),
          _StudioSlider(
            sliderKey: const ValueKey('studio-shadow-strength'),
            label: 'Strength',
            value: shadow.opacity,
            accent: widget.accent,
            onChanged: (v) => live((s) => s.copyWith(opacity: v)),
            onChangeEnd: (_) => _controller.commitPreview(),
          ),
          _StudioSlider(
            sliderKey: const ValueKey('studio-shadow-softness'),
            label: 'Softness',
            value: shadow.softness,
            accent: widget.accent,
            onChanged: (v) => live((s) => s.copyWith(softness: v)),
            onChangeEnd: (_) => _controller.commitPreview(),
          ),
          _StudioSlider(
            sliderKey: const ValueKey('studio-shadow-distance'),
            label: shadow.kind == StudioShadowKind.contact
                ? 'Width'
                : 'Distance',
            value: shadow.distance,
            accent: widget.accent,
            onChanged: (v) => live((s) => s.copyWith(distance: v)),
            onChangeEnd: (_) => _controller.commitPreview(),
          ),
        ],
      ],
    );
  }

  // ── Adjust ────────────────────────────────────────────────────────────────

  Widget _adjustPanel() {
    final a = _controller.doc.adjustments;
    void live(StudioAdjustments Function(StudioAdjustments a) change) =>
        _controller.preview(
          (d) => d.copyWith(adjustments: change(d.adjustments)),
        );
    Widget slider(
      String key,
      String label,
      double value,
      StudioAdjustments Function(double v) set,
    ) => _StudioSlider(
      sliderKey: ValueKey('studio-adjust-$key'),
      label: label,
      value: value,
      min: -1,
      accent: widget.accent,
      centred: true,
      onChanged: (v) => live((_) => set(v)),
      onChangeEnd: (_) => _controller.commitPreview(),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        slider(
          'brightness',
          'Brightness',
          a.brightness,
          (v) => _controller.doc.adjustments.copyWith(brightness: v),
        ),
        slider(
          'contrast',
          'Contrast',
          a.contrast,
          (v) => _controller.doc.adjustments.copyWith(contrast: v),
        ),
        slider(
          'saturation',
          'Colour',
          a.saturation,
          (v) => _controller.doc.adjustments.copyWith(saturation: v),
        ),
        slider(
          'warmth',
          'Warmth',
          a.warmth,
          (v) => _controller.doc.adjustments.copyWith(warmth: v),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            key: const ValueKey('studio-adjust-reset'),
            onPressed: a.isNeutral
                ? null
                : () => _controller.apply(
                    (d) => d.copyWith(adjustments: const StudioAdjustments()),
                  ),
            child: Text(
              'Back to as taken',
              style: TextStyle(
                color: a.isNeutral ? StudioPalette.textFaint : widget.accent,
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ── Frame ─────────────────────────────────────────────────────────────────

  bool _checkingShirt = false;
  String? _shirtHint;

  Future<void> _straightenShirt() async {
    if (_checkingShirt || _saving || _controller.busy) return;
    setState(() {
      _checkingShirt = true;
      _shirtHint = null;
    });
    try {
      await _controller.settle();
      if (!mounted || _saving) return;
      final scene = _controller.scene;
      if (scene == null) return;
      final placement = await alignShirt(scene);
      if (!mounted ||
          _saving ||
          _controller.busy ||
          !identical(_controller.scene?.mask, scene.mask) ||
          !identical(_controller.doc, scene.doc)) {
        return;
      }
      if (placement == null) {
        _shirtHint =
            'Lay the shirt flat with both sleeves visible. Leave space around the edges and check the cutout.';
        return;
      }
      _controller.apply((d) => d.copyWith(placement: placement));
      _shirtHint =
          'Check the fit against the original. Folds and fabric are unchanged.';
    } catch (_) {
      _shirtHint =
          'Could not check the cutout. Try turning the shirt manually.';
    } finally {
      if (mounted) setState(() => _checkingShirt = false);
    }
  }

  Widget _framePanel() {
    final doc = _controller.doc;
    final moved = doc.placement != const SubjectPlacement();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _Segmented<StudioFrame>(
          value: doc.frame,
          accent: widget.accent,
          onChanged: (f) => _controller.apply((d) => d.copyWith(frame: f)),
          options: [
            for (final f in StudioFrame.values)
              (
                f,
                f.label,
                switch (f) {
                  StudioFrame.square => Icons.crop_square_rounded,
                  StudioFrame.landscape => Icons.crop_landscape_rounded,
                  StudioFrame.portrait => Icons.crop_portrait_rounded,
                },
              ),
          ],
          keyPrefix: 'studio-frame',
        ),
        const SizedBox(height: 10),
        _ChipRow(
          children: [
            _Choice(
              key: const ValueKey('studio-frame-centre'),
              label: 'Centre and fit',
              icon: Icons.center_focus_strong_rounded,
              selected: false,
              enabled: moved,
              accent: widget.accent,
              onTap: () => _controller.apply(
                (d) => d.copyWith(placement: const SubjectPlacement()),
              ),
            ),
            _Choice(
              key: const ValueKey('studio-frame-turn'),
              label: 'Turn',
              icon: Icons.rotate_90_degrees_cw_rounded,
              selected: false,
              accent: widget.accent,
              onTap: () => _controller.apply(
                (d) => d.copyWith(
                  placement: d.placement.copyWith(
                    rotation: d.placement.rotation + math.pi / 2,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_controller.scene?.cover == false)
          _Choice(
            key: const ValueKey('studio-align-shirt'),
            label: _checkingShirt ? 'Checking shirt?' : 'Straighten shirt',
            icon: Icons.straighten_rounded,
            selected: false,
            enabled: !_checkingShirt,
            accent: widget.accent,
            onTap: _straightenShirt,
          ),
        Semantics(
          liveRegion: true,
          child: Text(
            _shirtHint ??
                'Drag the product to move it. Pinch to resize or turn it.',
            style: const TextStyle(
              color: StudioPalette.textDim,
              fontSize: 12,
              height: 1.35,
            ),
          ),
        ),
      ],
    );
  }
}

// ── Small parts ─────────────────────────────────────────────────────────────

/// One control of a set, read out as one thing with whether it is chosen.
class _Selectable extends StatelessWidget {
  const _Selectable({required this.selected, required this.child});

  /// Null for a control that does something rather than being chosen.
  final bool? selected;
  final Widget child;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(button: true, selected: selected, child: child),
  );
}

class _Busy extends StatelessWidget {
  const _Busy({required this.label, required this.accent});
  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 36),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 30,
          height: 30,
          child: CircularProgressIndicator(strokeWidth: 2.6, color: accent),
        ),
        const SizedBox(height: 14),
        Semantics(
          container: true,
          liveRegion: true,
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: StudioPalette.text,
              fontSize: 14,
              height: 1.35,
            ),
          ),
        ),
      ],
    ),
  );
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.text,
    required this.isError,
    required this.onClose,
  });
  final String text;
  final bool isError;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => Material(
    color: StudioPalette.raised,
    elevation: 6,
    borderRadius: BorderRadius.circular(14),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 0, 4),
      child: Row(
        children: [
          Icon(
            isError ? Icons.error_outline_rounded : Icons.info_outline_rounded,
            size: 18,
            color: isError ? StudioPalette.erase : StudioPalette.textDim,
          ),
          const SizedBox(width: 8),
          Expanded(
            // Read out when it appears: it covers why Done did not work.
            child: Semantics(
              container: true,
              liveRegion: true,
              child: Text(
                text,
                key: const ValueKey('studio-notice'),
                style: const TextStyle(
                  color: StudioPalette.text,
                  fontSize: 13,
                  height: 1.35,
                ),
              ),
            ),
          ),
          IconButton(
            key: const ValueKey('studio-notice-close'),
            tooltip: 'Dismiss',
            onPressed: onClose,
            constraints: const BoxConstraints.tightFor(width: 48, height: 48),
            icon: const Icon(
              Icons.close_rounded,
              size: 18,
              color: StudioPalette.textDim,
            ),
          ),
        ],
      ),
    ),
  );
}

class _Tag extends StatelessWidget {
  const _Tag({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xCC16181D),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Text(
        text,
        style: const TextStyle(color: StudioPalette.text, fontSize: 12),
      ),
    ),
  );
}

class _Pill extends StatelessWidget {
  const _Pill({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _Selectable(
    selected: null,
    child: Material(
      color: const Color(0xE616181D),
      shape: const StadiumBorder(side: BorderSide(color: StudioPalette.line)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: StudioPalette.text),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  color: StudioPalette.text,
                  fontSize: 12.5,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _ChipRow extends StatelessWidget {
  const _ChipRow({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          children[i],
        ],
      ],
    ),
  );
}

class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
    this.icon,
    this.enabled = true,
  });

  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;
  final IconData? icon;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final fg = !enabled
        ? StudioPalette.textFaint
        : selected
        ? const Color(0xFF06140E)
        : StudioPalette.text;
    return _Selectable(
      selected: icon == null ? selected : null,
      child: Material(
        color: selected ? accent : StudioPalette.raised,
        shape: StadiumBorder(
          side: BorderSide(color: selected ? accent : StudioPalette.line),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: enabled ? onTap : null,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 16, color: fg),
                  const SizedBox(width: 6),
                ],
                Text(
                  label,
                  style: TextStyle(
                    color: fg,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Segmented<T> extends StatelessWidget {
  const _Segmented({
    required this.value,
    required this.options,
    required this.onChanged,
    required this.accent,
    required this.keyPrefix,
  });

  final T value;
  final List<(T, String, IconData)> options;
  final ValueChanged<T> onChanged;
  final Color accent;
  final String keyPrefix;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: StudioPalette.raised,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: StudioPalette.line),
    ),
    padding: const EdgeInsets.all(3),
    child: Row(
      children: [
        for (final (option, label, icon) in options)
          Expanded(
            child: _Selectable(
              selected: option == value,
              child: Material(
                color: option == value ? accent : Colors.transparent,
                borderRadius: BorderRadius.circular(9),
                child: InkWell(
                  key: ValueKey(
                    '$keyPrefix-${option is Enum ? option.name : option}',
                  ),
                  borderRadius: BorderRadius.circular(9),
                  onTap: () => onChanged(option),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    padding: const EdgeInsets.symmetric(
                      vertical: 9,
                      horizontal: 4,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          icon,
                          size: 16,
                          color: option == value
                              ? const Color(0xFF06140E)
                              : StudioPalette.textDim,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: option == value
                                  ? const Color(0xFF06140E)
                                  : StudioPalette.text,
                            ),
                          ),
                        ),
                      ],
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

class _StudioSlider extends StatelessWidget {
  const _StudioSlider({
    required this.sliderKey,
    required this.label,
    required this.value,
    required this.accent,
    required this.onChanged,
    this.onChangeEnd,
    this.min = 0,
    this.max = 1,
    this.centred = false,
    this.display,
  });

  final Key sliderKey;
  final String label;
  final double value;
  final double min;
  final double max;
  final Color accent;

  /// True when the middle means "unchanged" (shown as 0, with a sign).
  final bool centred;
  final String Function(double v)? display;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;

  String _shown(double v) {
    final d = display;
    if (d != null) return d(v);
    final pct = (v * 100).round();
    return centred && pct > 0 ? '+$pct' : '$pct';
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 48,
    child: Row(
      children: [
        SizedBox(
          width: 92,
          // The slider carries its name and value: these two texts would
          // only make a screen reader stop three times for one control.
          child: ExcludeSemantics(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: StudioPalette.text, fontSize: 13),
            ),
          ),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderThemeData(
              trackHeight: 3,
              activeTrackColor: accent,
              inactiveTrackColor: StudioPalette.line,
              thumbColor: Colors.white,
              overlayColor: accent.withValues(alpha: 0.16),
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
            ),
            // One control to a screen reader, with a name and a value.
            child: MergeSemantics(
              child: Semantics(
                label: label,
                child: Slider(
                  key: sliderKey,
                  value: value.clamp(min, max).toDouble(),
                  min: min,
                  max: max,
                  onChanged: onChanged,
                  onChangeEnd: onChangeEnd,
                  semanticFormatterCallback: _shown,
                ),
              ),
            ),
          ),
        ),
        SizedBox(
          width: 50,
          child: ExcludeSemantics(
            child: Text(
              _shown(value),
              textAlign: TextAlign.right,
              style: const TextStyle(
                color: StudioPalette.textDim,
                fontSize: 12,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    super.key,
    required this.child,
    required this.selected,
    required this.accent,
    required this.onTap,
    required this.tooltip,
  });

  final Widget child;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 10),
    child: Tooltip(
      message: tooltip,
      // The label below already says it.
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        selected: selected,
        label: tooltip,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: 48,
            height: 48,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? accent : Colors.transparent,
                width: 2,
              ),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: StudioPalette.line),
              ),
              child: ClipOval(child: SizedBox.expand(child: child)),
            ),
          ),
        ),
      ),
    ),
  );
}

class _CheckerSwatchPainter extends CustomPainter {
  const _CheckerSwatchPainter();

  @override
  void paint(Canvas canvas, Size size) =>
      paintStudioChecker(canvas, Offset.zero & size, size.width / 4);

  @override
  bool shouldRepaint(_CheckerSwatchPainter oldDelegate) => false;
}

class _AddTile extends StatelessWidget {
  const _AddTile({
    super.key,
    required this.icon,
    required this.label,
    required this.spoken,
    required this.onTap,
  });
  final IconData icon;
  final String label;

  /// What a screen reader says: [label] alone does not say what is taken.
  final String spoken;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 10),
    child: Semantics(
      container: true,
      button: true,
      label: spoken,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: StudioPalette.raised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: StudioPalette.line),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: SizedBox(
            width: 62,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 20, color: StudioPalette.text),
                const SizedBox(height: 3),
                Text(
                  label,
                  style: const TextStyle(
                    color: StudioPalette.textDim,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _BackdropTile extends StatelessWidget {
  const _BackdropTile({
    required this.number,
    required this.backdrop,
    required this.selected,
    required this.accent,
    required this.onTap,
    required this.onRemove,
  });

  /// Its place in the row, to tell one from another when read out.
  final int number;
  final StudioBackdrop backdrop;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  Future<void> _askRemove(BuildContext context) async {
    final remove = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: StudioPalette.panel,
        title: const Text(
          'Remove this background?',
          style: TextStyle(color: StudioPalette.text),
        ),
        content: const Text(
          'It is removed from this phone. Photos already saved keep it.',
          style: TextStyle(color: StudioPalette.textDim),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text(
              'Keep',
              style: TextStyle(color: StudioPalette.text),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(
              'Remove',
              style: TextStyle(color: StudioPalette.erase),
            ),
          ),
        ],
      ),
    );
    if (remove == true) onRemove();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 10),
    child: Semantics(
      button: true,
      selected: selected,
      label: 'Your background $number. Hold to remove.',
      child: GestureDetector(
        onTap: onTap,
        onLongPress: () => unawaited(_askRemove(context)),
        child: Container(
          width: 58,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? accent : StudioPalette.line,
              width: selected ? 2 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Image.file(
            backdrop.file,
            fit: BoxFit.cover,
            cacheWidth: 174,
            errorBuilder: (_, _, _) => const ColoredBox(
              color: StudioPalette.raised,
              child: Icon(
                Icons.broken_image_outlined,
                size: 18,
                color: StudioPalette.textFaint,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
