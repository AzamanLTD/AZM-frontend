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

class _TillScanPage extends StatefulWidget {
  const _TillScanPage({required this.title});
  final String title;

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
        title: Text(widget.title),
      ),
      body: MobileScanner(
        controller: _controller,
        onDetect: (capture) {
          final text = capture.barcodes.firstOrNull?.rawValue;
          if (_done || text == null || text.isEmpty) return;
          _done = true;
          HapticFeedback.mediumImpact();
          Navigator.of(context).pop(text);
        },
      ),
    );
  }
}
