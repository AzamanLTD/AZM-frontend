// lib/widgets/chat/chat_paid_moment.dart
// =============================================================================
// Getting paid in chat lands like paying at a till.
//
// When money arrives in a conversation (a transfer a friend sent you, or a
// "Pay for me" card a friend has just paid for you), the card drops into its
// place on the same spring as the Eat / Shop / Stay checkout ([AzPaidDrop])
// with the "money landed" haptic.
//
// It plays ONCE per payment, ever. [PaidMomentLedger] remembers which moments
// have landed, so scrolling back, reopening the chat or a rebuild never
// replays it. A moment older than [kPaidMomentFreshFor] never plays, so a
// fresh install does not rain cards through old history. Under reduced
// motion the card stays still (AzPaidDrop's own rule); the haptic follows
// the global haptics switch.
// =============================================================================

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_paid_drop.dart';

/// How long after the money moved its moment may still play. Opening the
/// chat from the payment notification a day later still lands; a transfer
/// from last month does not.
const Duration kPaidMomentFreshFor = Duration(days: 3);

/// The moments that have already landed on this device.
class PaidMomentLedger {
  PaidMomentLedger._();
  static final PaidMomentLedger instance = PaidMomentLedger._();

  static const String _prefsKey = 'az_chat_paid_moments_v1';

  /// Oldest keys fall off past this; by then their moments are long stale.
  static const int _cap = 400;

  final List<String> _order = <String>[];
  final Set<String> _landed = <String>{};
  bool _ready = false;
  Future<void>? _loading;

  bool get isReady => _ready;

  /// Loads the remembered moments once; later calls share the same load.
  Future<void> ready() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance().timeout(
        const Duration(milliseconds: 600),
      );
      for (final key in prefs.getStringList(_prefsKey) ?? const <String>[]) {
        if (_landed.add(key)) _order.add(key);
      }
    } catch (_) {
      // No storage: each moment still plays at most once per run.
    }
    _ready = true;
  }

  /// True exactly once per [key]: the caller plays the moment.
  bool claim(String key) {
    assert(_ready, 'await ready() before claiming');
    if (!_landed.add(key)) return false;
    _order.add(key);
    while (_order.length > _cap) {
      _landed.remove(_order.removeAt(0));
    }
    unawaited(_persist());
    return true;
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_prefsKey, List<String>.of(_order));
    } catch (_) {}
  }

  @visibleForTesting
  void resetForTest() {
    _order.clear();
    _landed.clear();
    _ready = false;
    _loading = null;
  }
}

enum _Phase { still, deciding, drop }

/// Wraps a chat money card so it drops into place the first time the money
/// in it is seen landed.
class ChatPaidMoment extends StatefulWidget {
  const ChatPaidMoment({
    super.key,
    required this.momentKey,
    required this.at,
    required this.landed,
    required this.child,
    this.now,
  });

  /// One payment, one key (a transfer reference, a bill request id).
  final String momentKey;

  /// When the money moved, for the freshness rule.
  final DateTime at;

  /// The server says the money has landed for the viewer. A card that turns
  /// true while on screen (a friend pays while you watch) drops right then.
  final bool landed;

  final Widget child;

  /// The clock, for tests.
  final DateTime? now;

  @override
  State<ChatPaidMoment> createState() => _ChatPaidMomentState();
}

class _ChatPaidMomentState extends State<ChatPaidMoment> {
  _Phase _phase = _Phase.still;

  bool get _eligible {
    if (!widget.landed) return false;
    final now = widget.now ?? DateTime.now();
    return now.difference(widget.at) < kPaidMomentFreshFor;
  }

  @override
  void initState() {
    super.initState();
    _consider();
  }

  @override
  void didUpdateWidget(ChatPaidMoment oldWidget) {
    super.didUpdateWidget(oldWidget);
    final sameMoment = oldWidget.momentKey == widget.momentKey;
    if (!sameMoment) _phase = _Phase.still;
    if (_phase == _Phase.still && (!sameMoment || !oldWidget.landed)) {
      _consider();
    }
  }

  void _consider() {
    if (!_eligible) return;
    final ledger = PaidMomentLedger.instance;
    if (ledger.isReady) {
      _phase = ledger.claim(widget.momentKey) ? _Phase.drop : _Phase.still;
      _land();
      return;
    }
    _phase = _Phase.deciding;
    final key = widget.momentKey;
    ledger.ready().then((_) {
      // Not claimed when it left the screen first: it plays next time.
      if (!mounted || widget.momentKey != key) return;
      setState(() {
        _phase = ledger.claim(key) ? _Phase.drop : _Phase.still;
      });
      _land();
    });
  }

  void _land() {
    if (_phase == _Phase.drop) unawaited(AzamanHaptics.moneyLanded());
  }

  @override
  Widget build(BuildContext context) {
    switch (_phase) {
      case _Phase.deciding:
        // Only the first money card after launch, for the few milliseconds
        // the ledger takes to load: held invisible in its place so it can
        // drop in rather than pop and then jump.
        return IgnorePointer(
          child: Opacity(opacity: 0, child: widget.child),
        );
      case _Phase.drop:
        // Stays in the tree after landing; it only ever plays on mount.
        return AzPaidDrop(
          key: ValueKey<String>('paid-moment-${widget.momentKey}'),
          child: widget.child,
        );
      case _Phase.still:
        return widget.child;
    }
  }
}
