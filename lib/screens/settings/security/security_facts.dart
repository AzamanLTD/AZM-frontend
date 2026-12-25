// =============================================================================
// SECURITY — what the server and this phone say, one read for every page.
//
//   GET  /security/sign-in-methods             password, Google, Apple
//   GET  /security/app-unlock/capabilities     authenticator, PIN
//   GET  /security/2fa/backup-codes            how many are left
//   GET  /security/sessions                    where the account is signed in
//   POST /security/sessions/<id>/revoke        one of them
//   POST /security/sessions/revoke-others      all but this phone
//   POST /security/sessions/revoke-all         all of them
//
// Three answers are kept apart everywhere: yes, no, and not known. A server
// from before a route gives none, and then its row is not there.
// =============================================================================

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/services/account_deletion_service.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/app_lock.dart';
import 'package:azaman/services/app_unlock_gateway.dart';
import 'package:azaman/services/money_unlock_flow.dart';

/// The security pages' single HTTP client. Injectable because the false states
/// these pages used to report (a PIN "removed", two-step "on" the moment a
/// secret was minted) are only provable by driving real responses.
final securityApiClientProvider = Provider<ApiClient>((ref) => ApiClient());

/// The clock behind "Last seen"; tests fix it.
@visibleForTesting
DateTime Function() securityNow = DateTime.now;

/// What the account can use to prove it is them. An answer that is not from
/// the server is an error here, never "nothing set up".
final unlockCapabilitiesProvider =
    FutureProvider.autoDispose<AppUnlockCapabilities>((ref) async {
      final caps = await ref.watch(appUnlockGatewayProvider).capabilities();
      if (!caps.known) throw StateError('unlock methods not known');
      return caps;
    });

/// How the account signs in.
final signInMethodsProvider = FutureProvider.autoDispose<SignInMethods>(
  (ref) => ref.watch(accountDeletionServiceProvider).signInMethods(),
);

/// Backup codes left for an authenticator that is on. [offered] is false on a
/// server that has none to give.
typedef BackupCodesLeft = ({bool offered, bool authenticatorOn, int left});

final backupCodesLeftProvider = FutureProvider.autoDispose<BackupCodesLeft>((
  ref,
) async {
  try {
    final res = await ref
        .watch(securityApiClientProvider)
        .get('/security/2fa/backup-codes');
    final body = jsonDecode(res.body);
    if (body is Map && body['left'] is int) {
      return (
        offered: true,
        authenticatorOn: body['authenticatorOn'] == true,
        left: body['left'] as int,
      );
    }
    throw const FormatException('backup codes');
  } on ApiException catch (e) {
    if (e.statusCode != 404) rethrow;
    return (offered: false, authenticatorOn: false, left: 0);
  }
});

/// One place the account is signed in.
@immutable
class SignedInDevice {
  const SignedInDevice({
    required this.id,
    required this.name,
    this.lastSeen,
    this.isThisPhone = false,
  });

  final String id;
  final String name;

  /// When it last renewed its sign-in: a phone in use does so every few
  /// minutes.
  final DateTime? lastSeen;
  final bool isThisPhone;

  bool get isComputer =>
      RegExp('windows|mac|linux', caseSensitive: false).hasMatch(name);

  static SignedInDevice? from(Object? json) {
    if (json is! Map || json['id'] == null) return null;
    final name = '${json['device'] ?? ''}'.trim();
    return SignedInDevice(
      id: '${json['id']}',
      name: name.isEmpty || name.startsWith('Unknown')
          ? 'A device we could not name'
          : name,
      lastSeen: DateTime.tryParse('${json['createdAt']}')?.toLocal(),
      isThisPhone: json['isCurrent'] == true,
    );
  }
}

