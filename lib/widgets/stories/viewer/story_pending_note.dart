import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/pending_story.dart';
import 'package:azaman/providers/story_provider.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';

/// Asks before a story that may already be live is sent a second time.
Future<bool> confirmPostStoryAgain(BuildContext context) async =>
    await AzamanConfirmSheet.show(
      context,
      title: 'Post again?',
      message:
          'The last attempt was not confirmed. If it went through, this story will appear twice.',
      confirmLabel: 'Post again',
      cancelLabel: 'Not now',
    ) ==
    true;

/// What happened to the member's own story, under the story itself. It says
/// "Posted" only after the server did.
class StoryPendingNote extends ConsumerWidget {
  const StoryPendingNote({
    super.key,
    required this.story,
    required this.onAsking,
    required this.onDiscarded,
  });

  /// As it was when the viewer opened; the outbox knows the latest.
  final PendingStory story;

  /// True while a question is on screen.
  final ValueChanged<bool> onAsking;
  final VoidCallback onDiscarded;

  Future<bool> _ask(Future<bool> Function() question) async {
    onAsking(true);
    try {
      return await question();
    } finally {
      onAsking(false);
    }
  }

  Future<void> _retry(BuildContext context, WidgetRef ref) async {
    final outbox = ref.read(storyOutboxProvider);
    final unsure = outbox.find(story.id)?.mayBePosted ?? false;
    if (unsure && !await _ask(() => confirmPostStoryAgain(context))) return;
    await outbox.retry(story.id);
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final outbox = ref.read(storyOutboxProvider);
    final unsure = outbox.find(story.id)?.mayBePosted ?? false;
    final delete = await _ask(
      () async =>
          await AzamanConfirmSheet.show(
            context,
            title: 'Delete this story?',
            message: unsure
                ? 'The last attempt was not confirmed, so it may already be posted. Only the copy on this phone is deleted.'
                : 'It was not posted, and this copy will be lost.',
            confirmLabel: 'Delete',
            cancelLabel: 'Keep',
            destructive: true,
          ) ==
          true,
    );
    if (!delete) return;
    outbox.discard(story.id);
    if (context.mounted) onDiscarded();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A story leaves the outbox once the feed carries it.
    final live = ref.watch(storyOutboxProvider).find(story.id);
    final stage = live?.stage ?? PendingStoryStage.posted;
    final failed = stage == PendingStoryStage.notPosted;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AzSpace.xl,
        AzSpace.sm,
        AzSpace.xl,
        AzSpace.md,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  switch (stage) {
                    PendingStoryStage.sending => HugeIconsStroke.upload04,
                    PendingStoryStage.notPosted => HugeIconsStroke.alertCircle,
                    PendingStoryStage.posted =>
                      HugeIconsStroke.checkmarkCircle02,
                  },
                  color: Colors.white,
                  size: 18,
                ),
                const SizedBox(width: AzSpace.sm),
                Expanded(
                  child: Text(
                    failed
                        ? live?.reason ??
                              'We could not confirm whether your story was posted.'
                        : live?.status ?? 'Posted',
                    style: AzText.body.copyWith(
                      color: Colors.white,
                      shadows: const [
                        Shadow(blurRadius: 8, color: Colors.black54),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (failed)
            Wrap(
              spacing: AzSpace.sm,
              children: [
                TextButton(
                  style: _button,
                  onPressed: () => _retry(context, ref),
                  child: const Text('Try again'),
                ),
                TextButton(
                  style: _button,
                  onPressed: () => _delete(context, ref),
                  child: const Text('Delete'),
                ),
              ],
            ),
        ],
      ),
    );
  }

  static final ButtonStyle _button = TextButton.styleFrom(
    foregroundColor: Colors.white,
    minimumSize: const Size(48, 48),
    padding: const EdgeInsets.symmetric(horizontal: AzSpace.md),
    textStyle: AzText.button,
  );
}
