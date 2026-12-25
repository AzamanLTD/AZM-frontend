import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/azaman_id/azaman_id_repository.dart';
import 'package:azaman/providers/presence_preferences_provider.dart';
import 'package:azaman/safety/blocked_people.dart';
import 'package:azaman/screens/settings/settings_destination.dart';
import 'package:azaman/screens/settings/settings_kit.dart';

/// Who can find the person, and who cannot reach them.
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

  @override
  Widget build(BuildContext context) {
    final card = ref.watch(azamanIdProvider);
    final findable = _findable ?? card.valueOrNull?.discoverable;
    final blocked = ref.watch(blockedPeopleProvider);
    final failed = _failed;

    return SettingsPage(
      title: 'Privacy',
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
                  onChanged: _setFindable,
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
        ],
      ),
    );
  }
}
