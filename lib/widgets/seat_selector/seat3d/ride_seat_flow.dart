// =============================================================================
// AZAMAN — RIDE SEAT FLOW
//
// Choosing a seat in a Ride vehicle is two steps on ONE vehicle:
//
//   1. Pick     the plan of the vehicle from above: the body outline with the
//               windscreen, doors, wheels and the driver, and every seat as a
//               squircle you can tap (free, taken, held, VIP, yours). Seats are
//               picked here, never in 3D: it is too hard to hit a seat on a
//               tilted picture.
//   2. Confirm  the tap carries on to the next step with the SAME vehicle: it
//               tilts and turns into the 3D view with your seat in colour,
//               while the trip summary and Pay come up under it. "Change seat"
//               tilts it back to the plan.
//
// Both steps read and write ONE [SeatSelectorController], so the screen's hold
// and booking flow hear about a seat exactly as before.
//
// A vehicle with no body in the catalogue is shown in a drawn cabin built from
// the trip's own rows and columns. There is no 3D picture of it to confirm on,
// so it stays on the plan: choosing a seat confirms it at once, and the other
// seats stay there to add or let go.
//
// Effects (plan U.4): Full tilts and turns with inertia; Lite tilts faster and
// turns by drag without inertia; Still (reduced motion) cuts straight to the
// 3D view and does not turn.
// =============================================================================

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/seat_selector/seat_fit.dart';
import 'package:azaman/widgets/seat_selector/seat_layout_models.dart';
import 'package:azaman/widgets/seat_selector/seat_selector_controller.dart';

import 'seat3d_catalogue.dart';
import 'seat3d_geometry.dart';
import 'seat_stage_geometry.dart';
import 'seat_stage_painter.dart';
import 'package:hugeicons_pro/hugeicons.dart';

/// Loads one frame. Tests pass a loader that returns null (no picture).
typedef Seat3dFrameLoader = Future<ui.Image?> Function(String assetPath);

Future<ui.Image?> defaultSeat3dFrameLoader(String assetPath) async {
  try {
    final data = await rootBundle.load(assetPath);
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    final frame = await codec.getNextFrame();
    return frame.image;
  } catch (_) {
    return null;
  }
}

/// The colours the flow takes from the app theme.
@immutable
class RideSeatPickerColors {
  const RideSeatPickerColors({
    required this.accent,
    required this.onAccent,
    required this.surface,
    required this.card,
    required this.divider,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
  });

  final Color accent;
  final Color onAccent;
  final Color surface;
  final Color card;
  final Color divider;
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
}

class RideSeatFlow extends StatefulWidget {
  const RideSeatFlow({
    super.key,
    required this.body,
    required this.layout,
    required this.controller,
    required this.colors,
    required this.priceFor,
    this.tier = AzTier.full,
    this.frameLoader = defaultSeat3dFrameLoader,
    this.onSelectionChanged,
    this.onConfirmedChanged,
    this.totalLabel,
    this.pricesInHeader = true,
  });

  /// The rendered body for this vehicle, or null for a drawn cabin.
  final Seat3dBody? body;
  final VehicleLayout layout;
  final SeatSelectorController controller;

  final RideSeatPickerColors colors;

  /// The seat's price as the trip states it ("GH₵ 150.00"), or "—" when the
  /// server sent none. Never a made-up zero.
  final String Function(String seatId) priceFor;
  final AzTier tier;
  final Seat3dFrameLoader frameLoader;

  /// The selection changed.
  final void Function(Set<String> selected)? onSelectionChanged;

  /// The flow moved to the confirm step (true) or back to picking (false).
  final ValueChanged<bool>? onConfirmedChanged;

  /// What the chosen seats come to, shown beside Continue on the plan.
  final String? totalLabel;

  /// Whether the header lists the fares. Off when the screen around the flow
  /// already states them; the header then counts the free seats.
  final bool pricesInHeader;

  @override
  State<RideSeatFlow> createState() => _RideSeatFlowState();
}

