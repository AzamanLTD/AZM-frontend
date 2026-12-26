// =============================================================================
// AZAMAN — STORY VIEWER: MY OWN STORY
//
//   showOwnStoryMenu   the menu in the header: Add to highlight, Delete story
//   showKeptStoryMenu  the same for a story shown from a highlight
//   StoryDeletingVeil  what is shown while the server is asked
//   StoryViewsChip     how many people have seen it, under the story
//
// "Story deleted" is said only after the server confirmed it. If it did not,
// the story stays exactly where it was and the reason is said.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/story_model.dart' show KeptIn;
import 'package:azaman/providers/story_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/notifications/notification_row.dart'
    show notificationTimeAgo;
import 'package:azaman/services/story_actions.dart';
import 'package:azaman/services/story_highlights.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/stories/highlights/keep_story_sheet.dart';

/// Opens the menu for the member's own story and, when they choose to, deletes
/// it. [onDeleting] is called when the server is being asked, and again when it
/// has answered. True only when the story is gone.
///
/// It finishes and says so even if the viewer was closed meanwhile.
Future<bool> showOwnStoryMenu(
  BuildContext context, {
  required String storyId,
  required ValueChanged<bool> onDeleting,
  bool canKeep = true,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final chosen = await AzamanSheet.showWhisper<String>(
    context,
    builder: (_) => _OwnMenu([
      if (canKeep)
        const _Choice('keep', 'Add to highlight', HugeIconsStroke.star),
      const _Choice('delete', 'Delete story', HugeIconsStroke.delete02),
    ]),
  );
  if (chosen == null || !context.mounted) return false;
  if (chosen == 'keep') {
    final done = await showKeepStorySheet(context, storyId: storyId);
    if (done != null && messenger != null && messenger.mounted) {
      messenger.showSnackBar(azMessage(done));
    }
    return false;
  }
  final sure = await AzamanConfirmSheet.show(
    context,
    title: 'Delete this story?',
    message: 'It goes for everyone, and from your highlights.',
    confirmLabel: 'Delete',
    cancelLabel: 'Keep',
    destructive: true,
    icon: HugeIconsStroke.delete02,
  );
  if (sure != true) return false;

  void say(String text) {
    if (messenger != null && messenger.mounted) {
      messenger.showSnackBar(azMessage(text));
    }
  }

  onDeleting(true);
  try {
    await container.read(storyActionsProvider).delete(storyId);
    container.read(storyOutboxProvider).settle([storyId]);
    if (container.exists(storyFeedProvider)) {
      container.read(storyFeedProvider.notifier).forget(storyId);
    }
    AzamanHaptics.confirm();
    say('Story deleted');
    return true;
  } on StoryActionFailure catch (e) {
    say(e.message);
    return false;
  } finally {
    onDeleting(false);
  }
}

/// Opens the menu for a story the member keeps in a highlight. [last] when the
/// highlight holds nothing else, which leaves only the highlight to delete.
/// True when the viewer has nothing left to show for it.
Future<bool> showKeptStoryMenu(
  BuildContext context, {
  required KeptIn kept,
  required bool last,
  required ValueChanged<bool> onAsking,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final chosen = await AzamanSheet.showWhisper<String>(
    context,
    builder: (_) => _OwnMenu([
      if (!last)
        const _Choice(
          'let-go',
          'Remove from this highlight',
          HugeIconsStroke.starOff,
        ),
      const _Choice(
        'delete-highlight',
        'Delete highlight',
        HugeIconsStroke.delete02,
      ),
    ]),
  );
  if (chosen == null || !context.mounted) return false;
  final whole = chosen == 'delete-highlight';
  final sure = await AzamanConfirmSheet.show(
    context,
    title: whole ? 'Delete “${kept.title}”?' : 'Remove this story?',
    message: whole
        ? 'Every story in it goes for good.'
        : 'It leaves “${kept.title}” for good.',
    confirmLabel: whole ? 'Delete' : 'Remove',
    cancelLabel: 'Keep',
    destructive: true,
    icon: HugeIconsStroke.delete02,
  );
  if (sure != true) return false;

  void say(String text) {
    if (messenger != null && messenger.mounted) {
      messenger.showSnackBar(azMessage(text));
    }
  }

  onAsking(true);
  try {
    final api = container.read(storyHighlightsApiProvider);
    whole
        ? await api.delete(kept.highlightId)
        : await api.letGo(kept.highlightId, kept.itemId);
    container.invalidate(storyHighlightsProvider);
    AzamanHaptics.confirm();
    say(whole ? 'Highlight deleted' : 'Story removed');
    return true;
  } on StoryActionFailure catch (e) {
    say(e.message);
    return false;
  } finally {
    onAsking(false);
  }
}

class _Choice {
  const _Choice(this.id, this.label, this.icon);
  final String id;
  final String label;
  final IconData icon;
}

class _OwnMenu extends ConsumerWidget {
  const _OwnMenu(this.choices);

  final List<_Choice> choices;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: AzSpace.md),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final choice in choices)
            ListTile(
              key: ValueKey('story-${choice.id}'),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AzSpace.xl,
              ),
              leading: Icon(
                choice.icon,
                color: choice.id == 'keep' ? colors.textPrimary : colors.danger,
                size: 22,
              ),
              title: Text(
                choice.label,
                style: AzText.bodyL.copyWith(
                  color: choice.id == 'keep'
                      ? colors.textPrimary
                      : colors.danger,
                  fontWeight: FontWeight.w600,
                ),
              ),
              onTap: () => Navigator.pop(context, choice.id),
            ),
        ],
      ),
    );
  }
}

