// =============================================================================
// AZAMAN SEAL
//
// The one mark shown whenever the SERVER has confirmed a payment. It plays
// from assets/rive/az_seal.riv (artboard `az_seal`, state machine
// `State Machine 1`, view model `SealVM`: state, accent, amountText,
// reducedMotion). When that file cannot play (it failed to load, a test, or
// the caller passes animate: false for the still / lite tier) the same
// three-tier mark is drawn in plain Flutter from the brand SVG's paths.
//
// The widget only draws. WHEN it is shown (only after the server's word,
// once per payment) stays with the caller and with AzPaidDrop.
// =============================================================================

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:rive/rive.dart' as rive;

import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/widgets/seal/az_seal_painter.dart';

/// What the Seal is telling the member.
enum AzSealState {
  /// Waiting for the PIN or for the server.
  waiting,

  /// The server has confirmed the payment.
  confirmed,

  /// The payment did not go through.
  failed;

  /// The value the Rive view model's `state` enum uses.
  String get riveName => name;
}

/// The Seal's colour when no store has set its own: the app's installed
/// brand variant (Azaman blue by default).
Color azSealAppAccent(BalanceCardVariant variant) =>
    kCardPalettes[variant]!.mid;

/// The Seal's colour: the store's own accent when it has set one, else the
/// app's brand variant.
Color azSealAccent({Color? store, required BalanceCardVariant variant}) =>
    store ?? azSealAppAccent(variant);

/// The amount line the Seal may show. The money lock decides: while it hides
/// figures the Seal carries no amount at all. A missing or blank figure is
/// also null (never "0").
String? azSealAmountText({
  required bool canViewMoney,
  required String? formatted,
}) {
  if (!canViewMoney) return null;
  final t = formatted?.trim();
  return t == null || t.isEmpty ? null : t;
}

/// Whether the Seal's `reducedMotion` switch is on: the OS asks for no
/// animation (MediaQuery.disableAnimations) or the app's own reduce-motion
/// choice is set.
bool azSealReducedMotion(BuildContext context) => !AzMotion.of(context).travel;

/// The four properties the Seal's view model takes. The Rive runtime
/// implements this; tests use a recording fake.
abstract class AzSealChannels {
  void setState(String enumValue);
  void setAccent(Color color);
  void setAmountText(String text);
  void setReducedMotion(bool value);
}

/// Pushes the widget's values into [channels]. Kept apart from the runtime so
/// the mapping is testable.
void applySealProps(
  AzSealChannels channels, {
  required AzSealState state,
  required Color accent,
  required String? amountText,
  required bool reducedMotion,
}) {
  channels.setState(state.riveName);
  channels.setAccent(accent);
  channels.setAmountText(amountText ?? '');
  channels.setReducedMotion(reducedMotion);
}

class _RiveChannels implements AzSealChannels {
  _RiveChannels(this.vmi);
  final rive.ViewModelInstance vmi;

  @override
  void setState(String v) => vmi.enumerator('state')?.value = v;
  @override
  void setAccent(Color c) => vmi.color('accent')?.value = c;
  @override
  void setAmountText(String t) => vmi.string('amountText')?.value = t;
  @override
  void setReducedMotion(bool v) => vmi.boolean('reducedMotion')?.value = v;
}

class AzSeal extends StatefulWidget {
  const AzSeal({
    super.key,
    required this.state,
    required this.accent,
    this.amountText,
    this.size = 96,
    this.animate = true,
  });

  final AzSealState state;
  final Color accent;

  /// Already money-gated and formatted (see [azSealAmountText]); null shows
  /// no amount.
  final String? amountText;
  final double size;

  /// False for the still / lite visual tier: the static drawing is used.
  final bool animate;

  static const String asset = 'assets/rive/az_seal.riv';
  static const String artboard = 'az_seal';
  static const String stateMachine = 'State Machine 1';

  /// Tests may force the Rive path off or on; null decides by environment.
  @visibleForTesting
  static bool? debugUseRive;