class _RideSeatFlowState extends State<RideSeatFlow>
    with TickerProviderStateMixin {
  late final AnimationController _morph;
  late final AnimationController _spin;
  final Map<int, ui.Image> _frames = {};
  bool _confirmed = false;
  bool _disposed = false;
  double _yaw = seat3dOpeningYawDeg - 360;
  Size _stage = Size.zero;
  double _deckOffset = 0;
  Set<String> _reported = const {};
  String _layoutSig = '';
  List<Seat3dSeat> _seats = const [];
  late Seat3dBody _body;

  /// The seat tapped last, kept in view when the booking dock takes room.
  String? _focus;

  bool get _drawn => widget.body == null;
  bool get _canTurn => !_drawn && widget.tier != AzTier.still;
  int get _stride => widget.tier == AzTier.lite ? 2 : 1;

  @override
  void initState() {
    super.initState();
    _morph = AnimationController(vsync: this)
      ..addStatusListener((_) {
        if (mounted) setState(() {});
      });
    _spin = AnimationController.unbounded(vsync: this)
      ..addListener(() {
        if (_confirmed && _morph.value == 1) {
          setState(() => _yaw = _spin.value);
        }
      });
    widget.controller.addListener(_onSelection);
    _syncLayout();
    if (_drawn && widget.controller.selectedSeats.isNotEmpty) {
      _confirmed = true;
      _reported = Set<String>.from(widget.controller.selectedSeats);
    }
    _loadFrames();
  }

  @override
  void didUpdateWidget(RideSeatFlow old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onSelection);
      widget.controller.addListener(_onSelection);
    }
    if ((old.body == null) != _drawn) {
      // The trip now names another vehicle: start again on its plan.
      _spin.stop();
      _morph.value = 0;
      final was = _confirmed;
      _confirmed = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (was) widget.onConfirmedChanged?.call(false);
        _onSelection();
      });
    }
    _syncLayout();
    if (old.body?.key != widget.body?.key || old.tier != widget.tier) {
      _clearFrames();
      _loadFrames();
    }
    if (widget.tier == AzTier.still && _confirmed) {
      _spin.stop();
      _yaw = seat3dOpeningYawDeg - 360;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    widget.controller.removeListener(_onSelection);
    _morph.dispose();
    _spin.dispose();
    _clearFrames();
    super.dispose();
  }

  // ── layout and selection ──────────────────────────────────────────────────

  String _sig(VehicleLayout l) =>
      '${widget.body?.key}|${l.id}|${l.decks.expand((d) => d.grid.expand((r) => r)).map((s) => '${s.type.name}:${s.row}:${s.col}:${s.seatId}:${s.status.name}:${s.fare}').join(',')}';

  /// Hands the layout to the controller and keeps the placed seats.
  void _syncLayout() {
    final sig = _sig(widget.layout);
    if (sig == _layoutSig) return;
    _layoutSig = sig;
    _body = widget.body ?? drawnCabinFor(widget.layout);
    _seats = placeSeats(widget.layout, _body);
    widget.controller.loadLayout(widget.layout);
  }

  void _onSelection() {
    if (!mounted) return;
    void run() {
      if (!mounted) return;
      final sel = widget.controller.selectedSeats;
      if (_drawn) {
        final chosen = sel.isNotEmpty;
        final changed = chosen != _confirmed;
        setState(() => _confirmed = chosen);
        if (changed) widget.onConfirmedChanged?.call(chosen);
      } else if (_confirmed && sel.isEmpty) {
        _goTop(clear: false);
      } else {
        setState(() {});
      }
      if (sel.length != _reported.length || !sel.every(_reported.contains)) {
        _reported = Set<String>.from(sel);
        widget.onSelectionChanged?.call(_reported);
      }
    }

    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => run());
    } else {
      run();
    }
  }

  // ── the move ──────────────────────────────────────────────────────────────

  Duration get _moveDuration => switch (widget.tier) {
    AzTier.full => const Duration(milliseconds: 820),
    AzTier.lite => const Duration(milliseconds: 420),
    AzTier.still => Duration.zero,
  };

  void _goConfirm() {
    if (_confirmed) return;
    _spin.stop();
    _yaw = seat3dOpeningYawDeg - 360;
    setState(() => _confirmed = true);
    widget.onConfirmedChanged?.call(true);
    final d = _moveDuration;
    if (d == Duration.zero) {
      _morph.value = 1;
    } else {
      _morph.animateTo(1, duration: d, curve: Curves.linear);
    }
  }

  void _goTop({required bool clear}) {
    _spin.stop();
    // Come back by the short way round.
    var d = (_yaw - seatStageTopYawDeg) % 360;
    if (d > 180) d -= 360;
    if (d < -180) d += 360;
    _yaw = seatStageTopYawDeg + d;
    setState(() => _confirmed = false);
    widget.onConfirmedChanged?.call(false);
    if (clear) widget.controller.clearSelection();
    final dur = _moveDuration;
    if (dur == Duration.zero) {
      _morph.value = 0;
    } else {
      _morph.animateBack(0, duration: dur, curve: Curves.linear);
    }
  }

  /// Back to the plan with the seats you have, to add another.
  void _addAnother() => _goTop(clear: false);

  void _changeSeat() {
    AzamanHaptics.selection();
    _goTop(clear: true);
  }

  void _tapSeat(String id) {
    final c = widget.controller;
    final was = c.selectedSeats.contains(id);
    if (!c.toggleSeat(id)) {
      AzamanHaptics.warning();
      return;
    }
    if (was) {
      if (_focus == id) _focus = null;
      AzamanHaptics.selection();
      return;
    }
    _focus = id;
    AzamanHaptics.seatSelected(c.selectedSeats.length - 1);
    // A drawn cabin is confirmed by the selection itself (_onSelection).
    if (!_drawn) _goConfirm();
  }

  // ── the render frames ─────────────────────────────────────────────────────

  void _clearFrames() {
    for (final f in _frames.values) {
      f.dispose();
    }
    _frames.clear();
  }

  /// The opening frame first, then outwards, so turning is smooth early.
  Future<void> _loadFrames() async {
    final body = widget.body;
    if (body == null) return;
    final stride = _stride;
    final start = frameForYaw(seat3dOpeningYawDeg, body, stride: stride);
    final order = <int>[start];
    if (widget.tier != AzTier.still) {
      for (var k = 1; k * stride <= body.frames / 2; k++) {
        order
          ..add((start + k * stride) % body.frames)
          ..add(
            ((start - k * stride) % body.frames + body.frames) % body.frames,
          );
      }
    }
    final loader = widget.frameLoader;
    final key = body.key;
    for (final i in order.toSet()) {
      if (_disposed || widget.body?.key != key) return;
      final img = await loader(body.framePath(i));
      if (_disposed || widget.body?.key != key) {
        img?.dispose();
        return;
      }
      if (img != null) {
        _frames[i] = img;
        if (mounted) setState(() {});
      }
    }
  }

  int? _shownFrame(int want) {
    if (_frames.isEmpty) return null;
    if (_frames.containsKey(want)) return want;
    final n = widget.body!.frames;
    int? best;
    var bestD = n;
    for (final i in _frames.keys) {
      final d = (i - want).abs();
      final circ = d > n / 2 ? n - d : d;
      if (circ < bestD) {
        bestD = circ;
        best = i;
      }
    }
    return best;
  }

  // ── turning in 3D ─────────────────────────────────────────────────────────

  bool get _canDrag => _canTurn && _confirmed && _morph.value == 1;

  void _onDragUpdate(DragUpdateDetails d) {
    if (!_canDrag) return;
    _spin.stop();
    final width = _stage.width <= 0 ? 360.0 : _stage.width;
    setState(() {
      _yaw += d.delta.dx * 330 / width;
      _spin.value = _yaw;
    });
  }

  void _onDragEnd(DragEndDetails d) {
    if (!_canDrag || widget.tier != AzTier.full) return;
    final width = _stage.width <= 0 ? 360.0 : _stage.width;
    final v = d.velocity.pixelsPerSecond.dx * 330 / width;
    if (v.abs() < 30) return;
    _spin.animateWith(FrictionSimulation(0.12, _yaw, v));
  }

  // ── build ─────────────────────────────────────────────────────────────────

  Seat3dPalette get _palette {
    final c = widget.colors;
    return Seat3dPalette(
      accent: c.accent,
      onAccent: c.onAccent,
      bodyFill: c.card,
      bodyStroke: Color.lerp(c.divider, c.textTertiary, 0.35)!,
      floor: Color.lerp(c.surface, c.divider, 0.55)!,
      ink: c.textSecondary,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    if (widget.layout.totalSeats == 0) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'No seat map has been published for this trip.',
            key: const ValueKey('seat-map-missing'),
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.textSecondary, fontSize: 14),
          ),
        ),
      );
    }
    if (_drawn) {
      return LayoutBuilder(
        builder: (context, box) => _drawnCabin(context, box.maxHeight),
      );
    }
    final atTop = _morph.value == 0 && !_confirmed;
    return Column(
      children: [
        if (!_largeText(context))
          _Header(
            confirmed: _confirmed,
            colors: colors,
            layout: widget.layout,
            priceFor: widget.priceFor,
            selected: widget.controller.selectedSeats,
            turnable: _canTurn,
          ),
        Expanded(child: _stageView(atTop)),
        if (_confirmed)
          _ConfirmBar(
            colors: colors,
            seats: widget.controller.selectedSeats,
            onChange: _changeSeat,
            onAdd: _addAnother,
          )
        else
          _Legend(
            priceFor: widget.priceFor,
            colors: colors,
            layout: widget.layout,
            palette: _palette,
            selected: widget.controller.selectedSeats,
            totalLabel: widget.totalLabel,
            onContinue: _goConfirm,
          ),
      ],
    );
  }

  /// The plan of a vehicle with no rendered body. The dock below names the
  /// chosen seats, so when room is short the header gives way to the seats.
  Widget _drawnCabin(BuildContext context, double height) {
    final largeText = _largeText(context);
    final roomy = !largeText && height >= 220;
    return Column(
      children: [
        if (!largeText && (height >= 410 || !_confirmed))
          _Header(
            confirmed: _confirmed,
            colors: widget.colors,
            layout: widget.layout,
            priceFor: widget.priceFor,
            selected: widget.controller.selectedSeats,
            turnable: false,
            drawn: true,
            showTitle: roomy,
            showPrices: widget.pricesInHeader,
          ),
        Expanded(child: _stageView(true)),
        if (!_confirmed)
          _Legend(
            priceFor: widget.priceFor,
            colors: widget.colors,
            layout: widget.layout,
            palette: _palette,
            selected: const {},
            totalLabel: null,
            onContinue: _goConfirm,
          ),
      ],
    );
  }

  Widget _stageView(bool atTop) {
    final body = _body;
    final selected = widget.controller.selectedSeats;
    return LayoutBuilder(
      builder: (context, c) {
        _stage = Size(c.maxWidth, c.maxHeight);
        final height = SeatStagePlan.deckHeight(body, _seats, _stage);
        final offset = _deckOffset.clamp(0.0, height - _stage.height);
        final plan = SeatStagePlan(
          body: body,
          seats: _seats,
          size: Size(_stage.width, height),
        );
        final want = frameForYaw(_yaw, body, stride: _stride);
        final shown = _shownFrame(want);
        // Seats follow the frame on show, so they never drift off the body.
        var yaw3 = _yaw;
        if (shown != null && _morph.value == 1) {
          final fy = shown * body.degreesPerFrame;
          yaw3 = fy + 360 * ((_yaw - fy) / 360).round();
        }
        final free = _seats.where((s) => s.isBookable && s.slot.isTappable);
        final surface = GestureDetector(
          key: const ValueKey('seat3d-surface'),
          behavior: HitTestBehavior.opaque,
          onHorizontalDragUpdate: _canDrag ? _onDragUpdate : null,
          onHorizontalDragEnd: _canDrag ? _onDragEnd : null,
          child: Semantics(
            container: true,
            explicitChildNodes: true,
            label: _confirmed && !_drawn
                ? 'Selected seat in the vehicle, in 3D.'
                : 'Seat map seen from above. '
                      '${free.length} of ${_seats.where((s) => s.isBookable).length} seats free.',
            child: Stack(
              children: [
                Positioned.fill(
                  child: ExcludeSemantics(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        key: const ValueKey('seat-stage-paint'),
                        painter: SeatStagePainter(
                          planHeight: height,
                          planOffset: atTop ? 0 : offset,
                          body: body,
                          layout: widget.layout,
                          selected: selected,
                          palette: _palette,
                          morph: _morph,
                          yawDeg: yaw3,
                          frame: shown == null ? null : _frames[shown],
                          priceFor: widget.priceFor,
                        ),
                      ),
                    ),
                  ),
                ),
                if (atTop)
                  for (final s in _seats)
                    if (s.isBookable)
                      _seatTarget(plan, s, selected)
                    else
                      _crewLabel(plan, s),
              ],
            ),
          ),
        );
        if (!atTop || height <= _stage.height) return ClipRect(child: surface);
        final focus = _drawn && selected.contains(_focus)
            ? _seats.where((s) => s.id == _focus).firstOrNull
            : null;
        return _ScrollingDeck(
          initial: offset,
          reveal: focus != null
              ? plan.cellFor(focus)
              : (_drawn || _largeText(context)) &&
                    _deckOffset == 0 &&
                    free.isNotEmpty &&
                    selected.isEmpty
              ? plan.cellFor(free.first)
              : null,
          viewHeight: _stage.height,
          onScroll: (value) => _deckOffset = value,
          child: SizedBox(height: height, width: _stage.width, child: surface),
        );
      },
    );
  }

  Widget _seatTarget(SeatStagePlan plan, Seat3dSeat s, Set<String> selected) {
    final id = s.id!;
    final isMine = selected.contains(id);
    final open = s.slot.isTappable || isMine;
    final state = isMine ? 'Selected' : s.slot.status.label;
    final tier = _drawn && s.slot.tier != SeatTier.standard
        ? '${s.slot.tier.label}, '
        : '';
    // Screen readers get a plain space between the currency and the amount.
    final price = widget.priceFor(id).replaceAll('\u00a0', ' ');
    final rect = plan.cellFor(s);
    return Positioned.fromRect(
      rect: rect,
      child: Semantics(
        container: true,
        button: true,
        selected: isMine,
        enabled: open,
        label: 'Seat $id, $tier$state${open ? ', $price' : ''}',
        excludeSemantics: true,
        onTap: open ? () => _tapSeat(id) : null,
        child: GestureDetector(
          key: ValueKey('seat-pick-$id'),
          behavior: HitTestBehavior.opaque,
          onTap: open ? () => _tapSeat(id) : null,
        ),
      ),
    );
  }

  /// The driver and the mate are announced, never offered.
  Widget _crewLabel(SeatStagePlan plan, Seat3dSeat s) => Positioned.fromRect(
    rect: plan.cellFor(s),
    child: Semantics(
      container: true,
      label: s.isDriver
          ? 'Driver'
          : '${s.slot.seatLabel ?? 'Mate'}, crew seat beside the door, not for booking',
      child: const SizedBox.expand(),
    ),
  );
}

