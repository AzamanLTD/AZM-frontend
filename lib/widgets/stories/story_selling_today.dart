// =============================================================================
// How many stories with products a shop may still post today, as the server
// says it. Not known means nothing is said, and posting is left to the server.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/store_shelf.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';

class StorySellingTodayNote extends ConsumerWidget {
  const StorySellingTodayNote({
    super.key,
    required this.businessId,
    this.onOrdinary,
  });

  final String businessId;

  /// Starts an ordinary story, offered when none with products is left.
  final VoidCallback? onOrdinary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(storySellingTodayProvider(businessId)).valueOrNull;
    if (today == null) return const SizedBox.shrink();
    final colors = ref.watch(themeProvider).colors;
    final quiet = AzText.body.copyWith(color: colors.textSecondary);
    final now = ref.watch(storyDayClockProvider)();
    if (!today.usedUp(now)) {
      return Text(
        '${today.left} of ${today.limit} left today',
        key: const ValueKey('stories-left-today'),
        semanticsLabel:
            '${today.left} of ${today.limit} stories with products left today',
        style: quiet,
      );
    }
    return Semantics(
      container: true,
      liveRegion: true,
      child: Column(
        key: const ValueKey('stories-used-up'),
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            today.limit == 1
                ? 'You have posted today\'s story with products'
                : 'You have posted today\'s ${today.limit} stories with '
                      'products',
            style: AzText.title.copyWith(color: colors.textPrimary),
          ),
          const SizedBox(height: AzSpace.xs),
          Text(
            'The next one can go up after midnight, ${today.untilWords(now)}. '
            'A deleted story still counts for its day.',
            style: quiet,
          ),
          if (onOrdinary != null) ...[
            const SizedBox(height: AzSpace.md),
            OutlinedButton(
              key: const ValueKey('stories-ordinary'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: onOrdinary,
              child: const Text('Post an ordinary story'),
            ),
          ],
        ],
      ),
    );
  }
}
