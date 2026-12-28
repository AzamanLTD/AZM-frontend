// =============================================================================
// ACTIVITY WIDGETS — the pieces of the money timeline.
//
// Shared by the Activity screen and its receipt. Rules held here: squircle
// faces, tabular figures on every amount, Hugeicons, no glow, no frosted
// glass, 48dp targets, every motion honours [AzMotion] (Full animates, Lite
// and Still draw the finished state), and an unknown figure prints "—".
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:shimmer/shimmer.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/activity/activity_entry.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/az_state_illustration.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// A squircle outline of the given size. The radius is the "continuous"
/// kind, so it reads as the app's squircle and not as a rounded rectangle.
ShapeBorder activitySquircle(double size) =>
    ContinuousRectangleBorder(borderRadius: BorderRadius.circular(size * 0.62));

const List<Color> _faceTints = <Color>[
  Color(0xFF3B6FE0),
  Color(0xFF1F9D74),
  Color(0xFFD9822B),
  Color(0xFF8A5AD6),
  Color(0xFFD14B6A),
  Color(0xFF2A8FB0),
];

String _initials(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty) return '?';
  final first = String.fromCharCode(parts.first.runes.first).toUpperCase();
  if (parts.length == 1) return first;
  final last = String.fromCharCode(parts.last.runes.first).toUpperCase();
  return '$first$last';
}

/// A person or business as a squircle face, or a type as a squircle symbol.
class ActivityAvatar extends StatelessWidget {
  const ActivityAvatar({
    super.key,
    required this.entry,
    required this.colors,
    this.size = 44,
  });

  final ActivityEntry entry;
  final AzamanColors colors;
  final double size;

  @override
  Widget build(BuildContext context) {
    final failed = entry.status == ActivityStatus.failed;
    final Color fill;
    final Color ink;
    final Widget child;
    if (entry.hasFace && !failed) {
      final name = entry.party!;
      final tint =
          _faceTints[name.runes.fold<int>(0, (a, b) => a + b) %
              _faceTints.length];
      fill = tint.withValues(alpha: 0.16);
      ink = tint;
      child = Text(
        _initials(name),
        style: TextStyle(
          color: ink,
          fontSize: size * 0.34,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.2,
        ),
      );
    } else {
      if (failed) {
        fill = colors.danger.withValues(alpha: 0.12);
        ink = colors.danger;
      } else if (entry.outbound) {
        fill = colors.textPrimary.withValues(alpha: 0.07);
        ink = colors.textPrimary;
      } else {
        fill = colors.success.withValues(alpha: 0.14);
        ink = colors.success;
      }
      child = Icon(
        failed
            ? HugeIconsStroke.cancel01
            : activityIconFor(entry.record.rawType, outbound: entry.outbound),
        color: ink,
        size: size * 0.46,
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: ShapeDecoration(color: fill, shape: activitySquircle(size)),
      alignment: Alignment.center,
      child: child,
    );
  }
}

/// One record in the timeline.
class ActivityRow extends StatelessWidget {
  const ActivityRow({
    super.key,
    required this.entry,
    required this.colors,
    required this.secondaryInk,
    required this.cediFirst,
    required this.onTap,
  });

