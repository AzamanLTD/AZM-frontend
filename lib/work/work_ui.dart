// =============================================================================
// WORK UI — the shared pieces of Work mode
//
// Work mode is two-tone: a dark upper panel taken from the business's own Work
// colour (Seal blue until a business sets one) and the app's light or dark
// lower panel with its content. Squircle avatars, Hugeicons, no glow (one soft
// contact shadow under the floating tab band), 48 point targets. The stamp
// carries Full, Lite and Still: Full sweeps and turns, Lite fades, Still is a
// plain frame, and reduced motion always gives Still.
// =============================================================================

import 'dart:async';
import 'package:azaman/widgets/glass/az_glass_surface.dart';
import 'package:azaman/widgets/navigation/nav_tab_glyph.dart';
import 'package:azaman/widgets/glass/az_glass_tier.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/experience/launch/azaman_mark.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/work/eat/bookings_data.dart';

/// Seal blue, the default Work colour.
const Color kWorkSealBlue = Color(0xFF0A499E);

/// The colours of Work mode for one workplace.
class WorkTone {
  const WorkTone({
    required this.seed,
    required this.upper,
    required this.upperSoft,
    required this.onUpper,
    required this.onUpperMuted,
  });

  /// The business's Work colour: buttons, selected tab, progress.
  final Color seed;

  /// The dark upper panel.
  final Color upper;

  /// A slightly lighter fill inside the upper panel (cards, tiles).
  final Color upperSoft;
  final Color onUpper;
  final Color onUpperMuted;

  static WorkTone of(Workplace? w) {
    final seed = _parseHex(w?.themeHex) ?? kWorkSealBlue;
    final hsl = HSLColor.fromColor(seed);
    final upper = hsl
        .withLightness(0.15)
        .withSaturation(math.min(hsl.saturation, 0.62))
        .toColor();
    final soft = hsl
        .withLightness(0.22)
        .withSaturation(math.min(hsl.saturation, 0.55))
        .toColor();
    return WorkTone(
      seed: seed,
      upper: upper,
      upperSoft: soft,
      onUpper: Colors.white,
      onUpperMuted: const Color(0xFFB9C6DD),
    );
  }

  static Color? _parseHex(String? hex) {
    if (hex == null) return null;
    final h = hex.replaceFirst('#', '');
    if (h.length != 6) return null;
    final v = int.tryParse(h, radix: 16);
    return v == null ? null : Color(0xFF000000 | v);
  }
}

IconData workVerticalIcon(String vertical) {
  switch (vertical.toLowerCase()) {
    case 'eat':
      return HugeIconsStroke.restaurant01;
    case 'shop':
      return HugeIconsStroke.store01;
    case 'stay':
      return HugeIconsStroke.hotel01;
    case 'ride':
      return HugeIconsStroke.bus01;
    case 'fuel':
      return HugeIconsStroke.fuelStation;
    default:
      return HugeIconsStroke.briefcase01;
  }
}

/// Whether any Ride station can open: trips, the seat counter or the fleet.
bool _opensRide(StaffAccess a) =>
    a.canViewManifest ||
    a.can('transit.counter.sell') ||
    (a.canAssignVehicles && a.can('transit.fleet.view'));

/// What the Work tab is called for this role (plan F.1): Kitchen or Floor for
/// Eat, Till for Shop, Front desk for Stay, Trips for Ride, Pumps for Fuel.
///
/// Null [access] means the rights are not known yet, and the tab keeps the
/// name of the line of work. Known rights that open none of its stations read
/// "Work", so the tab never names a tool the member cannot use.
String workTabLabel(Workplace? w, {StaffAccess? access}) {
  switch (w?.vertical.toLowerCase()) {
    case 'eat':
      // Rights decide: cooks see Kitchen, waiters Floor, and a role with both
      // sees Floor with the kitchen a tap away.
      if (access != null && access.canViewKitchen && !access.canWaitTables) {
        return 'Kitchen';
      }
      if (access != null && !access.canWaitTables) {
        return access.canSeeBookings ? 'Bookings' : 'Work';
      }
      return 'Floor';
    case 'shop':
      if (access != null && !access.canUseTill) {
        if (access.canViewStock) return 'Stock';
        if (access.canSeeOrders) return 'Pickups';
        return 'Work';
      }
      return 'Till';
    case 'stay':
      if (access != null && !access.canViewFrontDesk) {
        return access.canKeepRooms ? 'Rooms' : 'Work';
      }
      return 'Front desk';
    case 'ride':
      if (access != null && !_opensRide(access)) return 'Work';
      return 'Trips';
    case 'fuel':
      if (access?.permissions.contains('fuel.pumps.attend') == true) {
        return 'Pumps';
      }
      if (access?.permissions.contains('fuel.shifts.manage') == true) {
        return 'Shift';
      }
      return 'Station';
    default:
      return 'Work';
  }
}

