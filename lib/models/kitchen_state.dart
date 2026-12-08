// lib/models/kitchen_state.dart
// =============================================================================
// Where each dish on a customer's table bill is in the kitchen.
//
// GET /api/dine-in/tabs/:tabId gives every tab line a `kitchenState` (the
// least-progressed of that line's live tickets), and the socket event
// `tab_kitchen_updated` { tabId, lines: [{ tabItemId, kitchenState, ... }] }
// carries the full current picture for a tab. Older backends send neither:
// an unknown or missing value parses to null and the line shows no status.
// =============================================================================

/// How a kitchen status reads at a glance; the screen picks the colour.
enum KitchenTone { quiet, waiting, active, ready, done, problem }

enum KitchenState {
  notSent('NOT_SENT', 'Not sent yet', KitchenTone.quiet),
  awaitingConfirmation(
    'AWAITING_CONFIRMATION',
    'Waiting for the waiter',
    KitchenTone.waiting,
  ),
  held('HELD', 'Waiting for the kitchen', KitchenTone.waiting),
  sent('SENT', 'Sent to the kitchen', KitchenTone.active),
  preparing('PREPARING', 'Preparing', KitchenTone.active),
  ready('READY', 'Ready', KitchenTone.ready),
  served('SERVED', 'Served', KitchenTone.done),
  unavailable('UNAVAILABLE', 'Not available', KitchenTone.problem);

  const KitchenState(this.wire, this.customerLabel, this.tone);

  /// The server's value, e.g. 'AWAITING_CONFIRMATION'.
  final String wire;

  /// What the customer reads on their bill.
  final String customerLabel;

  final KitchenTone tone;

  /// Null for a missing or unknown value (an older or newer backend).
  static KitchenState? parse(Object? raw) {
    if (raw == null) return null;
    final value = raw.toString().trim().toUpperCase();
    for (final s in KitchenState.values) {
      if (s.wire == value) return s;
    }
    return null;
  }
}

/// One line of a `tab_kitchen_updated` event.
class TabKitchenLine {
  final String tabItemId;
  final KitchenState? kitchenState;
  const TabKitchenLine({required this.tabItemId, this.kitchenState});
}

/// A parsed `tab_kitchen_updated` event: the full current picture of a tab.
class TabKitchenUpdate {
  final String tabId;
  final List<TabKitchenLine> lines;
  const TabKitchenUpdate({required this.tabId, required this.lines});

  /// Null when the payload names no tab. Lines without an id are dropped.
  static TabKitchenUpdate? fromPayload(Map<String, dynamic> payload) {
    final tabId = payload['tabId']?.toString();
    if (tabId == null || tabId.isEmpty) return null;
    final raw = payload['lines'];
    final lines = <TabKitchenLine>[];
    if (raw is List) {
      for (final entry in raw.whereType<Map>()) {
        final id = entry['tabItemId']?.toString();
        if (id == null || id.isEmpty) continue;
        lines.add(
          TabKitchenLine(
            tabItemId: id,
            kitchenState: KitchenState.parse(entry['kitchenState']),
          ),
        );
      }
    }
    return TabKitchenUpdate(tabId: tabId, lines: lines);
  }
}

/// The result of applying kitchen states to the lines a screen holds.
class KitchenStatesApplied {
  /// Line id -> its new state, for the lines the screen holds.
  final Map<String, KitchenState?> states;

  /// The event named a line the screen does not hold: refetch the tab.
  final bool hasUnknownLine;

  const KitchenStatesApplied({
    required this.states,
    required this.hasUnknownLine,
  });
}

/// Matches [lines] against the ids the screen holds ([knownItemIds]).
KitchenStatesApplied matchKitchenLines(
  Iterable<String> knownItemIds,
  Iterable<TabKitchenLine> lines,
) {
  final known = knownItemIds.toSet();
  final states = <String, KitchenState?>{};
  var unknown = false;
  for (final line in lines) {
    if (known.contains(line.tabItemId)) {
      states[line.tabItemId] = line.kitchenState;
    } else {
      unknown = true;
    }
  }
  return KitchenStatesApplied(states: states, hasUnknownLine: unknown);
}
