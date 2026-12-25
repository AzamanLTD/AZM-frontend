// The number pad for a PIN: the boxes, and the twelve keys under them.
//
// The keys write into the caller's own controller, and the boxes stay the real
// input: a keyboard that is plugged in, a paste and a screen reader work as
// before. The phone's own keyboard stays closed.

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/screens/settings/settings_kit.dart' show settingsShape;
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_code_boxes.dart';

class PinPad extends StatelessWidget {
  const PinPad({
    super.key,
    required this.controller,
    required this.ink,
    required this.keyFill,
    required this.onCompleted,
    this.focusNode,
    this.fieldKey,
    this.label = 'Azaman PIN',
    this.enabled = true,
    this.hasError = false,
    this.onPhoneLock,
    this.phoneLockKey,
    this.phoneLockIcon = HugeIconsStroke.fingerPrint,
    this.phoneLockLabel = 'Use fingerprint or face',
  });

  static const length = 4;

  final TextEditingController controller;
  final FocusNode? focusNode;
  final Key? fieldKey;

  /// The digits, and the ground of one key.
  final Color ink;
  final Color keyFill;

  /// What is being typed, for a screen reader.
  final String label;
  final bool enabled;
  final bool hasError;
  final ValueChanged<String> onCompleted;

  /// The key beside the nought asks the phone instead (finger or face). Null
  /// leaves the place empty.
  final VoidCallback? onPhoneLock;
  final Key? phoneLockKey;
  final IconData phoneLockIcon;
  final String phoneLockLabel;

  void _type(String digit) {
    if (controller.text.length >= length) return;
    _write('${controller.text}$digit');
  }

  void _rub() {
    if (controller.text.isEmpty) return;
    _write(controller.text.substring(0, controller.text.length - 1));
  }

  void _write(String text) {
    AzamanHaptics.toggle();
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  Widget _key({
    required String says,
    required Widget face,
    required VoidCallback? onTap,
    Key? key,
    bool filled = true,
  }) => Expanded(
    child: Padding(
      padding: const EdgeInsets.all(4),
      child: Semantics(
        button: true,
        enabled: enabled,
        label: says,
        excludeSemantics: true,
        onTap: enabled ? onTap : null,
        child: Material(
          key: key,
          color: filled ? keyFill : Colors.transparent,
          shape: settingsShape(24),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            canRequestFocus: false,
            onTap: enabled ? onTap : null,
            child: SizedBox(height: 56, child: Center(child: face)),
          ),
        ),
      ),
    ),
  );

  Widget _digit(String digit) => _key(
    key: ValueKey('pin-key-$digit'),
    says: digit,
    onTap: () => _type(digit),
    face: Text(
      digit,
      textScaler: TextScaler.noScaling,
      style: TextStyle(
        color: ink.withValues(alpha: enabled ? 1 : 0.4),
        fontSize: 25,
        height: 1,
        fontWeight: FontWeight.w600,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final quiet = ink.withValues(alpha: enabled ? 1 : 0.4);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        CodeBoxTones(
          ink: ink,
          fill: keyFill,
          child: AzCodeBoxes(
            controller: controller,
            focusNode: focusNode,
            fieldKey: fieldKey,
            length: length,
            label: label,
            autofocus: true,
            ownKeys: true,
            enabled: enabled,
            hasError: hasError,
            onCompleted: onCompleted,
          ),
        ),
        const SizedBox(height: 14),
        for (final row in const ['123', '456', '789'])
          Row(children: [for (final d in row.split('')) _digit(d)]),
        Row(
          children: [
            if (onPhoneLock == null)
              const Expanded(child: SizedBox())
            else
              _key(
                key: phoneLockKey,
                says: phoneLockLabel,
                filled: false,
                onTap: onPhoneLock,
                face: Icon(phoneLockIcon, size: 28, color: quiet),
              ),
            _digit('0'),
            _key(
              key: const ValueKey('pin-key-delete'),
              says: 'Delete',
              filled: false,
              onTap: _rub,
              face: Icon(HugeIconsStroke.arrowLeft01, size: 26, color: quiet),
            ),
          ],
        ),
      ],
    );
  }
}
