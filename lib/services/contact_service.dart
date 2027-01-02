import 'dart:convert';

import 'package:azaman/config.dart';
import 'package:azaman/utils/person_name.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:http/http.dart' as http;

import '../widgets/inbox/search_friendship.dart';
import '../widgets/team_badge.dart';
import 'api_client.dart';

// =============================================================================
// AZAMAN — CONTACT DISCOVERY (P8)
//
// THE DEFECT THIS REPLACES, AND WHY IT WAS SILENT
//
// The app used to POST `{hashedPhones: sha256(digits)}` to `/contacts/sync`.
// The backend stores `User.phoneHash` as **HMAC-SHA256(E.164, server pepper)**
// (services/identity/phoneHash.js) and `/contacts/sync` matches hash-to-hash
// against exactly that column. A plain SHA-256 of the digits can therefore
// NEVER equal a peppered HMAC — so the endpoint returned 200 with matches: []
// forever. The UI showed "no one from your contacts is on Azaman yet", which
// was a truthful-looking claim produced by a contract that could not match.
//
// THE CONTRACT THAT ACTUALLY WORKS
//
//   POST /api/users/discover   (authenticated, strict rate limit)
//   body  { phones: ["+233201234567", ...] }     ← E.164, hashed server-side
//   200   { success: true, data: { matches: [{azamanId, displayName, avatar}] } }
//
// The server hashes in memory for the duration of the request; nothing is
// persisted. Its projection is deliberately minimal: azamanId, displayName,
// avatar — no email, no balance, no KYC, and crucially no echo of which
// submitted number matched — plus the caller's own friendship with that
// person. An accepted friend also carries the id and username their chat
// opens with. This file must never ask for more.
//
// WHAT IS SENT, AND WHEN
//
// One typed number, one chosen person or, on explicit confirmation only,
// all numbers the phone permits us to read. Never on launch or in the background.
//
// Numbers only, normalized to E.164. No contact names, no label ("mum",
// "work"), no email fields, no address-book identifiers, and no raw numbers
// are persisted by this service — the normalized list exists only for the
// duration of the call. The picked person's saved name goes back to the screen
// that asked, so the user can see who they picked, and is gone with it.
// =============================================================================

/// The E.164 assumption used when an address-book entry is a local number.
///
/// Ghana is the launch market, so a bare `0244123456` is read as +233 24 412
/// 3456. This is an explicit, overridable assumption rather than a silent
/// guess: once the signed-in user's `country` is threaded through from the
/// profile, callers should pass their own `defaultDialCode`. Getting this
/// wrong does not corrupt anything (the server refuses to match a number that
/// is not a verified user's), it simply fails to find the person.
const String kDefaultDialCode = '+233';

/// Dial codes of the markets Azaman supports, used to decide whether a bare
/// digit string already carries a country code.
const Set<String> _knownDialCodes = {
  '+233', // Ghana
  '+234', // Nigeria
  '+254', // Kenya
  '+27', // South Africa
  '+225', // Côte d'Ivoire
  '+228', // Togo
  '+1', // US/Canada
  '+44', // UK
};

