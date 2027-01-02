import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/settings/choices/notification_choices.dart';
import 'package:azaman/screens/settings/choices/server_choices.dart';
import 'package:azaman/screens/settings/kept_chats.dart';
import 'package:azaman/screens/settings/kept_chats_screen.dart';
import 'package:azaman/screens/settings/settings_controls.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/screens/settings/settings_upper.dart';
import 'package:azaman/services/connectivity_service.dart';
import 'package:azaman/services/phone_notices.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// What may reach this phone, and when.
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen>
    with WidgetsBindingObserver {
  /// The phone's settings did not open when asked.
  bool _didNotOpen = false;
  bool _alertFailed = false;
  Future<void> _testAlert() async {
    final posted = await tryBackgroundAlert();
    if (!mounted) return;
    ref.invalidate(backgroundToneProvider);
    setState(() => _alertFailed = !posted);
  }

  Future<void> _openAlert() async {
    if (!await openAlertChannel() && mounted) await _openPhoneSettings();
  }

  /// The person went to the phone's settings, or was asked, from here.
  bool _sentAway = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) readKeptChats(ref);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The answer may have changed in the phone's own settings.
    if (state == AppLifecycleState.resumed) unawaited(_lookAgain());
  }

  Future<void> _lookAgain() async {
    ref.invalidate(backgroundToneProvider);
    ref.invalidate(phoneTimeZoneProvider);
    ref.invalidate(phoneNoticesProvider);
    final now = await ref.read(phoneNoticesProvider.future);
    if (!mounted) return;
    if (_sentAway && now == PhoneNotices.allowed) {
      _sentAway = false;
      unawaited(ref.read(startNoticesProvider)());
    }
  }

  Future<void> _openPhoneSettings() async {
    _sentAway = true;
    final opened = await ref.read(phoneNoticesDoorProvider).openSettings();
    if (mounted) setState(() => _didNotOpen = !opened);
  }

  Future<void> _ask() async {
    _sentAway = true;
    await ref.read(phoneNoticesDoorProvider).ask();
    if (mounted) await _lookAgain();
  }

  Future<void> _pickTimes(NotificationChoices choices) async {
    final picked = await AzamanSheet.showWhisper<QuietTimes>(
      context,
      builder: (_) => _TimesSheet(times: choices.times),
    );
    if (picked == null || !mounted) return;
    final zone = ref.read(phoneTimeZoneProvider).valueOrNull;
    // The same hours are still a change when they now mean the time here.
    if (picked == choices.times && (zone == null || zone == choices.timeZone)) {
      return;
    }
    unawaited(_saveTimes(picked));
  }

  Future<void> _saveTimes(QuietTimes times) => ref
      .read(notificationChoicesProvider.notifier)
      .setTimes(times, timeZone: ref.read(phoneTimeZoneProvider).valueOrNull);

  Future<void> _saveQuiet(bool on) => ref
      .read(notificationChoicesProvider.notifier)
      .setQuiet(on, timeZone: ref.read(phoneTimeZoneProvider).valueOrNull);

  @override
  Widget build(BuildContext context) {
    final phone = ref.watch(phoneNoticesProvider);
    final toneLabel = phone.valueOrNull == PhoneNotices.allowed
        ? ref.watch(backgroundToneProvider).valueOrNull
        : null;
    final state = ref.watch(notificationChoicesProvider);
    final online = ref.watch(isOnlineProvider);
    final choices = state.value;
    ref.watch(phoneTimeZoneProvider);

    return SettingsPage(
      title: 'Notifications',
      upper: (context, tone, look) =>
          _upper(tone, look, phone.valueOrNull, phone.isLoading, state, online),
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsOffline(tone: tone, look: look),
          if (choices != null) ...[
            SettingsGroupTitle('Tell me about', look: look),
            _kinds(tone, look, state, choices, online),
            if (!choices.push)
              SettingsNote(
                'Notifications are off, so only Security reaches you.',
                look: look,
              ),
            SettingsGroupTitle('Quiet hours', look: look),
            _quiet(tone, look, state, choices, online),
            const SizedBox(height: 12),
          ] else if (state.failed) ...[
            SettingsProblem(
              tone: tone,
              text: 'Your choices are still kept.',
              onRetry: ref.read(notificationChoicesProvider.notifier).reload,
            ),
            const SizedBox(height: 12),
          ] else if (state.loading)
            SettingsNote('Reading your choices…', look: look),
          if (toneLabel != null) ...[
            SettingsGroupTitle('On this phone', look: look),
            SettingsCard(
              tone: tone,
              children: [
                SettingsRow(
                  look: look,
                  icon: HugeIconsStroke.volumeHigh,
                  title: 'Notification sound',
                  subtitle: toneLabel,
                  onTap: _openAlert,
                ),
                SettingsRow(
                  look: look,
                  icon: HugeIconsStroke.notification01,
                  title: 'Test notification',
                  subtitle: _alertFailed
                      ? 'Could not post. Check Notification sound above.'
                      : 'Uses the same channel as background alerts',
                  onTap: _testAlert,
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          _muted(tone, look),
        ],
      ),
    );
  }

  Widget _upper(
    AzTwoTone tone,
    SettingsLook look,
    PhoneNotices? phone,
    bool looking,
    Choices<NotificationChoices> state,
    bool online,
  ) {
    final notifier = ref.read(notificationChoicesProvider.notifier);
    const push = NotificationChoicesNotifier.push;
    if (phone == PhoneNotices.blocked || phone == PhoneNotices.notAsked) {
      final blocked = phone == PhoneNotices.blocked;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsUpperCard(
            key: const ValueKey('notifications-phone'),
            tone: tone,
            look: look,
            icon: HugeIconsStroke.notificationOff01,
            title: blocked
                ? 'Your phone is blocking Azaman'
                : 'Your phone has not allowed Azaman yet',
            second: 'No notification can reach you',
          ),
          const SizedBox(height: 10),
          SettingsButton(
            look: look,
            solid: true,
            label: blocked ? 'Open phone settings' : 'Allow notifications',
            onTap: blocked ? _openPhoneSettings : _ask,
          ),
          if (_didNotOpen)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                'Your phone did not open its settings. Open them yourself, '
                'then Apps, Azaman, Notifications.',
                style: TextStyle(
                  color: tone.upper.textSecondary,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
            ),
        ],
      );
    }
    final failed = state.notSaved[push];
    return SettingsUpperCard(
      key: const ValueKey('notifications-push'),
      tone: tone,
      look: look,
      icon: HugeIconsStroke.notification01,
      title: 'Notifications',
      second: phone == PhoneNotices.allowed
          ? 'Allowed on this phone'
          : looking
          ? 'Asking your phone…'
          : 'Your phone did not say if they are allowed',
      good: phone == PhoneNotices.allowed,
      value: state.value?.push,
      saving: state.saving.containsKey(push),
      problem: state.switchProblem(push),
      onChanged: online ? notifier.setPush : null,
      onRetry: failed == null || !online
          ? null
          : () => notifier.setPush(failed.choice as bool),
    );
  }

  Widget _kinds(
    AzTwoTone tone,
    SettingsLook look,
    Choices<NotificationChoices> state,
    NotificationChoices choices,
    bool online,
  ) {
    final notifier = ref.read(notificationChoicesProvider.notifier);
    // With notifications off these have nothing to do.
    final can = online && choices.push;
    const words = NotificationChoicesNotifier.messageText;
    final wordsFailed = state.notSaved[words];
    return SettingsCard(
      tone: tone,
      children: [
        for (final MapEntry(key: kind, value: on) in choices.kinds.entries) ...[
          SettingsSwitchRow(
            key: ValueKey('notifications-${kind.name}'),
            look: look,
            tone: tone,
            icon: kind.icon,
            title: kind.title,
            value: on,
            saving: state.saving.containsKey(kind.name),
            problem: state.switchProblem(kind.name),
            onChanged: can ? (to) => notifier.setKind(kind, to) : null,
            onRetry: !can || state.notSaved[kind.name] == null
                ? null
                : () => notifier.setKind(
                    kind,
                    state.notSaved[kind.name]!.choice as bool,
                  ),
          ),
          if (kind == NoticeKind.messages && on)
            if (choices.messageText case final shown?)
              SettingsSwitchRow(
                key: const ValueKey('notifications-messageText'),
                look: look,
                tone: tone,
                icon: HugeIconsStroke.view,
                title: 'Show message text',
                subtitle: shown
                    ? 'Anybody who sees your phone can read it'
                    : 'Only who wrote is shown',
                value: shown,
                saving: state.saving.containsKey(words),
                problem: state.switchProblem(words),
                onChanged: can ? notifier.setMessageText : null,
                onRetry: wordsFailed == null || !can
                    ? null
                    : () => notifier.setMessageText(wordsFailed.choice as bool),
              ),
        ],
        SettingsRow(
          look: look,
          icon: HugeIconsStroke.shield01,
          title: 'Security',
          subtitle: 'New sign-ins and password changes',
          value: 'Always on',
        ),
      ],
    );
  }

  Widget _quiet(
    AzTwoTone tone,
    SettingsLook look,
    Choices<NotificationChoices> state,
    NotificationChoices choices,
    bool online,
  ) {
    const quiet = NotificationChoicesNotifier.quiet;
    const times = NotificationChoicesNotifier.times;
    final failed = state.notSaved[quiet];
    final failedTimes = state.notSaved[times];
    final can = online && choices.push;
    final zone = ref.read(phoneTimeZoneProvider).valueOrNull;
    final kept = choices.timeZone;
    return SettingsCard(
      tone: tone,
      children: [
        SettingsSwitchRow(
          key: const ValueKey('notifications-quiet'),
          look: look,
          tone: tone,
          icon: HugeIconsStroke.moon02,
          title: 'Quiet hours',
          subtitle: _throughWords(choices.letThrough),
          value: choices.quiet,
          saving: state.saving.containsKey(quiet),
          problem: state.switchProblem(quiet),
          onChanged: can ? _saveQuiet : null,
          onRetry: failed == null || !can
              ? null
              : () => _saveQuiet(failed.choice as bool),
        ),
        if (choices.quiet)
          SettingsChoiceRow(
            key: const ValueKey('notifications-times'),
            look: look,
            icon: HugeIconsStroke.clock01,
            title: 'Between',
            // The hours are counted where the phone was when they were saved.
            subtitle: zone != null && kept != null && zone != kept
                ? 'In ${kept.split('/').last.replaceAll('_', ' ')} time. '
                      'Pick them again to use the time here.'
                : null,
            value: timesWords(choices.times),
            saving: state.saving.containsKey(times),
            problem: state.problem(
              times,
              'between ${timesWords(choices.times)}',
            ),
            onRetry: failedTimes == null || !can
                ? null
                : () => _saveTimes(failedTimes.choice as QuietTimes),
            onTap: can ? () => _pickTimes(choices) : null,
          ),
      ],
    );
  }

  /// What quiet hours never hold back, and what an older page let through.
  static String _throughWords(Set<NoticeKind> also) {
    if (also.isEmpty) {
      return 'Security and orders on their way still come through';
    }
    final names = [
      'Security',
      'orders on their way',
      for (final kind in also) kind.title.toLowerCase(),
    ];
    return '${names.sublist(0, names.length - 1).join(', ')} and '
        '${names.last} still come through';
  }

  Widget _muted(AzTwoTone tone, SettingsLook look) {
    final kept = ref.watch(keptChatsProvider);
    final muted = kept.muted;
    return SettingsCard(
      tone: tone,
      children: [
        if (muted == null && kept.failed)
          SettingsRow(
            look: look,
            icon: HugeIconsStroke.notificationOff01,
            title: 'Muted chats',
            subtitle: 'We could not load this',
            trailing: SettingsButton(
              look: look,
              label: 'Try again',
              onTap: () => readKeptChats(ref),
            ),
          )
        else
          SettingsRow(
            look: look,
            icon: HugeIconsStroke.notificationOff01,
            title: 'Muted chats',
            value: muted == null ? '—' : '${muted.length}',
            onTap: () => pushWithVerticalTransition(
              context,
              const KeptChatsScreen.muted(),
            ),
          ),
      ],
    );
  }
}

