// =============================================================================
// AZAMAN — SERVER RESULT MARK
//
// A brief, non-blocking mark over the screen once the server has answered:
// the success tick or the fail cross from the Rive loader set. It is never
// shown before the answer, and it never blocks touches. The caller still shows
// its own words (snackbar or inline text); this is the feedback beside them.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:azaman/widgets/rive/az_rive_loaders.dart';

/// Shows the success ([success] true) or fail mark for about 1.6 s. Safe to
/// call when the context has gone: it then does nothing.
void showAzRiveResult(BuildContext context, {required bool success}) {
  if (!context.mounted) return;
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  late final OverlayEntry entry;
  var removed = false;
  void remove() {
    if (removed) return;
    removed = true;
    entry.remove();
  }

  entry = OverlayEntry(
    builder: (_) => IgnorePointer(
      child: Center(
        child: success
            ? const AzRiveSuccess(key: ValueKey('az-rive-result-success'))
            : const AzRiveFail(key: ValueKey('az-rive-result-fail')),
      ),
    ),
  );
  overlay.insert(entry);
  Timer(const Duration(milliseconds: 1600), remove);
}