/// This phone first, then the ones seen last.
final signedInDevicesProvider =
    FutureProvider.autoDispose<List<SignedInDevice>>((ref) async {
      final res = await ref
          .watch(securityApiClientProvider)
          .get('/security/sessions');
      final body = jsonDecode(res.body);
      final rows = body is Map ? body['sessions'] : null;
      if (rows is! List) throw const FormatException('sessions');
      final devices = [for (final row in rows) ?SignedInDevice.from(row)];
      final long = DateTime(2000);
      return devices..sort((a, b) {
        if (a.isThisPhone != b.isThisPhone) return a.isThisPhone ? -1 : 1;
        return (b.lastSeen ?? long).compareTo(a.lastSeen ?? long);
      });
    });

String _clock(DateTime at) {
  final hour = at.hour % 12 == 0 ? 12 : at.hour % 12;
  final minute = at.minute.toString().padLeft(2, '0');
  return '$hour:$minute ${at.hour < 12 ? 'am' : 'pm'}';
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// "Last seen yesterday, 6:12 pm". A dash when the server did not say.
String lastSeenWords(DateTime? at, {DateTime? now}) {
  if (at == null) return 'Last seen: —';
  final today = now ?? securityNow();
  final days = DateTime.utc(
    today.year,
    today.month,
    today.day,
  ).difference(DateTime.utc(at.year, at.month, at.day)).inDays;
  final day = switch (days) {
    <= 0 => 'today',
    1 => 'yesterday',
    _ =>
      '${at.day} ${_months[at.month - 1]}'
          '${at.year == today.year ? '' : ' ${at.year}'}',
  };
  return 'Last seen $day, ${_clock(at)}';
}

/// One thing that keeps other people out.
@immutable
class Protection {
  const Protection(this.label, this.on, {this.advice = ''});

  final String label;

  /// Null when it is not known.
  final bool? on;

  /// What to do when it is off, up to the word that ends the sentence.
  final String advice;
}

@immutable
class Protections {
  const Protections(this.parts, {this.checking = false});

  final List<Protection> parts;

  /// Still being asked.
  final bool checking;

  int get _on => parts.where((p) => p.on == true).length;

  String get headline {
    if (parts.every((p) => p.on != null)) {
      return _on == parts.length
          ? 'All your protections are on'
          : '$_on of ${parts.length} protections are on';
    }
    return checking
        ? 'Checking your protections'
        : 'We could not check everything';
  }

  String get next {
    final off = parts.where((p) => p.on == false).toList();
    if (off.isNotEmpty) {
      return '${off.first.advice} ${off.length == 1 && parts.every((p) => p.on != null) ? 'to finish' : 'next'}.';
    }
    if (parts.every((p) => p.on == true)) {
      return 'Look here again when you change phones.';
    }
    return checking ? 'One moment.' : 'Pull down to try again.';
  }
}

final protectionsProvider = Provider.autoDispose<Protections>((ref) {
  final methods = ref.watch(signInMethodsProvider);
  final caps = ref.watch(unlockCapabilitiesProvider);
  final codes = ref.watch(backupCodesLeftProvider);
  final how = methods.valueOrNull;
  final twoStep = caps.valueOrNull?.authenticatorConfigured;
  final left = codes.valueOrNull;
  return Protections([
    Protection(
      how == null || how.hasPassword
          ? 'Password'
          : how.google
          ? 'Google'
          : 'Apple',
      how == null ? null : how.hasPassword || how.google || how.apple,
      advice: 'Set a password',
    ),
    Protection('Two-step', twoStep, advice: 'Turn on two-step sign-in'),
    Protection(
      'App lock',
      ref.watch(appLockProvider.select((lock) => lock.on)),
      advice: 'Lock Azaman on this phone',
    ),
    // Codes only stand in for an authenticator, so without one there are
    // none to save.
    if (left == null || left.offered)
      Protection(
        'Backup codes',
        left == null ? null : left.authenticatorOn && left.left > 0,
        advice: 'Save your backup codes',
      ),
  ], checking: methods.isLoading || caps.isLoading || codes.isLoading);
});
