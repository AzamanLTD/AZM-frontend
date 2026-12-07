// =============================================================================
// EAT SERVING STATE — what a restaurant's kitchen is serving right now.
//
// Which part of the menu is being served, until when, and how long food
// takes — from what the restaurant set in its portal (section serving
// times, prep times, opening hours). A fact the restaurant didn't set is
// left out, never shown as 0.
// =============================================================================

import 'package:azaman/marketplace/menu/menu_document.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/utils/business_hours.dart';

/// The clock the Eat header reads ("serving now", "until 15:00"). Tests and
/// screenshot captures pin it so the page is reproducible.
DateTime Function() eatStoreClock = DateTime.now;

/// Today's opening hours at [location] as `(from, to)` strings, or null when
/// the restaurant set none (or set them in a shape we can't read).
(String, String)? todaysHours(BusinessLocation? location, DateTime now) {
  final hours = location?.operatingHours;
  if (hours == null) return null;
  final raw = hours[BusinessHours.dayKeys[now.weekday % 7]];
  if (raw is! String) return null;
  final parts = raw.split('-').map((p) => p.trim()).toList();
  if (parts.length != 2 ||
      parts.any((p) => !RegExp(r'^\d{1,2}:\d{2}$').hasMatch(p))) {
    return null;
  }
  return (parts[0], parts[1]);
}

/// The typical time the kitchen takes, from the prep times the restaurant
/// set on its dishes (the median, so one slow dish doesn't skew it). Null
/// when no dish carries one.
int? typicalPrepMinutes(MenuDocument menu) {
  final mins = [
    for (final item in menu.items)
      if (item.product.preparationMins != null) item.product.preparationMins!,
  ]..sort();
  if (mins.isEmpty) return null;
  return mins[mins.length ~/ 2];
}

/// What the headline says about the kitchen right now.
class EatServingState {
  const EatServingState({required this.headline, required this.detail});

  /// "Lunch", "Open now", "Closed".
  final String headline;

  /// "until 15:00 · food in about 20 min" — null when there's nothing true
  /// to add.
  final String? detail;

  static EatServingState of({
    required MenuDocument menu,
    required BusinessLocation? location,
    required DateTime now,
  }) {
    final open = location == null
        ? OpenState.unknown
        : BusinessHours.stateAt([location], now);
    final hours = todaysHours(location, now);
    final prep = typicalPrepMinutes(menu);
    final prepText = prep == null ? null : 'food in about $prep min';

    if (open == OpenState.closed) {
      return EatServingState(
        headline: 'Closed',
        detail: hours == null
            ? 'Browse the menu for later'
            : 'Today ${hours.$1} – ${hours.$2}',
      );
    }

    // The section the kitchen is serving right now, when sections have
    // serving times; the one ending soonest wins when several overlap.
    MenuChapter? serving;
    for (final c in menu.chapters) {
      if (!c.hasWindow || !c.servingNow) continue;
      if (serving == null ||
          c.servingUntil!.compareTo(serving.servingUntil!) < 0) {
        serving = c;
      }
    }
    final until = serving?.servingUntil ?? hours?.$2;
    final detail = [
      if (until != null) 'until $until',
      if (prepText != null) prepText,
    ].join(' · ');
    return EatServingState(
      headline:
          serving?.title ?? (open == OpenState.open ? 'Open now' : 'Menu'),
      detail: detail.isEmpty ? null : detail,
    );
  }
}
