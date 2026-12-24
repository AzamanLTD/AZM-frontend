// =============================================================================
// GROUP CHAT PROVIDER  (Master Sprint, 2026-05-27 — Phase 11.0 cleanup)
//
// Group metadata, list, detail, and Susu-initiation state.
// Message state is handled by premium_chat_provider.dart (PremiumChatNotifier)
// with ChatContext.group — this file no longer defines its own message model.
// =============================================================================

import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/widgets/team_badge.dart';

class GroupMember {
  final String id;
  final int userId;
  final String? username;
  final String? profilePictureUrl;

  /// Their place in this group: ADMIN | MEMBER. Not the Azaman [badge].
  final String role;
  final TeamBadge? badge;
  final DateTime joinedAt;
  final DateTime? removedAt;

  GroupMember({
    required this.id,
    required this.userId,
    this.username,
    this.profilePictureUrl,
    required this.role,
    this.badge,
    required this.joinedAt,
    this.removedAt,
  });

  factory GroupMember.fromJson(Map<String, dynamic> j) => GroupMember(
    id: j['id']?.toString() ?? '',
    userId: j['userId'] != null ? (j['userId'] as num).toInt() : 0,
    username: j['user']?['username']?.toString(),
    profilePictureUrl: j['user']?['profilePictureUrl']?.toString(),
    role: j['role']?.toString() ?? 'MEMBER',
    badge: TeamBadge.parse(j['user']?['teamBadge']),
    joinedAt: j['joinedAt'] != null
        ? DateTime.tryParse(j['joinedAt'].toString()) ?? DateTime.now()
        : DateTime.now(),
    removedAt: j['removedAt'] != null
        ? DateTime.tryParse(j['removedAt'].toString())
        : null,
  );
}

class GroupSummary {
  final String id;
  final String name;
  final String? description;
  final String? avatarUrl;

  /// Who made the group. Null when the server did not say.
  final int? createdById;
  final String status;
  final String? susuGroupId;
  final String?
  susuStatus; // CONFIGURING | ACTIVE | COMPLETED | ... (null if no susu)
  final DateTime? initiationDeadline;
  final List<GroupMember> members;
  final DateTime updatedAt;

  /// This member's own chat-list choices (false when the server has not
  /// sent them).
  final bool muted;
  final bool archived;

  GroupSummary({
    required this.id,
    required this.name,
    this.description,
    this.avatarUrl,
    this.createdById,
    required this.status,
    this.susuGroupId,
    this.susuStatus,
    this.initiationDeadline,
    required this.members,
    required this.updatedAt,
    this.muted = false,
    this.archived = false,
  });

  GroupSummary copyWith({bool? muted, bool? archived}) => GroupSummary(
    id: id,
    name: name,
    description: description,
    avatarUrl: avatarUrl,
    createdById: createdById,
    status: status,
    susuGroupId: susuGroupId,
    susuStatus: susuStatus,
    initiationDeadline: initiationDeadline,
    members: members,
    updatedAt: updatedAt,
    muted: muted ?? this.muted,
    archived: archived ?? this.archived,
  );

  /// The people in the group now. An older server also lists those who left.
  List<GroupMember> get activeMembers => [
    for (final m in members)
      if (m.removedAt == null) m,
  ];

  bool get isSusuEnabled => susuGroupId != null;
  bool get isSusuConfiguring => susuStatus == 'CONFIGURING';
  bool get isSusuActive => susuStatus == 'ACTIVE';

  factory GroupSummary.fromJson(Map<String, dynamic> j) => GroupSummary(
    id: j['id']?.toString() ?? '',
    name: j['name']?.toString() ?? 'Group',
    description: j['description']?.toString(),
    avatarUrl: j['avatarUrl']?.toString(),
    createdById: (j['createdById'] as num?)?.toInt(),
    status: j['status']?.toString() ?? 'ACTIVE',
    susuGroupId: j['susuGroupId']?.toString(),
    susuStatus: j['susuGroup']?['status']?.toString(),
    initiationDeadline: j['susuGroup']?['initiationDeadline'] != null
        ? DateTime.tryParse(j['susuGroup']['initiationDeadline'].toString())
        : null,
    members: (j['members'] as List<dynamic>? ?? const [])
        .map((m) => GroupMember.fromJson(m))
        .toList(),
    updatedAt: j['updatedAt'] != null
        ? DateTime.tryParse(j['updatedAt'].toString()) ?? DateTime.now()
        : DateTime.now(),
    muted: j['muted'] == true,
    archived: j['archived'] == true,
  );
}

