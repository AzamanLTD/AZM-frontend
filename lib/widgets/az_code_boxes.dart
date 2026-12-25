// AZAMAN — CODE BOXES
//
// The one input for every short numeric code in the app: the money unlock
// PIN, authenticator and text-message codes, the phone verification code and
// the PIN fields in Security. A row of separate squircle boxes, one per digit,
// so it reads as a code and not as a place to type anything.
//
// It is a view over a real [TextField] that the caller's own
// [TextEditingController] drives, so the controller, its text, its callbacks
// and every existing rule (attempt limits, lockout, routing) stay exactly where
// they were. The field is invisible and sits under the boxes:
//   * numeric keyboard, digits only, never longer than [length];
//   * typing fills the next box, backspace empties the last, and pasting a full
//     code (even with spaces or a dash in it) fills every box;
//   * a digit is a dot when [obscure] is set, so it is never painted on screen
//     and never put in the accessibility tree;
//   * one semantics node says "Enter your N digit code, X of N entered" and
//     never the digits themselves.
//
// Error state is in place: the boxes take the error colour and, in the Full
// and Lite effect tiers, shake once. Still, and anyone who asked for reduced
// motion, gets the colour change alone.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/visual/az_tier.dart';

/// The effect tier for the shake. Full and Lite move, Still does not.
AzTier _tierOf(BuildContext context) {
  if (azReducedMotion(context)) return AzTier.still;
  try {
    final container = ProviderScope.containerOf(context, listen: false);
    final s = container.read(azTierControllerProvider);
    return resolveAzTier(
      override: s.override,
      benchmark: s.benchmark,
      reducedMotion: false,
      lowPower: container.read(azLowPowerProvider),
    );
  } catch (_) {
    // No provider scope above (a bare widget test): the default is Full.
    return AzTier.full;
  }
}

/// Gives the boxes under it the colours of the page they stand on. Without it
/// they have the theme's own, which do not belong on a coloured ground.
class CodeBoxTones extends StatelessWidget {
  const CodeBoxTones({
    super.key,
    required this.ink,
    required this.fill,
    required this.child,
  });

  final Color ink;
  final Color fill;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        colorScheme: theme.colorScheme.copyWith(
          primary: ink,
          onSurface: ink,
          surfaceContainerHigh: fill,
          outline: ink.withValues(alpha: 0.18),
        ),
      ),
      child: child,
    );
  }
}

/// The squircle digit boxes. See the file header.
class AzCodeBoxes extends StatefulWidget {
  const AzCodeBoxes({
    super.key,
    required this.controller,
    required this.length,
    this.fieldKey,
    this.focusNode,
    this.obscure = true,
    this.hasError = false,
    this.enabled = true,
    this.autofocus = false,
    this.oneTimeCode = false,
    this.ownKeys = false,
    this.label,
    this.onChanged,
    this.onCompleted,
    this.onSubmitted,
  });

  /// The caller's own controller: it holds the digits, as it always did.
  final TextEditingController controller;

  /// How many digits the code has (4 for a PIN, 6 for a one-time code).
  final int length;

  /// Key of the underlying [TextField], so existing tests and callers that
  /// found the old field by key still find the input.
  final Key? fieldKey;

  final FocusNode? focusNode;

  /// Paint a dot instead of each digit.
  final bool obscure;

  /// Paints the boxes in the error colour; the first time it turns true the
  /// boxes shake once (Full and Lite tiers). Typing again clears the colour.
  final bool hasError;

  final bool enabled;
  final bool autofocus;

  /// Offer the SMS or authenticator code the phone has just received.
  final bool oneTimeCode;

  /// The page draws its own number keys, so the phone's keyboard stays closed.
  final bool ownKeys;

  /// What the code is, for the spoken label: "Enter your {label}". Defaults to
  /// "N digit code".
  final String? label;

  final ValueChanged<String>? onChanged;

  /// Called once each time the last box is filled.
  final ValueChanged<String>? onCompleted;

  /// The keyboard's own Done / Enter key.
  final ValueChanged<String>? onSubmitted;

  @override
  State<AzCodeBoxes> createState() => _AzCodeBoxesState();
}

