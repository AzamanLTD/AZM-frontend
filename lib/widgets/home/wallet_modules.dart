// AZAMAN — SAVE / SUSU / BILLS PILLS
//
// Home block 3. Three glass pills in one row, fed by curved lines from the
// card selector above:
//
//   SAVE  → /savings                          (unchanged destination)
//   (P2P was removed from Home on 7 Dec 2026 until it has clearance)
//   SUSU  → the deterministic active group, else the susu hub (unchanged)
//   BILLS → the canonical /bills destination
//
// OWNER DECISION (6 Dec 2026): the round bubbles become PILLS (stadium
// shape, after the reference the owner sent). Icon and word sit inside the
// pill, side by side. When something is active, a progress bar runs around
// the pill's outline from twelve o'clock (see home_module_figures.dart for
// what each pill measures). No amount is ever shown under a pill.
//
// The lines: four soft curves leave one point under the Balance/Visa
// selector and land on each pill's top centre, so the pills read as fed by
// the card. Now and then a short light travels down them. One small painter
// in its own RepaintBoundary, paused by TickerMode when Home is covered, and
// still when the platform asks for reduced motion.
//
// FEEL: press and pop are one gesture (bubble_press.dart). A second tap
// during the pop is swallowed so one gesture cannot queue two pushes.
import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/models/susu_model.dart';
import 'package:azaman/providers/susu_provider.dart';
import 'package:azaman/widgets/home/home_fit.dart';
import 'package:azaman/widgets/home/home_module_figures.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/widgets/navigation/bubble_morph.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/quiet_depth.dart';
import 'package:azaman/widgets/home/bubble_press.dart';

/// Deterministic active-group selection, unchanged: the first active group in
/// the server's own order wins.
SusuSummary? chooseMostRelevantSusu(List<SusuSummary> groups) {
  SusuSummary? best;
  DateTime? bestRunAt;
  for (final g in groups) {
    if (g.status != SusuStatus.active) continue;
    final runAt = g.nextCycle?.scheduledRunAt;
    if (best == null) {
      best = g;
      bestRunAt = runAt;
      continue;
    }
    if (runAt == null) continue; // best already chosen; unscheduled loses
    if (bestRunAt == null || runAt.isBefore(bestRunAt)) {
      best = g;
      bestRunAt = runAt;
    }
  }
  return best;
}

