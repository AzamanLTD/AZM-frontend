// =============================================================================
// Who a story is for.
//
//   StoryAudiencePill   while posting: says who will see it, and changes it
//   StoryCloseMark      on a story that is for close friends
//
// The member's own Privacy choice rules over all their stories, so the pill
// says that one when it is the narrower of the two.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/close_friends_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/close_friends_screen.dart';
import 'package:azaman/screens/settings/choices/privacy_choices.dart';
import 'package:azaman/screens/settings/privacy_screen.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/nav_transitions.dart';

/// Stands on the black ground of the story editors. Nothing at all while the
/// server cannot keep a story for close friends.
class StoryAudiencePill extends ConsumerWidget {
  const StoryAudiencePill({
    super.key,
    required this.closeOnly,
    required this.onChanged,
  });

  final bool closeOnly;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final close = ref.watch(closeFriendsProvider).valueOrNull;
    if (close == null || !close.forStories) return const SizedBox.shrink();
    final rule = ref
        .watch(privacyChoicesProvider)
        .value?[PrivacyChoice.stories];
    final who = rule == Who.nobody
        ? 'Nobody'
        : closeOnly || rule == Who.closeFriends
        ? 'Close friends'
        : 'All friends';
    return Semantics(
      button: true,
      label: 'Who sees this story: $who',
      excludeSemantics: true,
      onTap: () => _ask(context),
      child: TextButton.icon(
        key: const ValueKey('story-audience'),
        style: TextButton.styleFrom(
          foregroundColor: Colors.white,
          backgroundColor: Colors.white.withValues(alpha: 0.12),
          minimumSize: const Size(48, 40),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          shape: const StadiumBorder(),
        ),
        onPressed: () => _ask(context),
        icon: Icon(
          who == 'Close friends'
              ? HugeIconsSolid.star
              : who == 'Nobody'
              ? HugeIconsStroke.viewOffSlash
              : HugeIconsStroke.userMultiple,
          size: 17,
        ),
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(who, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            const SizedBox(width: 4),
            const Icon(HugeIconsStroke.arrowDown01, size: 16),
          ],
        ),
      ),
    );
  }

  Future<void> _ask(BuildContext context) async {
    AzamanHaptics.nav();
    final picked = await AzamanSheet.showWhisper<bool>(
      context,
      builder: (_) => _AudienceSheet(closeOnly: closeOnly),
    );
    if (picked != null && picked != closeOnly) onChanged(picked);
  }
}

class _AudienceSheet extends ConsumerWidget {
  const _AudienceSheet({required this.closeOnly});

  final bool closeOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.watch(themeProvider).colors;
    final count = ref.watch(closeFriendsProvider).valueOrNull?.ids.length;
    final rule = ref
        .watch(privacyChoicesProvider)
        .value?[PrivacyChoice.stories];
    final ruled = rule == Who.nobody || rule == Who.closeFriends;

    Future<void> editList({bool thenChoose = false}) async {
      await pushWithVerticalTransition(context, const CloseFriendsScreen());
      if (!context.mounted) return;
      final now = ref.read(closeFriendsProvider).valueOrNull?.ids.length ?? 0;
      if (thenChoose && now > 0) Navigator.of(context).pop(true);
      // A story for close friends with nobody on the list would reach nobody.
      if (closeOnly && now == 0) Navigator.of(context).pop(false);
    }

    Widget row({
      required String id,
      required IconData icon,
      required String title,
      required String line,
      required bool chosen,
      required VoidCallback? onTap,
      Widget? trailing,
    }) => Semantics(
      selected: chosen,
      child: ListTile(
        key: ValueKey('story-audience-$id'),
        enabled: onTap != null,
        contentPadding: const EdgeInsets.symmetric(horizontal: AzSpace.xs),
        leading: Icon(icon, color: c.textPrimary, size: 24),
        title: Text(
          title,
          style: AzText.bodyL.copyWith(
            color: onTap == null ? c.textSecondary : c.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          line,
          style: AzText.bodyS.copyWith(color: c.textSecondary),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ?trailing,
            Icon(
              chosen
                  ? HugeIconsSolid.checkmarkCircle02
                  : HugeIconsStroke.circle,
              size: 24,
              color: chosen ? c.textPrimary : c.textTertiary,
            ),
          ],
        ),
        onTap: onTap,
      ),
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AzSpace.xl,
        AzSpace.sm,
        AzSpace.xl,
        AzSpace.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Who sees this story?',
              style: AzText.title.copyWith(color: c.textPrimary),
            ),
          ),
          const SizedBox(height: AzSpace.sm),
          if (ruled) ...[
            Text(
              rule == Who.nobody
                  ? 'In Privacy you chose that nobody sees your stories.'
                  : 'In Privacy you keep all your stories for close friends.',
              style: AzText.body.copyWith(color: c.textSecondary, height: 1.4),
            ),
            const SizedBox(height: AzSpace.sm),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const ValueKey('story-audience-privacy'),
                style: TextButton.styleFrom(foregroundColor: c.textPrimary),
                onPressed: () =>
                    pushWithVerticalTransition(context, const PrivacyScreen()),
                child: const Text('Open Privacy'),
              ),
            ),
          ],
          if (!ruled)
            row(
              id: 'all',
              icon: HugeIconsStroke.userMultiple,
              title: 'All friends',
              line: 'Everybody on your friends list',
              chosen: !closeOnly,
              onTap: () => Navigator.of(context).pop(false),
            ),
          if (rule != Who.nobody)
            row(
              id: 'close',
              icon: HugeIconsStroke.star,
              title: 'Close friends',
              line: switch (count) {
                null => '—',
                0 => 'Nobody yet. Tap to choose them.',
                1 => '1 person',
                final n => '$n people',
              },
              chosen: closeOnly || rule == Who.closeFriends,
              onTap: count == null
                  ? null
                  : count == 0
                  ? () => editList(thenChoose: !ruled)
                  : ruled
                  ? editList
                  : () => Navigator.of(context).pop(true),
              trailing: (count ?? 0) == 0
                  ? null
                  : TextButton(
                      key: const ValueKey('story-audience-edit'),
                      style: TextButton.styleFrom(
                        foregroundColor: c.textPrimary,
                      ),
                      onPressed: editList,
                      child: const Text('Edit'),
                    ),
            ),
        ],
      ),
    );
  }
}

/// A story for close friends. With [words] it says so; without, it is the
/// small sign on a story card.
class StoryCloseMark extends StatelessWidget {
  const StoryCloseMark({super.key, this.words = false, this.size = 18});

  final bool words;
  final double size;

  static const _green = Color(0xFF1E9E5A);

  @override
  Widget build(BuildContext context) => words
      ? Container(
          key: const ValueKey('story-close-words'),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: _green,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(HugeIconsSolid.star, size: 11, color: Colors.white),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  'Close friends',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AzText.caption.copyWith(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        )
      : ExcludeSemantics(
          child: Container(
            key: const ValueKey('story-close-mark'),
            width: size,
            height: size,
            decoration: ShapeDecoration(
              color: _green,
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(size * 0.6),
              ),
            ),
            child: Icon(
              HugeIconsSolid.star,
              size: size * 0.6,
              color: Colors.white,
            ),
          ),
        );
}
