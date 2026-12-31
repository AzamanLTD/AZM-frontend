import 'package:flutter/material.dart';

/// This input stays on the staff device until the cashier submits a sale
/// or return. The parent clears it once the server confirms the operation.
class TillSerialField extends StatelessWidget {
  const TillSerialField({
    super.key,
    required this.controller,
    required this.label,
    required this.readOnly,
    required this.onChanged,
  });

  final TextEditingController controller;
  final String label;
  final bool readOnly;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    readOnly: readOnly,
    autocorrect: false,
    enableSuggestions: false,
    enableIMEPersonalizedLearning: false,
    autofillHints: null,
    smartDashesType: SmartDashesType.disabled,
    smartQuotesType: SmartQuotesType.disabled,
    minLines: 1,
    maxLines: 4,
    keyboardType: TextInputType.multiline,
    decoration: InputDecoration(labelText: label),
    onChanged: (_) => onChanged(),
  );
}
