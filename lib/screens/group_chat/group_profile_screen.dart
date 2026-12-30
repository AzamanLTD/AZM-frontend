// =============================================================================
// GROUP PROFILE SCREEN — Phase 5 / Workstream D (2026-06-01)
//
// Opened by tapping the group header in GroupChatScreen. Shows:
//   • member bubbles (avatar cluster) + full roster
//   • per-member KYC / PoA verification chips (red/yellow/green) when the
//     group is initiating a Susu
//   • add-member control (admin) for plain groups
//   • "Initiate Susu" control (admin) for plain groups → opens the config
//     sheet with dynamic pool math
//   • initiation summary + cancel (admin) while a Susu is configuring
//   • an active payout-wheel PREVIEW (live from the susu providers) that
//     deep-links the Susu dashboard — replaces the old static text badge
//
// Reuses group_chat_provider (groupDetailProvider, susuInitiationStatusProvider,
// groupActionsProvider), susuSuppliedRateProvider for cedis conversion, and
// the same susuDetail/members/cycles providers the dashboard renders from.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/screens/chat_profile_screen.dart' show GroupFilesTabs;
import 'package:azaman/screens/chat_transactions_screen.dart';
import 'package:azaman/widgets/friends/open_person.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/models/susu_model.dart';
import 'package:azaman/providers/susu_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/safety/safety_service.dart';
import 'package:azaman/safety/safety_sheets.dart';
import 'package:azaman/screens/group_chat/group_people_picker.dart';
import 'package:azaman/screens/susu/susu_dashboard_screen.dart';
import 'package:azaman/widgets/home/money_route_guard.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/skeleton_loader.dart';
import 'package:azaman/widgets/susu/initiate_susu_sheet.dart';
import 'package:azaman/widgets/susu/susu_wheel.dart';
import 'package:azaman/widgets/susu/verification_chip.dart';
import 'package:azaman/widgets/team_badge.dart';
import 'package:azaman/widgets/az_pull_to_refresh.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/chat_avatar.dart';

