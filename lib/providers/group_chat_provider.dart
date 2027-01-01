// =============================================================================
// GROUP CHAT PROVIDER  (Master Sprint, 2026-05-27 — Phase 11.0 cleanup)
//
// Group metadata, list, detail, and Susu-initiation state.
// Message state is handled by premium_chat_provider.dart (PremiumChatNotifier)
// with ChatContext.group — this file no longer defines its own message model.
// =============================================================================

import 'dart:async';
import 'package:azaman/models/group_mention_bindings.dart';
import 'dart:convert';

import 'package:azaman/utils/person_name.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/widgets/inbox/inbox_preview.dart';
import 'package:azaman/services/chat_drafts.dart';
import 'package:azaman/services/direct_history.dart';
import 'package:azaman/services/recent_chats.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/open_conversations.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/widgets/team_badge.dart';

class GroupMember {
  final String id;
  final int userId;
  final String? username;

  /// The name they chose.
  final String? displayName;
  final String? profilePictureUrl;

  /// What the group calls them: the chosen name, else the handle.
  String? get name =>
      PersonName.of({'displayName': displayName, 'username': username});

  /// Their place in this group: ADMIN | MEMBER. Not the Azaman [badge].
  final String role;
  final TeamBadge? badge;
  final DateTime joinedAt;
  final DateTime? removedAt;
  final bool _historyIdentityValid;

  GroupMember({
    required this.id,
    required this.userId,
    this.username,
    this.displayName,
    this.profilePictureUrl,
    required this.role,
    this.badge,
    required this.joinedAt,
    this.removedAt,
    bool historyIdentityValid = true,
  }) : _historyIdentityValid = historyIdentityValid;

  // Only a server timestamp with a timezone can identify a join across
  // restarts. DateTime.parse alone silently normalizes dates like February 31.
  static DateTime? _joinTime(Object? raw) {
    if (raw is! String) return null;
    final parts = RegExp(
      r'^(\d{4})-(\d\d)-(\d\d)T([01]\d|2[0-3]):[0-5]\d:[0-5]\d'
      r'(?:\.\d{1,6})?(?:Z|[+-](?:[01]\d|2[0-3]):[0-5]\d)$',
    ).firstMatch(raw);
    if (parts == null) return null;
    final day = DateTime.utc(
      int.parse(parts[1]!),
      int.parse(parts[2]!),
      int.parse(parts[3]!),
    );
    if (!day.toIso8601String().startsWith(raw.substring(0, 10))) return null;
    return DateTime.tryParse(raw);
  }

  factory GroupMember.fromJson(Map<String, dynamic> j) {
    final joined = _joinTime(j['joinedAt']);
    return GroupMember(
      historyIdentityValid:
          joined != null &&
          j['id'] is String &&
          j['userId'] is int &&
          j['removedAt'] == null,
      id: j['id']?.toString() ?? '',
      userId: j['userId'] is int ? j['userId'] as int : 0,
      username: j['user']?['username']?.toString(),
      displayName: j['user']?['displayName']?.toString(),
      profilePictureUrl: j['user']?['profilePictureUrl']?.toString(),
      role: j['role']?.toString() ?? 'MEMBER',
      badge: TeamBadge.parse(j['user']?['teamBadge']),
      joinedAt:
          joined ??
          DateTime.tryParse(j['joinedAt'].toString()) ??
          DateTime.now(),
      removedAt: j['removedAt'] != null
          ? DateTime.tryParse(j['removedAt'].toString())
          : null,
    );
  }
}

/// The newest message of a group, as its row in the chat list tells it.
class GroupLatest {
  final String id;
  final String type; // TEXT | IMAGE | AUDIO | STICKER | SUSU_EVENT | ...
  final String content;
  final DateTime? createdAt;
  final int? senderId;
  final String? senderUsername;
  final bool fromMe;
  final Set<int>? mentionedIds;

  const GroupLatest({
    required this.id,
    required this.type,
    required this.content,
    this.createdAt,
    this.senderId,
    this.senderUsername,
    this.fromMe = false,
    this.mentionedIds,
  });

