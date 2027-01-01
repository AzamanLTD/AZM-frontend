// lib/screens/worker/portal_companion_screen.dart
// =============================================================================
// "Pair with the portal": this phone as the business portal's scanner for a
// shift (Work → Pair with the portal).
//
// Not paired: what it does, and a button that opens the camera on the
// portal's pairing code (Settings → Paired phones on the portal).
// Paired: which business and portal, until when; "Scan into the portal"
// keeps the camera open and sends each new code (a product barcode, a
// customer's QR) to the page open on the portal, e.g. the till; a code can be
// typed too. "End pairing" ends it from the phone.
//
// Two-tone: the pairing card on the upper panel, the actions below.
// =============================================================================

import 'package:azaman/widgets/two_tone/tone_tide.dart';
import 'package:azaman/assistant/assistant_routes.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/device_pairing_service.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/az_loading.dart';

/// Opens the camera and returns the first code read, or null.
typedef ReadOneCode = Future<String?> Function(BuildContext context);

String _hhmm(DateTime d) {
  final l = d.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

String _deviceName() => switch (defaultTargetPlatform) {
  TargetPlatform.iOS => 'iPhone',
  TargetPlatform.android => 'Android phone',
  _ => 'Phone',
};

class PortalCompanionScreen extends ConsumerStatefulWidget {
  const PortalCompanionScreen({super.key, this.readOneCode});

  /// Injected in tests; the camera otherwise.
  final ReadOneCode? readOneCode;

  @override
  ConsumerState<PortalCompanionScreen> createState() =>
      _PortalCompanionScreenState();
}

class _PortalCompanionScreenState extends ConsumerState<PortalCompanionScreen>
    with WidgetsBindingObserver {
  PortalPairing? _pairing;
  bool _loading = true;
  bool _busy = false;
  bool _checking = false;
  bool _unverified = false;
  bool _typingSend = false;
  final _inFlight = <(String, String)>{};

  Route<void>? _scanner;

  void _forget() {
    // Dismiss only the scanner opened for the retired pairing.
    final scanner = _scanner;
    _scanner = null;
    if (scanner != null && scanner.isActive) {
      scanner.navigator?.removeRoute(scanner);
    }
    _pairing = null;
    _typed.clear();
    _sent.clear();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _pairing != null && !_busy) {
      _load();
    }
  }

  final List<String> _sent = [];
  final _typed = TextEditingController();

  DevicePairingService get _svc => ref.read(devicePairingServiceProvider);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _typed.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final prior = _pairing;
    if (_checking) return;
    setState(() {
      _checking = true;
      _loading = true;
    });
    try {
      final p = await _svc.mine();
      if (!mounted || !identical(prior, _pairing)) return;
      setState(() {
        _unverified = false;
        if (prior?.id != p?.id) _forget();
        _pairing = p;
      });
    } catch (_) {
      if (mounted && identical(prior, _pairing)) {
        setState(() {
          _forget();
          _unverified = true;
        });
      }
    } finally {
      _checking = false;
      if (mounted) setState(() => _loading = false);
    }
  }

  void _say(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(azMessage(text));
  }

  Future<void> _pair() async {
    final read = widget.readOneCode ?? _readWithCamera;
    final code = await read(context);
    if (code == null || !mounted) return;
    if (!isPairingCode(code)) {
      _say(
        'That is not a portal pairing code. On the portal, open Settings, Paired phones.',
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final p = await _svc.claim(code, deviceName: _deviceName());
      AzamanHaptics.confirm();
      if (mounted) setState(() => _pairing = p);
    } catch (e) {
      if (mounted) _say(pairingErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _send(String value) async {
    final p = _pairing;
    final v = value.trim();
    if (!mounted ||
        p == null ||
        _checking ||
        _busy ||
        v.isEmpty ||
        !_inFlight.add((p.id, v))) {
      return false;
    }
    try {
      await _svc.scan(
        p.id,
        kind: v.contains('://') || v.length > 32 ? 'QR' : 'BARCODE',
        value: v,
      );
      if (!mounted || _pairing?.id != p.id) return false;
      AzamanHaptics.selection();
      setState(() => _sent.insert(0, v));
      return true;
    } catch (e) {
      if (!mounted || _pairing?.id != p.id) return false;
      _say(
        e is ApiException
            ? pairingErrorText(e)
            : 'Delivery was not confirmed. Check the portal before trying again.',
      );
      if (e is ApiException &&
          (e.code == 'PAIRING_ENDED' || e.code == 'PAIRING_NOT_FOUND')) {
        setState(_forget);
      }
      return false;
    } finally {
      _inFlight.remove((p.id, v));
    }
  }

  Future<void> _sendTyped(String value) async {
    if (_typingSend) return;
    _typingSend = true;
    try {
      if (await _send(value) && mounted && _typed.text == value) _typed.clear();
    } finally {
      _typingSend = false;
    }
  }

  Future<void> _end() async {
    final p = _pairing;
    if (p == null) return;
    setState(() => _busy = true);
    try {
      await _svc.leave(p.id);
      if (mounted) {
        setState(_forget);
      }
    } catch (e) {
      if (mounted) _say(pairingErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _readWithCamera(BuildContext context) =>
      Navigator.of(context).push<String>(
        MaterialPageRoute(
          builder: (_) => const _CameraPage(title: 'Scan the portal\'s code'),
        ),
      );

  Future<void> _scanInto() async {
    final target = _pairing;
    if (_scanner != null || target == null || _checking || _busy) return;
    final route = MaterialPageRoute<void>(
      builder: (_) => _CameraPage(
        title: 'Scan into ${target.label}',
        onEach: (code) async =>
            mounted && _pairing?.id == target.id && await _send(code),
      ),
    );
    _scanner = route;
    await Navigator.of(context).push(route);
    if (identical(route, _scanner)) _scanner = null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeProvider);
    final dark = theme.colors.isDark;
    final panel = homePanelColors(theme);
    final lower = homeLowerColors(theme);
    final fill = homePanelFill(dark);
    final ground = homeLowerFill(dark, theme.cardVariant);
    final ink = dark ? Colors.black : Colors.white;
    final p = _pairing;
    return Scaffold(
      key: const Key('portal-companion'),
      backgroundColor: ground,
      appBar: AppBar(
        backgroundColor: fill,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        foregroundColor: panel.textPrimary,
        title: const Text('Pair with the portal'),
      ),
      body: _loading
          ? AzLoadingRows(ink: lower.textPrimary)
          : _unverified
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Could not verify this pairing.',
                    style: TextStyle(color: lower.textPrimary),
                  ),
                  TextButton(
                    onPressed: _load,
                    child: const Text('Check pairing'),
                  ),
                ],
              ),
            )
          : Stack(
              fit: StackFit.expand,
              children: [
                ToneTide.backdrop(upper: fill, lower: ground),
                ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        color: fill,
                        borderRadius: const BorderRadius.vertical(
                          bottom: Radius.circular(26),
                        ),
                      ),
                      child: Stack(
                        fit: StackFit.passthrough,
                        children: [
                          Positioned.fill(
                            child: ToneTide(
                              upper: fill,
                              lower: ground,
                              anchor: true,
                              fromBottom: 0,
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(18, 8, 18, 22),
                            child: p == null
                                ? Column(
                                    key: const Key('companion-unpaired'),
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Icon(
                                        HugeIconsStroke.laptopPhoneSync,
                                        size: 34,
                                        color: panel.textPrimary,
                                      ),
                                      const SizedBox(height: 10),
                                      Text(
                                        'Use this phone as the portal\'s scanner',
                                        style: TextStyle(
                                          color: panel.textPrimary,
                                          fontSize: 20,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        'On the portal, open Settings, Paired phones, and show a code. Scan it here. '
                                        'Until your shift ends, what this phone scans goes straight into the page open there, like the till.',
                                        style: TextStyle(
                                          color: panel.textSecondary,
                                          fontSize: 13.5,
                                          height: 1.4,
                                        ),
                                      ),
                                    ],
                                  )
                                : Column(
                                    key: const Key('companion-paired'),
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(
                                            HugeIconsStroke.checkmarkCircle02,
                                            color: panel.success,
                                            size: 22,
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            'Paired',
                                            style: TextStyle(
                                              color: panel.success,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        p.label,
                                        style: TextStyle(
                                          color: panel.textPrimary,
                                          fontSize: 22,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                      Text(
                                        [
                                          if (p.businessName != null)
                                            p.businessName!,
                                          if (p.endsAt != null)
                                            'until ${_hhmm(p.endsAt!)}',
                                        ].join(' · '),
                                        style: TextStyle(
                                          color: panel.textSecondary,
                                          fontSize: 13.5,
                                        ),
                                      ),
                                    ],
                                  ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 18, 16, 32),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (p == null)
                            FilledButton.icon(
                              key: const Key('companion-pair'),
                              style: FilledButton.styleFrom(
                                backgroundColor: lower.textPrimary,
                                foregroundColor: ink,
                                minimumSize: const Size.fromHeight(54),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(18),
                                ),
                              ),
                              onPressed: _busy ? null : _pair,
                              icon: const Icon(HugeIconsStroke.qrCode),
                              label: const Text(
                                'Scan the portal\'s code',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                            )
                          else ...[
                            FilledButton.icon(
                              key: const Key('companion-scan'),
                              style: FilledButton.styleFrom(
                                backgroundColor: lower.textPrimary,
                                foregroundColor: ink,
                                minimumSize: const Size.fromHeight(54),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(18),
                                ),
                              ),
                              onPressed: _scanInto,
                              icon: const Icon(HugeIconsStroke.barCode01),
                              label: const Text(
                                'Scan into the portal',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    key: const Key('companion-type'),
                                    controller: _typed,
                                    textInputAction: TextInputAction.send,
                                    style: TextStyle(color: lower.textPrimary),
                                    decoration: InputDecoration(
                                      hintText: 'Or type a code',
                                      hintStyle: TextStyle(
                                        color: lower.textSecondary,
                                      ),
                                      filled: true,
                                      fillColor: lower.surface,
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(16),
                                        borderSide: BorderSide.none,
                                      ),
                                    ),
                                    onSubmitted: _sendTyped,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                IconButton.filled(
                                  key: const Key('companion-send'),
                                  style: IconButton.styleFrom(
                                    backgroundColor: lower.textPrimary,
                                    foregroundColor: ink,
                                  ),
                                  onPressed: () => _sendTyped(_typed.text),
                                  icon: const Icon(HugeIconsStroke.sent),
                                  tooltip: 'Send to the portal',
                                ),
                              ],
                            ),
                            if (_sent.isNotEmpty) ...[
                              const SizedBox(height: 16),
                              Text(
                                'Sent',
                                style: TextStyle(
                                  color: lower.textPrimary,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 6),
                              for (final v in _sent.take(8))
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Text(
                                    v,
                                    key: Key('companion-sent-$v'),
                                    style: TextStyle(
                                      color: lower.textSecondary,
                                      fontFamily: 'monospace',
                                    ),
                                  ),
                                ),
                            ],
                            const SizedBox(height: 18),
                            TextButton(
                              key: const Key('companion-end'),
                              onPressed: _busy ? null : _end,
                              style: TextButton.styleFrom(
                                foregroundColor: lower.danger,
                              ),
                              child: const Text('End pairing'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}

/// The camera. With [onEach], it stays open and hands over every new code
/// (the same code again only after two seconds); otherwise it returns the
/// first code read.
class _CameraPage extends StatefulWidget {
  const _CameraPage({required this.title, this.onEach});

  final String title;
  final Future<bool> Function(String value)? onEach;

  @override
  State<_CameraPage> createState() => _CameraPageState();
}

/// Camera frames can repeat indefinitely. A timeout can also mean that the
/// item was added but the acknowledgement was lost.
class CompanionScanGate {
  String? _last;
  bool busy = false;
  bool uncertain = false;

  bool get hasScan => _last != null;

  bool begin(String code) {
    if (busy || uncertain || code.isEmpty || _last == code) return false;
    busy = true;
    _last = code;
    return true;
  }

  void finish(bool received) {
    busy = false;
    uncertain = !received;
  }

  void rearm() {
    if (busy) return;
    uncertain = false;
    _last = null;
  }
}

class _CameraPageState extends State<_CameraPage>
    with HideAssistant<_CameraPage> {
  final _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
    facing: CameraFacing.back,
  );
  final _gate = CompanionScanGate();
  int _count = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _detect(BarcodeCapture capture) async {
    final raw = capture.barcodes.firstOrNull?.rawValue;
    if (raw == null || raw.isEmpty) return;
    if (!mounted || !_gate.begin(raw.trim())) return;
    if (widget.onEach == null) {
      Navigator.of(context).pop(raw);
      return;
    }
    setState(() {});
    final received = await widget.onEach!(raw);
    if (!mounted) return;
    setState(() {
      _gate.finish(received);
      if (received) _count += 1;
    });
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
      body: Stack(
        children: [
          MobileScanner(controller: _controller, onDetect: _detect),
          if (widget.onEach != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 40,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _gate.busy
                            ? 'Waiting for the portal...'
                            : _gate.uncertain
                            ? 'Check the portal before scanning again'
                            : _count == 0
                            ? 'Point at a barcode or QR code'
                            : '$_count received by portal',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (_gate.hasScan && !_gate.busy)
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: Colors.white,
                            minimumSize: const Size(48, 48),
                          ),
                          onPressed: () => setState(_gate.rearm),
                          child: Text(
                            _gate.uncertain
                                ? 'Resume scanning'
                                : 'Scan same code again',
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