class GroupProfileScreen extends ConsumerWidget {
  final String groupId;
  const GroupProfileScreen({super.key, required this.groupId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final groupAsync = ref.watch(groupDetailProvider(groupId));
    final initAsync = ref.watch(susuInitiationStatusProvider(groupId));
    final me = ref.watch(currentUserProvider).value;
    final account = ref.watch(authProvider.select(_confirmedAccount));

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(
            HugeIconsStroke.arrowLeft01,
            color: colors.textPrimary,
            size: 18,
          ),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(
          'Group',
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Transactions',
            icon: Icon(
              HugeIconsStroke.invoice01,
              color: colors.textPrimary,
              size: 20,
            ),
            onPressed: () => ChatTransactionsScreen.open(
              context,
              chatId: groupId,
              group: true,
            ),
          ),
          if (_isAdmin(groupAsync.valueOrNull, me?.id))
            IconButton(
              key: const ValueKey('group-edit'),
              tooltip: 'Edit group',
              icon: Icon(
                HugeIconsStroke.pencilEdit01,
                color: colors.textPrimary,
                size: 20,
              ),
              onPressed: () => _edit(context, ref, groupAsync.valueOrNull!),
            ),
          IconButton(
            key: const ValueKey('group-report'),
            tooltip: 'Report group',
            icon: Icon(
              HugeIconsStroke.flag01,
              color: colors.textPrimary,
              size: 20,
            ),
            onPressed: () => showReportSheet(
              context,
              target: ReportTarget(ReportTargetType.group, groupId),
              reportWhat: 'this group',
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: AzPullToRefresh(
          color: colors.warning,
          onRefresh: () async {
            ref.invalidate(groupDetailProvider(groupId));
            ref.invalidate(susuInitiationStatusProvider(groupId));
            await ref.read(groupDetailProvider(groupId).future);
          },
          child: groupAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text(plainError(e))),
            data: (group) {
              if (group == null) {
                return const Center(child: Text('Group not found'));
              }
              final init = initAsync.valueOrNull;
              final members = group.activeMembers;
              final iAmAdmin = _isAdmin(group, me?.id);
              final hasSusu = init?.susuGroupId != null;
              final isConfiguring = init?.isConfiguring == true;

              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
                children: [
                  _Header(group: group, colors: colors),
                  if (account != null && _hasFiles(groupAsync, account))
                    ListTile(
                      key: const ValueKey('group-shared-files'),
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        HugeIconsStroke.folder01,
                        color: colors.textPrimary,
                        size: 20,
                      ),
                      title: Text(
                        'Shared files',
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      trailing: Icon(
                        HugeIconsStroke.arrowRight01,
                        color: colors.textSecondary,
                        size: 18,
                      ),
                      onTap: () => _openFiles(context, ref, account, colors),
                    ),
                  // ── Susu initiation summary / CTA ──────────────────────
                  // Launch edition: while Susu waits none of this is built.
                  if (!ref.watch(
                    featureLockedProvider(LaunchFeature.susu),
                  )) ...[
                    const SizedBox(height: 18),
                    if (isConfiguring && init != null)
                      _InitiationSummary(
                        groupId: groupId,
                        init: init,
                        iAmAdmin: iAmAdmin,
                        colors: colors,
                      )
                    else if (init?.isActive == true)
                      _ActiveSusuPreview(
                        susuGroupId:
                            init?.susuGroupId ?? group.susuGroupId ?? '',
                        meUserId: me?.id,
                        colors: colors,
                      )
                    else if (iAmAdmin)
                      _InitiateCta(
                        colors: colors,
                        memberCount: members.length,
                        onTap: () => _openInitiateSheet(context, ref, group),
                      ),
                  ],

                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Text(
                        'MEMBERS · ${members.length}',
                        style: TextStyle(
                          color: colors.textTertiary,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const Spacer(),
                      if (iAmAdmin && !hasSusu)
                        TextButton.icon(
                          onPressed: () => _addMember(context, ref, group),
                          icon: Icon(
                            HugeIconsStroke.userAdd01,
                            size: 15,
                            color: colors.accent,
                          ),
                          label: Text(
                            'Add',
                            style: TextStyle(
                              color: colors.accent,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ..._buildRoster(
                    context,
                    ref,
                    group,
                    init,
                    colors,
                    me?.id.toString(),
                    iAmAdmin,
                  ),
                  if (members.any((m) => '${m.userId}' == me?.id)) ...[
                    const SizedBox(height: 14),
                    TextButton.icon(
                      key: const ValueKey('group-leave'),
                      style: TextButton.styleFrom(
                        foregroundColor: colors.danger,
                        minimumSize: const Size.fromHeight(48),
                      ),
                      onPressed: () => _leave(context, ref, group),
                      icon: const Icon(HugeIconsStroke.logout01, size: 18),
                      label: const Text('Leave group'),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  static String? _confirmedAccount(AuthProvider auth) =>
      auth.isAuthenticated && !auth.sessionUnconfirmed ? auth.user?.id : null;

  bool _hasFiles(AsyncValue<GroupSummary?> detail, String account) {
    final group = detail.valueOrNull;
    return !detail.isLoading &&
        !detail.hasError &&
        groupId.trim().isNotEmpty &&
        group != null &&
        group.id == groupId &&
        group.status == 'ACTIVE' &&
        group.activeMembers.any((m) => m.userId.toString() == account);
  }

  void _openFiles(
    BuildContext context,
    WidgetRef ref,
    String account,
    AzamanColors colors,
  ) {
    if (_confirmedAccount(ref.read(authProvider)) != account ||
        !_hasFiles(ref.read(groupDetailProvider(groupId)), account)) {
      return;
    }
    AzamanSheet.showStage<void>(
      context,
      builder: (sheet) => SafeArea(
        child: Column(
          children: [
            Row(
              children: [
                IconButton(
                  key: const ValueKey('group-files-back'),
                  tooltip: 'Back',
                  icon: Icon(
                    HugeIconsStroke.arrowLeft01,
                    color: colors.textPrimary,
                    size: 18,
                  ),
                  onPressed: () => Navigator.of(sheet).maybePop(),
                ),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      'Shared files',
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            Expanded(
              child: GroupFilesTabs(groupId: groupId, account: account),
            ),
          ],
        ),
      ),
    );
  }

  static bool _isAdmin(GroupSummary? group, String? myId) =>
      group != null &&
      group.activeMembers.any(
        (m) => '${m.userId}' == myId && m.role == 'ADMIN',
      );

  List<Widget> _buildRoster(
    BuildContext context,
    WidgetRef ref,
    GroupSummary group,
    SusuInitiationStatus? init,
    AzamanColors colors,
    String? myId,
    bool iAmAdmin,
  ) {
    // Index initiation member projections by userId for the chips.
    final initByUser = {
      for (final m in (init?.members ?? const <SusuInitiationMember>[]))
        m.userId: m,
    };
    final showChips = init?.isConfiguring == true;

    return group.activeMembers.map((gm) {
      final proj = initByUser[gm.userId];
      final isMe = myId != null && gm.userId.toString() == myId;
      final memberId = isMe ? null : int.tryParse('${gm.userId}');
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Material(
          color: colors.card,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: colors.divider, width: 0.6),
          ),
          child: InkWell(
            key: memberId == null ? null : ValueKey('member-$memberId'),
            onTap: memberId == null
                ? null
                : () => openPerson(
                    context,
                    userId: memberId,
                    name: gm.name ?? 'Member',
                  ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  ChatAvatar(
                    imageUrl: gm.profilePictureUrl,
                    name: gm.name ?? '',
                    size: 36,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                gm.name ?? 'Member',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.textPrimary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            if (gm.badge case final badge?) ...[
                              const SizedBox(width: 6),
                              TeamBadgePill(
                                badge,
                                ink: colors.textPrimary,
                                paper: colors.card,
                              ),
                            ],
                            if (isMe) ...[
                              const SizedBox(width: 6),
                              _youTag(colors),
                            ],
                          ],
                        ),
                        if (gm.role == 'ADMIN')
                          GroupAdminMark(color: colors.textSecondary),
                        if (showChips && proj != null) ...[
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              VerificationChip(
                                label: 'KYC',
                                state: proj.kycChip,
                                colors: colors,
                              ),
                              const SizedBox(width: 6),
                              VerificationChip(
                                label: 'PoA',
                                state: proj.poaChip,
                                colors: colors,
                              ),
                              if (proj.ready) ...[
                                const SizedBox(width: 6),
                                Icon(
                                  HugeIconsStroke.checkmarkCircle02,
                                  color: colors.success,
                                  size: 14,
                                ),
                              ],
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (memberId != null)
                    IconButton(
                      key: ValueKey('member-more-$memberId'),
                      tooltip: iAmAdmin ? 'More' : 'Report or block',
                      icon: Icon(
                        HugeIconsStroke.moreVertical,
                        size: 18,
                        color: colors.textTertiary,
                      ),
                      onPressed: () => showSafetyMenu(
                        context,
                        target: ReportTarget(
                          ReportTargetType.user,
                          '$memberId',
                        ),
                        reportWhat: gm.name ?? 'this member',
                        person: SafetyPerson(id: memberId, name: gm.name ?? ''),
                        extras: iAmAdmin
                            ? _adminChoices(context, ref, group, gm)
                            : const [],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }).toList();
  }

  Widget _youTag(AzamanColors colors) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
    decoration: BoxDecoration(
      color: colors.accent.withValues(alpha: 0.15),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Text(
      'YOU',
      style: TextStyle(
        color: colors.accent,
        fontSize: 9,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.5,
      ),
    ),
  );

  void _openInitiateSheet(
    BuildContext context,
    WidgetRef ref,
    GroupSummary group,
  ) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => InitiateSusuSheet(
        groupId: group.id,
        memberCount: group.activeMembers.length,
      ),
    );
  }

  /// What an admin can do with [m]. The person who made the group keeps their
  /// place; the server holds to all of this.
  List<SafetyMenuExtra> _adminChoices(
    BuildContext context,
    WidgetRef ref,
    GroupSummary group,
    GroupMember m,
  ) {
    if (m.userId == group.createdById && m.role == 'ADMIN') return const [];
    final name = m.name ?? 'this member';
    final actions = ref.read(groupActionsProvider);
    final isAdmin = m.role == 'ADMIN';
    return [
      SafetyMenuExtra(
        id: 'admin',
        icon: HugeIconsStroke.userSettings01,
        label: isAdmin ? 'Remove as group admin' : 'Make group admin',
        onChosen: () => _run(
          context,
          () => actions.setAdmin(groupId, m.userId, !isAdmin),
          done: isAdmin
              ? '$name is no longer a group admin'
              : '$name is now a group admin',
        ),
      ),
      SafetyMenuExtra(
        id: 'remove',
        icon: HugeIconsStroke.userRemove01,
        label: 'Remove $name from the group',
        danger: true,
        onChosen: () async {
          final ok = await AzamanConfirmSheet.show(
            context,
            title: 'Remove $name?',
            message:
                'They will not be able to read or write in this group. '
                'The group sees that they were removed.',
            confirmLabel: 'Remove',
            destructive: true,
            icon: HugeIconsStroke.userRemove01,
          );
          if (ok != true || !context.mounted) return;
          await _run(
            context,
            () => actions.removeMember(groupId, m.userId),
            done: '$name was removed',
          );
        },
      ),
    ];
  }

  /// Runs [action] and says [done] once the server confirmed it, or what went
  /// wrong. True when it was confirmed.
  Future<bool> _run(
    BuildContext context,
    Future<void> Function() action, {
    String? done,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    void say(String text) {
      if (messenger.mounted) {
        messenger.showSnackBar(SnackBar(content: Text(text)));
      }
    }

    try {
      await action();
      if (done != null) say(done);
      return true;
    } catch (e) {
      say(plainError(e));
      return false;
    }
  }

  Future<void> _leave(
    BuildContext context,
    WidgetRef ref,
    GroupSummary group,
  ) async {
    final ok = await AzamanConfirmSheet.show(
      context,
      title: 'Leave ${group.name}?',
      message:
          'You will not get its messages any more. The group sees that you '
          'left, and only a group admin can add you again.',
      confirmLabel: 'Leave',
      destructive: true,
      icon: HugeIconsStroke.logout01,
    );
    if (ok != true || !context.mounted) return;
    final left = await _run(
      context,
      () => ref.read(groupActionsProvider).leave(groupId),
      done: 'You left ${group.name}',
    );
    if (left && context.mounted) Navigator.of(context).pop(true);
  }

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    GroupSummary group,
  ) async {
    final actions = ref.read(groupActionsProvider);
    final hasPicture = (group.avatarUrl ?? '').isNotEmpty;
    final choice = await AzamanSheet.showWhisper<String>(
      context,
      builder: (sheet) {
        final colors = ref.read(themeProvider).colors;
        Widget row(String id, IconData icon, String label) => ListTile(
          key: ValueKey('group-edit-$id'),
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          leading: Icon(icon, color: colors.textPrimary, size: 22),
          title: Text(
            label,
            style: TextStyle(
              color: colors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
          onTap: () => Navigator.pop(sheet, id),
        );
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              row('name', HugeIconsStroke.pencilEdit01, 'Change name'),
              row(
                'picture',
                HugeIconsStroke.camera01,
                hasPicture ? 'Change picture' : 'Add a picture',
              ),
              if (hasPicture)
                row('no-picture', HugeIconsStroke.delete02, 'Remove picture'),
            ],
          ),
        );
      },
    );
    if (!context.mounted) return;
    switch (choice) {
      case 'name':
        final name = await showDialog<String>(
          context: context,
          builder: (_) => _NameDialog(name: group.name),
        );
        if (name == null || name.isEmpty || name == group.name) return;
        if (!context.mounted) return;
        await _run(context, () => actions.update(groupId, name: name));
      case 'picture':
        await _run(context, () async {
          final url = await ref.read(groupPicturePickerProvider)();
          if (url != null) await actions.update(groupId, avatarUrl: url);
        });
      case 'no-picture':
        await _run(context, () => actions.update(groupId, avatarUrl: ''));
    }
  }

  Future<void> _addMember(
    BuildContext context,
    WidgetRef ref,
    GroupSummary group,
  ) async {
    final pick = await showGroupPeoplePicker(
      context,
      exclude: {for (final m in group.activeMembers) m.userId},
      allowPhone: true,
    );
    if (pick == null || !context.mounted) return;
    final actions = ref.read(groupActionsProvider);
    if (pick.phone case final phone?) {
      await _run(
        context,
        () => actions.addMember(groupId, phone: phone),
        done: 'Member added',
      );
      return;
    }
    // One at a time, so what is said is what the server confirmed.
    final added = <String>[];
    final problems = <String>[];
    for (final person in pick.people) {
      try {
        await actions.addMember(groupId, userId: person.userId);
        added.add(person.name);
      } catch (e) {
        problems.add('${person.name}: ${plainError(e)}');
      }
    }
    if (!context.mounted || (added.isEmpty && problems.isEmpty)) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          [
            if (added.isNotEmpty) 'Added ${added.join(', ')}',
            if (problems.isNotEmpty) 'Not added: ${problems.join(' ')}',
          ].join('. '),
        ),
      ),
    );
  }
}

class _NameDialog extends ConsumerStatefulWidget {
  final String name;
  const _NameDialog({required this.name});

  @override
  ConsumerState<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends ConsumerState<_NameDialog> {
  late final _field = TextEditingController(text: widget.name);

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    return AlertDialog(
      backgroundColor: colors.surface,
      title: Text(
        'Group name',
        style: TextStyle(color: colors.textPrimary, fontSize: 16),
      ),
      content: TextField(
        key: const ValueKey('group-name-field'),
        controller: _field,
        autofocus: true,
        maxLength: 80,
        style: TextStyle(color: colors.textPrimary),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Cancel', style: TextStyle(color: colors.textSecondary)),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, _field.text.trim()),
          child: Text('Save', style: TextStyle(color: colors.textPrimary)),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

class _Header extends StatelessWidget {
  final GroupSummary group;
  final AzamanColors colors;
  const _Header({required this.group, required this.colors});

  @override
  Widget build(BuildContext context) {
    final bubbles = group.activeMembers.take(5).toList();
    return Column(
      children: [
        // The group's own picture, or else the people in it.
        if ((group.avatarUrl ?? '').isNotEmpty)
          ChatAvatar(imageUrl: group.avatarUrl, name: group.name, size: 84)
        else
          SizedBox(
            height: 56,
            child: Stack(
              alignment: Alignment.center,
              children: [
                for (int i = 0; i < bubbles.length; i++)
                  Transform.translate(
                    offset: Offset((i - (bubbles.length - 1) / 2) * 34, 0),
                    child: ChatAvatar(
                      imageUrl: bubbles[i].profilePictureUrl,
                      name: bubbles[i].name ?? '',
                      size: 48,
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 12),
        Text(
          group.name,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w900,
          ),
        ),
        if (group.description != null && group.description!.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            group.description!,
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.textTertiary, fontSize: 12),
          ),
        ],
      ],
    );
  }
}

class _InitiateCta extends StatelessWidget {
  final AzamanColors colors;
  final int memberCount;
  final VoidCallback onTap;
  const _InitiateCta({
    required this.colors,
    required this.memberCount,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final canStart = memberCount >= 2 && memberCount <= 24;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            colors.warning.withValues(alpha: 0.16),
            colors.accent.withValues(alpha: 0.05),
          ],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: colors.warning.withValues(alpha: 0.30),
          width: 0.8,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(HugeIconsStroke.bank, color: colors.warning, size: 18),
              const SizedBox(width: 8),
              Text(
                'Start a Susu in this group',
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Turn this group into a rotating savings circle. Every member '
            'verifies KYC + proof of residency within a countdown window, '
            'then payouts rotate by AZM rank.',
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 12,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: canStart ? onTap : null,
              icon: const Icon(HugeIconsStroke.rocket01, size: 16),
              label: Text(
                canStart
                    ? 'Initiate Susu'
                    : 'Need 2–24 members (have $memberCount)',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.3,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.warning,
                foregroundColor: Colors.black,
                disabledBackgroundColor: colors.warning.withValues(alpha: 0.30),
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(11),
                ),
                elevation: 0,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InitiationSummary extends ConsumerWidget {
  final String groupId;
  final SusuInitiationStatus init;
  final bool iAmAdmin;
  final AzamanColors colors;
  const _InitiationSummary({
    required this.groupId,
    required this.init,
    required this.iAmAdmin,
    required this.colors,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rate = ref.watch(susuSuppliedRateProvider).valueOrNull;
    final contribution = init.contributionUsdc ?? 0;
    final pool = init.projectedPoolUsdc;
    final ghsRate = rate?.usdcToGhs ?? 0;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.warning.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: colors.warning.withValues(alpha: 0.30),
          width: 0.8,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(HugeIconsStroke.clock01, color: colors.warning, size: 16),
              const SizedBox(width: 6),
              Text(
                'Susu configuring',
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Spacer(),
              Text(
                '${init.readyCount}/${init.memberCount} ready',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _row(
            colors,
            'Per cycle',
            '\$${contribution.toStringAsFixed(2)}'
                '${ghsRate > 0 ? '  ≈ GH₵ ${(contribution * ghsRate).toStringAsFixed(2)}' : ''}',
          ),
          _row(
            colors,
            'Projected pool / cycle',
            '\$${pool.toStringAsFixed(2)}'
                '${ghsRate > 0 ? '  ≈ GH₵ ${(pool * ghsRate).toStringAsFixed(2)}' : ''}',
          ),
          _row(colors, 'Frequency', init.frequency ?? '—'),
          if (init.deadline != null)
            _row(colors, 'Verify before', _fmt(init.deadline!)),
          if (iAmAdmin) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () async {
                  try {
                    await ref
                        .read(groupActionsProvider)
                        .cancelInitiation(groupId);
                  } catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(
                        context,
                      ).showSnackBar(SnackBar(content: Text(plainError(e))));
                    }
                  }
                },
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: colors.danger.withValues(alpha: 0.5)),
                  padding: const EdgeInsets.symmetric(vertical: 11),
                ),
                child: Text(
                  'Cancel initiation',
                  style: TextStyle(
                    color: colors.danger,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _row(AzamanColors colors, String k, String v) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(k, style: TextStyle(color: colors.textTertiary, fontSize: 11.5)),
        Flexible(
          child: Text(
            v,
            textAlign: TextAlign.right,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
  );

  String _fmt(DateTime d) {
    final l = d.toLocal();
    return '${l.year}-${l.month.toString().padLeft(2, '0')}-${l.day.toString().padLeft(2, '0')} '
        '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }
}

/// Static, honest fallback for the rare case where the group is active
/// but no susu id is reachable — keep the promise, skip the preview.
class _ActiveSusuBadge extends StatelessWidget {
  final AzamanColors colors;
  const _ActiveSusuBadge({required this.colors});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.success.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.success.withValues(alpha: 0.30)),
      ),
      child: Row(
        children: [
          Icon(
            HugeIconsStroke.checkmarkCircle02,
            color: colors.success,
            size: 16,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'This group is an active Susu. Open the Susu dashboard from the chat banner to see the cycle schedule.',
              style: TextStyle(color: colors.textSecondary, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Active payout-wheel preview ─────────────────────────────────────────────
// The live wheel, in miniature, fed by the same susuDetail/members/cycles
// providers the dashboard renders from — so the profile can never show a
// preview that contradicts the dashboard it deep-links to. Tap-through
// opens the real dashboard for this susu.
class _ActiveSusuPreview extends ConsumerWidget {
  final String susuGroupId;
  final dynamic meUserId;
  final AzamanColors colors;

  const _ActiveSusuPreview({
    required this.susuGroupId,
    required this.meUserId,
    required this.colors,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (susuGroupId.isEmpty) return _ActiveSusuBadge(colors: colors);

    final detail = ref.watch(susuDetailV2Provider(susuGroupId));
    final members = ref.watch(susuMembersProvider(susuGroupId));
    final cycles = ref.watch(susuCyclesProvider(susuGroupId));

    Widget body;
    if (detail.isLoading) {
      body = const SkeletonBlock(
        key: ValueKey('susu-preview-skeleton'),
        height: 220,
        width: double.infinity,
      );
    } else {
      body = detail.when(
        loading: () => const SizedBox.shrink(),
        error: (e, _) => _ActiveSusuBadge(colors: colors),
        data: (susu) {
          final roster = members.valueOrNull ?? const <SusuMemberView>[];
          final schedule = cycles.valueOrNull ?? const <SusuCycleView>[];
          final upcoming = schedule.firstWhere(
            (c) =>
                c.status == SusuCycleStatus.pending ||
                c.status == SusuCycleStatus.collecting ||
                c.status == SusuCycleStatus.collectingGrace,
            orElse: () => schedule.isEmpty ? susu.cycles.first : schedule.first,
          );
          final payee = roster
              .where(
                (m) => m.userId.toString() == upcoming.payoutUserId.toString(),
              )
              .firstOrNull;

          return Column(
            children: [
              SusuWheel(
                key: const ValueKey('susu-preview-wheel'),
                members: roster,
                cycles: schedule.isEmpty ? susu.cycles : schedule,
                totalSlots: susu.totalCycles,
                meUserId: meUserId,
              ),
              const SizedBox(height: 10),
              Text(
                payee == null
                    ? 'Next payout · slot ${upcoming.cycleNumber}'
                    : 'Next payout · ${payee.displayName} · slot ${upcoming.cycleNumber}',
                key: const ValueKey('susu-preview-next'),
                style: TextStyle(
                  color: colors.textTertiary,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          );
        },
      );
    }

    return InkWell(
      key: const ValueKey('susu-preview-card'),
      borderRadius: BorderRadius.circular(16),
      onTap: susuGroupId.isEmpty
          ? null
          : () => pushWithVerticalTransition(
              context,
              MoneyRouteGuard(child: SusuDashboardScreen(susuId: susuGroupId)),
            ),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
        decoration: BoxDecoration(
          color: colors.success.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: colors.success.withValues(alpha: 0.30)),
        ),
        child: Column(
          children: [
            Row(
              children: [
                Icon(
                  HugeIconsStroke.dashboardCircle,
                  color: colors.success,
                  size: 16,
                ),
                const SizedBox(width: 8),
                Text(
                  'ACTIVE SUSU',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.8,
                  ),
                ),
                const Spacer(),
                Icon(
                  HugeIconsStroke.arrowRight01,
                  color: colors.textTertiary,
                  size: 18,
                ),
              ],
            ),
            const SizedBox(height: 12),
            body,
          ],
        ),
      ),
    );
  }
}
