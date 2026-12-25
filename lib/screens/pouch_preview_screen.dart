// =============================================================================
// AZAMAN — POUCH PREVIEW (Labs)
//
// A place to see and tug the lit pouch. It is reachable only from
// Settings > Labs, and only while "New visual effects" is on. It shows no
// balance, no figure and no money action; the pouch is decoration.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/labs/lab_flags.dart';
import 'package:azaman/labs/labs_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/pouch/az_pouch.dart';
import 'package:hugeicons_pro/hugeicons.dart';

class PouchPreviewScreen extends ConsumerWidget {
  const PouchPreviewScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final on = ref.watch(labEnabledProvider(LabIds.newVisualEffects));

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        backgroundColor: colors.surface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        leading: IconButton(
          tooltip: 'Back',
          icon: Icon(HugeIconsStroke.arrowLeft01, color: colors.textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Pouch preview',
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: Center(
        child: on
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const AzPouch(key: ValueKey('pouch-preview')),
                  const SizedBox(height: 24),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Text(
                      'Pull the pouch down and let go. The light follows the '
                      'time of day and how you hold the phone. This is only a '
                      'picture; it shows no balance and moves no money.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: colors.textTertiary,
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              )
            : Text(
                'Turn on "New visual effects" in Labs to see this.',
                style: TextStyle(color: colors.textTertiary, fontSize: 13),
              ),
      ),
    );
  }
}
