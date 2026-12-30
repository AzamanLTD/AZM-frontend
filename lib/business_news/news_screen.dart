// lib/business_news/news_screen.dart
// =============================================================================
// NEWS TO FOLLOWERS: how many want it, how many may still go out this week, and
// what went out. Writing one is a question on its own page, and so is showing a
// picture for a day among their stories.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_news/day_data.dart';
import 'package:azaman/business_news/day_pictures.dart';
import 'package:azaman/business_news/day_step.dart';
import 'package:azaman/business_news/news_data.dart';
import 'package:azaman/business_news/news_step.dart';
import 'package:azaman/business_news/stay_event_editor.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:azaman/business_place/place_data.dart' show dayWords;
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class NewsScreen extends ConsumerWidget {
  const NewsScreen({
    super.key,
    required this.businessId,
    this.eventEntry = false,
  });

  final String businessId;

  /// Work can open just the door desk, even for staff who also run News.
  final bool eventEntry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(handsProvider(businessId));
    final hands = access.valueOrNull;
    final canPost = mayPublishStayEvent(access.asData?.value);
    final canAdmit =
        !access.isLoading &&
        !access.hasError &&
        mayAdmitStayEvent(access.asData?.value);
    final account = canPost || canAdmit || eventEntry
        ? ref.watch(authProvider.select((s) => s.user?.id))
        : null;
    if (canPost || canAdmit || eventEntry) {
      ref.listen(
        authProvider.select((s) => s.user?.id),
        (_, __) => ref.invalidate(handsProvider(businessId)),
      );
    }
    Widget events(AzTwoTone tone, SettingsLook look) => StayEventEditor(
      key: ValueKey((account, businessId, canPost, canAdmit, eventEntry)),
      entryOnly: eventEntry,
      id: businessId,
      tone: tone,
      look: look,
    );
    if (hands == null) {
      return SettingsPage(
        title: eventEntry ? 'Event entry' : 'News',
        lower: (context, tone, look) => access.hasError
            ? SettingsProblem(
                tone: tone,
                text: plainError(access.error!),
                onRetry: () => ref.invalidate(handsProvider(businessId)),
              )
            : const Center(child: AzTurning(size: 26)),
      );
    }
    if (eventEntry) {
      return SettingsPage(
        title: 'Event entry',
        lower: (context, tone, look) {
          if (access.isLoading) return const Center(child: AzTurning(size: 26));
          if (!canAdmit || account == null || account.isEmpty) {
            return SettingsNote(
              'You need permission to admit guests at this hotel.',
              look: look,
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (hands.businessName.isNotEmpty)
                SettingsGroupTitle(hands.businessName, look: look),
              events(tone, look),
            ],
          );
        },
      );
    }
    if (!maySeeNews(hands)) {
      if (canPost) {
        return SettingsPage(
          title: 'Events',
          lower: (context, tone, look) => events(tone, look),
        );
      }
      return SettingsPage(
        title: 'News',
        lower: (context, tone, look) => Padding(
          padding: const EdgeInsets.only(top: 16),
          child: SettingsNote(
            'You do not look after the news here. Ask the owner.',
            look: look,
          ),
        ),
      );
    }
    final read = ref.watch(newsDeskProvider(businessId));
    final desk = read.valueOrNull;
    Future<void> refresh() async {
      ref.invalidate(handsProvider(businessId));
      ref.invalidate(newsDeskProvider(businessId));
      ref.invalidate(dayPicturesProvider(businessId));
      try {
        await ref.read(newsDeskProvider(businessId).future);
      } catch (_) {
        // The page says it.
      }
    }

    return SettingsPage(
      title: 'News',
      scrollKey: const PageStorageKey('business-news'),
      onRefresh: refresh,
      upper: desk == null
          ? null
          : (context, tone, look) => _Readers(tone: tone, desk: desk),
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 14),
          if (canPost) events(tone, look),
          ...read.when(
            skipLoadingOnRefresh: true,
            skipError: true,
            loading: () => const [
              Padding(
                padding: EdgeInsets.symmetric(vertical: 60),
                child: Center(child: AzTurning(size: 26)),
              ),
            ],
            error: (e, _) => [
              SettingsProblem(
                tone: tone,
                text: plainError(e),
                onRetry: refresh,
              ),
            ],
            data: (desk) => [
              if (maySendNews(hands)) ...[
                SettingsButton(
                  key: const ValueKey('news-write'),
                  look: look,
                  solid: true,
                  icon: HugeIconsStroke.megaphone01,
                  label: 'Write news',
                  onTap: desk.full || desk.wanted == 0
                      ? null
                      : () => pushWithVerticalTransition<bool>(
                          context,
                          WriteNewsStep(
                            businessId: businessId,
                            name: hands.businessName,
                            desk: desk,
                          ),
                        ),
                ),
                const SizedBox(height: 10),
              ],
              SettingsNote(_mayGoOut(desk), look: look),
              if (mayShowDay(hands)) ...[
                const SizedBox(height: 12),
                SettingsButton(
                  key: const ValueKey('day-new'),
                  look: look,
                  icon: HugeIconsStroke.image01,
                  label: 'Show a picture for a day',
                  onTap: () => pushWithVerticalTransition<bool>(
                    context,
                    ShowDayStep(
                      businessId: businessId,
                      name: hands.businessName,
                    ),
                  ),
                ),
                DayPictures(businessId: businessId, tone: tone, look: look),
              ],
              if (desk.sent.isNotEmpty) ...[
                SettingsGroupTitle('What you sent', look: look),
                for (final one in desk.sent)
                  _Sent(
                    key: ValueKey('news-${one.id}'),
                    tone: tone,
                    look: look,
                    one: one,
                  ),
              ],
            ],
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  String _mayGoOut(NewsDesk desk) {
    if (desk.wanted == 0) {
      return desk.followers == 0
          ? 'Nobody follows you yet. People follow from your page in Azaman.'
          : 'None of your followers wants news now. They still follow you.';
    }
    final next = desk.nextAt;
    if (desk.full) {
      return next == null
          ? 'You sent all the news of this week.'
          : 'You sent all the news of this week. The next one can go on '
                '${dayWords(next)}.';
    }
    return switch ((desk.left, desk.perWeek)) {
      (final int left, final int all) =>
        '$left of $all left this week. Say only what is worth a message: '
            'people can stop the news of one shop.',
      _ =>
        'Say only what is worth a message: people can stop the news of one '
            'shop.',
    };
  }
}

class _Readers extends StatelessWidget {
  const _Readers({required this.tone, required this.desk});

  final AzTwoTone tone;
  final NewsDesk desk;

  @override
  Widget build(BuildContext context) {
    final wanted = desk.wanted ?? desk.followers;
    if (wanted == null) return const SizedBox(width: double.infinity);
    final quiet = [
      if (desk.wanted != null &&
          desk.followers != null &&
          desk.followers! > desk.wanted!)
        '${people(desk.followers!)} follow you',
      if ((desk.newOnes ?? 0) > 0) '${desk.newOnes} new this month',
    ].join(', ');
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$wanted',
            key: const ValueKey('news-readers'),
            style: TextStyle(
              color: tone.upper.textPrimary,
              fontSize: 34,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.8,
            ),
          ),
          Text(
            wanted == 1 ? 'person gets your news' : 'people get your news',
            style: TextStyle(
              color: tone.upper.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (quiet.isNotEmpty)
            Text(
              quiet,
              style: TextStyle(color: tone.upper.textSecondary, fontSize: 13.5),
            ),
        ],
      ),
    );
  }
}

class _Sent extends StatelessWidget {
  const _Sent({
    super.key,
    required this.tone,
    required this.look,
    required this.one,
  });

  final AzTwoTone tone;
  final SettingsLook look;
  final SentNews one;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: MergeSemantics(
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: tone.lowerCard,
          shape: settingsShape(24),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (one.title case final title?)
                Text(
                  title,
                  style: TextStyle(
                    color: look.ink,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              Text(
                one.words,
                style: TextStyle(color: look.ink, fontSize: 15, height: 1.4),
              ),
              const SizedBox(height: 6),
              Text(
                [
                  if (one.to != null) 'To ${people(one.to!)}',
                  if (one.at != null) dayWords(one.at!),
                ].join(', '),
                style: TextStyle(color: look.quietInk, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
