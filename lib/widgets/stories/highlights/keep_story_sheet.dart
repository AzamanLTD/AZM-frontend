// =============================================================================
// Keeping stories in a highlight, one question at a time.
//
//   showKeepStorySheet     this story: which highlight? (or a new one: its name)
//   showNewHighlightSheet  which of my stories? then its name
//
// Both answer with the words to show once the server has it, or null when
// nothing was kept. A refusal is said in the sheet, and nothing is lost.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/story_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/story_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/story_actions.dart' show StoryActionFailure;
import 'package:azaman/services/story_highlights.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/azaman_button.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/stories/highlights/highlight_tiles.dart';

Future<String?> showKeepStorySheet(
  BuildContext context, {
  required String storyId,
}) => _show(context, storyId);

Future<String?> showNewHighlightSheet(BuildContext context) =>
    _show(context, null);

Future<String?> _show(BuildContext context, String? storyId) =>
    AzamanSheet.showPanel<String>(
      context,
      // Room for the name and its button above the keyboard.
      initialFraction: 0.72,
      builder: (_, scroll) => _KeepSheet(storyId: storyId, scroll: scroll),
    );

enum _Step { stories, highlight, name }

class _KeepSheet extends ConsumerStatefulWidget {
  const _KeepSheet({required this.storyId, required this.scroll});

  /// The story to keep; null asks which.
  final String? storyId;
  final ScrollController scroll;

  @override
  ConsumerState<_KeepSheet> createState() => _KeepSheetState();
}

class _KeepSheetState extends ConsumerState<_KeepSheet> {
  late _Step _step = widget.storyId == null ? _Step.stories : _Step.highlight;

  /// In the order they were chosen, which is the order they are shown in.
  late final List<String> _chosen = [?widget.storyId];
  final _name = TextEditingController();

