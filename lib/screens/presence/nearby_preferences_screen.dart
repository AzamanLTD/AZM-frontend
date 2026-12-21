// lib/screens/presence/nearby_preferences_screen.dart
// =============================================================================
// AZAMAN — NEARBY PREFERENCES (Part 6.6 §E)
//
// Three switches, each independent, each defaulting OFF. Turning one on never
// turns another on. No permission is requested here: the copy explains what
// each does and the scan action stays explicit.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/presence_preferences_provider.dart';
import 'package:azaman/providers/nearby_presence_controller.dart';
import 'package:azaman/services/presence/presence_gateway.dart';
import 'package:azaman/providers/presence_session_controller.dart';

class NearbyPreferencesScreen extends ConsumerWidget {
  const NearbyPreferencesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(presencePreferencesProvider);
    final notifier = ref.read(presencePreferencesProvider.notifier);
    return Scaffold(
      appBar: AppBar(title: const Text('Nearby')),
      body: ListView(
        children: [
          SwitchListTile(
            value: prefs.nearbyDiscovery,
            onChanged: (value) async {
              if (!value) {
                ref.read(nearbyPresenceControllerProvider.notifier).cancel();
                await notifier.setNearbyDiscovery(false);
                if (context.mounted)
                  await ref
                      .read(presenceSessionControllerProvider.notifier)
                      .syncDiscoveryOff();
                return;
              }
              final status = ref.read(presenceStatusProvider).valueOrNull;
              if (!ref.read(presenceVisibleProvider) || status == null) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Store detection is currently unavailable.'),
                  ),
                );
                return;
              }
              final agreed = await showDialog<bool>(
                context: context,
                builder: (dialog) => AlertDialog(
                  title: const Text('Find stores using Bluetooth?'),
                  content: const Text(
                    'While Marketplace is open, Azaman can send nearby store device identifiers and signal strength bands to match registered branches. This does not check you in or share your profile with a store. Turn it off here anytime.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialog, false),
                      child: const Text('Not now'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(dialog, true),
                      child: const Text('Allow discovery'),
                    ),
                  ],
                ),
              );
              if (!context.mounted ||
                  agreed != true ||
                  !ref.read(presenceVisibleProvider))
                return;
              try {
                final gateway = ref.read(presenceApiGatewayProvider);
                final current = await gateway.fetchPreferences();
                if (!context.mounted || !ref.read(presenceVisibleProvider))
                  return;
                final saved = await gateway.savePreferences(
                  current.copyWith(
                    nearbyDiscovery: true,
                    consentVersion: status.consentVersion,
                  ),
                );
                if (!saved.allowsDiscovery(status.consentVersion))
                  throw StateError('Consent not recorded');
                if (context.mounted) await notifier.setNearbyDiscovery(true);
              } catch (_) {
                if (context.mounted)
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Could not enable discovery. Try again.'),
                    ),
                  );
              }
            },
            title: const Text('Discover stores near me'),
            subtitle: const Text(
              'Finds participating stores while Marketplace is open. '
              'Off by default.',
            ),
          ),
          SwitchListTile(
            value: prefs.presenceNotifications,
            onChanged: notifier.setPresenceNotifications,
            title: const Text('Nearby notifications'),
            subtitle: const Text('Separate from discovery. Off by default.'),
          ),
          SwitchListTile(
            value: prefs.personalisation,
            onChanged: notifier.setPersonalisation,
            title: const Text('Personalise from visits'),
            subtitle: const Text(
              'Separate from the two above. Off by default.',
            ),
          ),
        ],
      ),
    );
  }
}
