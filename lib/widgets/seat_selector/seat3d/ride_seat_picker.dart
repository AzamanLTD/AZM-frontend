// =============================================================================
// AZAMAN — RIDE SEAT PICKER
//
// The seat map of a Ride trip with two ways to look at it, in the same place
// on the same screen (no extra step):
//
//   3D   the cutaway vehicle you can swipe to turn, with a strip of seat chips
//        under it (48 dp targets, and the seat list for screen readers);
//   Top  the existing top-down seat map ([topView]).
//
// Both read and write ONE [SeatSelectorController], so a seat chosen in either
// glows in the other, and the screen's hold and booking flow hears about it
// exactly as before. A vehicle with no body in the catalogue (a coach, say)
// shows the top view alone, with no toggle.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/seat_selector/seat_layout_models.dart';
import 'package:azaman/widgets/seat_selector/seat_selector_controller.dart';
import 'seat3d_catalogue.dart';
import 'seat3d_painter.dart';
import 'seat3d_view.dart';

enum RideSeatView { threeD, top }

/// The colours the picker takes from the app theme.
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

class RideSeatPicker extends StatefulWidget {
  const RideSeatPicker({
    super.key,
    required this.body,
    required this.layout,
    required this.controller,
    required this.topView,
    required this.colors,
    required this.priceFor,
    this.tier = AzTier.full,
    this.initialView,
    this.frameLoader = defaultSeat3dFrameLoader,
  });

  /// The rendered body for this vehicle, or null for the top view alone.
  final Seat3dBody? body;
  final VehicleLayout layout;
  final SeatSelectorController controller;

  /// The existing top-down selector, already wired to [controller].
  final Widget topView;
  final RideSeatPickerColors colors;

  /// The seat's price as the trip states it ("GH₵ 150.00"), or "—" when the
  /// server sent none. Never a made-up zero.
  final String Function(String seatId) priceFor;
  final AzTier tier;

  /// null opens on 3D when there is a body.
  final RideSeatView? initialView;
  final Seat3dFrameLoader frameLoader;

  @override
  State<RideSeatPicker> createState() => _RideSeatPickerState();
}

class _RideSeatPickerState extends State<RideSeatPicker> {
  late RideSeatView _view;

  bool get _has3d => widget.body != null;

  @override
  void initState() {
    super.initState();
    _view = widget.initialView ?? RideSeatView.threeD;
    widget.controller.addListener(_onSelection);
  }

