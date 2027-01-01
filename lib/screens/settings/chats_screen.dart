import 'package:azaman/providers/hide_archive_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/data_use_provider.dart';
import 'package:azaman/safety/blocked_people.dart';
import 'package:azaman/screens/settings/choices/privacy_choices.dart';
import 'package:azaman/screens/settings/kept_chats.dart';
import 'package:azaman/screens/settings/kept_chats_screen.dart';
import 'package:azaman/screens/settings/settings_controls.dart';
import 'package:azaman/screens/settings/settings_destination.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_upper.dart';
import 'package:azaman/services/phone_storage.dart';
import 'package:azaman/widgets/nav_transitions.dart';

/// Chats put away or muted, how their pictures load, and the way to what other
/// pages hold about chats.
class ChatsScreen extends ConsumerStatefulWidget {
  const ChatsScreen({super.key});

  @override
  ConsumerState<ChatsScreen> createState() => _ChatsScreenState();
}

class _ChatsScreenState extends ConsumerState<ChatsScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      readKeptChats(ref);
      ref.read(blockedPeopleProvider.notifier).load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final kept = ref.watch(keptChatsProvider);
    final blocked = ref.watch(blockedPeopleProvider).people;
    final readMarks = ref.watch(privacyChoicesProvider).value?.readMarks;
    final storage = ref.watch(phoneStorageProvider).valueOrNull;
    return SettingsPage(
      title: 'Chats',
      upper: (context, tone, look) {
        final archived = SettingsTile(
          key: const ValueKey('chats-archived'),
          tone: tone,
          look: look,
          icon: HugeIconsStroke.archive02,
          label: 'Archived',
          count: kept.archived?.length,
          onTap: () => pushWithVerticalTransition(
            context,
            const KeptChatsScreen.archived(),
          ),
        );
        final muted = SettingsTile(
          key: const ValueKey('chats-muted'),
          tone: tone,
          look: look,
          icon: HugeIconsStroke.notificationOff01,
          label: 'Muted',
          count: kept.muted?.length,
          onTap: () => pushWithVerticalTransition(
            context,
            const KeptChatsScreen.muted(),
          ),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (settingsStacks(context)) ...[
              archived,
              const SizedBox(height: 10),
              muted,
            ] else
              Row(
                children: [
                  Expanded(child: archived),
                  const SizedBox(width: 10),
                  Expanded(child: muted),
                ],
              ),
            if (kept.failed) ...[
              const SizedBox(height: 10),
              SettingsButton(
                look: look,
                label: 'We could not count them. Try again',
                fill: tone.chipFill,
                ink: tone.upper.textPrimary,
                onTap: () => readKeptChats(ref),
              ),
            ],
          ],
        );
      },
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsCard(
            tone: tone,
            children: [
              SettingsSwitchRow(
                key: const ValueKey('chats-hide-archive'),
                look: look,
                tone: tone,
                icon: HugeIconsStroke.archive02,
                title: 'Hide Archive',
                subtitle:
                    'In Personal, pull down with stories open to see archived chats. You can also open them here.',
                value: ref.watch(hideArchiveProvider),
                onChanged: ref.read(hideArchiveProvider.notifier).set,
              ),
              SettingsRow(
                look: look,
                icon: SettingsDestination.starred.icon,
                title: SettingsDestination.starred.title,
                subtitle: SettingsDestination.starred.subtitle,
                onTap: () => SettingsDestination.starred.open(context),
              ),
            ],
          ),
          SettingsGroupTitle('Pictures in chats', look: look),
          SettingsCard(
            tone: tone,
            dividers: false,
            children: [
              SettingsControlTitle(
                'Load them on their own',
                subtitle: 'Off means you tap each one to see it. Saves data.',
                look: look,
              ),
              SettingsSegments<ChatPictures>(
                key: const ValueKey('chats-pictures'),
                look: look,
                name: 'Load pictures on their own',
                choices: [for (final v in ChatPictures.values) (v, v.label)],
                value: ref.watch(chatPicturesProvider),
                onChanged: ref.read(chatPicturesProvider.notifier).set,
              ),
            ],
          ),
          SettingsGroupTitle('In Privacy', look: look),
          SettingsCard(
            tone: tone,
            children: [
              if (readMarks != null)
                SettingsRow(
                  look: look,
                  icon: SettingsDestination.readMarks.icon,
                  title: 'Read marks and last seen',
                  value: readMarks ? 'On' : 'Read marks off',
                  onTap: () => SettingsDestination.readMarks.open(context),
                ),
              SettingsRow(
                look: look,
                icon: SettingsDestination.blocked.icon,
                title: SettingsDestination.blocked.title,
                value: blocked == null ? '—' : '${blocked.length}',
                onTap: () => SettingsDestination.blocked.open(context),
              ),
            ],
          ),
          SettingsGroupTitle('In Storage and data', look: look),
          SettingsCard(
            tone: tone,
            children: [
              SettingsRow(
                look: look,
                icon: SettingsDestination.storage.icon,
                title: 'Space used by chats',
                value: storage == null ? '—' : sizeWords(storage.chat),
                onTap: () => SettingsDestination.storage.open(context),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