// ── Providers ─────────────────────────────────────────────────────────────

class GroupListNotifier extends AsyncNotifier<List<GroupSummary>> {
  String? _ownerId;

  // Bumped by every build, so a request that outlives its build (sign-out or
  // account switch) can no longer write into the next member's list.
  int _generation = 0;

  /// The list belongs to the signed-in member: it rebuilds when they change.
  @override
  FutureOr<List<GroupSummary>> build() {
    final userId = ref.watch(authProvider.select((a) => a.user?.id));
    final previousOwner = _ownerId;
    _ownerId = userId;
    _generation++;
    if (userId == null) return const [];
    _followConnection();
    SocketService.instance.socketChanges.addListener(_followConnection);
    ref.onDispose(() {
      SocketService.instance.socketChanges.removeListener(_followConnection);
      _offConnect?.call();
      _offConnect = null;
    });
    if (previousOwner != null && previousOwner != userId) {
      // Riverpod carries the previous value through loading and error
      // states. Replace it, or the last member's groups would show here.
      state = const AsyncValue.data([]);
      state = const AsyncValue.loading();
    }
    return _fetch();
  }

  // Loading-to-loading changes are silent by default; a value dropped on an
  // account switch must still reach the screen.
  @override
  bool updateShouldNotify(
    AsyncValue<List<GroupSummary>> previous,
    AsyncValue<List<GroupSummary>> next,
  ) =>
      super.updateShouldNotify(previous, next) ||
      !identical(previous.valueOrNull, next.valueOrNull);

  Future<List<GroupSummary>> _fetch() async {
    final res = await apiClient.get('/group-chats');
    if (res.statusCode != 200) {
      throw Exception('Failed to load groups (${res.statusCode})');
    }
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final list = body['groups'] as List<dynamic>? ?? const [];
    return list.map((e) => GroupSummary.fromJson(e)).toList();
  }

  Future<void> refresh() async {
    final generation = _generation;
    state = const AsyncValue.loading();
    final next = await AsyncValue.guard(_fetch);
    if (generation != _generation) return;
    state = next;
  }

  /// Reads the list again after a break (the connection came back, or the app
  /// did). The list on screen stays until the new one is here, and stays if
  /// the read fails.
  Future<void> catchUp() async {
    if (state.isLoading) return;
    final generation = _generation;
    try {
      final next = await _fetch();
      if (generation == _generation) state = AsyncValue.data(next);
    } catch (_) {
      // Unknown: what is shown is still the last list the server gave.
    }
  }

  void Function()? _offConnect;

  void _followConnection() {
    _offConnect?.call();
    _offConnect = null;
    final off = SocketService.instance.rawSocket?.on(
      'connect',
      (_) => catchUp(),
    );
    if (off != null) _offConnect = () => (off as dynamic)();
  }

  Future<GroupSummary> create({
    required String name,
    String? description,
    String? avatarUrl,
    List<int> initialMemberIds = const [],
    List<int> adminIds = const [],
  }) async {
    final res = await apiClient.post('/group-chats', {
      'name': name,
      if (description != null) 'description': description,
      if (avatarUrl != null) 'avatarUrl': avatarUrl,
      'initialMemberIds': initialMemberIds,
      'adminIds': adminIds,
    });
    if (res.statusCode != 201) {
      throw Exception(_msg(res.body));
    }
    await refresh();
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    return GroupSummary.fromJson(body['group']);
  }

  /// Mutes or archives this group in the member's own chat list. The list
  /// changes at once and goes back if the server refuses.
  Future<void> setChatPreference(
    String groupId, {
    bool? muted,
    bool? archived,
  }) async {
    final before = state.valueOrNull;
    if (before == null) return;
    final generation = _generation;
    state = AsyncValue.data([
      for (final g in before)
        g.id == groupId ? g.copyWith(muted: muted, archived: archived) : g,
    ]);
    try {
      final res = await apiClient.put(
        '/group-chats/$groupId/chat-preferences',
        {'muted': ?muted, 'archived': ?archived},
      );
      if (res.statusCode != 200) throw Exception(_msg(res.body));
    } catch (e) {
      if (generation == _generation) state = AsyncValue.data(before);
      rethrow;
    }
  }

  String _msg(String body) {
    try {
      final m = jsonDecode(body) as Map<String, dynamic>;
      return m['message']?.toString() ?? 'Group request failed';
    } catch (_) {
      return 'Group request failed';
    }
  }
}

final groupListProvider =
    AsyncNotifierProvider<GroupListNotifier, List<GroupSummary>>(
      GroupListNotifier.new,
    );