/// The Home resting row: the feed lines, then three pills.
class WalletModulesRow extends ConsumerWidget {
  const WalletModulesRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = homeColors(context, ref);
    // Launch edition: the three pills stay, but they carry no figure (no
    // numbers are read for a feature that waits) and open the glass.
    final saveWaiting = ref.watch(featureLockedProvider(LaunchFeature.save));
    final billsWaiting = ref.watch(featureLockedProvider(LaunchFeature.bills));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ModuleFeedLines(
            key: const ValueKey('wallet-modules-bracket'),
            line: colors.textTertiary.withValues(alpha: 0.42),
            // The travelling light: the accent on dark, a white glint on
            // the light page (a dark accent there reads as dashes).
            glow:
                colors.textPrimary.computeLuminance() >
                    0.5 // dark page
                ? colors.accent
                : Colors.white,
          ),
          Row(
            children: [
              Expanded(
                child: BubbleMorphSource(
                  tag: BubbleMorphTag.save,
                  child: HomeActionBubble(
                    key: const ValueKey('wallet-module-save'),
                    icon: HugeIconsSolid.piggyBank,
                    label: 'Save',
                    figure: saveWaiting
                        ? ModuleFigure.none
                        : ref.watch(homeSaveFigureProvider),
                    onTap: () {
                      AzamanHaptics.nav();
                      if (!BubbleNavigation.allow(AzRoutes.savings)) return;
                      context.push(AzRoutes.savings);
                    },
                  ),
                ),
              ),
              // OWNER DECISION (7 Dec 2026): no P2P pill on Home. P2P needs
              // international clearance first, so Home does not invite it.
              // The P2P figure (homeP2pFigureProvider) is kept for when it
              // returns.
              const SizedBox(width: kModuleGap),
              const Expanded(child: _SusuBubble()),
              const SizedBox(width: kModuleGap),
              Expanded(
                child: BubbleMorphSource(
                  tag: BubbleMorphTag.bills,
                  child: HomeActionBubble(
                    key: const ValueKey('wallet-module-bills'),
                    icon: HugeIconsSolid.invoice01,
                    label: 'Bills',
                    // The member's own due-day reminder, if they set one.
                    figure: billsWaiting
                        ? ModuleFigure.none
                        : ref.watch(homeBillsFigureProvider),
                    onTap: () {
                      AzamanHaptics.nav();
                      if (!BubbleNavigation.allow(AzRoutes.bills)) return;
                      context.push(AzRoutes.bills);
                    },
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// How many pills the row holds (Save, Susu, Bills). The feed lines land on
/// this many slots, so it must match the row.
const int kHomeModuleCount = 3;

/// Gap between pills.
const double kModuleGap = 8;

/// Height of the band the feed lines are drawn in, on a tall phone.
const double kModuleBracketHeight = 30;

/// The same band on a compact phone ([HomeFit]): the curves stay readable,
/// they just drop more steeply onto the pills.
const double kModuleBracketHeightCompact = 20;

/// Pill height: also the hit target (at least 48).
const double kModulePillHeight = 52;

/// Susu pill: the destination stays data-aware — the deterministic active
/// group's detail when one exists, the susu hub otherwise.
class _SusuBubble extends ConsumerWidget {
  const _SusuBubble();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Launch edition: no Susu list is read and no figure is shown; the pill
    // opens the hub address, which lands on the glass.
    final waiting = ref.watch(featureLockedProvider(LaunchFeature.susu));
    final groups = waiting
        ? const <SusuSummary>[]
        : ref.watch(susuListProvider).valueOrNull ?? const <SusuSummary>[];
    final active = chooseMostRelevantSusu(groups);
    final destination = active != null ? '/susu/${active.id}' : '/susu';
    return BubbleMorphSource(
      tag: BubbleMorphTag.susu,
      child: HomeActionBubble(
        key: const ValueKey('wallet-module-susu'),
        icon: HugeIconsSolid.userGroup,
        label: 'Susu',
        figure: waiting ? ModuleFigure.none : ref.watch(homeSusuFigureProvider),
        onTap: () {
          AzamanHaptics.nav();
          if (!BubbleNavigation.allow(destination)) return;
          context.push(destination);
        },
      ),
    );
  }
}

/// One module pill: a glass stadium with the icon and word inside, and a
/// progress bar around its outline when [figure] has progress.
class HomeActionBubble extends ConsumerWidget {
  const HomeActionBubble({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.figure = ModuleFigure.none,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// What is active behind this pill: its progress draws on the outline and
  /// its words are the pill's semantic value.
  final ModuleFigure figure;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = homeColors(context, ref);
    final accent = colors.accent;

    // Glass: a light-facing tint, a bright top sheen, a rim and a soft lift.
    Widget body(bool recessed) => DecoratedBox(
      key: ValueKey<bool>(recessed),
      decoration: ShapeDecoration(
        shape: StadiumBorder(
          side: BorderSide(
            color: colors.textTertiary.withValues(
              alpha: recessed ? 0.36 : 0.78,
            ),
          ),
        ),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            accent.withValues(alpha: recessed ? 0.10 : 0.18),
            accent.withValues(alpha: recessed ? 0.03 : 0.07),
          ],
        ),
        shadows: [
          BoxShadow(
            color: Colors.black.withValues(alpha: recessed ? 0.06 : 0.12),
            blurRadius: 12,
            spreadRadius: -3,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: const SizedBox.expand(),
    );

    Widget sheen(bool recessed) => IgnorePointer(
      child: Align(
        alignment: Alignment.topCenter,
        child: FractionallySizedBox(
          widthFactor: 0.78,
          heightFactor: 0.46,
          child: DecoratedBox(
            decoration: ShapeDecoration(
              shape: const StadiumBorder(),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.white.withValues(alpha: recessed ? 0.10 : 0.20),
                  Colors.white.withValues(alpha: 0.0),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    final content = Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 17, color: colors.mutedAccent),
              const SizedBox(width: 5),
              Text(
                label,
                maxLines: 1,
                style: AzText.caption.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w800,
                  height: 1.05,
                  letterSpacing: 0.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final progressColor = figure.caution ? const Color(0xFFE0A030) : accent;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.clamp(64.0, 112.0);
        return SizedBox(
          height: kModulePillHeight,
          child: Center(
            child: SizedBox(
              width: width,
              height: kModulePillHeight,
              child: Semantics(
                value: figure.semantics,
                child: BubblePress(
                  onTap: () {
                    QuietDepthScope.maybeOf(context)?.wake();
                    onTap();
                  },
                  child: QuietDepthSurface(
                    content: content,
                    backdrop: (context, recessed) => Stack(
                      fit: StackFit.expand,
                      children: [
                        body(recessed),
                        sheen(recessed),
                        // The bar itself: a soft fill from the leading
                        // edge up to the progress, clipped to the pill, so
                        // it reads as a bar at a glance; the outline arc
                        // below sharpens its end.
                        if (figure.progress != null)
                          IgnorePointer(
                            child: ClipPath(
                              key: ValueKey('module-fill-$label'),
                              clipper: const ShapeBorderClipper(
                                shape: StadiumBorder(),
                              ),
                              child: Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: FractionallySizedBox(
                                  widthFactor: figure.progress!.clamp(0.0, 1.0),
                                  heightFactor: 1,
                                  child: ColoredBox(
                                    color: progressColor.withValues(
                                      alpha: recessed ? 0.14 : 0.24,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (figure.progress != null)
                          IgnorePointer(
                            child: CustomPaint(
                              key: ValueKey('module-arc-$label'),
                              painter: ModuleProgressArcPainter(
                                progress: figure.progress!,
                                color: progressColor.withValues(
                                  alpha: recessed ? 0.6 : 1.0,
                                ),
                                track: colors.textTertiary.withValues(
                                  alpha: 0.16,
                                ),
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
        );
      },
    );
  }
}

/// The stadium outline, starting at top centre and running clockwise.
Path stadiumOutline(Size size, double inset) {
  final r = (size.height / 2) - inset;
  final left = inset + r;
  final right = size.width - inset - r;
  final top = inset;
  final bottom = size.height - inset;
  final mid = size.width / 2;
  return Path()
    ..moveTo(mid, top)
    ..lineTo(right, top)
    ..arcToPoint(Offset(right, bottom), radius: Radius.circular(r))
    ..lineTo(left, bottom)
    ..arcToPoint(Offset(left, top), radius: Radius.circular(r))
    ..lineTo(mid, top);
}

/// The progress bar around a pill's outline, from twelve o'clock clockwise.
class ModuleProgressArcPainter extends CustomPainter {
  const ModuleProgressArcPainter({
    required this.progress,
    required this.color,
    required this.track,
  });

  final double progress;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 2.6;
    final outline = stadiumOutline(size, stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = track;
    canvas.drawPath(outline, paint);
    final p = progress.clamp(0.0, 1.0);
    if (p <= 0) return;
    for (final PathMetric m in outline.computeMetrics()) {
      canvas.drawPath(m.extractPath(0, m.length * p), paint..color = color);
    }
  }

  @override
  bool shouldRepaint(ModuleProgressArcPainter old) =>
      old.progress != progress || old.color != color || old.track != track;
}

/// The feed lines: three soft curves (one per pill) from one point under
/// the card selector
/// to each pill's top centre, with an occasional light travelling down them.
class ModuleFeedLines extends StatefulWidget {
  const ModuleFeedLines({super.key, required this.line, required this.glow});

  final Color line;
  final Color glow;

  @override
  State<ModuleFeedLines> createState() => _ModuleFeedLinesState();
}

class _ModuleFeedLinesState extends State<ModuleFeedLines>
    with SingleTickerProviderStateMixin {
  // One cycle: the light travels for the first 40%, then the lines rest.
  // It plays [_kPasses] times when Home appears and then stops for good, so
  // an idle Home draws nothing and costs nothing.
  static const int _kPasses = 3;
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4200),
  );
  bool _played = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _ctrl.stop();
      _ctrl.value = 1;
    } else if (!_played) {
      _played = true;
      _ctrl.repeat(count: _kPasses);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: IgnorePointer(
        child: RepaintBoundary(
          child: SizedBox(
            height: HomeFit.gap(
              context,
              kModuleBracketHeightCompact,
              kModuleBracketHeight,
            ),
            width: double.infinity,
            child: CustomPaint(
              painter: ModuleBracketPainter(
                color: widget.line,
                glow: widget.glow,
                count: kHomeModuleCount,
                gap: kModuleGap,
                phase: _ctrl,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ModuleBracketPainter extends CustomPainter {
  ModuleBracketPainter({
    required this.color,
    required this.count,
    required this.gap,
    this.glow,
    this.phase,
  }) : super(repaint: phase);

  final Color color;
  final Color? glow;
  final int count;
  final double gap;

  /// 0..1 through one cycle; null draws the lines still.
  final Animation<double>? phase;

  static const double _travel = 0.40;

  List<Path> curves(Size size) {
    final slot = (size.width - gap * (count - 1)) / count;
    final origin = Offset(size.width / 2, 0);
    return [
      for (var i = 0; i < count; i++)
        () {
          final x = i * (slot + gap) + slot / 2;
          final end = Offset(x, size.height);
          return Path()
            ..moveTo(origin.dx, origin.dy)
            ..cubicTo(
              origin.dx,
              size.height * 0.62,
              x,
              size.height * 0.30,
              end.dx,
              end.dy,
            );
        }(),
    ];
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (count < 1 || size.width <= 0) return;
    final paths = curves(size);
    final base = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    for (final p in paths) {
      canvas.drawPath(p, base);
    }
    // The root: a small node where the three lines leave the card.
    canvas.drawCircle(
      Offset(size.width / 2, 1.5),
      2.2,
      Paint()..color = color.withValues(alpha: math.min(1, color.a * 1.6)),
    );

    final t = phase?.value;
    final g = glow;
    if (t == null || g == null || t >= _travel) return;
    final k = Curves.easeInOut.transform(t / _travel);
    final light = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..color = g.withValues(alpha: 0.85 * math.sin(math.pi * k));
    for (final p in paths) {
      for (final m in p.computeMetrics()) {
        final head = m.length * k;
        final tail = math.max(0.0, head - m.length * 0.22);
        canvas.drawPath(m.extractPath(tail, head), light);
      }
    }
  }

  @override
  bool shouldRepaint(ModuleBracketPainter old) =>
      old.color != color ||
      old.glow != glow ||
      old.count != count ||
      old.gap != gap ||
      old.phase != phase;
}
