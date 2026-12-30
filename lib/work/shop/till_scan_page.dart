// lib/work/shop/till_scan_page.dart
// The till's camera: reads one barcode or one code, and leaves with it.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'package:azaman/assistant/assistant_routes.dart';

Future<String?> scanAtTill(BuildContext context, {required String title}) =>
    Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => _TillScanPage(title: title)),
    );

/// A single physical unit or delivery line must never be chosen by the
/// order in which the camera happens to return several labels.
Future<String?> scanStockBarcode(
  BuildContext context, {
  required String title,
}) => Navigator.of(context).push<String>(
  MaterialPageRoute(
    builder: (_) => _TillScanPage(title: title, requireSingle: true),
  ),
);

String? singleStockCode(BarcodeCapture frame) {
  if (frame.barcodes.length != 1) return null;
  final code = frame.barcodes.single.rawValue;
  if (code == null ||
      code.isEmpty ||
      code.length > 128 ||
      code != code.trim() ||
      code.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
    return null;
  }
  return code;
}

class _TillScanPage extends StatefulWidget {
  const _TillScanPage({required this.title, this.requireSingle = false});
  final String title;
  final bool requireSingle;

  @override
  State<_TillScanPage> createState() => _TillScanPageState();
}

class _TillScanPageState extends State<_TillScanPage>
    with HideAssistant<_TillScanPage> {
  final _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [
      BarcodeFormat.ean13,
      BarcodeFormat.ean8,
      BarcodeFormat.upcA,
      BarcodeFormat.upcE,
      BarcodeFormat.code128,
      BarcodeFormat.qrCode,
    ],
  );
  bool _done = false;
  bool _retry = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(_retry ? 'Show one barcode' : widget.title),
      ),
      body: MobileScanner(
        controller: _controller,
        onDetect: (capture) {
          if (!mounted || _done || ModalRoute.of(context)?.isCurrent != true) {
            return;
          }
          final text = widget.requireSingle
              ? singleStockCode(capture)
              : capture.barcodes.firstOrNull?.rawValue;
          if (text == null || text.isEmpty) {
            if (widget.requireSingle &&
                !_retry &&
                capture.barcodes.isNotEmpty) {
              setState(() => _retry = true);
            }
            return;
          }
          _done = true;
          HapticFeedback.mediumImpact();
          Navigator.of(context).pop(text);
        },
      ),
    );
  }
}