/// Text so large that the seats need the room of the key and the title.
bool _largeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(16) > 21;

// ── pieces around the stage ─────────────────────────────────────────────────

class _ScrollingDeck extends StatefulWidget {
  const _ScrollingDeck({
    required this.initial,
    required this.onScroll,
    required this.viewHeight,
    required this.child,
    this.reveal,
  });
  final double initial;

  /// The cell of the seat to keep in view, on the deck.
  final Rect? reveal;
  final double viewHeight;
  final ValueChanged<double> onScroll;
  final Widget child;
  @override
  State<_ScrollingDeck> createState() => _ScrollingDeckState();
}

class _ScrollingDeckState extends State<_ScrollingDeck> {
  late final _controller = ScrollController(
    initialScrollOffset: _offsetFor(widget.initial),
    keepScrollOffset: false,
  )..addListener(_remember);
  void _remember() => widget.onScroll(_controller.offset);

  /// The scroll offset nearest to [from] that shows the whole seat.
  double _offsetFor(double from) {
    final cell = widget.reveal;
    if (cell == null) return from;
    var to = from;
    if (cell.bottom + 8 > to + widget.viewHeight) {
      to = cell.bottom + 8 - widget.viewHeight;
    }
    if (cell.top - 8 < to) to = cell.top - 8;
    return to < 0 ? 0 : to;
  }