class _AzCodeBoxesState extends State<AzCodeBoxes>
    with SingleTickerProviderStateMixin {
  static const double _boxHeight = 56;
  static const double _minBoxWidth = 40;
  static const double _maxBoxWidth = 56;

  FocusNode? _ownFocus;
  FocusNode get _focus => widget.focusNode ?? (_ownFocus ??= FocusNode());

  late final AnimationController _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
  );

  /// True from the moment the caller flags an error until the member edits.
  bool _errorShown = false;
  double _shakeAmplitude = 8;
  int _lastLength = 0;

  @override
  void initState() {
    super.initState();
    _errorShown = widget.hasError;
    _lastLength = widget.controller.text.length;
    widget.controller.addListener(_onText);
    _focus.addListener(_onFocus);
    // The caller's focus node can already hold focus: the sheet moved from one
    // code to the next and handed the same node to a new row of boxes. The new
    // field then never sees a focus change, so nothing would connect it to the
    // keyboard and every digit typed would be lost. Connect it here.
    if (_focus.hasFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.enabled && _focus.hasFocus) _openKeyboard();
      });
    }
  }

  @override
  void didUpdateWidget(AzCodeBoxes old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onText);
      widget.controller.addListener(_onText);
      _lastLength = widget.controller.text.length;
    }
    if (old.focusNode != widget.focusNode) {
      (old.focusNode ?? _ownFocus)?.removeListener(_onFocus);
      _focus.addListener(_onFocus);
    }
    if (widget.hasError && !old.hasError) {
      _errorShown = true;
      _playShake();
    } else if (!widget.hasError) {
      _errorShown = false;
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onText);
    _focus.removeListener(_onFocus);
    _ownFocus?.dispose();
    _shake.dispose();
    super.dispose();
  }

  void _onFocus() {
    if (mounted) setState(() {});
  }

  void _onText() {
    final length = widget.controller.text.length;
    final completed = length == widget.length && _lastLength != length;
    _lastLength = length;
    if (_errorShown) _errorShown = false;
    if (mounted) setState(() {});
    if (completed) widget.onCompleted?.call(widget.controller.text);
  }

  void _playShake() {
    final tier = _tierOf(context);
    if (tier == AzTier.still) return;
    _shakeAmplitude = tier == AzTier.full ? 8 : 4;
    _shake.forward(from: 0);
  }

  void _focusField() {
    if (!widget.enabled) return;
    _openKeyboard();
  }

  /// Focuses the hidden field and connects it to the keyboard. Asking the
  /// focus node alone is not enough: when it already has focus nothing changes,
  /// and the keyboard that slides up types into nothing.
  void _openKeyboard() {
    final field = _editable();
    if (field == null) {
      _focus.requestFocus();
      return;
    }
    field.requestKeyboard();
  }

  EditableTextState? _editable() {
    EditableTextState? found;
    void visit(Element element) {
      if (found != null) return;
      if (element is StatefulElement && element.state is EditableTextState) {
        found = element.state as EditableTextState;
        return;
      }
      element.visitChildren(visit);
    }

    if (mounted) (context as Element).visitChildren(visit);
    return found;
  }

  /// A long press on the boxes pastes the clipboard, for keyboards that offer
  /// no paste of their own. Only the digits are kept, up to [AzCodeBoxes.length].
  Future<void> _pasteFromClipboard() async {
    if (!widget.enabled) return;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final digits = (data?.text ?? '').replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty || !mounted) return;
    final code = digits.length > widget.length
        ? digits.substring(0, widget.length)
        : digits;
    widget.controller.value = TextEditingValue(
      text: code,
      selection: TextSelection.collapsed(offset: code.length),
    );
    widget.onChanged?.call(code);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = widget.controller.text;
    final filled = math.min(text.length, widget.length);
    final focused = _focus.hasFocus && widget.enabled;
    final activeIndex = math.min(filled, widget.length - 1);
    final label = widget.label ?? '${widget.length} digit code';

    return Semantics(
      container: true,
      textField: true,
      enabled: widget.enabled,
      focused: focused,
      obscured: widget.obscure,
      liveRegion: true,
      label: 'Enter your $label, $filled of ${widget.length} entered',
      onTap: widget.enabled ? _focusField : null,
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final available = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : widget.length * (_maxBoxWidth + 8);
          final n = widget.length;
          final gap = n <= 1
              ? 0.0
              : ((available - n * 48) / (n - 1)).clamp(4.0, 10.0);
          final boxWidth = ((available - gap * (n - 1)) / n).clamp(
            _minBoxWidth,
            _maxBoxWidth,
          );
          final rowWidth = boxWidth * n + gap * (n - 1);

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _focusField,
            onLongPress: _pasteFromClipboard,
            child: AnimatedBuilder(
              animation: _shake,
              builder: (context, child) {
                final t = _shake.value;
                final dx = _shake.isAnimating
                    ? math.sin(t * math.pi * 6) * (1 - t) * _shakeAmplitude
                    : 0.0;
                return Transform.translate(offset: Offset(dx, 0), child: child);
              },
              child: SizedBox(
                key: const ValueKey('az-code-boxes'),
                width: double.infinity,
                height: _boxHeight,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // The real input: invisible, no caret, no handles. It owns
                    // the keyboard, paste, autofill and the length rule.
                    Positioned.fill(
                      child: IgnorePointer(
                        child: ExcludeSemantics(
                          child: Opacity(
                            opacity: 0.01,
                            child: TextField(
                              key: widget.fieldKey,
                              controller: widget.controller,
                              focusNode: _focus,
                              enabled: widget.enabled,
                              autofocus: widget.autofocus,
                              keyboardType: widget.ownKeys
                                  ? TextInputType.none
                                  : TextInputType.number,
                              textInputAction: TextInputAction.done,
                              autofillHints: widget.oneTimeCode
                                  ? const [AutofillHints.oneTimeCode]
                                  : null,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                                LengthLimitingTextInputFormatter(widget.length),
                              ],
                              enableInteractiveSelection: false,
                              showCursor: false,
                              enableSuggestions: false,
                              autocorrect: false,
                              obscureText: widget.obscure,
                              cursorColor: Colors.transparent,
                              style: const TextStyle(
                                color: Colors.transparent,
                                fontSize: 1,
                              ),
                              decoration: const InputDecoration.collapsed(
                                hintText: '',
                              ),
                              onChanged: widget.onChanged,
                              onSubmitted: widget.onSubmitted,
                            ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: rowWidth,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          for (var i = 0; i < n; i++)
                            _Box(
                              key: ValueKey('az-code-box-$i'),
                              width: boxWidth,
                              height: _boxHeight,
                              character: i < text.length ? text[i] : null,
                              obscure: widget.obscure,
                              active: focused && i == activeIndex,
                              error: _errorShown,
                              enabled: widget.enabled,
                              scheme: scheme,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({
    super.key,
    required this.width,
    required this.height,
    required this.character,
    required this.obscure,
    required this.active,
    required this.error,
    required this.enabled,
    required this.scheme,
  });

  final double width;
  final double height;
  final String? character;
  final bool obscure;
  final bool active;
  final bool error;
  final bool enabled;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    final borderColor = error
        ? scheme.error
        : active
        ? scheme.primary
        : scheme.outline;
    final ink = enabled
        ? scheme.onSurface
        : scheme.onSurface.withValues(alpha: 0.5);
    final Widget content;
    if (character != null) {
      content = obscure
          ? Container(
              key: const ValueKey('az-code-dot'),
              width: 12,
              height: 12,
              decoration: BoxDecoration(color: ink, shape: BoxShape.circle),
            )
          : Text(
              character!,
              style: TextStyle(
                color: ink,
                fontSize: 24,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            );
    } else if (active) {
      content = Container(
        key: const ValueKey('az-code-caret'),
        width: 2,
        height: 24,
        decoration: BoxDecoration(
          color: scheme.primary,
          borderRadius: BorderRadius.circular(1),
        ),
      );
    } else {
      content = const SizedBox.shrink();
    }

    return Container(
      width: width,
      height: height,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: scheme.surfaceContainerHigh,
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(
            color: borderColor,
            width: (active || error) ? 2 : 1,
          ),
        ),
      ),
      child: content,
    );
  }
}