  final ActivityEntry entry;
  final AzamanColors colors;
  final Color secondaryInk;
  final bool cediFirst;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final status = entry.status;
    final word = entry.statusWord;
    final amountColor = switch (status) {
      ActivityStatus.failed => secondaryInk,
      ActivityStatus.pending => colors.textPrimary.withValues(alpha: 0.7),
      _ => entry.outbound ? colors.textPrimary : colors.success,
    };
    final amount = entry.amountText(cediFirst: cediFirst);
    final semantics =
        '${entry.title}, ${entry.typeLabel}, '
        '${entry.outbound ? 'out' : 'in'} $amount'
        '${word == null ? '' : ', $word'}';
    return Semantics(
      button: true,
      label: semantics,
      excludeSemantics: true,
      child: ScaleTap(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 68),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: LayoutBuilder(
              builder: (context, bounds) {
                final scaled = MediaQuery.textScalerOf(context).scale(15);
                final stack =
                    bounds.maxWidth < 58 + scaled * 15 || amount.length > 16;
                final identity = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      entry.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: secondaryInk,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        height: 1.3,
                      ),
                    ),
                  ],
                );
                final figures = Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      amount,
                      style:
                          AzText.money(
                            amountColor,
                            size: 15,
                            weight: FontWeight.w600,
                            tracking: 0,
                            height: 1.25,
                          ).copyWith(
                            decoration: status == ActivityStatus.failed
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                    ),
                    const SizedBox(height: 2),
                    if (word != null)
                      Text(
                        word,
                        style: TextStyle(
                          color: status == ActivityStatus.failed
                              ? colors.danger
                              : secondaryInk,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          height: 1.3,
                        ),
                      )
                    else if (!cediFirst)
                      Text(
                        entry.altAmountText(cediFirst: cediFirst),
                        style: AzText.money(
                          secondaryInk,
                          size: 12,
                          weight: FontWeight.w500,
                          tracking: 0,
                          height: 1.3,
                        ),
                      )
                    else
                      Text(
                        _time(entry.record.createdAt.toLocal()),
                        style: AzText.money(
                          secondaryInk,
                          size: 12,
                          weight: FontWeight.w500,
                          tracking: 0,
                          height: 1.3,
                        ),
                      ),
                  ],
                );
                final who = Row(
                  children: [
                    ActivityAvatar(entry: entry, colors: colors),
                    const SizedBox(width: 14),
                    Expanded(child: identity),
                  ],
                );
                if (stack) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [who, const SizedBox(height: 6), figures],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: who),
                    const SizedBox(width: 12),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: bounds.maxWidth * 0.50,
                      ),
                      child: figures,
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

String _time(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// A day: its header with the day's net movement, and its rows on one card.
class ActivityDayCard extends StatelessWidget {
  const ActivityDayCard({
    super.key,
    required this.day,
    required this.tone,
    required this.cediFirst,
    required this.onOpen,
  });

  final ActivityDay day;
  final AzTwoTone tone;
  final bool cediFirst;
  final void Function(ActivityEntry entry) onOpen;

  @override
  Widget build(BuildContext context) {
    final lower = tone.lower;
    final net = cediFirst ? day.net : null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    dayHeaderLabel(day.day),
                    style: TextStyle(
                      color: lower.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (net != null)
                  Text(
                    '${net < 0 ? '\u{2212}' : '+'}${cediLabel(net.abs())}',
                    style: AzText.money(
                      tone.lowerSecondaryInk,
                      size: 13,
                      weight: FontWeight.w600,
                      tracking: 0,
                      height: 1.2,
                    ),
                  ),
              ],
            ),
          ),
          Container(
            decoration: ShapeDecoration(
              color: tone.lowerCard,
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(44),
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var i = 0; i < day.entries.length; i++) ...[
                  if (i > 0)
                    Padding(
                      padding: const EdgeInsets.only(left: 74),
                      child: Divider(
                        height: 1,
                        thickness: 0.5,
                        color: tone.lowerTrack,
                      ),
                    ),
                  ActivityRow(
                    entry: day.entries[i],
                    colors: lower,
                    secondaryInk: tone.lowerSecondaryInk,
                    cediFirst: cediFirst,
                    onTap: () => onOpen(day.entries[i]),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The month at a glance, on the upper tone: what went out, what came in and
/// the last seven days of spending, from the records the screen has loaded.
class ActivitySummary extends StatelessWidget {
  const ActivitySummary({
    super.key,
    required this.insights,
    required this.tone,
    required this.loading,
    required this.onOpenInsights,
  });

  final ActivityInsights? insights;
  final AzTwoTone tone;
  final bool loading;
  final VoidCallback onOpenInsights;

  @override
  Widget build(BuildContext context) {
    final c = tone.upper;
    final i = insights;
    final spent = i?.spent;
    final received = i?.received;
    return Semantics(
      button: true,
      label:
          'Spent this month ${cediLabel(spent)}, received ${cediLabel(received)}. '
          'Open spending insights.',
      excludeSemantics: true,
      child: ScaleTap(
        onTap: onOpenInsights,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Spent this month',
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (loading && i == null)
                      _Bone(width: 168, height: 38, color: tone.chipFill)
                    else
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          cediLabel(spent),
                          style: AzText.money(
                            c.textPrimary,
                            size: 38,
                            weight: FontWeight.w600,
                            tracking: -0.8,
                            height: 1.1,
                          ),
                        ),
                      ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(
                          HugeIconsStroke.arrowDown01,
                          size: 15,
                          color: c.success,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            'Received ${cediLabel(received)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AzText.money(
                              c.textSecondary,
                              size: 14,
                              weight: FontWeight.w500,
                              tracking: 0,
                              height: 1.2,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (i != null && i.partial)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          'From your latest ${i.counted} this month. Scroll to '
                          'load earlier activity.',
                          style: TextStyle(
                            color: c.textTertiary,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              _WeekBars(values: i?.weekSpend, tone: tone),
            ],
          ),
        ),
      ),
    );
  }
}

class _Bone extends StatelessWidget {
  const _Bone({required this.width, required this.height, required this.color});
  final double width;
  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(10),
    ),
  );
}

