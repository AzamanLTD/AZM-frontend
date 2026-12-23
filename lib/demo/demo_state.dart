// =============================================================================
// AZAMAN — DEMO SESSION STATE
//
// Everything the demo "server" remembers while the app is open: which network
// conditions to pretend, whether the launch edition is on, who joined an
// early-access list, and a short log of the requests it answered.
//
// This is in memory only. Nothing here is written to the phone, so demo data
// can never be read back by the real product, and "Reset demo data" returns
// the session to its first state. Only ever read behind [DemoGuard.enabled].
// =============================================================================

import 'package:flutter/foundation.dart';
import 'package:azaman/utils/order_expiry.dart';

/// The network conditions the demo server pretends to be in.
enum DemoNetwork {
  /// A good connection: answers in a few hundred milliseconds.
  normal('Normal', 'A few hundred milliseconds per request'),

  /// A poor connection: answers take two to four seconds.
  slow('Slow', 'Two to four seconds per request'),

  /// Every third change fails with a server error, reads still work.
  flaky('Flaky', 'Every third change fails, then works on retry'),

  /// No connection: every request fails at once.
  offline('Offline', 'Every request fails: no connection');

  const DemoNetwork(this.label, this.hint);

  final String label;
  final String hint;
}

/// One answered request, kept for the menu's "Recent requests" list.
class DemoRequestLog {
  const DemoRequestLog({
    required this.method,
    required this.path,
    required this.status,
    required this.millis,
    required this.at,
  });

  final String method;
  final String path;

  /// The status the app saw. 0 means no answer (offline).
  final int status;
  final int millis;
  final DateTime at;
}

/// The published demo PIN. A demo value only, never a real credential.
const String kDemoUnlockPin = '1234';

class DemoState extends ChangeNotifier {
  DemoState._();

  /// The one session. Tests may call [reset] between cases.
  static final DemoState instance = DemoState._();

  /// True once the demo overlay is on screen, which is when delays are
  /// applied. Unit tests that talk to the fake server directly never set it,
  /// so they are not slowed down.
  bool liveSession = false;

  DemoNetwork _network = DemoNetwork.normal;
  DemoNetwork get network => _network;
  set network(DemoNetwork value) {
    if (_network == value) return;
    _network = value;
    notifyListeners();
  }

  /// When true the very next change (anything but a read) fails once.
  bool _failNext = false;
  bool get failNext => _failNext;
  set failNext(bool value) {
    if (_failNext == value) return;
    _failNext = value;
    notifyListeners();
  }

  /// Launch edition ON: the waiting features do not appear.
  /// OFF: the full edition, every feature open. Starts OFF in demo mode (owner,
  /// 16 Dec 2026): every finance screen stays visible and reachable while the
  /// designs are finished; the menu switch previews the hidden variant.
  bool _launchEdition = false;
  bool get launchEdition => _launchEdition;
  set launchEdition(bool value) {
    if (_launchEdition == value) return;
    _launchEdition = value;
    notifyListeners();
  }

  /// Work mode: when on, the demo server says the member is an employee, so
  /// the Workplace rows and the worker hub open populated. Off by default,
  /// like a customer who works nowhere. Kept for the session.
  final shiftCovers = <String, Map<String, dynamic>>{};
  final teamThreads = <String, List<Map<String, dynamic>>>{};
  bool _workMode = false;
  bool get workMode => _workMode;
  set workMode(bool value) {
    if (_workMode == value) return;
    shiftCovers.clear();
    teamThreads.clear();
    _workMode = value;
    notifyListeners();
  }

  /// Work mode role: false holds the highest role (General manager) at every
  /// workplace; true holds each place's plain staff role (Waiter, Cashier,
  /// Receptionist, Counter clerk, Pump attendant), which opens Today first and
  /// has no My Business. Lets a walk-through see both landings.
  bool _workStaffRole = false;
  bool get workStaffRole => _workStaffRole;
  set workStaffRole(bool value) {
    if (_workStaffRole == value) return;
    shiftCovers.clear();
    teamThreads.clear();
    _workStaffRole = value;
    notifyListeners();
  }

  /// Notifications the demo adds as things happen (an order that ran out of
  /// time). The notifications answer lists them above the fixed ones.
  final List<Map<String, dynamic>> extraNotifications = [];

  /// Demo clock fast-forward for expiry countdowns (Developer options). Moves
  /// the "now" used by [orderExpiryNow], so an unpaid order can be seen
  /// running out and being cancelled without waiting. Zero by default.
  Duration _clockSkew = Duration.zero;
  Duration get clockSkew => _clockSkew;
  set clockSkew(Duration value) {
    if (_clockSkew == value) return;
    _clockSkew = value;
    orderExpiryClockSkew = value;
    notifyListeners();
  }

  /// The demo member's unlock PIN, or null when the demo starts as a brand-new
  /// member with no PIN yet (Developer options). Creating one in the unlock
  /// sheet fills it for the rest of the session. In memory only.
  String? _unlockPin = kDemoUnlockPin;
  String? get unlockPin => _unlockPin;
  set unlockPin(String? value) {
    if (_unlockPin == value) return;
    _unlockPin = value;
    notifyListeners();
  }

  /// Early-access features the member joined this session (wire names).
  final Set<String> earlyAccessJoined = <String>{};

  /// Counts changes so "flaky" can fail every third one.
  int _changeCount = 0;

  /// Named stores other demo slices keep their session data in. A slice asks
  /// for its own map with [bucket] and everything in it is dropped on reset.
  final Map<String, Map<String, Object?>> _buckets = {};

  Map<String, Object?> bucket(String name) =>
      _buckets.putIfAbsent(name, () => <String, Object?>{});

  final List<DemoRequestLog> _log = <DemoRequestLog>[];
  List<DemoRequestLog> get log => List.unmodifiable(_log);

  void record(DemoRequestLog entry) {
    _log.insert(0, entry);
    if (_log.length > 40) _log.removeRange(40, _log.length);
    notifyListeners();
  }

  /// Whether this change (a non-read) should fail under the current
  /// conditions. Consumes a one-shot [failNext].
  bool shouldFailChange() {
    if (_failNext) {
      _failNext = false;
      notifyListeners();
      return true;
    }
    if (_network != DemoNetwork.flaky) return false;
    _changeCount += 1;
    return _changeCount % 3 == 0;
  }

  /// Tells listeners something inside a bucket changed.
  void poke() => notifyListeners();

  /// Back to the first state: data, conditions and the log. The launch
  /// edition returns to off.
  void reset() {
    _network = DemoNetwork.normal;
    _failNext = false;
    _launchEdition = false;
    shiftCovers.clear();
    teamThreads.clear();
    _workMode = false;
    _workStaffRole = false;
    _clockSkew = Duration.zero;
    orderExpiryClockSkew = Duration.zero;
    extraNotifications.clear();
    _unlockPin = kDemoUnlockPin;
    _changeCount = 0;
    earlyAccessJoined.clear();
    _buckets.clear();
    _log.clear();
    notifyListeners();
  }
}
