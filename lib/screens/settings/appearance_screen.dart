import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/theme_picker_screen.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/sensory_preferences_section.dart';

/// How the app looks, moves and sounds.
class AppearanceScreen extends ConsumerWidget {
  const AppearanceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    return SettingsPage(
      title: 'Appearance',
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsCard(
            tone: tone,
            children: [
              SettingsRow(
                look: look,
                icon: HugeIconsStroke.paintBoard,
                title: 'Theme',
                value: ThemeProvider.getColors(theme.currentTheme).name,
                onTap: () => pushWithVerticalTransition(
                  context,
                  const ThemePickerScreen(),
                ),
              ),
            ],
          ),
          SettingsGroupTitle('Motion, sound and touch', look: look),
          SettingsCard(
            tone: tone,
            children: const [SensoryPreferencesSection(embedded: true)],
          ),
        ],
      ),
    );
  }
}