/// Seven small columns, one per day, today on the right. A day with an
/// unknown figure is a dash, not an empty bar.
class _WeekBars extends StatelessWidget {
  const _WeekBars({required this.values, required this.tone});

  final List<double?>? values;
  final AzTwoTone tone;

  @override
  Widget build(BuildContext context) {
    final c = tone.upper;
    final v = values;
    const labels = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    final today = DateTime.now();
    final peak = v == null
        ? 0.0
        : v.fold<double>(0, (m, x) => math.max(m, x ?? 0));
    return SizedBox(
      width: 112,
      height: 84,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (var d = 0; d < 7; d++)
            Builder(
              builder: (context) {
                final dayDate = today.subtract(Duration(days: 6 - d));
                final value = v?[d];
                final isToday = d == 6;
                final h = value == null || peak <= 0
                    ? 3.0
                    : math.max(4.0, 56 * value / peak);
                return Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: h),
                      duration: AzMotion.duration(
                        context,
                        Duration(milliseconds: 420 + d * 40),
                      ),
                      curve: Curves.easeOutCubic,
                      builder: (_, height, _) => Container(
                        width: 9,
                        height: height,
                        decoration: ShapeDecoration(
                          color: value == null
                              ? tone.lowerTrack
                              : c.textPrimary.withValues(
                                  alpha: isToday ? 0.95 : 0.32,
                                ),
                          shape: ContinuousRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      labels[(dayDate.weekday - 1) % 7],
                      style: TextStyle(
                        color: isToday ? c.textPrimary : c.textTertiary,
                        fontSize: 12,
                        fontWeight: isToday ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}

/// A search pill on the upper tone.
class ActivitySearchField extends StatelessWidget {
  const ActivitySearchField({
    super.key,
    required this.controller,
    required this.tone,
    required this.onChanged,
  });

  final TextEditingController controller;
  final AzTwoTone tone;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = tone.upper;
    return Container(
      height: 48,
      margin: const EdgeInsets.symmetric(horizontal: 20),
      decoration: ShapeDecoration(
        color: tone.chipFill,
        shape: activitySquircle(48),
      ),
      child: Row(
        children: [
          const SizedBox(width: 16),
          Icon(HugeIconsStroke.search01, size: 20, color: c.textTertiary),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              key: const ValueKey('activity-search'),
              controller: controller,
              onChanged: onChanged,
              textInputAction: TextInputAction.search,
              style: TextStyle(color: c.textPrimary, fontSize: 16),
              cursorColor: c.textPrimary,
              decoration: InputDecoration(
                hintText: 'Search people, shops, references',
                hintStyle: TextStyle(color: c.textTertiary, fontSize: 16),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (_, v, _) => v.text.isEmpty
                ? const SizedBox(width: 16)
                : Semantics(
                    button: true,
                    label: 'Clear search',
                    excludeSemantics: true,
                    child: ScaleTap(
                      onTap: () {
                        controller.clear();
                        onChanged('');
                      },
                      child: SizedBox(
                        width: 48,
                        height: 48,
                        child: Icon(
                          HugeIconsStroke.cancel01,
                          size: 18,
                          color: c.textSecondary,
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

/// A filter chip row. Each chip is a 48dp target around a 38dp pill.
class ActivityChips extends StatelessWidget {
  const ActivityChips({
    super.key,
    required this.labels,
    required this.selected,
    required this.tone,
    required this.onSelect,
  });

  final List<String> labels;
  final int selected;
  final AzTwoTone tone;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = tone.upper;
    return SizedBox(
      height: 52,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: labels.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final on = i == selected;
          return Semantics(
            button: true,
            selected: on,
            label: labels[i],
            excludeSemantics: true,
            child: ScaleTap(
              onTap: () => onSelect(i),
              child: Center(
                child: AnimatedContainer(
                  duration: AzMotion.duration(
                    context,
                    const Duration(milliseconds: 180),
                  ),
                  height: 38,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(
                    color: on ? c.textPrimary : tone.chipFill,
                    shape: activitySquircle(38),
                  ),
                  child: Text(
                    labels[i],
                    style: TextStyle(
                      color: on ? tone.upperFill : c.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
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

/// A shimmering stand-in shaped like the timeline. Still draws it flat.
class ActivitySkeleton extends StatelessWidget {
  const ActivitySkeleton({super.key, required this.tone});

  final AzTwoTone tone;

  @override
  Widget build(BuildContext context) {
    final base = tone.lowerTrack;
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: ShapeDecoration(
              color: base,
              shape: activitySquircle(44),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Bone(width: 130, height: 14, color: base),
                const SizedBox(height: 8),
                _Bone(width: 90, height: 11, color: base),
              ],
            ),
          ),
          _Bone(width: 64, height: 14, color: base),
        ],
      ),
    );
    Widget group(int rows) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 4, 6, 10),
            child: _Bone(width: 72, height: 14, color: base),
          ),
          Container(
            decoration: ShapeDecoration(
              color: tone.lowerCard,
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(44),
              ),
            ),
            child: Column(children: [for (var i = 0; i < rows; i++) row]),
          ),
        ],
      ),
    );
    final body = Column(children: [group(3), group(2)]);
    final travel = AzMotion.of(context).travel;
    return Semantics(
      label: 'Loading activity',
      excludeSemantics: true,
      child: travel
          ? Shimmer.fromColors(
              baseColor: base,
              highlightColor: base.withValues(alpha: 0.35),
              child: body,
            )
          : body,
    );
  }
}

/// An empty or failed state with a drawn scene that settles in.
class ActivityMessage extends StatelessWidget {
  const ActivityMessage({
    super.key,
    required this.scene,
    required this.title,
    required this.body,
    required this.tone,
    this.actionLabel,
    this.onAction,
  });

  final AzStateScene scene;
  final String title;
  final String body;
  final AzTwoTone tone;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final lower = tone.lower;
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 40, 32, 24),
      child: Column(
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: AzMotion.duration(
              context,
              const Duration(milliseconds: 900),
            ),
            curve: Curves.easeOutCubic,
            builder: (_, t, _) => Opacity(
              opacity: 0.35 + 0.65 * t,
              child: AzStateIllustration(
                scene: scene,
                colors: lower,
                size: 132,
                progress: t,
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: lower.textPrimary,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            body,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: tone.lowerSecondaryInk,
              fontSize: 15,
              height: 1.4,
            ),
          ),
          if (actionLabel != null) ...[
            const SizedBox(height: 20),
            ScaleTap(
              onTap: onAction,
              child: Container(
                height: 48,
                padding: const EdgeInsets.symmetric(horizontal: 28),
                alignment: Alignment.center,
                decoration: ShapeDecoration(
                  color: lower.textPrimary,
                  shape: activitySquircle(48),
                ),
                child: Text(
                  actionLabel!,
                  style: TextStyle(
                    color: tone.lowerFill,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A person or business as a squircle face of initials on a calm tint. The
/// tint is chosen from the name, so the same name always looks the same.
class NameFace extends StatelessWidget {
  const NameFace({super.key, required this.name, this.size = 44, this.muted});

  final String name;
  final double size;

  /// When set, the face is drawn in this ink on a faint wash instead of a
  /// colour (a request that is over, for example).
  final Color? muted;

  @override
  Widget build(BuildContext context) {
    final tint =
        muted ??
        _faceTints[name.runes.fold<int>(0, (a, b) => a + b) %
            _faceTints.length];
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: tint.withValues(alpha: 0.16),
        shape: activitySquircle(size),
      ),
      child: Text(
        _initials(name),
        style: TextStyle(
          color: tint,
          fontSize: size * 0.34,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}