  static GroupLatest? parse(Object? raw, {String? myUserId}) {
    if (raw is! Map) return null;
    final sender = raw['senderId']?.toString();
    final disappearing = InboxPreview.isDisappearing(raw);
    final content = raw['content']?.toString() ?? '';
    // Older live events have type or kind instead of messageType. Preserve
    // literal text from modern clients even when it looks like a placeholder.
    final suppliedType = (raw['messageType'] ?? raw['type'] ?? raw['kind'])
        ?.toString()
        .trim()
        .toUpperCase();
    final type = suppliedType == null || suppliedType.isEmpty
        ? switch (InboxPreview.of(null, content)) {
            InboxPreview.sticker => 'STICKER',
            InboxPreview.photo => 'IMAGE',
            InboxPreview.video => 'VIDEO',
            InboxPreview.voice => 'AUDIO',
            InboxPreview.file => 'DOCUMENT',
            _ => 'TEXT',
          }
        : suppliedType;
    return GroupLatest(
      id: raw['id']?.toString() ?? '',
      type: disappearing ? InboxPreview.disappearingType : type,
      content: disappearing ? InboxPreview.disappearingLabel : content,
      createdAt: DateTime.tryParse(raw['createdAt']?.toString() ?? ''),
      senderId: int.tryParse(sender ?? ''),
      senderUsername: PersonName.of({
        'displayName': raw['senderDisplayName'],
        'username': raw['senderUsername'],
      }),
      mentionedIds: disappearing
          ? const {}
          : groupMentionBindings(raw['metadata'])?.values.toSet(),
      fromMe: raw['isFromMe'] == true || (sender != null && sender == myUserId),
    );
  }
}

class GroupSummary {
  final String id;
  final String name;
  final String? description;
  final String? avatarUrl;

  /// Who made the group. Null when the server did not say.
  final int? createdById;
  final String status;
  final bool _historyGroupValid;

  /// A rejoin can reuse the same membership row. Its new join time must
  /// never unlock the earlier membership's offline messages.
  String? historyMembership(String owner) {
    if (!_historyGroupValid ||
        status != 'ACTIVE' ||
        isSusuEnabled ||
        susuStatus != null ||
        id.trim().isEmpty ||
        id != id.trim()) {
      return null;
    }
    GroupMember? active;
    for (final member in members) {
      if (member.userId <= 0 ||
          member.userId.toString() != owner ||
          member.removedAt != null) {
        continue;
      }
      if (active != null ||
          !member._historyIdentityValid ||
          member.id.trim().isEmpty ||
          member.id.trim() != member.id) {
        return null;
      }
      active = member;
    }
    if (active == null) return null;
    return '${active.id}:${active.joinedAt.toUtc().toIso8601String()}';
  }

  final String? susuGroupId;
  final String?
  susuStatus; // CONFIGURING | ACTIVE | COMPLETED | ... (null if no susu)
  final DateTime? initiationDeadline;
  final List<GroupMember> members;

  /// The names of people who left or were removed, by id. Only the detail
  /// carries them; they are for the notes in the chat.
  final Map<int, String> formerNames;
  final DateTime updatedAt;

  /// This member's own chat-list choices (false when the server has not
  /// sent them).
  final bool muted;
  final bool archived;

  /// The newest message. Null when nobody has written, or when the server
  /// did not say (an older one).
  final GroupLatest? latest;

  /// Most recent distinct writers, newest first. No message text is retained.
  final List<int> recentSenderIds;

  static List<int> _senderIds(Object? ids) {
    if (ids is! List) return const [];
    return ids
        .map((value) => int.tryParse(value.toString()))
        .whereType<int>()
        .where((id) => id > 0)
        .toSet()
        .take(3)
        .toList(growable: false);
  }

  List<int> withSender(GroupLatest? message) {
    final id = message?.senderId;
    if (id == null ||
        id <= 0 ||
        message == null ||
        const {
          'SUSU_EVENT',
          'SYSTEM',
          'GROUP_EVENT',
          InboxPreview.disappearingType,
        }.contains(message.type) ||
        !members.any((m) => m.userId == id && m.removedAt == null)) {
      return recentSenderIds;
    }
    return <int>{id, ...recentSenderIds}.take(3).toList(growable: false);
  }