final groupDetailProvider = FutureProvider.family<GroupSummary?, String>((
  ref,
  groupId,
) async {
  final owner = ref.watch(authProvider.select((a) => a.user?.id));
  // A dependency reload would retain the previous member's value in
  // valueOrNull, including after an access refusal.
  if (ref.state.isReloading) {
    ref.state = const AsyncData(null);
    ref.state = const AsyncLoading();
  }
  if (owner == null) return null;
  final res = await apiClient.get('/group-chats/$groupId');
  if (res.statusCode != 200) return null;
  final body = jsonDecode(res.body) as Map<String, dynamic>;
  return GroupSummary.fromJson(body['group']);
});

class GroupActions {
  final Ref ref;
  GroupActions(this.ref);

  Future<void> addMember(
    String groupId, {
    int? userId,
    String? phone,
    Map<String, dynamic>? vouch,
  }) async {
    final res = await apiClient.post('/group-chats/$groupId/members', {
      if (userId != null) 'userId': userId,
      if (phone != null) 'phone': phone,
      if (vouch != null) 'vouch': vouch,
    });
    if (res.statusCode != 201) {
      throw Exception(_msg(res.body));
    }
    // An older server also answers "added" when it found nobody.
    final body = jsonDecode(res.body);
    if (body is Map && body.containsKey('member') && body['member'] == null) {
      throw Exception('Nobody on Azaman can be found with that number.');
    }
    _changed(groupId);
  }

  /// Changes the name or the picture. An empty [avatarUrl] takes the picture
  /// away.
  Future<void> update(String groupId, {String? name, String? avatarUrl}) async {
    await apiClient.patch(
      '/group-chats/$groupId',
      body: {'name': ?name, 'avatarUrl': ?avatarUrl},
    );
    _changed(groupId);
  }

  Future<void> removeMember(String groupId, int userId) async {
    await apiClient.delete('/group-chats/$groupId/members/$userId');
    _changed(groupId);
  }

  Future<void> setAdmin(String groupId, int userId, bool admin) async {
    await apiClient.put('/group-chats/$groupId/members/$userId/role', {
      'role': admin ? 'ADMIN' : 'MEMBER',
    });
    _changed(groupId);
  }

  Future<void> leave(String groupId) async {
    try {
      await apiClient.post('/group-chats/$groupId/leave', const {});
    } on ApiException catch (e) {
      // A server from before there was a way to leave.
      if (e.statusCode == 404) {
        throw Exception("You can't leave a group yet. Try again later.");
      }
      rethrow;
    }
    unawaited(ref.read(groupListProvider.notifier).catchUp());
  }

  void _changed(String groupId) {
    ref.invalidate(groupDetailProvider(groupId));
    unawaited(ref.read(groupListProvider.notifier).catchUp());
  }

  String _msg(String body) {
    try {
      final m = jsonDecode(body) as Map<String, dynamic>;
      return m['message']?.toString() ?? 'Group request failed';
    } catch (_) {
      return 'Group request failed';
    }
  }
}

final groupActionsProvider = Provider<GroupActions>((ref) => GroupActions(ref));

// =============================================================================
// PHASE 5 / Workstream D — Group-chat-first Susu initiation
// =============================================================================

/// One member's verification snapshot for the group-profile chips.
class SusuInitiationMember {
  final int userId;
  final String username;
  final String? avatar;
  final String groupRole; // ADMIN | MEMBER
  final String kyc; // UNVERIFIED | PENDING | VERIFIED | REJECTED
  final String
  por; // NOT_SUBMITTED | PENDING_REVIEW | VERIFIED | REJECTED | EXPIRED
  final String?
  susuMemberStatus; // PENDING_VOUCH | PENDING_CONTRACT | ACTIVE | ...
  final bool ready;

  SusuInitiationMember({
    required this.userId,
    required this.username,
    required this.avatar,
    required this.groupRole,
    required this.kyc,
    required this.por,
    required this.susuMemberStatus,
    required this.ready,
  });

  factory SusuInitiationMember.fromJson(Map<String, dynamic> j) =>
      SusuInitiationMember(
        userId: (j['userId'] as num).toInt(),
        username: (j['username'] ?? 'Member').toString(),
        avatar: j['avatar']?.toString(),
        groupRole: (j['groupRole'] ?? 'MEMBER').toString(),
        kyc: (j['kyc'] ?? 'UNVERIFIED').toString(),
        por: (j['por'] ?? 'NOT_SUBMITTED').toString(),
        susuMemberStatus: j['susuMemberStatus']?.toString(),
        ready: j['ready'] == true,
      );

