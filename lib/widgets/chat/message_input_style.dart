import 'package:flutter/material.dart';

/// Use the same text metrics and insets for the conversation and a quick reply.
/// The surrounding pill supplies the surface. Explicit state borders keep the
/// application's form-field outline out of the composer, including on focus.
TextStyle messageInputStyle(Color ink) =>
    TextStyle(color: ink, fontSize: 15, height: 1.35);

InputDecoration messageInputDecoration({
  required Color hintColor,
  String hint = 'Message',
  bool hasStickerButton = false,
}) => InputDecoration(
  hintText: hint,
  hintMaxLines: 1,
  hintStyle: TextStyle(color: hintColor, fontSize: 15),
  isDense: true,
  filled: false,
  contentPadding: EdgeInsets.fromLTRB(18, 12, hasStickerButton ? 2 : 18, 12),
  border: InputBorder.none,
  enabledBorder: InputBorder.none,
  focusedBorder: InputBorder.none,
  disabledBorder: InputBorder.none,
  errorBorder: InputBorder.none,
  focusedErrorBorder: InputBorder.none,
);
