// =============================================================================
// AZAMAN — CONVERSATIONAL ONBOARDING: SMALL WIDGETS
//
// The header, the thread, answer bubbles, chips, sign-in rows and the status
// rows that sit above the action bar. All targets are at least 48 dp, all text
// at least 16 sp, and no status relies on colour alone (each has an icon and
// words).
// =============================================================================

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/onboarding_conversation/conversation_action_bar.dart';
import 'package:azaman/onboarding_conversation/conversation_animation.dart';
import 'package:azaman/onboarding_conversation/conversation_controller.dart';
import 'package:azaman/onboarding_conversation/conversation_copy.dart';
import 'package:azaman/onboarding_conversation/conversation_models.dart';
import 'package:azaman/onboarding_conversation/lyric_flow.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/visual/az_tier.dart';

IconData verticalIcon(Vertical v) => switch (v) {
  Vertical.eat => HugeIconsStroke.restaurant01,
  Vertical.shop => HugeIconsStroke.shoppingBag01,
  Vertical.stay => HugeIconsStroke.hotel01,
  Vertical.ride => HugeIconsStroke.car01,
  Vertical.fuel => HugeIconsStroke.fuelStation,
};

ShapeBorder _squircle(double r, {BorderSide side = BorderSide.none}) =>
    ContinuousRectangleBorder(
      borderRadius: BorderRadius.circular(r),
      side: side,
    );

// ── header ──────────────────────────────────────────────────────────────────

class ConvHeader extends StatelessWidget {
  const ConvHeader({
    super.key,
    required this.state,
    required this.colors,
    required this.onBack,
    this.onSignIn,
  });
  final ConversationState state;
  final AzamanColors colors;
  final VoidCallback onBack;

  /// Offered on the first question, for someone who already has an account.
  final VoidCallback? onSignIn;

