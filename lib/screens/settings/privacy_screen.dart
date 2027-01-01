import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/marketplace/browse/store_interests.dart';

import 'package:azaman/azaman_id/azaman_id_repository.dart';
import 'package:azaman/providers/presence_preferences_provider.dart';
import 'package:azaman/safety/blocked_people.dart';
import 'package:azaman/screens/settings/choices/privacy_choices.dart';
import 'package:azaman/screens/settings/choices/server_choices.dart';
import 'package:azaman/screens/settings/privacy_preview.dart';
import 'package:azaman/screens/settings/settings_controls.dart';
import 'package:azaman/screens/settings/settings_destination.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/connectivity_service.dart';
import 'package:azaman/services/recommendation_feedback_service.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// Who can find the person, who can reach them, and what they see.
class PrivacyScreen extends ConsumerStatefulWidget {
  const PrivacyScreen({super.key});

  @override
  ConsumerState<PrivacyScreen> createState() => _PrivacyScreenState();
}

class _PrivacyScreenState extends ConsumerState<PrivacyScreen> {
  /// The server's last answer to a change made here.
  bool? _findable;
  bool _saving = false;

  /// The choice that did not go through, to try again.
  bool? _failed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(blockedPeopleProvider.notifier).load();
    });
  }

  Future<void> _setFindable(bool on) async {
    setState(() {
      _saving = true;
      _failed = null;
    });
    bool? answer;
    try {
      answer = await ref.read(azamanIdRepositoryProvider).setDiscoverable(on);
    } catch (_) {
      // Said on the row.
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (answer == null) {
        _failed = on;
      } else {
        _findable = answer;
      }
    });
  }

  Future<void> _choose(PrivacyChoice choice, String title, Who now) async {
    final picked = await pickSettingsChoice<Who>(
      context,
      title: title,
      choices: [for (final who in choice.options) (who, choice.words(who))],
      chosen: now,
    );
    if (picked == null || picked == now || !mounted) return;
    await ref.read(privacyChoicesProvider.notifier).choose(choice, picked);
  }

  /// A row that names who something is open to.
  Widget _who(
    SettingsLook look,
    Choices<PrivacyChoices> state,
    PrivacyChoice choice,
    SettingsDestination d, {
    required bool online,
  }) {
    final now = state.value![choice];
    final failed = state.notSaved[choice.name];
    return SettingsChoiceRow(
      key: ValueKey('privacy-${choice.name}'),
      look: look,
      icon: d.icon,
      title: d.title,
      value: choice.words(now),
      saving: state.saving.containsKey(choice.name),
      problem: state.problem(choice.name, choice.words(now)),
      onRetry: failed == null || !online
          ? null
          : () => ref
                .read(privacyChoicesProvider.notifier)
                .choose(choice, failed.choice as Who),
      onTap: online ? () => _choose(choice, d.title, now) : null,
    );
  }

  Widget _seen(
    AzTwoTone tone,
    SettingsLook look,
    Choices<PrivacyChoices> state, {
    required bool online,
  }) {
    const marks = PrivacyChoicesNotifier.readMarks;
    final notifier = ref.read(privacyChoicesProvider.notifier);
    final failed = state.notSaved[marks];
    return SettingsCard(
      tone: tone,
      children: [
        _who(
          look,
          state,
          PrivacyChoice.lastSeen,
          SettingsDestination.lastSeen,
          online: online,
        ),
        SettingsSwitchRow(
          key: const ValueKey('privacy-readMarks'),
          look: look,
          tone: tone,
          icon: SettingsDestination.readMarks.icon,
          title: SettingsDestination.readMarks.title,
          subtitle: SettingsDestination.readMarks.subtitle,
          value: state.value!.readMarks,
          saving: state.saving.containsKey(marks),
          problem: state.switchProblem(marks),
          onChanged: online ? notifier.setReadMarks : null,
          onRetry: failed == null || !online
              ? null
              : () => notifier.setReadMarks(failed.choice as bool),
        ),
        _who(
          look,
          state,
          PrivacyChoice.stories,
          SettingsDestination.storyViewers,
          online: online,
        ),
        if (state.value![PrivacyChoice.stories] != Who.nobody)
          SettingsRow(
            look: look,
            icon: SettingsDestination.closeFriends.icon,
            title: SettingsDestination.closeFriends.title,
            subtitle: SettingsDestination.closeFriends.subtitle,
            onTap: () => SettingsDestination.closeFriends.open(context),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(privacyChoicesProvider);
    final choices = state.value;
    final online = ref.watch(isOnlineProvider);
    final card = ref.watch(azamanIdProvider);
    final findable = _findable ?? card.valueOrNull?.discoverable;
    final blocked = ref.watch(blockedPeopleProvider);
    final failed = _failed;
    final member = ref.watch(storeInterestAccountProvider);
    final interests = ref.watch(storeInterestsProvider);
    final preferences = ref.read(storeInterestsProvider.notifier);

    return SettingsPage(
      title: 'Privacy',
      upper: choices == null
          ? null
          : (context, tone, look) =>
                PrivacyPreview(tone: tone, look: look, choices: choices),
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsOffline(tone: tone, look: look),
          SettingsGroupTitle('Finding you', look: look),
          SettingsCard(
            tone: tone,
            children: [
              if (findable == null && card.hasError)
                SettingsRow(
                  look: look,
                  icon: SettingsDestination.findByPhone.icon,
                  title: SettingsDestination.findByPhone.title,
                  subtitle: 'We could not load this',
                  trailing: SettingsButton(
                    look: look,
                    label: 'Try again',
                    onTap: () => ref.invalidate(azamanIdProvider),
                  ),
                )
              else
                SettingsSwitchRow(
                  key: const ValueKey('privacy-find-by-phone'),
                  look: look,
                  tone: tone,
                  icon: SettingsDestination.findByPhone.icon,
                  title: SettingsDestination.findByPhone.title,
                  subtitle: SettingsDestination.findByPhone.subtitle,
                  value: findable,
                  saving: _saving,
                  problem: failed == null
                      ? null
                      : 'Not saved. It is still ${failed ? 'off' : 'on'}.',
                  onRetry: failed == null ? null : () => _setFindable(failed),
                  onChanged: online ? _setFindable : null,
                ),
              if (ref.watch(nearbyShopsOfferedProvider))
                SettingsRow(
                  look: look,
                  icon: SettingsDestination.nearby.icon,
                  title: SettingsDestination.nearby.title,
                  subtitle: SettingsDestination.nearby.subtitle,
                  value: ref.watch(presencePreferencesProvider).nearbyDiscovery
                      ? 'On'
                      : 'Off',
                  onTap: () => SettingsDestination.nearby.open(context),
                ),
            ],
          ),
          SettingsGroupTitle('Reaching you', look: look),
          SettingsCard(
            tone: tone,
            children: [
              if (choices != null) ...[
                _who(
                  look,
                  state,
                  PrivacyChoice.friendRequests,
                  SettingsDestination.friendRequests,
                  online: online,
                ),
                _who(
                  look,
                  state,
                  PrivacyChoice.groupAdds,
                  SettingsDestination.groupAdds,
                  online: online,
                ),
              ],
              SettingsRow(
                look: look,
                icon: SettingsDestination.blocked.icon,
                title: SettingsDestination.blocked.title,
                // Never a 0 for a list that could not be read.
                value: blocked.people == null
                    ? '—'
                    : '${blocked.people!.length}',
                onTap: () => SettingsDestination.blocked.open(context),
              ),
            ],
          ),
          SettingsNote('Only friends can message you.', look: look),
          if (choices != null) ...[
            SettingsGroupTitle('What friends see', look: look),
            _seen(tone, look, state, online: online),
          ] else if (state.failed) ...[
            const SizedBox(height: 12),
            SettingsProblem(
              tone: tone,
              text: 'Your choices are still kept.',
              onRetry: ref.read(privacyChoicesProvider.notifier).reload,
            ),
          ],
          if (member != null) ...[
            SettingsGroupTitle('Marketplace', look: look),
            SettingsCard(
              tone: tone,
              children: [
                SettingsSwitchRow(
                  key: const ValueKey('store-suggestions'),
                  look: look,
                  tone: tone,
                  icon: HugeIconsStroke.shoppingBag01,
                  title: 'Personalised suggestions',
                  subtitle:
                      'Use Shop and Eat category counts on this device. Counts reset every 30 days or when you turn this off.',
                  value: interests.loading ? null : interests.enabled,
                  saving: interests.saving,
                  problem: interests.failed
                      ? 'Could not update this preference. Suggestions are paused.'
                      : null,
                  onChanged: preferences.setEnabled,
                ),
                _ResetRanking(
                  key: ValueKey(member),
                  member: member,
                  look: look,
                ),
                if (interests.enabled && interests.counts.isNotEmpty)
                  SettingsRow(
                    look: look,
                    icon: HugeIconsStroke.delete02,
                    title: 'Clear interests',
                    subtitle: 'Start fresh and keep suggestions on.',
                    onTap: interests.saving ? null : preferences.clear,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ResetRanking extends ConsumerStatefulWidget {
  const _ResetRanking({super.key, required this.member, required this.look});
  final String member;
  final SettingsLook look;

  @override
  ConsumerState<_ResetRanking> createState() => _ResetRankingState();
}

class _ResetRankingState extends ConsumerState<_ResetRanking> {
  bool busy = false;
  String? result;

  Future<void> reset() async {
    if (busy) return;
    final member = widget.member;
    bool current() =>
        mounted && ref.read(storeInterestAccountProvider) == member;
    setState(() {
      busy = true;
      result = null;
    });
    try {
      final approved = await AzamanConfirmSheet.show(
        context,
        title: 'Reset Show less choices?',
        message:
            'Stores you asked to see less often can appear in their usual place again on all your devices. Your saved stores and interests stay as they are.',
        confirmLabel: 'Reset choices',
        confirmKey: const Key('reset-ranking-confirm'),
      );
      if (approved != true || !current()) return;
      final removed = await ref
          .read(recommendationFeedbackServiceProvider)
          .resetShowLess(member);
      if (current()) {
        result = removed == 0
            ? 'No stores were marked Show less.'
            : 'Choices reset. Your next search will use the usual ranking.';
      }
    } catch (_) {
      if (current()) result = 'Could not confirm the reset. Tap to try again.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SettingsRow(
    key: const Key('reset-ranking'),
    look: widget.look,
    icon: HugeIconsStroke.refresh,
    title: 'Reset Show less choices',
    subtitle:
        result ?? 'Restore the usual search ranking for stores on all devices.',
    onTap: busy ? null : reset,
  );
}