/// Covers the story while the server is asked to delete it.
class StoryDeletingVeil extends StatelessWidget {
  const StoryDeletingVeil({super.key});

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.black.withValues(alpha: 0.6),
    child: Center(
      child: Semantics(
        liveRegion: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AzTurning(size: 28, color: Colors.white, label: 'Deleting'),
            const SizedBox(height: AzSpace.md),
            Text(
              'Deleting your story…',
              style: AzText.body.copyWith(color: Colors.white),
            ),
          ],
        ),
      ),
    ),
  );
}

/// How many people have seen the member's own story. It opens the list. A
/// server that cannot say leaves it out; a count that could not be loaded
/// reads "—", never 0.
class StoryViewsChip extends ConsumerWidget {
  const StoryViewsChip({
    super.key,
    required this.storyId,
    required this.onPause,
    required this.onResume,
  });

  final String storyId;
  final VoidCallback onPause;
  final VoidCallback onResume;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final seen = ref.watch(storyViewersProvider(storyId));
    if (!seen.hasError && seen.valueOrNull == null) {
      return const SizedBox.shrink();
    }
    final total = seen.hasError ? null : seen.requireValue!.total;
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AzSpace.lg,
          0,
          AzSpace.lg,
          AzSpace.sm,
        ),
        child: TextButton.icon(
          key: const ValueKey('story-views'),
          style: TextButton.styleFrom(
            foregroundColor: Colors.white,
            backgroundColor: Colors.black.withValues(alpha: 0.45),
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AzRadius.pill),
            ),
          ),
          icon: const Icon(HugeIconsStroke.view, size: 18),
          label: Text(
            total == 0 ? 'No views yet' : 'Seen by ${total ?? '—'}',
            style: AzText.label.copyWith(color: Colors.white),
          ),
          onPressed: () {
            onPause();
            AzamanSheet.showPanel<void>(
              context,
              builder: (_, scroll) =>
                  _ViewersList(storyId: storyId, scroll: scroll),
            ).whenComplete(onResume);
          },
        ),
      ),
    );
  }
}

class _ViewersList extends ConsumerWidget {
  const _ViewersList({required this.storyId, required this.scroll});

  final String storyId;
  final ScrollController scroll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final seen = ref.watch(storyViewersProvider(storyId));
    final words = AzText.body.copyWith(color: colors.textSecondary);
    final value = seen.hasError ? null : seen.valueOrNull;
    if (value == null || value.people.isEmpty) {
      return ListView(
        controller: scroll,
        padding: const EdgeInsets.all(AzSpace.xl),
        children: [
          if (seen.isLoading)
            const AzLoadingRows(rows: 3, padding: EdgeInsets.zero)
          else if (value != null)
            Text('Nobody has seen this story yet.', style: words)
          else ...[
            Text('We could not load who has seen this story.', style: words),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => ref.invalidate(storyViewersProvider(storyId)),
                child: const Text('Try again'),
              ),
            ),
          ],
        ],
      );
    }
    final now = DateTime.now();
    final more = value.total - value.people.length;
    return ListView.builder(
      controller: scroll,
      padding: const EdgeInsets.only(bottom: AzSpace.xl),
      itemCount: value.people.length + (more > 0 ? 2 : 1),
      itemBuilder: (context, i) {
        if (i == 0) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(
              AzSpace.xl,
              AzSpace.md,
              AzSpace.xl,
              AzSpace.sm,
            ),
            child: Semantics(
              header: true,
              child: Text(
                'Seen by ${value.total}',
                style: AzText.title.copyWith(color: colors.textPrimary),
              ),
            ),
          );
        }
        if (i > value.people.length) {
          return Padding(
            padding: const EdgeInsets.all(AzSpace.xl),
            child: Text('and $more more', style: words),
          );
        }
        final person = value.people[i - 1];
        final at = person.viewedAt;
        return ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: AzSpace.xl),
          leading: ChatAvatar(
            imageUrl: person.avatarUrl,
            name: person.name,
            size: 44,
          ),
          title: Text(
            person.name.isEmpty ? '—' : person.name,
            style: AzText.bodyL.copyWith(color: colors.textPrimary),
          ),
          subtitle: Text(
            at == null ? '—' : notificationTimeAgo(at, now),
            style: AzText.bodyS.copyWith(color: colors.textSecondary),
          ),
          trailing: person.reaction == null
              ? null
              : Text(
                  person.reaction!,
                  semanticsLabel: 'Reacted ${person.reaction}',
                  style: const TextStyle(fontSize: 22),
                ),
        );
      },
    );
  }
}