  /// Tri-state for a chip: 'green' (verified), 'yellow' (in-process),
  /// 'red' (not started / rejected / expired).
  static String chipState(String raw) {
    switch (raw.toUpperCase()) {
      case 'VERIFIED':
        return 'green';
      case 'PENDING':
      case 'PENDING_REVIEW':
        return 'yellow';
      default:
        return 'red';
    }
  }

  String get kycChip => chipState(kyc);
  String get poaChip => chipState(por);
}

class SusuInitiationStatus {
  final String? susuGroupId;
  final String? status; // CONFIGURING | ACTIVE | ...
  final DateTime? deadline;
  final double? contributionUsdc;
  final String? frequency;
  final int? totalCycles;
  final int memberCount;
  final int readyCount;
  final List<SusuInitiationMember> members;

  SusuInitiationStatus({
    required this.susuGroupId,
    required this.status,
    required this.deadline,
    required this.contributionUsdc,
    required this.frequency,
    required this.totalCycles,
    required this.memberCount,
    required this.readyCount,
    required this.members,
  });

  bool get isConfiguring => status == 'CONFIGURING';
  bool get isActive => status == 'ACTIVE';

  /// Projected pool per cycle = contribution × member count (USDC).
  double get projectedPoolUsdc => (contributionUsdc ?? 0) * (memberCount);

  factory SusuInitiationStatus.fromJson(Map<String, dynamic> j) =>
      SusuInitiationStatus(
        susuGroupId: j['susuGroupId']?.toString(),
        status: j['status']?.toString(),
        deadline: j['initiationDeadline'] != null
            ? DateTime.tryParse(j['initiationDeadline'].toString())
            : null,
        contributionUsdc: j['contributionUsdc'] == null
            ? null
            : (j['contributionUsdc'] as num).toDouble(),
        frequency: j['frequency']?.toString(),
        totalCycles: j['totalCycles'] != null
            ? (j['totalCycles'] as num).toInt()
            : null,
        memberCount: (j['memberCount'] as num?)?.toInt() ?? 0,
        readyCount: (j['readyCount'] as num?)?.toInt() ?? 0,
        members: (j['members'] as List<dynamic>? ?? const [])
            .map(
              (m) => SusuInitiationMember.fromJson(m as Map<String, dynamic>),
            )
            .toList(),
      );
}

/// GET /api/group-chats/:id/susu/status — drives the group-profile chips
/// and the countdown banner. Refreshable.
final susuInitiationStatusProvider =
    FutureProvider.family<SusuInitiationStatus?, String>((ref, groupId) async {
      final owner = ref.watch(authProvider.select((a) => a.user?.id));
      // A dependency reload would retain the previous member's value in
      // valueOrNull, including after an access refusal.
      if (ref.state.isReloading) {
        ref.state = const AsyncData(null);
        ref.state = const AsyncLoading();
      }
      if (owner == null) return null;
      final res = await apiClient.get('/group-chats/$groupId/susu/status');
      if (res.statusCode != 200) return null;
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      return SusuInitiationStatus.fromJson(body);
    });

extension SusuInitiationActions on GroupActions {
  /// POST /api/group-chats/:id/susu/initiate (group admin only).
  Future<void> initiateSusu(
    String groupId, {
    required double contributionUsdc,
    required String frequency,
    int windowHours = 72,
  }) async {
    final res = await apiClient.post('/group-chats/$groupId/susu/initiate', {
      'contributionUsdc': contributionUsdc.toStringAsFixed(2),
      'frequency': frequency,
      'windowHours': windowHours,
    });
    if (res.statusCode != 201) {
      throw Exception(_initMsg(res.body));
    }
    ref.invalidate(susuInitiationStatusProvider(groupId));
    ref.invalidate(groupDetailProvider(groupId));
  }

  /// POST /api/group-chats/:id/susu/cancel (group admin only).
  Future<void> cancelInitiation(String groupId) async {
    final res = await apiClient.post(
      '/group-chats/$groupId/susu/cancel',
      const {},
    );
    if (res.statusCode != 200) throw Exception(_initMsg(res.body));
    ref.invalidate(susuInitiationStatusProvider(groupId));
    ref.invalidate(groupDetailProvider(groupId));
  }

  String _initMsg(String body) {
    try {
      final m = jsonDecode(body) as Map<String, dynamic>;
      return m['message']?.toString() ?? 'Susu initiation failed';
    } catch (_) {
      return 'Susu initiation failed';
    }
  }
}
