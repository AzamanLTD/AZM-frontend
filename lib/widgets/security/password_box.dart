// A box to type a password in: hidden, with an eye to show it.

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/screens/settings/settings_look.dart';

class PasswordBox extends StatelessWidget {
  const PasswordBox({
    super.key,
    required this.look,
    required this.controller,
    required this.label,
    required this.hidden,
    this.fill,
    this.isNew = true,
    this.enabled = true,
    this.autofocus = false,
    this.onEye,
    this.onDone,
  });

  final SettingsLook look;
  final TextEditingController controller;
  final String label;
  final bool hidden;
  final Color? fill;

  /// A password being chosen, not the one of today: the phone's password
  /// keeper offers to make one, or to fill the one it has.
  final bool isNew;
  final bool enabled;
  final bool autofocus;

  /// Shows or hides what is typed. Null leaves the eye out.
  final VoidCallback? onEye;

  /// The keyboard's own button. Null moves to the next box.
  final VoidCallback? onDone;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    enabled: enabled,
    autofocus: autofocus,
    obscureText: hidden,
    autocorrect: false,
    enableSuggestions: false,
    textInputAction: onDone == null
        ? TextInputAction.next
        : TextInputAction.done,
    onSubmitted: onDone == null ? null : (_) => onDone!(),
    autofillHints: [isNew ? AutofillHints.newPassword : AutofillHints.password],
    style: TextStyle(color: look.ink, fontSize: 16),
    decoration: InputDecoration(
      labelText: label,
      labelStyle: TextStyle(color: look.quietInk),
      floatingLabelStyle: TextStyle(color: look.ink),
      filled: true,
      fillColor: fill ?? look.iconTint,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: look.ink, width: 1.6),
      ),
      suffixIcon: onEye == null
          ? null
          : IconButton(
              tooltip: hidden ? 'Show password' : 'Hide password',
              onPressed: onEye,
              icon: Icon(
                hidden ? HugeIconsStroke.viewOffSlash : HugeIconsStroke.view,
                color: look.quietInk,
                size: 20,
              ),
            ),
    ),
  );
}
