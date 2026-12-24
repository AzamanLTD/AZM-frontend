// =============================================================================
// STORAGE AND DATA — what the app keeps on this phone, a way to give the room
// back, and what it fetches on mobile data.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/data_use_provider.dart';
import 'package:azaman/screens/settings/settings_controls.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/phone_storage.dart';
import 'package:azaman/services/picture_cache.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class StorageScreen extends ConsumerStatefulWidget {
  const StorageScreen({super.key});

  @override
  ConsumerState<StorageScreen> createState() => _StorageScreenState();
}

class _StorageScreenState extends ConsumerState<StorageScreen> {
  bool _clearing = false;

  Future<void> _clear() async {
    setState(() => _clearing = true);
    String said;
    try {
      // The room it really freed, measured.
      said = clearedWords(await ref.read(clearSavedPicturesProvider)());
    } catch (e) {
      said = plainError(e, fallback: 'Could not clear the saved pictures.');
    }
    if (!mounted) return;
    ref.invalidate(phoneStorageProvider);
    setState(() => _clearing = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(said), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    final storage = ref.watch(phoneStorageProvider);
    final known = storage.hasError ? null : storage.valueOrNull;
    final nothing = known != null && known.pictures == 0;
    return SettingsPage(
      title: 'Storage and data',
      upper: (context, tone, look) => _Sizes(
        tone: tone,
        look: look,
        storage: known,
        failed: storage.hasError && !storage.isLoading,
        onRetry: () => ref.invalidate(phoneStorageProvider),
      ),
      lower: (context, tone, look) {
        final button = SettingsButton(
          look: look,
          label: known == null || nothing
              ? 'Clear'
              : 'Clear ${sizeWords(known.pictures)}',
          busy: _clearing,
          onTap: nothing ? null : _clear,
        );
        final stack = settingsStacks(context);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 4),
            SettingsCard(
              tone: tone,
              dividers: false,
              children: [
                SettingsRow(
                  look: look,
                  icon: HugeIconsStroke.clean,
                  title: 'Clear saved pictures',
                  subtitle: nothing
                      ? 'There are none on this phone.'
                      : 'They load again when you open them. Your chats stay.',
                  trailing: stack ? null : button,
                ),
                if (stack)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                    child: button,
                  ),
              ],
            ),
            SettingsGroupTitle('Mobile data', look: look),
            SettingsCard(
              tone: tone,
              children: [
                SettingsSwitchRow(
                  key: const ValueKey('storage-less-data'),
                  look: look,
                  tone: tone,
                  icon: HugeIconsStroke.cellularNetwork,
                  title: 'Use less data',
                  subtitle: 'Smaller pictures, and videos wait for a tap',
                  value: ref.watch(useLessDataProvider),
                  onChanged: ref.read(useLessDataProvider.notifier).set,
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SettingsControlTitle(
                      'Pictures in chats',
                      subtitle: switch (ref.watch(chatPicturesProvider)) {
                        ChatPictures.always => 'They load on their own.',
                        ChatPictures.wifiOnly =>
                          'On mobile data, tap a picture to load it.',
                        ChatPictures.off => 'Tap a picture to load it.',
                      },
                      look: look,
                    ),
                    SettingsSegments<ChatPictures>(
                      key: const ValueKey('storage-chat-pictures'),
                      look: look,
                      name: 'Pictures in chats',
                      choices: [
                        for (final v in ChatPictures.values) (v, v.label),
                      ],
                      value: ref.watch(chatPicturesProvider),
                      onChanged: ref.read(chatPicturesProvider.notifier).set,
                    ),
                  ],
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _Sizes extends StatelessWidget {
  const _Sizes({
    required this.tone,
    required this.look,
    required this.storage,
    required this.failed,
    required this.onRetry,
  });

  final AzTwoTone tone;
  final SettingsLook look;
  final PhoneStorage? storage;
  final bool failed;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final ink = tone.upper.textPrimary;
    final s = storage;
    if (failed) {
      return Row(
        children: [
          Expanded(
            child: Text(
              'We could not measure what is on this phone.',
              style: TextStyle(color: ink, fontSize: 14.5, height: 1.35),
            ),
          ),
          const SizedBox(width: 10),
          SettingsButton(
            look: look,
            label: 'Try again',
            fill: tone.chipFill,
            ink: ink,
            onTap: onRetry,
          ),
        ],
      );
    }
    final parts = s == null
        ? const <(String, int, double)>[]
        : [
            ('Chat pictures', s.chat, 1.0),
            ('Stories', s.stories, 0.6),
            ('Other', s.other, 0.3),
          ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          s == null ? 'Measuring…' : '${sizeWords(s.total)} on this phone',
          style: TextStyle(
            color: ink,
            fontSize: 22,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 12),
        ExcludeSemantics(
          child: ClipRSuperellipse(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              height: 16,
              child: s == null || s.total == 0
                  ? ColoredBox(
                      color: tone.chipFill,
                      child: const SizedBox.expand(),
                    )
                  : Row(
                      children: [
                        for (final (_, size, strength) in parts)
                          if (size > 0)
                            Expanded(
                              // Never too thin to be seen.
                              flex: (size * 1000 ~/ s.total).clamp(12, 1000),
                              child: ColoredBox(
                                color: ink.withValues(alpha: strength),
                                child: const SizedBox.expand(),
                              ),
                            ),
                      ],
                    ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 16,
          runSpacing: 6,
          children: [
            for (final (name, size, strength) in parts)
              MergeSemantics(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: ink.withValues(alpha: strength),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(
                        '$name ${sizeWords(size)}',
                        style: TextStyle(
                          color: tone.upper.textSecondary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}
