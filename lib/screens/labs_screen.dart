// =============================================================================
// AZAMAN — SETTINGS > LABS
//
// Lists every lab flag with its name, description and an on/off switch.
// Everything here is local to this phone. A flag the server controls shows
// "Set by Azaman" and cannot be flipped. While the saved choices are still
// being read, every row shows "—" and the switches are disabled, so the
// screen never claims a state it does not know.
//
// Nothing on this screen touches money. See `lib/labs/lab_flags.dart`.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/labs/lab_flags.dart';
import 'package:azaman/labs/labs_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/pouch_preview_screen.dart';
import 'package:azaman/widgets/az_toggle.dart';
import 'package:hugeicons_pro/hugeicons.dart';

class LabsScreen extends ConsumerWidget {
  const LabsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final labs = ref.watch(labsProvider);
    final flags = visibleLabFlags;

    return Scaffold(
      backgroundColor: Colors.transparent,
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
          'Labs',
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
            child: Text(
              'Early features that are still being built. They are off by '
              'default and may change or disappear. None of them can change '
              'how your money moves.',
              style: TextStyle(
                color: colors.textTertiary,
                fontSize: 13,
                height: 1.4,
              ),
            ),
          ),
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(18),
              border: colors.isDark
                  ? Border.all(color: colors.divider.withValues(alpha: 0.45))
                  : null,
            ),
            child: Column(
              children: [
                for (var i = 0; i < flags.length; i++) ...[
                  if (i > 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Divider(
                        height: 1,
                        thickness: 0.5,
                        color: colors.divider.withValues(alpha: 0.45),
                      ),
                    ),
                  _LabRow(
                    flag: flags[i],
                    colors: colors,
                    labs: labs,
                    onChanged: (v) => ref
                        .read(labsProvider.notifier)
                        .setEnabled(flags[i].id, v),
                  ),
                ],
              ],
            ),
          ),
          if (labs.isEnabled(LabIds.newVisualEffects))
            Container(
              margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              decoration: BoxDecoration(
                color: colors.card,
                borderRadius: BorderRadius.circular(18),
                border: colors.isDark
                    ? Border.all(color: colors.divider.withValues(alpha: 0.45))
                    : null,
              ),
              child: Material(
                type: MaterialType.transparency,
                child: ListTile(
                  key: const ValueKey('lab-open-pouch-preview'),
                  title: Text(
                    'Pouch preview',
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    'The lit leather pouch you can tug. Shows no balance.',
                    style: TextStyle(color: colors.textTertiary, fontSize: 12),
                  ),
                  trailing: Icon(
                    HugeIconsStroke.arrowRight01,
                    color: colors.textTertiary,
                  ),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const PouchPreviewScreen(),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _LabRow extends StatelessWidget {
  const _LabRow({
    required this.flag,
    required this.colors,
    required this.labs,
    required this.onChanged,
  });

  final LabFlag flag;
  final AzamanColors colors;
  final LabsState labs;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final value = labs.resolved(flag.id); // null = unknown
    final serverControlled = labs.isServerControlled(flag.id);
    final canEdit = value != null && !serverControlled;

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 13, 12, 13),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    flag.name,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    flag.description,
                    style: TextStyle(
                      color: colors.textTertiary,
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                  if (serverControlled) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Set by Azaman',
                      style: TextStyle(
                        color: colors.accent,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            if (value == null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Text(
                  '—',
                  key: ValueKey('lab-unknown-${flag.id}'),
                  style: TextStyle(color: colors.textTertiary, fontSize: 18),
                ),
              )
            else
              Opacity(
                opacity: canEdit ? 1 : 0.5,
                child: IgnorePointer(
                  ignoring: !canEdit,
                  child: AzToggle(
                    key: ValueKey('lab-toggle-${flag.id}'),
                    value: value,
                    colors: colors,
                    semanticLabel: flag.name,
                    onChanged: onChanged,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
