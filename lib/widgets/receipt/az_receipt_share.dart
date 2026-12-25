// =============================================================================
// SHARE A RECEIPT
//
// Draws an [AzReceiptCard] off screen inside a RepaintBoundary, turns it into
// a PNG, and hands the file to the system share sheet through share_plus, the
// same route the rest of the app uses for files. Nothing is drawn on the
// member's screen, and nothing is shared unless they tapped Share.
// =============================================================================

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'package:azaman/widgets/receipt/az_receipt_card.dart';
import 'package:azaman/widgets/receipt/az_receipt_data.dart';

class AzReceiptShare {
  AzReceiptShare._();

  /// Tests replace the final hand-off (path of the written PNG, caption).
  @visibleForTesting
  static Future<void> Function(String path, String text)? debugShareFile;

  /// Tests replace where the PNG is written.
  @visibleForTesting
  static Future<Directory> Function()? debugTempDir;

  /// Renders [data] to PNG bytes. Returns null if nothing could be drawn.
  static Future<Uint8List?> render(
    BuildContext context,
    AzReceiptData data, {
    double pixelRatio = 3,
  }) => _draw(context, AzReceiptCard(data: data), pixelRatio);

  static Future<Uint8List?> _draw(
    BuildContext context,
    Widget picture,
    double pixelRatio,
  ) async {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return null;
    final key = GlobalKey();
    final media = MediaQuery.maybeOf(context);
    final entry = OverlayEntry(
      builder: (_) => Positioned(
        left: -4 * kReceiptWidth,
        top: 0,
        child: MediaQuery(
          data: (media ?? const MediaQueryData()).copyWith(
            disableAnimations: true,
            textScaler: TextScaler.noScaling,
          ),
          child: Material(
            type: MaterialType.transparency,
            child: RepaintBoundary(key: key, child: picture),
          ),
        ),
      ),
    );
    overlay.insert(entry);
    try {
      // Let the card lay out and paint once.
      await WidgetsBinding.instance.endOfFrame;
      final boundary =
          key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return null;
      final image = await boundary.toImage(pixelRatio: pixelRatio);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return bytes?.buffer.asUint8List();
    } finally {
      entry.remove();
      entry.dispose();
    }
  }

  /// Renders [data] and opens the share sheet. Returns false when the picture
  /// could not be made or shared; the caller tells the member.
  static Future<bool> share(BuildContext context, AzReceiptData data) =>
      sharePicture(
        context,
        AzReceiptCard(data: data),
        reference: azMaskSensitive(data.reference),
      );

  /// The same for any other [picture] of a receipt, at most three times
  /// [kReceiptWidth] wide.
  static Future<bool> sharePicture(
    BuildContext context,
    Widget picture, {
    String? reference,
  }) async {
    try {
      final bytes = await _draw(context, picture, 3);
      if (bytes == null) return false;
      final dir = await (debugTempDir ?? getTemporaryDirectory)();
      final ref = (reference ?? 'receipt').replaceAll(
        RegExp(r'[^A-Za-z0-9]'),
        '',
      );
      final file = File('${dir.path}/azaman_receipt_$ref.png');
      await file.writeAsBytes(bytes, flush: true);
      const caption = 'Receipt from Azaman';
      final hook = debugShareFile;
      if (hook != null) {
        await hook(file.path, caption);
      } else {
        await SharePlus.instance.share(
          ShareParams(files: [XFile(file.path)], text: caption),
        );
      }
      return true;
    } catch (_) {
      return false;
    }
  }
}