IconData workTabIcon(Workplace? w, {StaffAccess? access}) {
  switch (w?.vertical.toLowerCase()) {
    case 'eat':
      if (access != null && access.canViewKitchen && !access.canWaitTables) {
        return HugeIconsStroke.chefHat;
      }
      if (access != null && !access.canWaitTables) {
        return HugeIconsStroke.briefcase01;
      }
      return HugeIconsStroke.diningTable;
    case 'shop':
      if (access != null && !access.canUseTill) {
        if (access.canViewStock) return HugeIconsStroke.package;
        if (access.canSeeOrders) return HugeIconsStroke.shoppingBag01;
        return HugeIconsStroke.briefcase01;
      }
      return HugeIconsStroke.cashier;
    case 'stay':
      if (access != null && !access.canViewFrontDesk) {
        return access.canKeepRooms
            ? HugeIconsStroke.bedSingle01
            : HugeIconsStroke.briefcase01;
      }
      return HugeIconsStroke.hotel01;
    case 'ride':
      if (access != null && !_opensRide(access)) {
        return HugeIconsStroke.briefcase01;
      }
      return HugeIconsStroke.bus01;
    case 'fuel':
      return HugeIconsStroke.fuelStation;
    default:
      return HugeIconsStroke.briefcase01;
  }
}

String workClock(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

String workClockSeconds(DateTime t) =>
    '${workClock(t)}:${t.second.toString().padLeft(2, '0')}';

/// 02:14:09, for the running shift timer.
String workElapsed(Duration d) {
  final s = d.inSeconds < 0 ? 0 : d.inSeconds;
  final h = (s ~/ 3600).toString().padLeft(2, '0');
  final m = ((s % 3600) ~/ 60).toString().padLeft(2, '0');
  final sec = (s % 60).toString().padLeft(2, '0');
  return '$h:$m:$sec';
}

/// 8 h 02 min.
String workHoursMinutes(Duration d) {
  final m = d.inMinutes;
  return '${m ~/ 60} h ${(m % 60).toString().padLeft(2, '0')} min';
}

/// Rebuilds [builder] once a second (only while mounted).
class WorkTicker extends StatefulWidget {
  const WorkTicker({super.key, required this.builder});
  final Widget Function(BuildContext context, DateTime now) builder;

  @override
  State<WorkTicker> createState() => _WorkTickerState();
}

class _WorkTickerState extends State<WorkTicker> {
  Timer? _timer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _now);
}

// ── The stamp ────────────────────────────────────────────────────────────────

/// The clock-in stamp: the Azaman mark and the time inside a ring. Dashed while
/// the server has not confirmed, a solid green ring once it has.
class WorkStamp extends ConsumerStatefulWidget {
  const WorkStamp({
    super.key,
    required this.confirmed,
    required this.time,
    required this.caption,
    this.size = 190,
    this.confirmedColor = const Color(0xFF34C77B),
  });

  final bool confirmed;
  final String time;
  final String caption;
  final double size;
  final Color confirmedColor;

  @override
  ConsumerState<WorkStamp> createState() => _WorkStampState();
}

