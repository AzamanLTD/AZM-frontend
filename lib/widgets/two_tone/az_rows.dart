// =============================================================================
// ROWS ON THE LOWER TONE — the kit the Profile page wears.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// A group heading on the lower tone.
class AzRowGroupTitle extends StatelessWidget {
  final String title;
  final AzTwoTone tone;
  const AzRowGroupTitle(this.title, {super.key, required this.tone});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 22, 8, 8),
        child: Text(
          title,
          style: TextStyle(
            color: tone.lowerSecondaryInk,
            fontSize: 13,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.1,
          ),
        ),
      ),
    );
  }
}

/// Rows grouped on one soft squircle card in the card colour. No shadow.
class AzRowGroup extends StatelessWidget {
  final AzTwoTone tone;
  final List<Widget> children;
  const AzRowGroup({super.key, required this.tone, required this.children});

  @override
  Widget build(BuildContext context) {
    final divider = tone.lower.divider;
    return Material(
      color: tone.lowerCard,
      shape: const ContinuousRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(28)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.only(left: 64, right: 18),
                child: Divider(height: 1, thickness: 0.5, color: divider),
              ),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// At large text sizes the value drops under the title instead of squeezing it.
bool _stackValue(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(16) > 21;

class _IconChip extends StatelessWidget {
  final AzamanColors colors;
  final IconData icon;
  final Color tint;
  const _IconChip({
    required this.colors,
    required this.icon,
    required this.tint,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      decoration: ShapeDecoration(
        color: tint.withValues(alpha: 0.10),
        shape: const ContinuousRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(14)),
        ),
      ),
      alignment: Alignment.center,
      child: Icon(icon, color: tint, size: 20),
    );
  }
}

class _ValuePill extends StatelessWidget {
  final AzamanColors colors;
  final String text;
  const _ValuePill({required this.colors, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: ShapeDecoration(
        color: colors.textPrimary.withValues(alpha: 0.08),
        shape: const StadiumBorder(),
      ),
      child: Text(
        text,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: colors.textPrimary,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.1,
        ),
      ),
    );
  }
}

/// One row: icon chip, title, optional subtitle, optional value, and a
/// chevron only when the row goes somewhere.
class AzRow extends StatelessWidget {
  final AzTwoTone tone;
  final IconData icon;
  final String title;
  final String? subtitle;
  final String? trailingText;
  final VoidCallback? onTap;

  const AzRow({
    super.key,
    required this.tone,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailingText,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = tone.lower;
    final titleColor = colors.textPrimary;
    final tint = colors.accent;
    final hasValue = trailingText != null && trailingText!.isNotEmpty;
    final stack = hasValue && _stackValue(context);
    final inlineValue = hasValue && !stack && subtitle != null;
    final titleText = Text(
      title,
      style: TextStyle(
        color: titleColor,
        fontSize: 15.5,
        fontWeight: FontWeight.w600,
      ),
    );

    final body = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 60),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(
          children: [
            _IconChip(colors: colors, icon: icon, tint: tint),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (inlineValue)
                    // The value sits after the title and drops to its own
                    // line when it does not fit, so it never squeezes the
                    // title or the subtitle.
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        titleText,
                        _ValuePill(colors: colors, text: trailingText!),
                      ],
                    )
                  else
                    titleText,
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: TextStyle(
                        color: tone.lowerSecondaryInk,
                        fontSize: 12,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                  if (stack) ...[
                    const SizedBox(height: 6),
                    _ValuePill(colors: colors, text: trailingText!),
                  ],
                ],
              ),
            ),
            if (hasValue && !stack && !inlineValue) ...[
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 170),
                child: _ValuePill(colors: colors, text: trailingText!),
              ),
            ],
            if (onTap != null) ...[
              const SizedBox(width: 8),
              Icon(
                HugeIconsStroke.arrowRight01,
                color: tone.lowerSecondaryInk,
                size: 16,
              ),
            ],
          ],
        ),
      ),
    );

    if (onTap == null) return body;
    return InkWell(onTap: onTap, child: body);
  }
}
