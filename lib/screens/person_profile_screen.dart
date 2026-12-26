// lib/screens/person_profile_screen.dart
// =============================================================================
// A PERSON'S PUBLIC PROFILE — for someone you are not friends with yet.
//
// Reached from people search. It uses the same header as every profile and
// the public fields the backend serves (GET /friends/profile/:userId):
// photo, handle, verified, trades, completion rate, reviews, loyalty tier,
// member since. Money and messages need a friendship, so the one action
// here is Add friend (or the honest "Request sent").
// =============================================================================

import 'dart:convert';

import 'package:azaman/utils/person_name.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/safety/blocked_people.dart';
import 'package:azaman/safety/safety_service.dart';
import 'package:azaman/safety/safety_sheets.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/money_stage/money_stage.dart'
    show AzStageRoundButton;
import 'package:azaman/widgets/profile/az_profile_header.dart';
import 'package:azaman/widgets/team_badge.dart';

/// The public fields of a person, as the backend serves them.
@immutable
class PublicProfile {
  const PublicProfile({
    required this.id,
    required this.username,
    this.displayName,
    this.profilePictureUrl,
    this.tradesCompleted = 0,
    this.completionRate = 0,
    this.positiveReviews = 0,
    this.negativeReviews = 0,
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
  final int tradesCompleted;
  final double completionRate;
  final int positiveReviews;
  final int negativeReviews;
  final bool isVerified;
  final String? loyaltyTier;
  final DateTime? memberSince;
  final TeamBadge? badge;

  factory PublicProfile.fromJson(Map<String, dynamic> j) {
    num n(Object? v) => v is num ? v : num.tryParse('$v') ?? 0;
    return PublicProfile(
      id: n(j['id']).toInt(),
      username: (j['username'] ?? '').toString(),
      displayName: j['displayName']?.toString(),
      profilePictureUrl: j['profilePictureUrl']?.toString(),
      tradesCompleted: n(j['tradesCompleted']).toInt(),
      completionRate: n(j['completionRate']).toDouble(),
      positiveReviews: n(j['positiveReviews']).toInt(),
      negativeReviews: n(j['negativeReviews']).toInt(),
      isVerified: j['isVerified'] == true,
      loyaltyTier: j['loyaltyTier']?.toString(),
      memberSince: DateTime.tryParse('${j['memberSince'] ?? ''}'),
      badge: TeamBadge.parse(j['teamBadge']),
    );
  }

  /// Completion rate as a percentage, accepting either 0..1 or 0..100.
  String get completionLabel {
    if (tradesCompleted == 0) return '—';
    final pct = completionRate <= 1 ? completionRate * 100 : completionRate;
    return '${pct.round()}%';
  }
}

/// Loads a public profile. Overridable for tests.
typedef PublicProfileLoader = Future<PublicProfile> Function(int userId);

Future<PublicProfile> loadPublicProfile(int userId) async {
  final res = await apiClient.get('/friends/profile/$userId');
  if (res.statusCode != 200) {
    throw Exception('Profile unavailable (${res.statusCode})');
  }
  final body = jsonDecode(res.body) as Map<String, dynamic>;
  return PublicProfile.fromJson(body['profile'] as Map<String, dynamic>);
}

class PersonProfileScreen extends ConsumerStatefulWidget {
  const PersonProfileScreen({
    super.key,
    required this.userId,
    required this.username,
    this.requestSent = false,
    this.onAddFriend,
    this.loader,
  });

  final int userId;

  /// Shown while the profile loads.
  final String username;

  /// A request is already pending from you.
  final bool requestSent;

  /// Opens the add-friend flow (the same one people search uses).
  final VoidCallback? onAddFriend;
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
    final f = (widget.loader ?? loadPublicProfile)(widget.userId);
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

  void _retry() {
    final next = _load();
    setState(() {
      _future = next;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final blocked = ref.watch(isBlockedProvider(widget.userId));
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
                      onPressed: () => Navigator.of(context).maybePop(),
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
              onBack: () => Navigator.of(context).maybePop(),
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
              stats: p == null
                  ? const []
                  : [
                      AzProfileStat(
                        value: '${p.tradesCompleted}',
                        label: 'Trades',
                      ),
                      AzProfileStat(
                        value: p.completionLabel,
                        label: 'Completion',
                      ),
                      AzProfileStat(
                        value: '${p.positiveReviews}',
                        label: 'Good reviews',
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
                else
                  AzProfileAction(
                    key: const ValueKey('person-add-friend'),
                    label: widget.requestSent ? 'Request sent' : 'Add friend',
                    icon: widget.requestSent
                        ? HugeIconsStroke.clock01
                        : HugeIconsStroke.userAdd01,
                    primary: !widget.requestSent,
                    onTap: widget.requestSent ? null : widget.onAddFriend,
                  ),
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