/// Normalize a raw address-book number to E.164 (`+` then 7..15 digits), or
/// `null` when it cannot be interpreted. Junk is dropped here rather than
/// rejected by the server, because address books are full of `*123#`,
/// extensions and half-dialled numbers.
String? normalizeToE164(
  String raw, {
  String defaultDialCode = kDefaultDialCode,
}) {
  // Address books carry invisible direction marks around numbers; left in,
  // they hide a leading "+".
  var s = raw
      .replaceAll(RegExp(r'[\u200e\u200f\u202a-\u202e\u2066-\u2069\ufeff]'), '')
      .trim();
  // Dialler codes (*170#) are not phone numbers.
  if (s.contains('*') || s.contains('#')) return null;
  // An extension or a second number after the first is not part of it.
  s = s.split(RegExp(r'ext|x|[,;/]', caseSensitive: false)).first.trim();
  if (s.isEmpty) return null;

  // Keep a leading + (an explicit international number), drop everything else
  // that is not a digit: spaces, dashes, dots, parens.
  final hasPlus = s.startsWith('+');
  var digits = s.replaceAll(RegExp(r'[^\d]'), '');
  if (digits.isEmpty) return null;

  // 00-prefixed international form.
  if (!hasPlus && digits.startsWith('00')) {
    digits = digits.substring(2);
    if (digits.isEmpty) return null;
    return _validated('+$digits');
  }

  if (hasPlus) return _validated('+$digits');

  // A Ghana number saved without its leading 0 (27 123 4567) is nine digits.
  // Checked before the dial codes: 27 is also South Africa's.
  if (defaultDialCode == '+233' && RegExp(r'^[235]\d{8}$').hasMatch(digits)) {
    return _validated('+233$digits');
  }

  // Already carries a known country code?
  for (final code in _knownDialCodes) {
    final bare = code.substring(1);
    if (digits.startsWith(bare) && digits.length - bare.length >= 7) {
      return _validated('+$digits');
    }
  }

  // Local trunk prefix: 0244123456 -> +233 244123456.
  //
  // A bare digit string is only assumed to be a LOCAL number when the national
  // significant part is plausible (>= 7 digits). Without that floor, `12345`
  // would become the "valid" +23312345 — a short code dressed as a phone
  // number, uploaded to a discovery endpoint. Short codes, extensions and
  // half-dialled numbers are junk and are dropped here.
  final dial = defaultDialCode.startsWith('+')
      ? defaultDialCode.substring(1)
      : defaultDialCode;
  if (digits.startsWith('0')) digits = digits.substring(1);
  if (digits.length < 7) return null;
  return _validated('+$dial$digits');
}

String? _validated(String candidate) {
  // Ghana numbers have exactly nine digits after +233. People often keep the
  // trunk 0 as well: +233 (0)24 412 3456.
  if (candidate.startsWith('+233')) {
    var national = candidate.substring(4);
    if (national.startsWith('0')) national = national.substring(1);
    return RegExp(r'^[1-9]\d{8}$').hasMatch(national) ? '+233$national' : null;
  }
  return RegExp(r'^\+\d{7,15}$').hasMatch(candidate) ? candidate : null;
}

/// One matched Azaman member, exactly as the server projects it.
@immutable
class MatchedContact {
  const MatchedContact({
    required this.azamanId,
    required this.displayName,
    this.avatar,
    this.standing = SearchFriendship.none,
    this.friendshipId,
    this.friendId,
    this.username,
    this.badge,
  });

  /// The public handle (`AZM-000000123`).
  final String azamanId;
  final String displayName;
  final String? avatar;

  /// Where the signed-in user stands with this person.
  final SearchFriendship standing;
  final String? friendshipId;

  /// Sent for an accepted friend only; a stranger has no User.id here by
  /// design.
  final int? friendId;
  final String? username;

  /// Someone from the Azaman team.
  final TeamBadge? badge;

  /// A chat opens only on an accepted friendship the server named.
  bool get canChat =>
      standing == SearchFriendship.friends &&
      (friendshipId ?? '').isNotEmpty &&
      (username ?? '').isNotEmpty &&
      friendId != null;

  MatchedContact withStanding(
    SearchFriendship standing, {
    int? friendId,
    String? username,
  }) => MatchedContact(
    azamanId: azamanId,
    displayName: displayName,
    avatar: avatar,
    standing: standing,
    friendshipId: friendshipId,
    friendId: friendId ?? this.friendId,
    username: username ?? this.username,
    badge: badge,
  );