  @override
  Widget build(BuildContext context) {
    final canBack = state.canGoBack;
    final chapter = state.step.chapter;
    // Both ends share a width so the ticks stay centred; the sign-in link
    // needs more than a round button.
    final side = onSignIn != null ? 72.0 : kBarTarget;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      child: Row(
        children: [
          SizedBox(
            width: side,
            height: kBarTarget,
            child: canBack
                ? IconButton(
                    key: const Key('conv-back'),
                    tooltip: 'Back',
                    onPressed: onBack,
                    icon: Icon(
                      HugeIconsStroke.arrowLeft02,
                      size: 24,
                      color: colors.textPrimary,
                    ),
                  )
                : null,
          ),
          Expanded(
            child: Semantics(
              label: 'Step ${chapter + 1} of 5',
              excludeSemantics: true,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < 5; i++)
                    Container(
                      key: Key('conv-tick-$i'),
                      width: i == chapter ? 22 : 10,
                      height: 10,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: ShapeDecoration(
                        color: i <= chapter
                            ? colors.accent
                            : colors.textTertiary.withValues(alpha: 0.35),
                        shape: _squircle(4),
                      ),
                    ),
                ],
              ),
            ),
          ),
          SizedBox(
            width: side,
            height: kBarTarget,
            child: state.online
                ? (onSignIn == null
                      ? null
                      : TextButton(
                          key: const Key('conv-sign-in'),
                          onPressed: onSignIn,
                          style: TextButton.styleFrom(
                            foregroundColor: colors.textSecondary,
                            minimumSize: const Size(64, kBarTarget),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          child: const Text('Sign in'),
                        ))
                : Semantics(
                    label: 'Offline',
                    child: Icon(
                      HugeIconsStroke.wifiOff01,
                      key: const Key('conv-offline-chip'),
                      size: 22,
                      color: colors.textSecondary,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

// ── the thread ──────────────────────────────────────────────────────────────

class ConvThread extends StatelessWidget {
  const ConvThread({
    super.key,
    required this.state,
    required this.colors,
    required this.tier,
    required this.skip,
    required this.choices,
    this.onEdit,
  });
  final ConversationState state;
  final AzamanColors colors;
  final AzTier tier;
  final LyricSkip skip;
  final Widget choices;

  /// Tapping an answer bubble that can be changed (note 6.2).
  final ValueChanged<ThreadItem>? onEdit;

  @override
  Widget build(BuildContext context) {
    final items = state.thread;
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    // Large text shrinks the heading a little so a line still fits; it never
    // goes below 20 sp at the system's own scale.
    final history = items
        .where((item) => item.kind == ThreadKind.answer)
        .length;
    final lineStyle = TextStyle(
      fontSize: scale > 1.3
          ? 22
          : history >= 2
          ? 24
          : MediaQuery.sizeOf(context).width < 360
          ? 25
          : 29,
      height: 1.16,
      letterSpacing: -.55,
      fontWeight: FontWeight.w800,
      color: colors.textPrimary,
    );
    final hintStyle = TextStyle(
      fontSize: 16,
      height: 1.3,
      color: colors.textSecondary,
    );
    // Reverse list: index 0 sits at the bottom, just above the bar, and the
    // newest content stays in view when the keyboard shrinks the viewport.
    final thread = ListView.builder(
      shrinkWrap: history == 0,
      key: const Key('conv-thread'),
      reverse: true,
      padding: EdgeInsets.fromLTRB(24, 24, 24, scale > 1.3 ? 8 : 16),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
      itemCount: items.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          return Padding(
            padding: const EdgeInsets.only(top: 12),
            child: LyricReveal(
              key: ValueKey(state.step),
              skip: skip,
              tier: tier,
              lines: items.reversed
                  .takeWhile(
                    (item) =>
                        item.step == state.step &&
                        !item.replayed &&
                        item.kind != ThreadKind.answer,
                  )
                  .map((item) => item.text),
              child: choices,
            ),
          );
        }
        final index = items.length - i;
        final item = items[index];
        if (item.kind == ThreadKind.answer) {
          return ConvBubble(
            key: ValueKey('t-${item.id}'),
            item: item,
            colors: colors,
            onEdit: onEdit != null && state.canEdit(item)
                ? () => onEdit!(item)
                : null,
          );
        }
        var arrival = 0;
        for (var k = index - 1; k >= 0 && items[k].step == item.step; k--) {
          if (items[k].kind == ThreadKind.answer || items[k].replayed) break;
          arrival +=
              lyricSpanMs(items[k].text, tier) +
              (tier == AzTier.full ? 360 : 60);
        }
        final isHint = item.kind == ThreadKind.hint;
        return LyricLine(
          key: ValueKey('t-${item.id}'),
          text: item.text,
          style: isHint
              ? hintStyle
              : item.step == state.step
              ? lineStyle
              : lineStyle.copyWith(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                  height: 1.1,
                ),
          tier: tier,
          skip: skip,
          delayMs: arrival,
          dimmed: item.step != state.step,
          animate: !item.replayed,
          leading: item.vertical == null
              ? null
              : Icon(
                  verticalIcon(item.vertical!),
                  size: 26,
                  color: colors.accent,
                ),
        );
      },
    );
    return history == 0
        ? Align(alignment: const Alignment(0, .12), child: thread)
        : thread;
  }
}

class ConvBubble extends StatelessWidget {
  const ConvBubble({
    super.key,
    required this.item,
    required this.colors,
    this.onEdit,
  });
  final ThreadItem item;
  final AzamanColors colors;

  /// Set when the answer can be changed: the bubble becomes a 48 dp button.
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final answerInk = colors.isDark
        ? const Color(0xff87d7ff)
        : const Color(0xff213edd);
    final bubble = Container(
      key: Key('conv-answer-${item.id}'),
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width * 0.8,
        minHeight: onEdit == null ? 0 : 48,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 0, vertical: 10),

      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (item.locked) ...[
            Icon(HugeIconsStroke.lockKey, size: 18, color: answerInk),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              item.text,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: answerInk,
              ),
            ),
          ),
          if (onEdit != null) ...[
            const SizedBox(width: 8),
            Icon(HugeIconsStroke.pencilEdit01, size: 18, color: answerInk),
          ],
        ],
      ),
    );
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            onEdit == null
                ? bubble
                : Semantics(
                    button: true,
                    label: 'Change answer: ${item.text}',
                    excludeSemantics: true,
                    onTap: onEdit,
                    child: GestureDetector(
                      key: Key('conv-edit-${item.id}'),
                      behavior: HitTestBehavior.opaque,
                      onTap: onEdit,
                      child: bubble,
                    ),
                  ),
            if (item.locked)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Change in Settings',
                  style: TextStyle(fontSize: 16, color: colors.textSecondary),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ── choice widgets ──────────────────────────────────────────────────────────