  /// Messages this member has not read. Null when the server did not say.
  final int? unread;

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
    this.formerNames = const {},
    required this.updatedAt,
    this.muted = false,
    this.archived = false,
    this.latest,
    this.recentSenderIds = const [],
    this.unread,
    bool historyGroupValid = true,
  }) : _historyGroupValid = historyGroupValid;

  GroupSummary copyWith({
    bool? muted,
    bool? archived,
    GroupLatest? latest,
    int? unread,
  }) => GroupSummary(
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
    formerNames: formerNames,
    updatedAt: updatedAt,
    muted: muted ?? this.muted,
    archived: archived ?? this.archived,
    latest: latest ?? this.latest,
    recentSenderIds: withSender(latest),
    unread: unread ?? this.unread,
    historyGroupValid: _historyGroupValid,
  );

  /// The name of someone who is or was in the group. Null when unknown.
  String? nameOf(int userId) {
    for (final m in members) {
      if (m.userId == userId && (m.name ?? '').isNotEmpty) return m.name;
    }
    return formerNames[userId];
  }

  bool get isSusuEnabled => susuGroupId != null;
  bool get isSusuConfiguring => susuStatus == 'CONFIGURING';
  bool get isSusuActive => susuStatus == 'ACTIVE';

  /// The people in the group now. An older server also lists those who left.
  List<GroupMember> get activeMembers => [
    for (final m in members)
      if (m.removedAt == null) m,
  ];

  factory GroupSummary.fromJson(Map<String, dynamic> j) {
    final summary = GroupSummary(
      historyGroupValid:
          j['id'] is String &&
          j['status'] == 'ACTIVE' &&
          j['susuGroup'] == null &&
          j['disappearAfterSeconds'] == null,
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
      formerNames: {
        for (final m in j['formerMembers'] as List<dynamic>? ?? const [])
          if (m['userId'] is num && PersonName.of(m['user']) != null)
            (m['userId'] as num).toInt(): PersonName.of(m['user'])!,
      },
      updatedAt: j['updatedAt'] != null
          ? DateTime.tryParse(j['updatedAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
      muted: j['muted'] == true,
      archived: j['archived'] == true,
      latest: GroupLatest.parse(j['latestMessage']),
      recentSenderIds: _senderIds(j['recentSenderIds']),
      unread: (j['unreadCount'] as num?)?.toInt(),
    );
    return j.containsKey('recentSenderIds')
        ? summary
        : summary.copyWith(latest: summary.latest);
  }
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
    _removedAtChange.clear();
    _generation++;
    if (userId == null) return const [];
    _followConnection();
    SocketService.instance.socketChanges.addListener(_followConnection);
    ref.onDispose(() {
      _generation++;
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

  int _readSequence = 0;
  final _removedAtChange = <String, int>{};

  // Invalidate earlier list reads even when the phone missed the socket
  // echo. A later server read can admit the member again after a rejoin.
  void _removeMembership(String id) {
    _removedAtChange[id] = ++_changes;
    final groups = state.valueOrNull;
    if (groups != null) {
      state = AsyncValue.data([
        for (final g in groups)
          if (g.id != id) g,
      ]);
    }
  }

  void _refreshSaved(String owner, Iterable<GroupSummary> groups) {
    final history = ref.read(directHistoryProvider);
    final updates = <SavedGroup>[];
    for (final g in groups) {
      final membership = g.historyMembership(owner);
      if (membership == null) {
        if (g.isSusuEnabled || g.susuStatus != null) {
          unawaited(history.forgetGroup(owner, g.id));
        }
        continue;
      }
      updates.add((
        thread: g.id,
        membership: membership,
        name: g.name,
        archived: g.archived,
        muted: g.muted,
        updatedAt: g.updatedAt,
      ));
    }
    if (updates.isNotEmpty) {
      unawaited(history.refreshGroupLabels(owner, updates));
    }
  }

  Future<List<GroupSummary>> _fetch() async {
    final owner = _ownerId;
    final generation = _generation;
    final change = _changes;
    final sequence = ++_readSequence;
    final res = await apiClient.get('/group-chats');
    if (res.statusCode != 200) {
      throw Exception('Failed to load groups (${res.statusCode})');
    }
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final list = body['groups'] as List<dynamic>? ?? const [];
    final groups = list.map((e) => GroupSummary.fromJson(e)).toList();
    // The unpaginated endpoint returns exactly success and groups. A new
    // partial/paged contract, a stale reply or a malformed row cannot erase
    // history for any omitted group.
    final ids = groups.map((g) => g.id).toSet();
    if (owner != null &&
        owner.isNotEmpty &&
        generation == _generation &&
        sequence == _readSequence &&
        change == _changes &&
        ref.read(authProvider).user?.id == owner &&
        body.length == 2 &&
        body['success'] == true &&
        body['groups'] is List &&
        ids.length == list.length &&
        list.every((row) => row['id'] is String) &&
        ids.every((id) => id.trim().isNotEmpty && id.trim() == id)) {
      unawaited(ref.read(directHistoryProvider).forgetGroupsExcept(owner, ids));
      _refreshSaved(owner, groups);
    }
    groups.removeWhere((g) => (_removedAtChange[g.id] ?? 0) > change);
    return groups;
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
    final change = _changes;
    try {
      final next = await _fetch();
      if (generation != _generation) return;
      state = AsyncValue.data(next);
      // Something happened while the answer was on its way, which it may not
      // know of: ask once more.
      if (change != _changes) unawaited(catchUp());
    } catch (_) {
      // Unknown: what is shown is still the last list the server gave.
    }
  }

  /// Counts the live events that changed the list.
  int _changes = 0;

  void Function()? _offConnect;

  void _followConnection() {
    _offConnect?.call();
    _offConnect = null;
    final socket = SocketService.instance.rawSocket;
    if (socket == null) return;
    final offs = [
      socket.on('connect', (_) => catchUp()),
      socket.on('group_activity', _onActivity),
      socket.on('group_changed', _onChanged),
      // The message changed may be the last one the list shows.
      for (final event in ['message_deleted', 'message_edited'])
        socket.on(event, (data) {
          if (data is! Map || data['context'] != 'group') return;
          final id = data['messageId']?.toString();
          final owner = _ownerId;
          if (id != null &&
              id.isNotEmpty &&
              owner != null &&
              owner == ref.read(authProvider).user?.id) {
            ref.read(recentChatsProvider).forgetMessage(id);
            unawaited(
              ref.read(directHistoryProvider).forgetGroupEvent(owner, id),
            );
            ref.invalidate(_groupDirectoryVersion);
          }
          if (state.hasValue) unawaited(catchUp());
        }),
    ];
    _offConnect = () {
      for (final off in offs) {
        (off as dynamic)();
      }
    };
  }

  /// A message was written in one of this member's groups.
  void _onActivity(dynamic data) {
    final groups = state.valueOrNull;
    if (data is! Map || groups == null) return;
    final id = data['groupId']?.toString();
    final latest = GroupLatest.parse(data['latestMessage'], myUserId: _ownerId);
    if (id == null || latest == null) return;
    _changes++;
    final i = groups.indexWhere((g) => g.id == id);
    if (i < 0) {
      unawaited(catchUp());
      return;
    }
    final group = groups[i];
    final held = group.latest;
    if (held != null && held.id == latest.id) return;
    final heldAt = held?.createdAt;
    final at = latest.createdAt;
    final older = heldAt != null && at != null && at.isBefore(heldAt);
    final read =
        latest.fromMe ||
        OpenConversations.isInFront(OpenConversations.group(id));
    final unread = group.unread;
    state = AsyncValue.data([
      ...groups.take(i),
      group.copyWith(
        latest: older ? null : latest,
        unread: read || unread == null ? null : unread + 1,
      ),
      ...groups.skip(i + 1),
    ]);
  }

  /// A group's name, picture or people changed, or this member is out of it.
  void _onChanged(dynamic data) {
    if (data is! Map) return;
    final id = data['groupId']?.toString();
    if (id == null) return;
    ref.invalidate(groupDetailProvider(id));
    if (data['member'] == false) {
      _removeMembership(id);
      ref.read(chatDraftsProvider).forgetRoom(id, group: true);
      final owner = _ownerId;
      if (owner != null && ref.read(authProvider).user?.id == owner) {
        unawaited(ref.read(directHistoryProvider).forgetGroup(owner, id));
        ref.invalidate(_groupDirectoryVersion);
      }
      return;
    }
    _changes++;
    unawaited(catchUp());
  }

  /// This member has the newest message of [groupId] in front of them.
  void seen(String groupId) {
    final groups = state.valueOrNull;
    if (groups == null ||
        !groups.any((g) => g.id == groupId && (g.unread ?? 0) > 0)) {
      return;
    }
    _changes++;
    state = AsyncValue.data([
      for (final g in groups) g.id == groupId ? g.copyWith(unread: 0) : g,
    ]);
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
      final owner = _ownerId;
      if (generation == _generation && owner != null) {
        _refreshSaved(
          owner,
          (state.valueOrNull ?? const <GroupSummary>[]).where(
            (g) => g.id == groupId,
          ),
        );
      }
    } catch (e) {
      if (generation == _generation && state.valueOrNull != null) {
        final original = before.where((g) => g.id == groupId).firstOrNull;
        if (original != null) {
          state = AsyncValue.data([
            for (final g in state.requireValue)
              if (g.id != groupId)
                g
              else
                g.copyWith(muted: original.muted, archived: original.archived),
          ]);
        }
      }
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

// A socket removal can arrive while the first list is still loading.
// Signal the disk reader without invalidating a dependent of that list.
final _groupDirectoryVersion = Provider<Object>((ref) => Object());

// A display-only index. It never feeds the member picker, settings,
// permissions or group actions. A live list, even an empty one, wins.
final offlineGroupsProvider = FutureProvider<List<SavedGroup>>((ref) async {
  final owner = ref.watch(authProvider.select((a) => a.user?.id));
  if (owner == null || owner.isEmpty) return const [];
  final live = ref.watch(groupListProvider.select((v) => v.hasValue));
  if (live) return const [];
  ref.watch(_groupDirectoryVersion);
  return ref.watch(directHistoryProvider).savedGroups(owner);
});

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
  var current = true;
  ref.onDispose(() => current = false);
  void refused(int? status) {
    if (current &&
        (status == 403 || status == 404) &&
        ref.read(authProvider).user?.id == owner) {
      unawaited(ref.read(directHistoryProvider).forgetGroup(owner, groupId));
      ref.invalidate(_groupDirectoryVersion);
    }
  }

  try {
    final res = await apiClient.get('/group-chats/$groupId');
    if (res.statusCode != 200) {
      refused(res.statusCode);
      return null;
    }
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    return GroupSummary.fromJson(body['group']);
  } on ApiException catch (error) {
    refused(error.statusCode);
    rethrow;
  }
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
    final drafts = ref.read(chatDraftsProvider);
    final auth = ref.read(authProvider);
    final owner = auth.user?.id;
    try {
      final response = await apiClient.post(
        '/group-chats/$groupId/leave',
        const {},
      );
      if (response.statusCode != 200 ||
          jsonDecode(response.body)['success'] != true) {
        throw Exception('Could not confirm leaving the group.');
      }
    } on ApiException catch (e) {
      // A server from before there was a way to leave.
      if (e.statusCode == 404) {
        throw Exception("You can't leave a group yet. Try again later.");
      }
      rethrow;
    }
    if (owner == null || auth.user?.id != owner) return;
    drafts.forgetRoom(groupId, group: true);
    if (ref.exists(groupListProvider)) {
      ref.read(groupListProvider.notifier)._removeMembership(groupId);
    }
    unawaited(ref.read(directHistoryProvider).forgetGroup(owner, groupId));
    ref.invalidate(_groupDirectoryVersion);
    _changed(groupId);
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
