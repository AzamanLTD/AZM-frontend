// =============================================================================
// My highlights: the stories I keep after their day. Tap one to play it; it is
// changed from the menu of the story that is playing.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/story_highlights.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/theme/nav_band_clearance.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/az_pull_to_refresh.dart';
import 'package:azaman/widgets/azaman_button.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/stories/highlights/highlight_tiles.dart';
import 'package:azaman/widgets/stories/highlights/keep_story_sheet.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// Makes a new highlight and says so where it was asked for.
Future<void> newHighlight(BuildContext context) async {
  AzamanHaptics.nav();
  final messenger = ScaffoldMessenger.maybeOf(context);
  final done = await showNewHighlightSheet(context);
  if (done != null && messenger != null && messenger.mounted) {
    messenger.showSnackBar(azMessage(done));
  }
}

/// The member themself, as the viewer names them.
final myHighlightOwnerProvider = Provider.autoDispose<HighlightOwner>((ref) {
  final user = ref.watch(authProvider.select((a) => a.user));
  return (
    id: int.tryParse('${user?.id}') ?? 0,
    name: user?.profileName ?? '',
    avatarUrl: user?.profilePictureUrl,
  );
});

class StoryHighlightsScreen extends ConsumerWidget {
  const StoryHighlightsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tone = AzTwoTone.of(ref.watch(themeProvider));
    final c = tone.page;
    final list = ref.watch(storyHighlightsProvider(null));
    final owner = ref.watch(myHighlightOwnerProvider);
    final rows = list.valueOrNull;

    Widget said(String title, String line, String label, VoidCallback act) =>
        // Scrollable so large text never pushes the button off the screen.
        Center(
          child: SingleChildScrollView(
            padding: navBandScrollPadding(context),
            child: Padding(
              padding: const EdgeInsets.all(AzSpace.xl),
              child: Column(
                children: [
                  Icon(HugeIconsStroke.star, size: 44, color: c.textSecondary),
                  const SizedBox(height: AzSpace.md),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: AzText.title.copyWith(color: c.textPrimary),
                  ),
                  const SizedBox(height: AzSpace.xs),
                  Text(
                    line,
                    textAlign: TextAlign.center,
                    style: AzText.body.copyWith(color: c.textSecondary),
                  ),
                  const SizedBox(height: AzSpace.lg),
                  AzamanButton(label: label, onPressed: act),
                ],
              ),
            ),
          ),
        );

    return AzTwoTonePage(
      title: 'Highlights',
      doodles: DoodlePage.chat,
      actions: [
        AzFrameIconButton(
          icon: HugeIconsStroke.plusSign,
          label: 'New highlight',
          onTap: () => newHighlight(context),
        ),
      ],
      body: rows == null
          ? list.isLoading
                ? const AzLoadingRows()
                : said(
                    'Your highlights did not load',
                    'Check your connection.',
                    'Try again',
                    () => ref.invalidate(storyHighlightsProvider(null)),
                  )
          : rows.isEmpty
          ? said(
              'No highlights yet',
              'Keep a story on your profile after its day is over.',
              'New highlight',
              () => newHighlight(context),
            )
          : AzPullToRefresh(
              onRefresh: () =>
                  ref.refresh(storyHighlightsProvider(null).future),
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: navBandScrollPadding(
                  context,
                  base: const EdgeInsets.all(AzSpace.lg),
                ),
                child: LayoutBuilder(
                  builder: (context, box) {
                    final across = (box.maxWidth / 128).floor().clamp(2, 6);
                    final size = box.maxWidth / across - AzSpace.lg;
                    return Wrap(
                      spacing: AzSpace.sm,
                      runSpacing: AzSpace.lg,
                      children: [
                        for (final row in rows)
                          OpeningHighlightTile(
                            key: ValueKey('highlight-${row.id}'),
                            highlight: row,
                            owner: owner,
                            size: size,
                            fill: c.softSurface,
                            ink: c.textPrimary,
                            softInk: c.textSecondary,
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
    );
  }
}