class ConvChipGroup<T> extends StatelessWidget {
  const ConvChipGroup({
    super.key,
    required this.colors,
    required this.values,
    required this.label,
    required this.isSelected,
    required this.onTap,
    required this.idOf,
    this.icon,
  });
  final AzamanColors colors;
  final List<T> values;
  final String Function(T) label;
  final IconData Function(T)? icon;
  final bool Function(T) isSelected;
  final void Function(T) onTap;
  final String Function(T) idOf;

  @override
  Widget build(BuildContext context) {
    final big = isLargeText(context);
    final chips = [
      for (final v in values)
        ConvChip(
          key: Key('conv-chip-${idOf(v)}'),
          label: label(v),
          icon: icon?.call(v),
          selected: isSelected(v),
          colors: colors,
          onTap: () => onTap(v),
          fill: big,
        ),
    ];
    // At large text the chips become one column so no label is squeezed.
    return big
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final c in chips)
                Padding(padding: const EdgeInsets.only(bottom: 8), child: c),
            ],
          )
        : Wrap(spacing: 8, runSpacing: 8, children: chips);
  }
}

class ConvChip extends StatelessWidget {
  const ConvChip({
    super.key,
    required this.label,
    required this.selected,
    required this.colors,
    required this.onTap,
    required this.fill,
    this.icon,
  });
  final String label;
  final IconData? icon;
  final bool selected;
  final AzamanColors colors;
  final VoidCallback onTap;
  final bool fill;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? Colors.white : colors.textPrimary;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: kBarTarget),
        decoration: ShapeDecoration(
          color: selected ? colors.accent : Colors.transparent,
          shape: _squircle(
            18,
            side: selected
                ? BorderSide.none
                : BorderSide(color: colors.border, width: 1.5),
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            customBorder: _squircle(18),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 22, color: fg),
                    const SizedBox(width: 8),
                  ],
                  if (selected && icon == null) ...[
                    Icon(HugeIconsStroke.tick02, size: 20, color: fg),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: fg,
                      ),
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
}

class ConvMethodRow extends StatelessWidget {
  const ConvMethodRow({
    super.key,
    required this.id,
    required this.colors,
    required this.leading,
    required this.title,
    required this.onTap,
    this.subtitle,
  });
  final String id;
  final AzamanColors colors;
  final Widget leading;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        button: true,
        enabled: enabled,
        label: subtitle == null ? title : '$title, $subtitle',
        excludeSemantics: true,
        child: Container(
          key: Key('conv-method-$id'),
          constraints: const BoxConstraints(minHeight: 56),
          decoration: ShapeDecoration(
            shape: _squircle(
              20,
              side: BorderSide(color: colors.border, width: 1.5),
            ),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              customBorder: _squircle(20),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    SizedBox(width: 28, child: Center(child: leading)),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: enabled
                                  ? colors.textPrimary
                                  : colors.textTertiary,
                            ),
                          ),
                          if (subtitle != null)
                            Text(
                              subtitle!,
                              style: TextStyle(
                                fontSize: 16,
                                color: colors.textTertiary,
                              ),
                            ),
                        ],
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
  }
}

// ── status rows in the bar ──────────────────────────────────────────────────

class _StatusLine extends StatelessWidget {
  const _StatusLine({
    required this.keyName,
    required this.icon,
    required this.text,
    required this.colors,
    this.leading,
  });
  final String keyName;
  final IconData icon;
  final String text;
  final AzamanColors colors;
  final Widget? leading;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    container: true,
    child: Row(
      children: [
        leading ?? Icon(icon, size: 20, color: colors.textSecondary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            key: Key(keyName),
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: colors.textPrimary,
            ),
          ),
        ),
      ],
    ),
  );
}

class ConvHandleStatus extends StatelessWidget {
  const ConvHandleStatus({
    super.key,
    required this.state,
    required this.colors,
    required this.tier,
    required this.animations,
    required this.onPick,
  });
  final ConversationState state;
  final AzamanColors colors;
  final AzTier tier;
  final OnboardingAnimationSet animations;
  final void Function(String) onPick;

