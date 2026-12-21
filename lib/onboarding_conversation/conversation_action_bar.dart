// =============================================================================
// AZAMAN — CONVERSATIONAL ONBOARDING: THE ACTION BAR THAT RIDES THE KEYBOARD
//
// The primary control is always one thumb away, directly above the keyboard,
// so the keyboard never has to be dismissed to go on.
//
// How: the screen is a Scaffold with `resizeToAvoidBottomInset: false`, and
// this bar is the last child of its body Column (not a bottom sheet and not
// `bottomNavigationBar`), so nothing can hide it. Its bottom padding is
// `max(viewInsets.bottom, viewPadding.bottom) + 8`. The system animates
// `viewInsets` frame by frame with the keyboard, so a plain `Padding` follows
// the keyboard exactly. An `AnimatedPadding` would lag it, so only the bar's
// own growth (a status row appearing) is animated, with `AnimatedSize`.
//
// Every target is at least 48 by 48 dp. Text is at least 16 sp. At large text
// (160% or more) the input and the button stack so nothing is squeezed.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/onboarding_conversation/conversation_animation.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/visual/az_tier.dart';

/// The smallest tappable size, in dp.
const double kBarTarget = 48;

enum SendState { disabled, ready, busy }

/// A button in a choice step's bar.
class BarAction {
  const BarAction({
    required this.id,
    required this.label,
    required this.onPressed,
    this.primary = false,
    this.busy = false,
  });

  /// Used for keys: `bar-action-<id>`.
  final String id;
  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final bool busy;
}

/// 1.0 is the system's default size; the bar stacks from 1.6 up.
bool isLargeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(16) / 16 >= 1.6;

class ConversationActionBar extends StatelessWidget {
  const ConversationActionBar({
    super.key,
    required this.colors,
    required this.tier,
    required this.animations,
    this.status,
    this.notice,
    this.noticeIcon,
    this.input,
    this.sendState = SendState.disabled,
    this.onSend,
    this.actions = const [],
  });

  final AzamanColors colors;
  final AzTier tier;
  final OnboardingAnimationSet animations;

  /// A status row above the input (handle check, password checklist).
  final Widget? status;

  /// What went wrong, in words, with an icon so colour is never the only cue.
  final String? notice;
  final IconData? noticeIcon;

  /// The input pill, when the step asks for typing.
  final Widget? input;
  final SendState sendState;
  final VoidCallback? onSend;

  /// Buttons for a choice step. First is the primary (left or top).
  final List<BarAction> actions;

  /// The bottom padding that keeps the bar above the keyboard and the home
  /// indicator. Public so a test can state the rule.
  static double bottomPadding(double viewInset, double viewPadding) =>
      math.max(viewInset, viewPadding) + 8;

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final safe = MediaQuery.viewPaddingOf(context).bottom;
    final big = isLargeText(context);
    final sizeDur = tier == AzTier.still
        ? Duration.zero
        : const Duration(milliseconds: 180);

    final children = <Widget>[
      if (status != null) status!,
      if (notice != null)
        _Notice(text: notice!, icon: noticeIcon, colors: colors),
      if (input != null)
        big
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  input!,
                  const SizedBox(height: 8),
                  _SendButton(
                    state: sendState,
                    onSend: onSend,
                    colors: colors,
                    tier: tier,
                    animations: animations,
                    wide: true,
                  ),
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: input!),
                  const SizedBox(width: 8),
                  _SendButton(
                    state: sendState,
                    onSend: onSend,
                    colors: colors,
                    tier: tier,
                    animations: animations,
                  ),
                ],
              ),
      if (actions.isNotEmpty)
        big || actions.length > 2
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < actions.length; i++) ...[
                    if (i > 0) const SizedBox(height: 8),
                    _ActionButton(action: actions[i], colors: colors),
                  ],
                ],
              )
            : Row(
                children: [
                  for (var i = 0; i < actions.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(
                      child: _ActionButton(action: actions[i], colors: colors),
                    ),
                  ],
                ],
              ),
    ];

    return Padding(
      key: const Key('conv-action-bar-inset'),
      padding: EdgeInsets.only(bottom: bottomPadding(inset, safe)),
      child: Container(
        key: const Key('conv-action-bar'),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Builder(
          builder: (_) {
            final content = Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  children[i],
                ],
              ],
            );
            // A zero-length AnimatedSize trips a framework assertion, so Still
            // simply has no animation.
            return sizeDur == Duration.zero
                ? content
                : AnimatedSize(
                    duration: sizeDur,
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.bottomCenter,
                    child: content,
                  );
          },
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text, required this.icon, required this.colors});
  final String text;
  final IconData? icon;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    container: true,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          icon ?? HugeIconsStroke.alert02,
          size: 20,
          color: colors.textSecondary,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            key: const Key('conv-notice'),
            style: TextStyle(fontSize: 16, color: colors.textSecondary),
          ),
        ),
      ],
    ),
  );
}

ShapeBorder _squircle(double r, {BorderSide side = BorderSide.none}) =>
    ContinuousRectangleBorder(
      borderRadius: BorderRadius.circular(r),
      side: side,
    );