  @override
  void didUpdateWidget(RideSeatPicker old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onSelection);
      widget.controller.addListener(_onSelection);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onSelection);
    super.dispose();
  }

  /// The top view reloads its layout while the screen builds, which notifies
  /// the controller mid-build: repaint after the frame in that case.
  void _onSelection() {
    if (!mounted) return;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
      setState(() {});
    }
  }

  void _toggle(String seatId) {
    final c = widget.controller;
    final was = c.selectedSeats.contains(seatId);
    if (!c.toggleSeat(seatId)) return;
    if (was) {
      AzamanHaptics.selection();
    } else {
      AzamanHaptics.seatSelected(c.selectedSeats.length - 1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final show3d = _has3d && _view == RideSeatView.threeD;
    // The structure is the same with or without a body, so the top view keeps
    // its state when the catalogue arrives after the first frame.
    return Column(
      children: [
        if (_has3d)
          _ViewChips(
            colors: widget.colors,
            view: _view,
            onChanged: (v) => setState(() => _view = v),
          )
        else
          const SizedBox.shrink(),
        Expanded(
          child: Stack(
            children: [
              // The top view stays mounted so its layout and the controller
              // are live while 3D is showing.
              Positioned.fill(
                child: Offstage(
                  offstage: show3d,
                  child: TickerMode(enabled: !show3d, child: widget.topView),
                ),
              ),
              if (show3d)
                Positioned.fill(
                  child: _ThreeD(
                    picker: widget,
                    selected: widget.controller.selectedSeats,
                    onToggle: _toggle,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ViewChips extends StatelessWidget {
  const _ViewChips({
    required this.colors,
    required this.view,
    required this.onChanged,
  });

  final RideSeatPickerColors colors;
  final RideSeatView view;
  final ValueChanged<RideSeatView> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget chip(String label, RideSeatView v, String hint) {
      final on = view == v;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          label: label == '3D' ? '3D view' : 'Top view',
          hint: hint,
          excludeSemantics: true,
          child: GestureDetector(
            key: ValueKey('seat-view-${v.name}'),
            behavior: HitTestBehavior.opaque,
            onTap: () => onChanged(v),
            child: Container(
              height: 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on ? colors.accent : Colors.transparent,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                label,
                style: TextStyle(
                  color: on ? colors.onAccent : colors.textSecondary,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: colors.divider, width: 0.6),
        ),
        child: Row(
          children: [
            chip('3D', RideSeatView.threeD, 'Turn the vehicle and pick a seat'),
            chip('Top', RideSeatView.top, 'See the seats from above'),
          ],
        ),
      ),
    );
  }
}

class _ThreeD extends StatelessWidget {
  const _ThreeD({
    required this.picker,
    required this.selected,
    required this.onToggle,
  });

  final RideSeatPicker picker;
  final Set<String> selected;
  final void Function(String) onToggle;

  @override
  Widget build(BuildContext context) {
    final colors = picker.colors;
    final seats = picker.layout.allSeats;
    final free = seats.where((s) => s.isTappable).length;
    final turnable = picker.tier != AzTier.still;
    return Column(
      children: [
        Expanded(
          child: Semantics(
            container: true,
            label:
                '3D seat map. $free of ${seats.length} seats free. '
                'The seat list below has every seat.',
            child: ExcludeSemantics(
              child: Seat3dView(
                body: picker.body!,
                layout: picker.layout,
                selected: selected,
                onToggle: onToggle,
                tier: picker.tier,
                frameLoader: picker.frameLoader,
                palette: Seat3dPalette(
                  accent: colors.accent,
                  onAccent: colors.onAccent,
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(
            turnable
                ? 'Swipe to turn · tap a seat'
                : 'Tap a seat · use Top to see from above',
            style: TextStyle(color: colors.textTertiary, fontSize: 11.5),
          ),
        ),
        SizedBox(
          height: 56,
          child: ListView.separated(
            key: const ValueKey('seat3d-strip'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: seats.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final s = seats[i];
              return _SeatChip(
                slot: s,
                selected: selected.contains(s.seatId),
                price: picker.priceFor(s.seatId!),
                colors: colors,
                onTap: () => onToggle(s.seatId!),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

class _SeatChip extends StatelessWidget {
  const _SeatChip({
    required this.slot,
    required this.selected,
    required this.price,
    required this.colors,
    required this.onTap,
  });

  final GridSlot slot;
  final bool selected;
  final String price;
  final RideSeatPickerColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final id = slot.seatId!;
    final open = slot.isTappable;
    final state = selected ? 'Selected' : slot.status.label;
    final fg = selected
        ? colors.onAccent
        : open
        ? colors.textPrimary
        : colors.textTertiary;
    return Semantics(
      button: true,
      selected: selected,
      enabled: open || selected,
      label: 'Seat $id, $state${open || selected ? ', $price' : ''}',
      excludeSemantics: true,
      onTap: open || selected ? onTap : null,
      child: GestureDetector(
        key: ValueKey('seat3d-chip-$id'),
        behavior: HitTestBehavior.opaque,
        onTap: open || selected ? onTap : null,
        child: Container(
          constraints: const BoxConstraints(minWidth: 64, minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: selected
                ? colors.accent
                : open
                ? colors.card
                : colors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? colors.accent : colors.divider,
              width: 0.8,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                id,
                style: TextStyle(
                  color: fg,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  decoration: open || selected
                      ? null
                      : TextDecoration.lineThrough,
                ),
              ),
              Text(
                open || selected ? price : 'Taken',
                style: TextStyle(color: fg, fontSize: 10.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