  _StatusLine _line(IconData icon, String text, {Widget? leading}) =>
      _StatusLine(
        keyName: 'conv-handle-status',
        icon: icon,
        text: text,
        colors: colors,
        leading: leading,
      );

  @override
  Widget build(BuildContext context) {
    final h = state.handleDraft;
    final row = switch (state.handlePhase) {
      HandleCheckPhase.idle => null,
      HandleCheckPhase.checking => _line(
        HugeIconsStroke.refresh01,
        ConversationCopy.handleChecking,
        leading: animations.build(
          context,
          SlotRequest(
            slot: OnboardingSlot.thinking,
            tier: tier,
            accent: colors.accent,
            ink: colors.textPrimary,
            size: 20,
            busy: true,
          ),
        ),
      ),
      HandleCheckPhase.free => _line(
        HugeIconsStroke.checkmarkCircle02,
        ConversationCopy.handleFree(h),
      ),
      HandleCheckPhase.taken => _line(
        HugeIconsStroke.cancelCircle,
        ConversationCopy.handleTaken(h),
      ),
      HandleCheckPhase.invalid => _line(
        HugeIconsStroke.alert02,
        state.handleProblem?.message ?? ConversationCopy.handleFailed,
      ),
      HandleCheckPhase.offline => _line(
        HugeIconsStroke.wifiOff01,
        ConversationCopy.handleOffline,
      ),
      HandleCheckPhase.rateLimited => _line(
        HugeIconsStroke.alert02,
        ConversationCopy.handleRateLimited,
      ),
      HandleCheckPhase.unavailable => _line(
        HugeIconsStroke.alert02,
        ConversationCopy.handleUnavailable,
      ),
      HandleCheckPhase.failed => _line(
        HugeIconsStroke.alert02,
        ConversationCopy.handleFailed,
      ),
    };
    if (row == null) return const SizedBox.shrink();
    final suggestions = state.handlePhase == HandleCheckPhase.taken
        ? state.suggestions
        : const <String>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        if (suggestions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final sgn in suggestions)
                  ConvChip(
                    key: Key('conv-suggest-$sgn'),
                    label: '@$sgn',
                    selected: false,
                    colors: colors,
                    onTap: () => onPick(sgn),
                    fill: false,
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class ConvPasswordChecklist extends StatelessWidget {
  const ConvPasswordChecklist({
    super.key,
    required this.password,
    required this.colors,
  });
  final String password;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    Widget item(String id, String text, bool ok) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Icon(
            ok
                ? HugeIconsStroke.checkmarkCircle02
                : HugeIconsStroke.cancelCircle,
            size: 18,
            color: ok ? colors.success : colors.textTertiary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              key: Key('conv-pw-$id'),
              style: TextStyle(
                fontSize: 16,
                color: ok ? colors.textPrimary : colors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        item('len', '8 or more characters', PasswordRules.longEnough(password)),
        item('upper', 'An upper-case letter', PasswordRules.hasUpper(password)),
        item('digit', 'A number', PasswordRules.hasDigit(password)),
      ],
    );
  }
}

class ConvReferralStatus extends StatelessWidget {
  const ConvReferralStatus({
    super.key,
    required this.state,
    required this.colors,
  });
  final ConversationState state;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    final (IconData, String)? v = switch (state.referralPhase) {
      ReferralPhase.checking => (HugeIconsStroke.refresh01, 'Checking'),
      ReferralPhase.unknown => (
        HugeIconsStroke.cancelCircle,
        ConversationCopy.referralUnknown,
      ),
      ReferralPhase.cannotUse => (
        HugeIconsStroke.alert02,
        ConversationCopy.referralCannotUse,
      ),
      ReferralPhase.tooMany => (
        HugeIconsStroke.alert02,
        ConversationCopy.referralTooMany,
      ),
      ReferralPhase.badFormat => (
        HugeIconsStroke.alert02,
        ConversationCopy.referralFormat,
      ),
      _ => null,
    };
    if (v == null) return const SizedBox.shrink();
    return _StatusLine(
      keyName: 'conv-referral-status',
      icon: v.$1,
      text: v.$2,
      colors: colors,
    );
  }
}