  factory MatchedContact.fromDiscoverJson(Map<String, dynamic> json) {
    final friend = json['friend'];
    return MatchedContact(
      azamanId: (json['azamanId'] ?? '').toString(),
      // The server falls back to username when displayName is unset, but a
      // blank name is still possible on a half-migrated row: never render
      // an empty tile.
      displayName: (json['displayName'] ?? '').toString().trim().isEmpty
          ? 'Azaman member'
          : json['displayName'].toString(),
      avatar: json['avatar']?.toString(),
      standing: searchFriendshipState(json),
      badge: TeamBadge.parse(json['teamBadge']),
      friendshipId: json['friendshipId']?.toString(),
      friendId: friend is Map ? int.tryParse('${friend['id']}') : null,
      username: friend is Map ? friend['username']?.toString() : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MatchedContact &&
      other.azamanId == azamanId &&
      other.displayName == displayName &&
      other.avatar == avatar &&
      other.standing == standing &&
      other.friendshipId == friendshipId &&
      other.friendId == friendId &&
      other.username == username &&
      other.badge == badge;

  @override
  int get hashCode => Object.hash(
    azamanId,
    displayName,
    avatar,
    standing,
    friendshipId,
    friendId,
    username,
    badge,
  );
}

enum ContactPickOutcome { chosen, cancelled, denied }

/// What came back from the system contact picker.
@immutable
class ContactPick {
  const ContactPick.chosen(this.numbers, {this.savedName})
    : outcome = ContactPickOutcome.chosen;
  const ContactPick.cancelled()
    : outcome = ContactPickOutcome.cancelled,
      savedName = null,
      numbers = const [];
  const ContactPick.denied()
    : outcome = ContactPickOutcome.denied,
      savedName = null,
      numbers = const [];

  final ContactPickOutcome outcome;

  /// The chosen person's numbers, as saved.
  final List<String> numbers;

  /// What this phone calls the person. Shown on the screen that asked and
  /// nowhere else: never sent, never stored.
  final String? savedName;
}

/// The server's answer to a friend request or an acceptance: the person with
/// their new standing, or the reason it did not happen.
@immutable
class FriendActionResult {
  const FriendActionResult.done(MatchedContact this.person) : message = null;
  const FriendActionResult.failed(String this.message) : person = null;

  final MatchedContact? person;
  final String? message;
}

/// Why a discovery call ended the way it did. A caller must be able to show
/// the difference between "you have not granted contacts", "your address book
/// has no numbers" and "the request failed" — all three used to look like an
/// empty match list.
enum ContactDiscoveryStatus {
  /// The call completed; [ContactDiscoveryResult.matches] may still be empty.
  ok,

  /// The user declined the OS permission, or closed the picker (see
  /// [ContactDiscoveryResult.cancelled]).
  permissionDenied,

  /// The chosen contact, or the typed text, has no usable number.
  noNumbers,

  /// The request failed (network, auth, server). Not a "no matches" answer.
  failed,
}

@immutable
class ContactDiscoveryResult {
  const ContactDiscoveryResult({
    required this.status,
    this.matches = const <MatchedContact>[],
    this.message,
    this.normalizedCount = 0,
    this.cancelled = false,
    this.savedName,
  });

  final ContactDiscoveryStatus status;
  final List<MatchedContact> matches;
  final String? message;

  /// How many numbers were actually submitted (after normalization + dedupe).
  final int normalizedCount;

  /// The user closed the picker without choosing. Nothing was refused and
  /// nothing was sent.
  final bool cancelled;

  /// What this phone calls the person who was picked; null for a typed number.
  /// It comes from the picker, not from the server, which is never told it.
  final String? savedName;

  bool get isOk => status == ContactDiscoveryStatus.ok;
  bool get hasMatches => matches.isNotEmpty;

  @override
  String toString() =>
      'ContactDiscoveryResult($status, matches: ${matches.length}, '
      'submitted: $normalizedCount)';
}

class ContactService {
  ContactService._({
    ApiClient? api,
    Future<ContactPick> Function()? pickContact,
    Future<List<String>?> Function()? readNumbers,
  }) : _api = api ?? apiClient,
       _pickContact = pickContact ?? _pickFromDevice,
       _readNumbers = readNumbers ?? _numbersFromDevice;

  static final ContactService instance = ContactService._();

  /// Test seam: a contact service wired to an [ApiClient] built on an
  /// injected `http.Client`, so the wire body can be asserted exactly.
  @visibleForTesting
  factory ContactService.withClient(
    ApiClient api, {
    Future<ContactPick> Function()? pickContact,
    Future<List<String>?> Function()? readNumbers,
  }) => ContactService._(
    api: api,
    pickContact: pickContact,
    readNumbers: readNumbers,
  );

  final ApiClient _api;
  final Future<ContactPick> Function() _pickContact;
  final Future<List<String>?> Function() _readNumbers;

  /// The server caps a discovery call at 1000 numbers; a longer list of
  /// chosen numbers is split to that limit rather than refused.
  static const int kMaxNumbersPerCall = 1000;

  /// Let the user choose ONE person in the system picker and check whether
  /// that person is on Azaman. Only the chosen person's numbers are sent; the
  /// address book is never listed, uploaded or watched in the background.
  ///
  /// Call this from a tap only. On Android the plugin needs the contacts
  /// permission to read a chosen person's number, so the system may ask then;
  /// iOS needs no permission at all.
  Future<ContactDiscoveryResult> discoverExistingMembers({
    String defaultDialCode = kDefaultDialCode,
  }) async {
    final ContactPick pick;
    try {
      pick = await _pickContact();
    } catch (_) {
      return const ContactDiscoveryResult(
        status: ContactDiscoveryStatus.failed,
        message: 'Contacts are not available on this device.',
      );
    }
    if (pick.outcome != ContactPickOutcome.chosen) {
      return ContactDiscoveryResult(
        status: ContactDiscoveryStatus.permissionDenied,
        cancelled: pick.outcome == ContactPickOutcome.cancelled,
      );
    }
    final normalized = <String>{
      for (final n in pick.numbers)
        ?normalizeToE164(n, defaultDialCode: defaultDialCode),
    };
    final result = await _discoverNumbers(normalized.toList(growable: false));
    final name = pick.savedName?.trim() ?? '';
    return ContactDiscoveryResult(
      status: result.status,
      matches: result.matches,
      message: result.message,
      normalizedCount: result.normalizedCount,
      savedName: name.isEmpty ? null : name,
    );
  }

  /// Run once after explicit confirmation. Only phone numbers leave the device.
  /// A null device result means permission was denied, not an empty phone book.
  Future<ContactDiscoveryResult> discoverAddressBook({
    required bool Function() stillWanted,
    String defaultDialCode = kDefaultDialCode,
  }) async {
    const cancelled = ContactDiscoveryResult(
      status: ContactDiscoveryStatus.permissionDenied,
      cancelled: true,
    );
    if (AppConfig.demoMode || !stillWanted()) return cancelled;
    try {
      final numbers = await _readNumbers();
      if (!stillWanted()) return cancelled;
      if (numbers == null) {
        return const ContactDiscoveryResult(
          status: ContactDiscoveryStatus.permissionDenied,
        );
      }
      final unique = <String>{
        for (final n in numbers)
          ?normalizeToE164(n, defaultDialCode: defaultDialCode),
      };
      final response = await _discoverNumbers(
        unique.toList(growable: false),
        stillWanted: stillWanted,
      );
      return stillWanted() ? response : cancelled;
    } catch (_) {
      return const ContactDiscoveryResult(
        status: ContactDiscoveryStatus.failed,
        message: 'Contacts are not available on this device.',
      );
    }
  }

  static Future<List<String>?> _numbersFromDevice() async {
    final permission = await FlutterContacts.permissions.request(
      PermissionType.read,
    );
    if (permission != PermissionStatus.granted &&
        permission != PermissionStatus.limited) {
      return null;
    }
    final contacts = await FlutterContacts.getAll(
      properties: {ContactProperty.phone},
    );
    return [
      for (final c in contacts)
        for (final p in c.phones) p.number,
    ];
  }

  /// Check one number the user typed. Nothing is sent unless it reads as a
  /// complete phone number.
  Future<ContactDiscoveryResult> discoverTypedNumber(
    String raw, {
    String defaultDialCode = kDefaultDialCode,
  }) async {
    final e164 = normalizeToE164(raw, defaultDialCode: defaultDialCode);
    return _discoverNumbers([?e164]);
  }

  static Future<ContactPick> _pickFromDevice() async {
    if (defaultTargetPlatform == TargetPlatform.android) {
      final status = await FlutterContacts.permissions.request(
        PermissionType.read,
      );
      if (status != PermissionStatus.granted &&
          status != PermissionStatus.limited) {
        return const ContactPick.denied();
      }
    }
    final contact = await FlutterContacts.native.showPicker(
      properties: {ContactProperty.phone},
    );
    if (contact == null) return const ContactPick.cancelled();
    return ContactPick.chosen([
      for (final p in contact.phones) p.number,
    ], savedName: contact.displayName);
  }

  /// Whether the signed-in user's own number is verified, which is what lets
  /// others find them by it. Null when the server did not say.
  Future<bool?> ownNumberVerified() async {
    try {
      final res = await _api.get('/users/profile');
      final body = jsonDecode(res.body);
      final data = body is Map ? body['data'] : null;
      final verified = data is Map ? data['phoneVerified'] : null;
      return verified is bool ? verified : null;
    } catch (_) {
      return null;
    }
  }

  /// Ask to be friends with a matched member. The answer is the server's: a
  /// request is only "sent" when it said so.
  Future<FriendActionResult> requestFriend(MatchedContact person) =>
      _friendAction(
        () => _api.post('/friends/request', {
          'addresseeAzamanId': person.azamanId,
        }),
        (_) => person.withStanding(SearchFriendship.requestSent),
      );

  /// Accept the request a matched member already sent.
  Future<FriendActionResult> acceptRequest(MatchedContact person) =>
      _friendAction(
        () => _api.put('/friends/request/${person.friendshipId}/accept', {}),
        (body) {
          final row = body['friendship'];
          final friend = row is Map ? row['requester'] : null;
          return person.withStanding(
            SearchFriendship.friends,
            friendId: friend is Map ? int.tryParse('${friend['id']}') : null,
            username: friend is Map ? friend['username']?.toString() : null,
          );
        },
      );

  Future<FriendActionResult> _friendAction(
    Future<http.Response> Function() send,
    MatchedContact Function(Map<String, dynamic> body) onDone,
  ) async {
    try {
      final res = await send();
      final body = jsonDecode(res.body);
      if (body is! Map<String, dynamic> || body['success'] != true) {
        return const FriendActionResult.failed('That did not go through.');
      }
      return FriendActionResult.done(onDone(body));
    } on ApiException catch (e) {
      // 4xx messages are written for the user ("A friend request already
      // exists..."); a server fault is not.
      return FriendActionResult.failed(
        e.statusCode >= 400 && e.statusCode < 500
            ? e.message
            : _messageForStatus(e.statusCode),
      );
    } catch (_) {
      return const FriendActionResult.failed(
        'Could not reach Azaman. Try again.',
      );
    }
  }

  /// The transport half of discovery: batch, post, parse. For numbers the
  /// user explicitly chose, and nothing else. Split out so the contract can be
  /// tested without a picker, a permission dialog or a device.
  Future<ContactDiscoveryResult> _discoverNumbers(
    List<String> e164, {
    bool Function()? stillWanted,
  }) async {
    if (e164.isEmpty) {
      return const ContactDiscoveryResult(
        status: ContactDiscoveryStatus.noNumbers,
      );
    }
    final found = <String, MatchedContact>{};
    var checked = 0;
    try {
      for (var i = 0; i < e164.length; i += kMaxNumbersPerCall) {
        final end = (i + kMaxNumbersPerCall) > e164.length
            ? e164.length
            : i + kMaxNumbersPerCall;
        final batch = {'phones': e164.sublist(i, end)};
        final res = stillWanted == null
            ? await _api.post('/users/discover', batch)
            : await _api.postWhileCurrent(
                '/users/discover',
                batch,
                stillWanted: stillWanted,
              );
        if (res.statusCode != 200) {
          return ContactDiscoveryResult(
            status: ContactDiscoveryStatus.failed,
            message: _messageForStatus(res.statusCode),
            normalizedCount: e164.length,
          );
        }
        final body = jsonDecode(res.body);
        if (body is! Map || body['success'] != true) {
          return ContactDiscoveryResult(
            status: ContactDiscoveryStatus.failed,
            message: 'Contact discovery was refused.',
            normalizedCount: e164.length,
          );
        }
        final rawMatches =
            (body['data'] is Map ? body['data']['matches'] : null) as List? ??
            const [];
        for (final m in rawMatches) {
          if (m is! Map) continue;
          final match = MatchedContact.fromDiscoverJson(
            Map<String, dynamic>.from(m),
          );
          // De-duplicate across batches: the same person may share two
          // numbers that are both in the address book.
          if (match.azamanId.isNotEmpty) found[match.azamanId] = match;
        }
        checked = end;
      }
    } on ApiException catch (e) {
      // ApiClient turns every non-2xx into a thrown ApiException, so the
      // status has to be read from the exception, not from a response object.
      // Without this, a 401/429/500 all collapsed into 'could not reach' —
      // three different truths reported as one guess.
      if (e.statusCode == 429 && stillWanted != null) {
        final dayLimit = e.body?['errorCode'] == 'DISCOVERY_DAY_LIMIT';
        final progress = checked > 0
            ? 'Checked $checked of ${e164.length} numbers. '
            : '';
        final reason = dayLimit
            ? 'Daily contact limit reached. Try tomorrow.'
            : 'Too many checks. Try again in a minute.';
        return ContactDiscoveryResult(
          status: ContactDiscoveryStatus.failed,
          matches: found.values.toList(growable: false),
          message: '$progress$reason',
          normalizedCount: checked,
        );
      }
      return ContactDiscoveryResult(
        status: ContactDiscoveryStatus.failed,
        message: _messageForStatus(e.statusCode),
        normalizedCount: e164.length,
      );
    } catch (_) {
      return ContactDiscoveryResult(
        status: ContactDiscoveryStatus.failed,
        message: 'Could not reach Azaman. Try again.',
        normalizedCount: e164.length,
      );
    }
    return ContactDiscoveryResult(
      status: ContactDiscoveryStatus.ok,
      matches: found.values.toList(growable: false),
      normalizedCount: e164.length,
    );
  }

  /// Test seam for the network half with explicit input.
  @visibleForTesting
  Future<ContactDiscoveryResult> discoverNumbersForTest(List<String> e164) =>
      _discoverNumbers(e164);

  @visibleForTesting
  static String messageForStatusForTest(int code) => _messageForStatus(code);

  static String _messageForStatus(int code) {
    if (code == 401 || code == 403) return 'Sign in again to find your people.';
    if (code == 429) return 'Too many attempts. Try again in a minute.';
    if (code >= 500) return 'Azaman is having trouble right now.';
    return 'Contact discovery failed.';
  }

  /// Legacy on-device hash. Kept ONLY so nothing else silently re-introduces
  /// a second hashing scheme: it is never sent to `/contacts/sync` any more,
  /// because a plain SHA-256 can never match the server's peppered HMAC.
  @Deprecated(
    'Discovery matches on E.164 via /users/discover; do not send hashes.',
  )
  String hashPhoneForLegacySync(String rawPhone) {
    final normalized = rawPhone.replaceAll(RegExp(r'[^0-9]'), '');
    return sha256.convert(utf8.encode(normalized)).toString();
  }

  Future<List<RecentContact>> getRecent() async {
    try {
      final res = await _api.get('/contacts/recent');
      if (res.statusCode != 200) return const [];
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      return (body['recent'] as List? ?? [])
          .map((r) => RecentContact.fromJson(r as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<String> getInviteLink() async {
    try {
      final res = await _api.get('/contacts/invite');
      final decoded = jsonDecode(res.body);
      if (decoded is Map) return decoded['link']?.toString() ?? '';
      return '';
    } catch (_) {
      return '';
    }
  }
}

class RecentContact {
  const RecentContact({
    required this.friendshipId,
    required this.userId,
    required this.username,
    required this.updatedAt,
    this.profilePictureUrl,
    this.badge,
  });

  final String friendshipId;
  final String userId;
  final String username;
  final String? profilePictureUrl;
  final DateTime updatedAt;
  final TeamBadge? badge;

  factory RecentContact.fromJson(Map<String, dynamic> json) => RecentContact(
    friendshipId: json['friendshipId'].toString(),
    userId: json['userId'].toString(),
    username: PersonName.of(json) ?? '',
    profilePictureUrl: json['profilePictureUrl']?.toString(),
    updatedAt:
        DateTime.tryParse(json['updatedAt']?.toString() ?? '') ??
        DateTime.now(),
    badge: TeamBadge.parse(json['teamBadge']),
  );
}

/// Unused import guard: [http] is referenced so the injectable client type in
/// tests stays in this file's public surface documentation.
typedef AzHttpClient = http.Client;