class _SendButton extends StatelessWidget {
  const _SendButton({
    required this.state,
    required this.onSend,
    required this.colors,
    required this.tier,
    required this.animations,
    this.wide = false,
  });

  final SendState state;
  final VoidCallback? onSend;
  final AzamanColors colors;
  final AzTier tier;
  final OnboardingAnimationSet animations;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final ready = state == SendState.ready;
    final busy = state == SendState.busy;
    final dur = switch (tier) {
      AzTier.full => const Duration(milliseconds: 220),
      AzTier.lite => const Duration(milliseconds: 120),
      AzTier.still => Duration.zero,
    };
    final fill = ready ? colors.accent : Colors.transparent;
    final ink = ready ? Colors.white : colors.textTertiary;
    return Semantics(
      button: true,
      enabled: ready,
      label: busy ? 'Sending' : 'Send',
      excludeSemantics: true,
      child: AnimatedContainer(
        key: const Key('conv-send'),
        duration: dur,
        curve: Curves.easeOutBack,
        width: wide ? double.infinity : kBarTarget,
        height: kBarTarget,
        decoration: ShapeDecoration(
          color: fill,
          shape: _squircle(
            18,
            side: ready
                ? BorderSide.none
                : BorderSide(color: colors.border, width: 1.5),
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            customBorder: _squircle(18),
            onTap: ready ? onSend : null,
            child: Center(
              child: busy
                  ? animations.build(
                      context,
                      SlotRequest(
                        slot: OnboardingSlot.thinking,
                        tier: tier,
                        accent: colors.accent,
                        ink: colors.textPrimary,
                        size: 26,
                        busy: true,
                      ),
                    )
                  : Icon(HugeIconsStroke.arrowUp02, size: 24, color: ink),
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({required this.action, required this.colors});
  final BarAction action;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    final enabled = action.onPressed != null && !action.busy;
    final bg = action.primary
        ? (enabled ? colors.accent : colors.accent.withValues(alpha: 0.35))
        : Colors.transparent;
    final fg = action.primary ? Colors.white : colors.textPrimary;
    return Semantics(
      button: true,
      enabled: enabled,
      label: action.label,
      excludeSemantics: true,
      child: Container(
        key: Key('bar-action-${action.id}'),
        constraints: const BoxConstraints(minHeight: kBarTarget),
        decoration: ShapeDecoration(
          color: bg,
          shape: _squircle(
            18,
            side: action.primary
                ? BorderSide.none
                : BorderSide(color: colors.border, width: 1.5),
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            customBorder: _squircle(18),
            onTap: enabled ? action.onPressed : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Center(
                child: Text(
                  action.busy ? 'One moment' : action.label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: enabled || action.primary ? fg : colors.textTertiary,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The input pill used by every typing step. One instance lives in the bar
/// for the whole conversation so the keyboard never closes between questions.
class BarTextField extends StatelessWidget {
  const BarTextField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.colors,
    required this.hint,
    required this.onChanged,
    required this.onSubmitted,
    this.prefix,
    this.obscure = false,
    this.keyboardType = TextInputType.text,
    this.textCapitalization = TextCapitalization.none,
    this.autofillHints,
    this.textInputAction = TextInputAction.send,
    this.suffix,
    this.maxLength,
    this.label,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final AzamanColors colors;
  final String hint;
  final String? label;
  final String? prefix;
  final bool obscure;
  final TextInputType keyboardType;
  final TextCapitalization textCapitalization;
  final Iterable<String>? autofillHints;
  final TextInputAction textInputAction;
  final Widget? suffix;
  final int? maxLength;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 52),
      decoration: ShapeDecoration(
        color: colors.softSurface,
        shape: _squircle(20, side: BorderSide(color: colors.border)),
      ),
      padding: const EdgeInsets.only(left: 16, right: 4),
      child: Row(
        children: [
          if (prefix != null)
            Text(
              prefix!,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: colors.textSecondary,
              ),
            ),
          Expanded(
            child: Semantics(
              label: label ?? hint,
              textField: true,
              child: TextField(
                key: const Key('conv-input'),
                controller: controller,
                focusNode: focusNode,
                obscureText: obscure,
                keyboardType: keyboardType,
                textCapitalization: textCapitalization,
                textInputAction: textInputAction,
                autofillHints: autofillHints,
                autocorrect: false,
                enableSuggestions: false,
                maxLength: maxLength,
                maxLengthEnforcement: MaxLengthEnforcement.enforced,
                // Never dismiss the keyboard by tapping outside the field.
                onTapOutside: (_) {},
                onChanged: onChanged,
                onSubmitted: onSubmitted,
                style: TextStyle(
                  fontSize: 18,
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
                cursorColor: colors.accent,
                decoration: InputDecoration(
                  hintText: hint,
                  hintStyle: TextStyle(
                    fontSize: 18,
                    color: colors.textTertiary,
                  ),
                  filled: false,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  border: InputBorder.none,
                  counterText: '',
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 14,
                  ),
                ),
              ),
            ),
          ),
          ?suffix,
        ],
      ),
    );
  }
}
