// lib/screens/person_profile_screen.dart
// =============================================================================
// A PERSON'S PUBLIC PROFILE, for someone who is not in the friends list.
//
// Reached from people search, a group and a shared link. It wears the same
// header as every profile. The server says what stands between the two (GET
// /friends/profile/:userId), and the page offers the one right next step:
// write to a friend, answer their request, wait for an answer, or ask.
// =============================================================================

import 'dart:convert';

import 'package:azaman/utils/person_name.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/safety/blocked_people.dart';
import 'package:azaman/safety/safety_service.dart';
import 'package:azaman/safety/safety_sheets.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/friends/add_friend_sheet.dart';
import 'package:azaman/widgets/friends/open_person.dart';
import 'package:azaman/widgets/money_stage/money_stage.dart'
    show AzStageRoundButton;
import 'package:azaman/widgets/profile/az_profile_header.dart';
import 'package:azaman/widgets/team_badge.dart';

/// A friendship, or a request still waiting for an answer.
typedef PersonTie = ({String id, bool friends, bool sentByMe});

/// The public fields of a person, as the backend serves them.
@immutable
class PublicProfile {
  const PublicProfile({
    required this.id,
    required this.username,
    this.displayName,
    this.profilePictureUrl,
    this.bio,
    this.friendship,
    this.isVerified = false,
    this.loyaltyTier,
    this.memberSince,
    this.badge,
  });

  final int id;
  final String username;
  final String? displayName;

  /// What to call them: the chosen name, else the handle.
  String get name =>
      PersonName.of({'displayName': displayName, 'username': username}) ?? '';
  final String? profilePictureUrl;

  /// What they wrote about themselves.
  final String? bio;

  /// The friendship or the open request between the two; null for none.
  final PersonTie? friendship;
  final bool isVerified;
  final String? loyaltyTier;
  final DateTime? memberSince;
  final TeamBadge? badge;

  factory PublicProfile.fromJson(Map<String, dynamic> j, {Object? friendship}) {
    final bio = j['bio']?.toString().trim() ?? '';
    return PublicProfile(
      id: int.tryParse('${j['id']}') ?? 0,
      username: (j['username'] ?? '').toString(),
      displayName: j['displayName']?.toString(),
      profilePictureUrl: j['profilePictureUrl']?.toString(),
      bio: bio.isEmpty ? null : bio,
      friendship: friendship is Map && friendship['id'] != null
          ? (
              id: '${friendship['id']}',
              friends: friendship['status'] == 'ACCEPTED',
              sentByMe: friendship['sentByMe'] == true,
            )
          : null,
      isVerified: j['isVerified'] == true,
      loyaltyTier: j['loyaltyTier']?.toString(),
      memberSince: DateTime.tryParse('${j['memberSince'] ?? ''}'),
      badge: TeamBadge.parse(j['teamBadge']),
    );
  }
}

/// Loads a public profile. Overridable for tests.
typedef PublicProfileLoader = Future<PublicProfile> Function(int userId);

Future<PublicProfile> loadPublicProfile(ApiClient api, int userId) async {
  final res = await api.get('/friends/profile/$userId');
  if (res.statusCode != 200) {
    throw Exception('Profile unavailable (${res.statusCode})');
  }
  final body = jsonDecode(res.body) as Map<String, dynamic>;
  return PublicProfile.fromJson(
    body['profile'] as Map<String, dynamic>,
    friendship: body['friendship'],
  );
}

class PersonProfileScreen extends ConsumerStatefulWidget {
  const PersonProfileScreen({
    super.key,
    required this.userId,
    required this.username,
    this.loader,
  });

  final int userId;

  /// Shown while the profile loads.
  final String username;
  final PublicProfileLoader? loader;

  @override
  ConsumerState<PersonProfileScreen> createState() =>
      _PersonProfileScreenState();
}

class _PersonProfileScreenState extends ConsumerState<PersonProfileScreen> {
  late Future<PublicProfile> _future = _load();

  /// Starts a load. A fast failure can land before the FutureBuilder has
  /// subscribed to the new future, so its error is marked as observed at
  /// once (`ignore` adds a discarding listener; the builder still gets it).
  Future<PublicProfile> _load() {
    final f =
        widget.loader?.call(widget.userId) ??
        loadPublicProfile(ref.read(apiClientProvider), widget.userId);
    f.ignore();
    return f;
  }

