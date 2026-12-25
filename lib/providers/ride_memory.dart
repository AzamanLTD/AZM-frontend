// lib/providers/ride_memory.dart
// =============================================================================
// WHAT THE PHONE REMEMBERS ABOUT SOMEBODY'S TRIPS.
//
//   the boarding pass   the signed code last shown, until it ends, with the
//                       ticket's own number. It is shown when there is no
//                       signal at the station. The server signs every code and
//                       says how long it lasts; the phone never makes one.
//   the time of a trip  as it was last shown. When the operator moves a trip,
//                       the ticket can say what the time was before.
//
// Nothing here is needed: when the phone kept nothing, the pages say only what
// the server says.
// =============================================================================

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';

/// The clock these pages read. Tests pin it.
final rideMemoryNowProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// A pass opened earlier on this phone.
@immutable
class KeptPass {
  const KeptPass({
    required this.qr,
    required this.until,
    this.bookingId = '',
    this.ref,
    this.route,
    this.leaves,
    this.owner,
  });

  final String qr;
  final DateTime until;

  /// The ticket's number, for the crew to look up when the code has ended.
  final String? ref;
  final String? route;
  final DateTime? leaves;
  final String bookingId;

  /// The AZM-ID it was opened by: a phone can be shared.
  final String? owner;

  bool worksAt(DateTime now) => now.isBefore(until);

  Map<String, dynamic> toJson() => {
    'qr': qr,
    'until': until.toUtc().toIso8601String(),
    'ref': ref,
    'route': route,
    'leaves': leaves?.toUtc().toIso8601String(),
    'owner': owner,
  };

  static KeptPass? read(String bookingId, String? text) {
    if (text == null) return null;
    try {
      final j = jsonDecode(text) as Map<String, dynamic>;
      return KeptPass(
        bookingId: bookingId,
        qr: j['qr'] as String,
        until: DateTime.parse(j['until'] as String),
        ref: j['ref'] as String?,
        route: j['route'] as String?,
        leaves: DateTime.tryParse('${j['leaves']}'),
        owner: j['owner'] as String?,
      );
    } catch (_) {
      return null;
    }
  }
}

const _passes = 'ride_pass_';
const _times = 'ride_times';

/// The passes this person opened on this phone, the next to leave first. One
/// that ended a day ago is thrown away.
final keptPassesProvider = FutureProvider.autoDispose<List<KeptPass>>((
  ref,
) async {
  final now = ref.watch(rideMemoryNowProvider)();
  final me = ref.watch(authProvider.select((a) => a.user?.azamanId));
  final prefs = await SharedPreferences.getInstance();
  final passes = <KeptPass>[];
  for (final key in prefs.getKeys().where((k) => k.startsWith(_passes))) {
    final pass = KeptPass.read(
      key.substring(_passes.length),
      prefs.getString(key),
    );
    if (pass == null || now.difference(pass.until).inHours >= 24) {
      await prefs.remove(key);
    } else if (me == null || pass.owner == null || pass.owner == me) {
      passes.add(pass);
    }
  }
  return passes
    ..sort((a, b) => (a.leaves ?? a.until).compareTo(b.leaves ?? b.until));
});

/// The pass kept for a booking, or null.
final keptPassProvider = FutureProvider.autoDispose.family<KeptPass?, String>(
  (ref, bookingId) async => (await ref.watch(
    keptPassesProvider.future,
  )).where((p) => p.bookingId == bookingId).firstOrNull,
);

/// Keeps a code that was just opened.
Future<void> keepPass(
  String bookingId,
  TransitBoardingCode code,
  TransitBookingSummary? booking, {
  String? owner,
}) async {
  final until = code.expiresAt;
  if (until == null || code.qrPayload.isEmpty) return;
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      '$_passes$bookingId',
      jsonEncode(
        KeptPass(
          qr: code.qrPayload,
          until: until,
          ref: booking?.bookingRef,
          route: booking == null
              ? null
              : '${booking.origin} to ${booking.destination}',
          leaves: booking?.departureAt,
          owner: owner,
        ).toJson(),
      ),
    );
  } catch (_) {
    // The pass on the screen works all the same.
  }
}

/// Trips whose time changed since this phone first showed it: the booking's
/// id, and the time it was before.
final movedTripsProvider = FutureProvider.autoDispose<Map<String, DateTime>>((
  ref,
) async {
  final trips = await ref.watch(myTransitBookingsProvider.future);
  try {
    final prefs = await SharedPreferences.getInstance();
    Map<String, dynamic> kept = const {};
    try {
      kept = jsonDecode(prefs.getString(_times) ?? '{}');
    } catch (_) {
      // Unreadable: begin again.
    }
    final next = <String, dynamic>{};
    final moved = <String, DateTime>{};
    for (final t in trips) {
      final leaves = t.departureAt?.toUtc();
      if (leaves == null || !t.isLive) continue;
      final seen = kept[t.id];
      final last = DateTime.tryParse('${seen is Map ? seen['now'] : null}');
      var was = DateTime.tryParse('${seen is Map ? seen['was'] : null}');
      if (last != null && last != leaves) was = last;
      // Moved back to where it was: nothing to say.
      if (was == leaves) was = null;
      next[t.id] = {
        'now': leaves.toIso8601String(),
        'was': ?was?.toIso8601String(),
      };
      if (was != null) moved[t.id] = was;
    }
    await prefs.setString(_times, jsonEncode(next));
    return moved;
  } catch (_) {
    return const {};
  }
});