class _WorkStampState extends ConsumerState<WorkStamp>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this);

  AzTier _tier = AzTier.still;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tier = azTierOf(context, ref);
    _drive();
  }

  @override
  void didUpdateWidget(WorkStamp old) {
    super.didUpdateWidget(old);
    if (old.confirmed != widget.confirmed) _drive();
  }

  void _drive() {
    _c.stop();
    if (widget.confirmed) {
      switch (_tier) {
        case AzTier.full:
          _c.duration = const Duration(milliseconds: 780);
          _c.forward(from: 0);
        case AzTier.lite:
          _c.duration = const Duration(milliseconds: 240);
          _c.forward(from: 0);
        case AzTier.still:
          _c.value = 1;
      }
    } else {
      // Pending: Full turns the dashes slowly, the others hold still.
      if (_tier == AzTier.full) {
        _c.duration = const Duration(seconds: 14);
        _c.repeat();
      } else {
        _c.value = 0;
      }
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: widget.confirmed
          ? 'Clocked in at ${widget.time}'
          : 'Sent at ${widget.time}, not confirmed yet',
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = Curves.easeOutCubic.transform(_c.value);
          final confirmed = widget.confirmed;
          final scale = confirmed && _tier == AzTier.full
              ? 0.94 + 0.06 * t
              : 1.0;
          final opacity = confirmed && _tier == AzTier.lite ? t : 1.0;
          return Opacity(
            opacity: opacity.clamp(0.0, 1.0),
            child: Transform.scale(
              scale: scale,
              child: SizedBox(
                width: widget.size,
                height: widget.size,
                child: CustomPaint(
                  painter: _StampPainter(
                    confirmed: confirmed,
                    sweep: confirmed ? (_tier == AzTier.full ? t : 1.0) : 0,
                    turn: confirmed ? 0 : _c.value,
                    color: widget.confirmedColor,
                  ),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 40,
                          height: 40 * AzamanMarkGeometry.aspect,
                          child: CustomPaint(painter: _MarkPainter()),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          widget.time,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 34,
                            fontWeight: FontWeight.w800,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                        Text(
                          widget.caption,
                          style: const TextStyle(
                            color: Color(0xFFB9C6DD),
                            fontSize: 11,
                            letterSpacing: 1.4,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _MarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final path = AzamanMarkGeometry.unionOn(Offset.zero & size);
    canvas.drawPath(
      path,
      Paint()..color = Colors.white.withValues(alpha: 0.92),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

class _StampPainter extends CustomPainter {
  _StampPainter({
    required this.confirmed,
    required this.sweep,
    required this.turn,
    required this.color,
  });

  final bool confirmed;
  final double sweep;
  final double turn;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2 - 4;
    final rect = Rect.fromCircle(center: c, radius: r);
    if (confirmed) {
      final p = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(rect, -math.pi / 2, 2 * math.pi * sweep, false, p);
    } else {
      final p = Paint()
        ..color = const Color(0xFF8FA3C7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round;
      const dashes = 44;
      const gap = 0.35;
      const step = 2 * math.pi / dashes;
      for (var i = 0; i < dashes; i++) {
        final a = turn * 2 * math.pi + i * step;
        canvas.drawArc(rect, a, step * (1 - gap), false, p);
      }
    }
  }

  @override
  bool shouldRepaint(_StampPainter o) =>
      o.confirmed != confirmed || o.sweep != sweep || o.turn != turn;
}

// ── Tab band ─────────────────────────────────────────────────────────────────

class WorkTabItem {
  const WorkTabItem(this.label, this.icon);
  final String label;
  final IconData icon;

  IconData get activeIcon => _selectedIcons[icon] ?? icon;

  static final _selectedIcons = <IconData, IconData>{
    HugeIconsStroke.store01: HugeIconsSolid.store01,
    HugeIconsStroke.home01: HugeIconsSolid.home01,
    HugeIconsStroke.chefHat: HugeIconsSolid.chefHat,
    HugeIconsStroke.briefcase01: HugeIconsSolid.briefcase01,
    HugeIconsStroke.diningTable: HugeIconsSolid.diningTable,
    HugeIconsStroke.package: HugeIconsSolid.package,
    HugeIconsStroke.shoppingBag01: HugeIconsSolid.shoppingBag01,
    HugeIconsStroke.cashier: HugeIconsSolid.cashier,
    HugeIconsStroke.bedSingle01: HugeIconsSolid.bedSingle01,
    HugeIconsStroke.hotel01: HugeIconsSolid.hotel01,
    HugeIconsStroke.bus01: HugeIconsSolid.bus01,
    HugeIconsStroke.fuelStation: HugeIconsSolid.fuelStation,
    HugeIconsStroke.userGroup: HugeIconsSolid.userGroup,
    HugeIconsStroke.user: HugeIconsSolid.user,
    HugeIconsStroke.ticket01: HugeIconsSolid.ticket01,
    HugeIconsStroke.invoice01: HugeIconsSolid.invoice01,
    HugeIconsStroke.key01: HugeIconsSolid.key01,
    HugeIconsStroke.calendar03: HugeIconsSolid.calendar03,
  };
}

/// Work uses the Home glyph and bar, with a destination in every slot.
class WorkTabBand extends ConsumerWidget {
  const WorkTabBand({
    super.key,
    required this.items,
    required this.index,
    required this.onChanged,
    required this.tone,
    this.onStationHold,
  });

  final List<WorkTabItem> items;
  final int index;
  final ValueChanged<int> onChanged;
  final WorkTone tone;
  final VoidCallback? onStationHold;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final l10n = MaterialLocalizations.of(context);
    return SizedBox(
      key: const ValueKey('work-tab-band'),
      height: NavBandMetrics.itemHeight + NavBandMetrics.barExtra,
      child: AzGlassSurface(
        tier: AzGlassTier.solid,
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: i == index,
                  // The icons carry no text, so the spoken name also says where
                  // the tab sits: "Floor, Tab 2 of 4".
                  label:
                      '${items[i].label}, '
                      '${l10n.tabLabel(tabIndex: i + 1, tabCount: items.length)}',
                  excludeSemantics: true,
                  onTap: () => onChanged(i),
                  onLongPress: i == 1 ? onStationHold : null,
                  hint: i == 1 && onStationHold != null
                      ? 'Hold for work shortcuts'
                      : null,
                  child: Tooltip(
                    triggerMode: i == 1 && onStationHold != null
                        ? TooltipTriggerMode.manual
                        : TooltipTriggerMode.longPress,
                    message: items[i].label,
                    child: GestureDetector(
                      key: ValueKey('work-tab-${items[i].label}'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onChanged(i),
                      onLongPress: i == 1 ? onStationHold : null,
                      child: NavTabGlyph(
                        icon: items[i].icon,
                        activeIcon: items[i].activeIcon,
                        selected: i == index,
                        colors: colors,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ── Small shared pieces ──────────────────────────────────────────────────────

/// The business's squircle badge: the line-of-work icon on a soft fill.
class WorkBadge extends StatelessWidget {
  const WorkBadge({
    super.key,
    required this.vertical,
    this.size = 48,
    this.fill,
    this.ink,
  });

  final String vertical;
  final double size;
  final Color? fill;
  final Color? ink;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: ShapeDecoration(
        color: fill ?? const Color(0xFF1B58B8),
        // Continuous corners: the squircle the app uses for avatars.
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(size * 0.62),
        ),
      ),
      child: Icon(
        workVerticalIcon(vertical),
        color: ink ?? Colors.white,
        size: size * 0.5,
      ),
    );
  }
}

enum WorkNoteKind { info, pending, confirmed, warning }

/// A one-line status card: dashed amber for "sent, not confirmed", green for
/// "confirmed by the server", amber for an open item.
class WorkNote extends StatelessWidget {
  const WorkNote({
    super.key,
    required this.kind,
    required this.text,
    required this.icon,
  });

  final WorkNoteKind kind;
  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    late final Color bg, fg;
    switch (kind) {
      case WorkNoteKind.confirmed:
        bg = const Color(0xFFE5F5EC);
        fg = const Color(0xFF1A7A48);
      case WorkNoteKind.pending:
      case WorkNoteKind.warning:
        bg = const Color(0xFFFFF3D6);
        fg = const Color(0xFF8A5A00);
      case WorkNoteKind.info:
        bg = const Color(0xFFEAEFF7);
        fg = const Color(0xFF3B4B66);
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: kind == WorkNoteKind.pending
            ? Border.all(color: fg.withValues(alpha: 0.6))
            : null,
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: fg),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: fg,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A big full-width button, 52 points tall.
class WorkButton extends StatelessWidget {
  const WorkButton({
    super.key,
    required this.label,
    required this.onTap,
    this.tone,
    this.kind = WorkButtonKind.primary,
    this.icon,
  });

  final String label;
  final VoidCallback? onTap;
  final WorkTone? tone;
  final WorkButtonKind kind;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final seed = tone?.seed ?? kWorkSealBlue;
    late final Color bg, fg;
    BorderSide? side;
    switch (kind) {
      case WorkButtonKind.primary:
        bg = seed;
        fg = Colors.white;
      case WorkButtonKind.danger:
        bg = const Color(0xFFC0392B);
        fg = Colors.white;
      case WorkButtonKind.quiet:
        bg = Colors.transparent;
        fg = Theme.of(context).colorScheme.onSurface;
        side = BorderSide(color: Theme.of(context).colorScheme.outlineVariant);
      case WorkButtonKind.dangerOutline:
        bg = Colors.transparent;
        fg = const Color(0xFFC0392B);
        side = const BorderSide(color: Color(0xFFE6B3AD));
    }
    return SizedBox(
      height: 52,
      width: double.infinity,
      child: Material(
        color: onTap == null ? bg.withValues(alpha: 0.4) : bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: side ?? BorderSide.none,
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 20, color: fg),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: fg,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                    ),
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

enum WorkButtonKind { primary, danger, quiet, dangerOutline }