/// From and until, kept together: neither is saved without the other.
class _TimesSheet extends ConsumerStatefulWidget {
  const _TimesSheet({required this.times});

  final QuietTimes times;

  @override
  ConsumerState<_TimesSheet> createState() => _TimesSheetState();
}

class _TimesSheetState extends ConsumerState<_TimesSheet> {
  late QuietTimes _times = widget.times;

  Future<void> _pick({required bool from}) async {
    final parts = (from ? _times.from : _times.until).split(':');
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: int.tryParse(parts.first) ?? 22,
        minute: int.tryParse(parts.last) ?? 0,
      ),
      helpText: from ? 'Quiet from' : 'Quiet until',
    );
    if (picked == null || !mounted) return;
    String two(int n) => '$n'.padLeft(2, '0');
    final time = '${two(picked.hour)}:${two(picked.minute)}';
    setState(
      () => _times = from
          ? (from: time, until: _times.until)
          : (from: _times.from, until: time),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final tone = AzTwoTone.of(ref.watch(themeProvider));
    final look = SettingsLook.of(tone);
    final same = _times.from == _times.until;
    Widget time(String title, String value, {required bool from}) => Material(
      type: MaterialType.transparency,
      child: MergeSemantics(
        child: Semantics(
          button: true,
          child: ListTile(
            minTileHeight: 56,
            title: Text(title, style: TextStyle(color: colors.textPrimary)),
            trailing: Text(
              clockWords(value),
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            onTap: () => _pick(from: from),
          ),
        ),
      ),
    );
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          time('Quiet from', _times.from, from: true),
          time('Quiet until', _times.until, from: false),
          if (same)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  'Pick two different times.',
                  style: TextStyle(color: colors.textPrimary, fontSize: 13),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: SettingsButton(
              look: look,
              solid: true,
              label: 'Save',
              onTap: same ? null : () => Navigator.pop(context, _times),
            ),
          ),
        ],
      ),
    );
  }
}