  @override
  void initState() {
    super.initState();
    // They are not in the friends list, so only this says they are blocked.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(blockedPeopleProvider.notifier).ensureLoaded();
    });
  }

  /// A shared link can be the first page of the app; back then goes Home.
  void _leave() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      context.go('/home');
    }
  }

  void _retry() {
    final next = _load();
    setState(() {
      _future = next;
    });
  }

  /// An answer to their request is on its way.
  bool _answering = false;

  Future<void> _answer(String id, {required bool accept}) async {
    if (_answering) return;
    setState(() => _answering = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await ref.read(friendProvider).answerRequest(id, accept: accept);
      if (accept) AzamanHaptics.confirm();
      _retry();
    } catch (e) {
      messenger?.showSnackBar(azMessage(plainError(e)));
    } finally {
      if (mounted) setState(() => _answering = false);
    }
  }

  Future<void> _ask(PublicProfile p) async {
    final sent = await showAddFriendSheet(
      context,
      userId: p.id,
      name: p.name,
      handle: PersonName.handle(p.username),
      avatarUrl: p.profilePictureUrl,
      badge: p.badge,
    );
    if (sent && mounted) _retry();
  }

  /// The one right next step. Nothing is offered until the server has said
  /// what stands between the two.
  List<AzProfileAction> _next(PublicProfile p) => switch (p.friendship) {
    (id: final id, friends: true, sentByMe: _) => [
      AzProfileAction(
        key: const ValueKey('person-message'),
        label: 'Message',
        icon: HugeIconsStroke.bubbleChat,
        primary: true,
        onTap: () =>
            openChatWith(context, friendshipId: id, userId: p.id, name: p.name),
      ),
    ],
    (id: _, friends: false, sentByMe: true) => const [
      AzProfileAction(
        key: ValueKey('person-request-sent'),
        label: 'Request sent',
        icon: HugeIconsStroke.clock01,
        onTap: null,
      ),
    ],
    (id: final id, friends: false, sentByMe: false) => [
      AzProfileAction(
        key: const ValueKey('person-accept'),
        label: 'Accept',
        icon: HugeIconsStroke.userCheck01,
        primary: true,
        onTap: _answering ? null : () => _answer(id, accept: true),
      ),
      AzProfileAction(
        key: const ValueKey('person-decline'),
        label: 'Decline',
        icon: HugeIconsStroke.cancel01,
        onTap: _answering ? null : () => _answer(id, accept: false),
      ),
    ],
    null => [
      AzProfileAction(
        key: const ValueKey('person-add-friend'),
        label: 'Add friend',
        icon: HugeIconsStroke.userAdd01,
        primary: true,
        onTap: () => _ask(p),
      ),
    ],
  };

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final blocked = ref.watch(isBlockedProvider(widget.userId));
    final me = int.tryParse(
      ref.watch(authProvider.select((a) => a.user?.id ?? '')),
    );
    return Scaffold(
      backgroundColor: colors.background,
      body: FutureBuilder<PublicProfile>(
        future: _future,
        builder: (context, snap) {
          if (snap.hasError) {
            return SafeArea(
              child: Column(
                children: [
                  Align(
                    alignment: Alignment.topLeft,
                    child: IconButton(
                      tooltip: 'Back',
                      icon: Icon(
                        HugeIconsStroke.arrowLeft01,
                        color: colors.textPrimary,
                      ),
                      onPressed: () => _leave(),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    'Could not load this profile.',
                    style: TextStyle(color: colors.textSecondary),
                  ),
                  TextButton(onPressed: _retry, child: const Text('Try again')),
                  const Spacer(),
                ],
              ),
            );
          }
          final p = snap.data;
          final person = SafetyPerson(
            id: widget.userId,
            name: p?.name ?? widget.username,
            avatarUrl: p?.profilePictureUrl,
          );
          return SingleChildScrollView(
            child: AzProfileHeader(
              seed: widget.userId,
              name: p?.name ?? widget.username,
              handle: PersonName.handle(p?.username),
              avatarUrl: p?.profilePictureUrl,
              verified: p?.isVerified ?? false,
              badge: p?.badge,
              subtitle: p?.bio,
              onBack: () => _leave(),
              trailing: AzStageRoundButton(
                key: const ValueKey('person-more'),
                icon: HugeIconsStroke.moreHorizontal,
                semanticsLabel: 'Report or block',
                onTap: () => showSafetyMenu(
                  context,
                  target: ReportTarget(
                    ReportTargetType.user,
                    '${widget.userId}',
                  ),
                  reportWhat: person.shownName,
                  person: person,
                ),
              ),
              chips: [
                if (blocked)
                  AzProfileChip(
                    icon: HugeIconsStroke.userBlock01,
                    label: 'Blocked',
                    tone: colors.danger,
                  ),
                if (p?.memberSince != null)
                  AzProfileChip(
                    icon: HugeIconsStroke.calendar03,
                    label: 'Member since ${_monthYear(p!.memberSince!)}',
                  ),
                if (p?.loyaltyTier != null && p!.loyaltyTier!.isNotEmpty)
                  AzProfileChip(
                    icon: HugeIconsStroke.award02,
                    label: _title(p.loyaltyTier!),
                  ),
              ],
              actions: [
                if (blocked)
                  AzProfileAction(
                    key: const ValueKey('person-unblock'),
                    label: 'Unblock',
                    icon: HugeIconsStroke.userCheck01,
                    primary: true,
                    onTap: () => unblockPerson(context, person),
                  )
                else if (p != null && p.id != me)
                  ..._next(p),
              ],
            ),
          );
        },
      ),
    );
  }

  String _monthYear(DateTime dt) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[dt.month - 1]} ${dt.year}';
  }

  String _title(String raw) => raw.isEmpty
      ? raw
      : raw[0].toUpperCase() +
            raw.substring(1).toLowerCase().replaceAll('_', ' ');
}
