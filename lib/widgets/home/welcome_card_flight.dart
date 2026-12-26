// =============================================================================
// THE WELCOME CARD GOES HOME
//
// The card a member picked on Welcome leaves that screen, crosses to Home and
// slides into the wallet, which closes over it.
//
//   Welcome  -> [WelcomeCardFlight.launch] lifts the card into the root overlay
//               at the exact place it was resting, then the router moves on.
//   Home     -> the wallet deck calls [WelcomeCardFlight.claim] when it mounts,
//               opens its pouch and says where the card should land.
//   Landing  -> the overlay card is gone in the same frame the deck shows its
//               own card there; the deck's one pose clock then closes the pouch.
//
// The travelling card never carries a figure. If no wallet claims it (another
// screen came first, such as a lock or a setup step), it fades away by itself.
// Only the Full motion tier flies; Lite and Still change screens without it.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/widgets/home/azaman_card_face.dart';
import 'package:azaman/widgets/home/balance_card_pair.dart'
    show BalanceCardGeometry;

/// The wallet's card with no figures on it: brand row and print only.
class BlankWalletCard extends StatelessWidget {
  const BlankWalletCard({
    super.key,
    required this.variant,
    this.radius = BalanceCardGeometry.radius,
  });

  final BalanceCardVariant variant;
  final double radius;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: AzamanCardSurface(
      variant: variant,
      radius: radius,
      showChip: false,
      child: const SizedBox.expand(),
    ),
  );
}

class WelcomeCardFlight {
  WelcomeCardFlight._(this._start, this.variant, this._face);

  final Rect _start;
  final BalanceCardVariant variant;
  final Widget _face;
  late final OverlayEntry _entry;
  final _claimed = ValueNotifier<_Landing?>(null);

  static WelcomeCardFlight? _current;

  /// Whether a card is on its way, landed or not claimed yet included.
  static final ValueNotifier<bool> travelling = ValueNotifier(false);

  /// How long the card waits for a wallet before it fades away.
  static const patience = Duration(milliseconds: 1600);
  static const travel = Duration(milliseconds: 620);

  /// Lifts [face] (the Welcome card, drawn at [from]'s size) into [overlay].
  static void launch({
    required OverlayState overlay,
    required Rect from,
    required BalanceCardVariant variant,
    required Widget face,
  }) {
    _current?._finish();
    final flight = WelcomeCardFlight._(from, variant, face);
    flight._entry = OverlayEntry(builder: (_) => _FlyingCard(flight));
    _current = flight;
    overlay.insert(flight._entry);
    travelling.value = true;
  }

  /// The wallet takes the card. Null when nothing is on its way.
  static WelcomeCardFlight? claim() {
    final flight = _current;
    _current = null;
    return flight;
  }

  /// [target] is read on every frame, because Home is still settling into
  /// place while the card travels. [onLanded] runs once, also when the
  /// journey is cut short.
  void landAt(Rect? Function() target, VoidCallback onLanded) =>
      _claimed.value = _Landing(target, onLanded);

  void _finish() {
    if (identical(_current, this)) _current = null;
    if (_entry.mounted) _entry.remove();
    travelling.value = false;
  }
}

class _Landing {
  _Landing(this.target, this._onLanded);
  final Rect? Function() target;
  VoidCallback? _onLanded;

  void complete() {
    final done = _onLanded;
    _onLanded = null;
    done?.call();
  }
}

class _FlyingCard extends StatefulWidget {
  const _FlyingCard(this.flight);
  final WelcomeCardFlight flight;

  @override
  State<_FlyingCard> createState() => _FlyingCardState();
}

class _FlyingCardState extends State<_FlyingCard>
    with TickerProviderStateMixin {
  late final _travel = AnimationController(
    vsync: this,
    duration: WelcomeCardFlight.travel,
  );
  late final _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  );
  late final Timer _patience;

  @override
  void initState() {
    super.initState();
    _patience = Timer(WelcomeCardFlight.patience, () {
      if (widget.flight._claimed.value == null) _giveUp();
    });
    widget.flight._claimed.addListener(_onClaimed);
    if (widget.flight._claimed.value != null) _onClaimed();
  }

  void _onClaimed() {
    _patience.cancel();
    _travel.forward().whenComplete(() {
      if (!mounted) return;
      widget.flight._claimed.value?.complete();
      widget.flight._finish();
    });
  }

  void _giveUp() {
    if (identical(WelcomeCardFlight._current, widget.flight)) {
      WelcomeCardFlight._current = null;
    }
    _fade.forward().whenComplete(() {
      if (mounted) widget.flight._finish();
    });
  }

  @override
  void dispose() {
    _patience.cancel();
    widget.flight._claimed.removeListener(_onClaimed);
    // An overlay torn down mid-flight must not leave the wallet open.
    final landing = widget.flight._claimed.value;
    scheduleMicrotask(() {
      landing?.complete();
      if (WelcomeCardFlight._current == null) {
        WelcomeCardFlight.travelling.value = false;
      }
    });
    _travel.dispose();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: AnimatedBuilder(
        animation: Listenable.merge([_travel, _fade]),
        builder: (context, _) {
          final start = widget.flight._start;
          final end = widget.flight._claimed.value?.target() ?? start;
          final t = Curves.easeInOutCubicEmphasized.transform(_travel.value);
          final box = Rect.lerp(start, end, t)!;
          // The Welcome face gives way to the wallet's own print on the way.
          final home = ((_travel.value - .12) / .5).clamp(0.0, 1.0);
          return Stack(
            children: [
              Positioned.fromRect(
                rect: box,
                child: Opacity(
                  opacity: 1 - _fade.value,
                  child: Material(
                    type: MaterialType.transparency,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        // Both faces keep one size and are scaled to the
                        // box, so their print stays a finished picture for
                        // the whole journey.
                        FittedBox(
                          fit: BoxFit.fill,
                          child: SizedBox.fromSize(
                            size: start.size,
                            child: widget.flight._face,
                          ),
                        ),
                        if (home > 0)
                          Opacity(
                            opacity: home,
                            child: FittedBox(
                              fit: BoxFit.fill,
                              child: SizedBox.fromSize(
                                size: end.size,
                                child: BlankWalletCard(
                                  key: const ValueKey('flying-wallet-face'),
                                  variant: widget.flight.variant,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}