  static bool get _runtimeAllowed {
    final forced = debugUseRive;
    if (forced != null) return forced;
    if (kIsWeb) return true;
    return !Platform.environment.containsKey('FLUTTER_TEST');
  }

  // The file is decoded once for the whole app.
  static Future<rive.File?>? _file;
  static Future<rive.File?> _loadFile() =>
      _file ??= rive.File.asset(asset, riveFactory: rive.Factory.rive)
          .catchError((Object _) {
            _file = null;
            return null;
          });

  @override
  State<AzSeal> createState() => _AzSealState();
}

class _AzSealState extends State<AzSeal> {
  rive.RiveWidgetController? _controller;
  rive.ViewModelInstance? _vmi;
  AzSealChannels? _channels;
  bool _loading = false;
  bool _reduced = false;

  bool get _wantsRive => widget.animate && AzSeal._runtimeAllowed;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = azSealReducedMotion(context);
    if (_wantsRive && _controller == null && !_loading) _load();
    _push();
  }

  @override
  void didUpdateWidget(AzSeal old) {
    super.didUpdateWidget(old);
    if (_wantsRive && _controller == null && !_loading) _load();
    if (!_wantsRive) _release();
    _push();
  }

  Future<void> _load() async {
    _loading = true;
    try {
      final file = await AzSeal._loadFile();
      if (!mounted || file == null || !_wantsRive) return;
      final controller = rive.RiveWidgetController(
        file,
        artboardSelector: rive.ArtboardSelector.byName(AzSeal.artboard),
        stateMachineSelector: rive.StateMachineSelector.byName(
          AzSeal.stateMachine,
        ),
      );
      final vmi = controller.dataBind(rive.DataBind.auto());
      setState(() {
        _controller = controller;
        _vmi = vmi;
        _channels = _RiveChannels(vmi);
      });
      _push();
    } catch (_) {
      // Anything wrong with the file or the runtime: the drawing stays.
      _release();
    } finally {
      _loading = false;
    }
  }

  void _push() {
    final channels = _channels;
    if (channels == null) return;
    applySealProps(
      channels,
      state: widget.state,
      accent: widget.accent,
      amountText: widget.amountText,
      reducedMotion: _reduced,
    );
  }

  void _release() {
    final controller = _controller;
    final vmi = _vmi;
    _controller = null;
    _vmi = null;
    _channels = null;
    controller?.dispose();
    vmi?.dispose();
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  String get _label {
    final what = switch (widget.state) {
      AzSealState.waiting => 'Waiting for payment',
      AzSealState.confirmed => 'Payment confirmed',
      AzSealState.failed => 'Payment failed',
    };
    final amount = widget.amountText;
    return amount == null ? what : '$what, $amount';
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final Widget body = controller != null
        ? rive.RiveWidget(controller: controller, fit: rive.Fit.contain)
        : _StillSeal(
            state: widget.state,
            accent: widget.accent,
            amountText: widget.amountText,
          );
    return Semantics(
      label: _label,
      image: true,
      child: ExcludeSemantics(
        child: SizedBox(width: widget.size, height: widget.size, child: body),
      ),
    );
  }
}

class _StillSeal extends StatelessWidget {
  const _StillSeal({
    required this.state,
    required this.accent,
    required this.amountText,
  });

  final AzSealState state;
  final Color accent;
  final String? amountText;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        CustomPaint(
          key: const ValueKey('az-seal-still'),
          painter: AzSealPainter(
            state: state,
            accent: accent,
            hasAmount: amountText != null,
          ),
        ),
        if (amountText != null)
          Align(
            alignment: const Alignment(0, 0.62),
            child: FractionallySizedBox(
              widthFactor: 0.6,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  amountText!,
                  key: const ValueKey('az-seal-amount'),
                  style: const TextStyle(
                    color: Color(0xFFFFFFFF),
                    fontWeight: FontWeight.w700,
                    decoration: TextDecoration.none,
                    fontSize: 16,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