  @override
  void didUpdateWidget(_ScrollingDeck old) {
    super.didUpdateWidget(old);
    final resized = old.viewHeight != widget.viewHeight;
    if (widget.reveal == null || (!resized && old.reveal == widget.reveal)) {
      return;
    }
    // Only a new seat or a new size moves the deck, never a plain rebuild, so
    // the passenger's own scrolling stands.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      final position = _controller.position;
      final to = _offsetFor(
        position.pixels,
      ).clamp(position.minScrollExtent, position.maxScrollExtent);
      if ((to - position.pixels).abs() < 0.5) return;
      if (resized || MediaQuery.disableAnimationsOf(context)) {
        _controller.jumpTo(to);
      } else {
        _controller.animateTo(
          to,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scrollbar(
    controller: _controller,
    child: SingleChildScrollView(
      key: const ValueKey('seat-deck-scroll'),
      controller: _controller,
      physics: const ClampingScrollPhysics(),
      child: widget.child,
    ),
  );
}

class _Header extends StatelessWidget {
  const _Header({
    required this.confirmed,
    required this.colors,
    required this.layout,
    required this.priceFor,
    required this.selected,
    required this.turnable,
    this.drawn = false,
    this.showTitle = true,
    this.showPrices = true,
  });

  final bool confirmed;
  final RideSeatPickerColors colors;
  final VehicleLayout layout;
  final String Function(String) priceFor;
  final Set<String> selected;
  final bool turnable;

  /// A drawn cabin stays on the plan, so its seats can still be changed there.
  final bool drawn;
  final bool showTitle;
  final bool showPrices;

  String _free() {
    final seats = layout.allSeats;
    return '${seats.where((s) => s.isTappable).length} of ${seats.length} seats free';
  }

  /// "GH₵ 120.00 per seat · VIP GH₵ 150.00", from what the trip states.
  String _prices() {
    final byLabel = <String, double>{};
    final vip = <String>{};
    for (final s in layout.allSeats) {
      if (!s.isTappable) continue;
      final p = priceFor(s.seatId!);
      if (p == '—') continue;
      byLabel.putIfAbsent(p, () => s.fare);
      if (s.tier != SeatTier.standard) vip.add(p);
    }
    if (byLabel.isEmpty) return 'Price per seat: —';
    final labels = byLabel.keys.toList()
      ..sort((a, b) => byLabel[a]!.compareTo(byLabel[b]!));
    if (labels.length == 1) return '${labels.first} per seat';
    return [
      '${labels.first} per seat',
      for (final l in labels.skip(1)) '${vip.contains(l) ? 'VIP ' : ''}$l',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final title = confirmed
        ? (selected.length == 1
              ? 'Selected seat ${selected.first}'
              : '${selected.length} seats chosen')
        : 'Tap a seat';
    final sub = confirmed
        ? (drawn
              ? 'Tap to add or remove seats'
              : turnable
              ? 'Drag to turn the vehicle'
              : 'Check the details below')
        : (showPrices ? _prices() : _free());
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showTitle) ...[
            Text(
              title,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
          ],
          Text(
            sub,
            style: TextStyle(color: colors.textSecondary, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  final String Function(String) priceFor;
  const _Legend({
    required this.priceFor,
    required this.colors,
    required this.layout,
    required this.palette,
    required this.selected,
    required this.totalLabel,
    required this.onContinue,
  });

  final RideSeatPickerColors colors;
  final VehicleLayout layout;
  final Seat3dPalette palette;
  final Set<String> selected;
  final String? totalLabel;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final seats = layout.allSeats;
    final hasVip = seats.any((s) => s.tier != SeatTier.standard);
    final hasHeld = seats.any((s) => s.status == SeatBookStatus.reserved);
    final hasBlocked = seats.any((s) => s.status == SeatBookStatus.blocked);
    Widget chip(String label, Color fill, {Color? line, Widget? mark}) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 18,
          height: 18,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(6),
            border: line == null ? null : Border.all(color: line, width: 1.4),
          ),
          child: mark,
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(color: colors.textSecondary, fontSize: 12),
        ),
      ],
    );
    const x = Icon(HugeIconsStroke.cancel01, size: 12, color: Colors.white);
    const dash = Icon(HugeIconsStroke.minusSign, size: 12, color: Colors.white);
    final key = Wrap(
      key: const ValueKey('seat-legend'),
      spacing: 16,
      runSpacing: 8,
      children: [
        chip('Free', palette.available, line: palette.bodyStroke),
        chip('Yours', palette.accent),
        chip('Taken', palette.taken, mark: x),
        if (hasHeld)
          chip(
            'Held',
            palette.held.withValues(alpha: 0.55),
            line: palette.held,
          ),
        if (hasBlocked) chip('Not for sale', palette.taken, mark: dash),
        if (hasVip) chip('VIP', palette.vip),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // The fare list can wrap to several lines. Keep it with the key
          // in the scrollable sheet so the seat map remains reachable.
          if (_largeText(context))
            TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                builder: (_) => SafeArea(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _Header(
                          confirmed: false,
                          colors: colors,
                          layout: layout,
                          priceFor: priceFor,
                          selected: selected,
                          turnable: false,
                          showTitle: false,
                        ),
                        const SizedBox(height: 16),
                        key,
                      ],
                    ),
                  ),
                ),
              ),
              child: const Text('Seat key'),
            )
          else
            key,
          if (selected.isNotEmpty) ...[
            const SizedBox(height: 10),
            if (totalLabel != null) ...[
              SeatTotalRow(
                selected: selected,
                total: totalLabel!,
                ink: colors.textPrimary,
                muted: colors.textSecondary,
              ),
              const SizedBox(height: 8),
            ],
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton(
                key: const ValueKey('seat-continue'),
                onPressed: onContinue,
                style: FilledButton.styleFrom(
                  backgroundColor: colors.accent,
                  foregroundColor: colors.onAccent,
                  shape: const StadiumBorder(),
                ),
                child: const Text(
                  'Continue with my seats',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The chosen seats and what they come to.
class SeatTotalRow extends StatelessWidget {
  const SeatTotalRow({
    super.key,
    required this.selected,
    required this.total,
    required this.ink,
    required this.muted,
  });

  final Set<String> selected;
  final String total;
  final Color ink;
  final Color muted;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 12,
        children: [
          Text(
            seatSelectionLabel(selected),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: muted,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),

          Text(
            total,
            key: const ValueKey('seat-total'),
            style: TextStyle(
              color: ink,
              fontSize: 18,
              fontWeight: FontWeight.w800,
              fontFeatures: const [ui.FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    ),
  );
}

class _ConfirmBar extends StatelessWidget {
  const _ConfirmBar({
    required this.colors,
    required this.seats,
    required this.onChange,
    required this.onAdd,
  });

  final RideSeatPickerColors colors;
  final Set<String> seats;
  final VoidCallback onChange;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    Widget pill(Key key, String label, IconData icon, VoidCallback onTap) =>
        Expanded(
          child: SizedBox(
            height: 48,
            child: OutlinedButton.icon(
              key: key,
              onPressed: onTap,
              icon: Icon(icon, size: 18),
              label: Text(
                label,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: colors.textPrimary,
                side: BorderSide(color: colors.divider),
                shape: const StadiumBorder(),
              ),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
      child: Row(
        children: [
          pill(
            const ValueKey('seat-change'),
            seats.length == 1 ? 'Change seat' : 'Change seats',
            HugeIconsStroke.arrowDataTransferHorizontal,
            onChange,
          ),
          const SizedBox(width: 10),
          pill(
            const ValueKey('seat-add'),
            'Add a seat',
            HugeIconsStroke.add01,
            onAdd,
          ),
        ],
      ),
    );
  }
}