  /// The highlight the server is being asked about; -1 for a new one.
  int? _asking;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _ask(int id, Future<String> Function() act) async {
    if (_asking != null) return;
    setState(() {
      _asking = id;
      _problem = null;
    });
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      final done = await act();
      container.invalidate(storyHighlightsProvider);
      AzamanHaptics.confirm();
      if (mounted) Navigator.of(context).pop(done);
    } on StoryActionFailure catch (e) {
      if (mounted) {
        setState(() {
          _asking = null;
          _problem = e.message;
        });
      }
    }
  }

  void _addTo(StoryHighlight highlight) => _ask(highlight.id, () async {
    await ref
        .read(storyHighlightsApiProvider)
        .keep(highlight.id, _chosen.single);
    return 'Added to ${highlight.title}';
  });

  void _create() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    _ask(-1, () async {
      await ref.read(storyHighlightsApiProvider).create(name, _chosen);
      return '$name is on your profile';
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = ref.watch(themeProvider).colors;
    final words = AzText.body.copyWith(color: c.textSecondary);
    return ListView(
      controller: widget.scroll,
      padding: EdgeInsets.fromLTRB(
        AzSpace.xl,
        AzSpace.sm,
        AzSpace.xl,
        AzSpace.xl +
            MediaQuery.paddingOf(context).bottom +
            MediaQuery.viewInsetsOf(context).bottom,
      ),
      children: [
        Semantics(
          header: true,
          child: Text(switch (_step) {
            _Step.stories => 'Which stories?',
            _Step.highlight => 'Which highlight?',
            _Step.name => 'What is it called?',
          }, style: AzText.title.copyWith(color: c.textPrimary)),
        ),
        const SizedBox(height: AzSpace.xs),
        Text(switch (_step) {
          _Step.stories => 'They stay on your profile after their day.',
          _Step.highlight => 'The story stays there after its day.',
          _Step.name => 'Your friends see this name on your profile.',
        }, style: words),
        if (_problem != null)
          Padding(
            padding: const EdgeInsets.only(top: AzSpace.md),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _problem!,
                key: const ValueKey('keep-problem'),
                style: AzText.body.copyWith(color: c.danger),
              ),
            ),
          ),
        const SizedBox(height: AzSpace.lg),
        ...switch (_step) {
          _Step.stories => _stories(c, words),
          _Step.highlight => _highlights(c, words),
          _Step.name => _naming(c),
        },
      ],
    );
  }

  // ── Which stories? ─────────────────────────────────────────────────────────

  List<Widget> _stories(AzamanColors c, TextStyle words) {
    final feed = ref.watch(storyFeedProvider);
    final me = int.tryParse(
      '${ref.watch(authProvider.select((a) => a.user?.id))}',
    );
    final mine = [
      for (final group in feed.valueOrNull ?? const <StoryGroup>[])
        if (group.authorId == me)
          for (final story in group.stories)
            if (story.pending == null && story.linkedBizId == null) story,
    ];
    if (mine.isEmpty) {
      if (feed.isLoading) return const [AzLoadingRows(rows: 2)];
      return [
        Text(
          feed.hasError
              ? 'Your stories could not be read.'
              : 'You have no story up right now. Post one, then keep it here '
                    'or from its own menu.',
          key: const ValueKey('keep-no-stories'),
          style: words,
        ),
        if (feed.hasError)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => ref.read(storyFeedProvider.notifier).load(),
              child: const Text('Try again'),
            ),
          ),
      ];
    }
    return [
      Wrap(
        spacing: AzSpace.md,
        runSpacing: AzSpace.md,
        children: [
          for (final (i, story) in mine.indexed)
            _StoryChoice(
              key: ValueKey('keep-story-${story.id}'),
              story: story,
              label: 'Story ${i + 1} of ${mine.length}',
              chosen: _chosen.contains(story.id),
              colors: c,
              onTap: () {
                AzamanHaptics.selection();
                setState(
                  () => _chosen.contains(story.id)
                      ? _chosen.remove(story.id)
                      : _chosen.add(story.id),
                );
              },
            ),
        ],
      ),
      const SizedBox(height: AzSpace.xl),
      AzamanButton(
        key: const ValueKey('keep-next'),
        label: 'Next',
        size: AzamanButtonSize.large,
        fullWidth: true,
        onPressed: _chosen.isEmpty
            ? null
            : () => setState(() => _step = _Step.name),
      ),
    ];
  }

  // ── Which highlight? ───────────────────────────────────────────────────────

  List<Widget> _highlights(AzamanColors c, TextStyle words) {
    final list = ref.watch(storyHighlightsProvider(null));
    return [
      _HighlightRow(
        key: const ValueKey('keep-new'),
        title: 'New highlight',
        cover: HighlightCover(
          size: 52,
          fill: c.softSurface,
          ink: c.textPrimary,
          icon: HugeIconsStroke.add01,
        ),
        colors: c,
        onTap: _asking != null
            ? null
            : () => setState(() {
                _problem = null;
                _step = _Step.name;
              }),
      ),
      if (list.valueOrNull case final rows?)
        for (final row in rows)
          _HighlightRow(
            key: ValueKey('keep-in-${row.id}'),
            title: row.title,
            line: switch (row.count) {
              0 => 'Nothing in it yet',
              1 => '1 story',
              final n => '$n stories',
            },
            cover: HighlightCover(
              size: 52,
              url: row.coverUrl,
              fill: c.softSurface,
              ink: c.textSecondary,
            ),
            colors: c,
            turning: _asking == row.id,
            onTap: _asking != null ? null : () => _addTo(row),
          )
      else if (list.isLoading)
        const AzLoadingRows(rows: 2, padding: EdgeInsets.zero)
      else ...[
        Text('Your other highlights could not be read.', style: words),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => ref.invalidate(storyHighlightsProvider(null)),
            child: const Text('Try again'),
          ),
        ),
      ],
    ];
  }

  // ── What is it called? ─────────────────────────────────────────────────────

  List<Widget> _naming(AzamanColors c) => [
    TextField(
      key: const ValueKey('keep-name'),
      controller: _name,
      autofocus: true,
      enabled: _asking == null,
      maxLength: kHighlightNameMaxLength,
      textCapitalization: TextCapitalization.sentences,
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => _create(),
      style: AzText.bodyL.copyWith(color: c.textPrimary),
      decoration: InputDecoration(
        hintText: 'Family, Work, Cape Coast…',
        hintStyle: TextStyle(color: c.textTertiary),
        counterText: '',
        filled: true,
        fillColor: c.softSurface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide.none,
        ),
      ),
    ),
    const SizedBox(height: AzSpace.lg),
    AzamanButton(
      key: const ValueKey('keep-create'),
      label: 'Keep it',
      size: AzamanButtonSize.large,
      fullWidth: true,
      isLoading: _asking != null,
      onPressed: _name.text.trim().isEmpty ? null : _create,
    ),
  ];
}

class _HighlightRow extends StatelessWidget {
  const _HighlightRow({
    super.key,
    required this.title,
    required this.cover,
    required this.colors,
    required this.onTap,
    this.line,
    this.turning = false,
  });

  final String title;
  final String? line;
  final Widget cover;
  final AzamanColors colors;
  final bool turning;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const EdgeInsets.symmetric(vertical: AzSpace.xs),
    leading: cover,
    title: Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AzText.bodyL.copyWith(
        color: colors.textPrimary,
        fontWeight: FontWeight.w600,
      ),
    ),
    subtitle: line == null
        ? null
        : Text(
            line!,
            style: AzText.bodyS.copyWith(color: colors.textSecondary),
          ),
    trailing: turning
        ? AzTurning(size: 20, color: colors.textSecondary, label: 'Adding')
        : null,
    onTap: onTap,
  );
}

class _StoryChoice extends StatelessWidget {
  const _StoryChoice({
    super.key,
    required this.story,
    required this.label,
    required this.chosen,
    required this.colors,
    required this.onTap,
  });

  final StoryItem story;
  final String label;
  final bool chosen;
  final AzamanColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: chosen,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: ScaleTap(
      onTap: onTap,
      child: Stack(
        children: [
          HighlightCover(
            size: 88,
            url: story.mediaUrl,
            fill: colors.softSurface,
            ink: colors.textSecondary,
            edge: chosen ? colors.textPrimary : null,
          ),
          if (chosen)
            Positioned(
              right: 6,
              bottom: 6,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colors.surface,
                ),
                child: Icon(
                  HugeIconsSolid.checkmarkCircle02,
                  size: 24,
                  color: colors.textPrimary,
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
