import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/screens/settings/settings_destination.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// Opens the search. Not a text field itself, so the page keeps one scroll.
class SettingsSearchBar extends StatelessWidget {
  const SettingsSearchBar({super.key, required this.tone});

  final AzTwoTone tone;

  @override
  Widget build(BuildContext context) {
    final look = SettingsLook.of(tone);
    void open() {
      AzamanHaptics.nav();
      AzamanSheet.showPanel<void>(
        context,
        builder: (sheet, controller) => _SearchSheet(
          tone: tone,
          controller: controller,
          pageContext: context,
        ),
      );
    }

    return Semantics(
      button: true,
      label: 'Search settings',
      excludeSemantics: true,
      onTap: open,
      child: Material(
        color: tone.chipFill,
        shape: settingsShape(24),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey('settings-search'),
          onTap: open,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Icon(
                    HugeIconsStroke.search01,
                    color: look.upperQuietInk,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Search settings',
                      style: TextStyle(
                        color: look.upperQuietInk,
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SearchSheet extends ConsumerStatefulWidget {
  const _SearchSheet({
    required this.tone,
    required this.controller,
    required this.pageContext,
  });

  final AzTwoTone tone;
  final ScrollController controller;
  final BuildContext pageContext;

  @override
  ConsumerState<_SearchSheet> createState() => _SearchSheetState();
}

class _SearchSheetState extends ConsumerState<_SearchSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final colors = widget.tone.upper;
    final look = SettingsLook.of(widget.tone);
    final results = [
      for (final d in SettingsDestination.values)
        if (d.matches(_query) && ref.watch(settingsOfferedProvider(d))) d,
    ];
    return ListView(
      controller: widget.controller,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        TextField(
          key: const ValueKey('settings-search-field'),
          autofocus: true,
          onChanged: (v) => setState(() => _query = v),
          style: TextStyle(color: colors.textPrimary, fontSize: 16),
          cursorColor: colors.textPrimary,
          decoration: InputDecoration(
            hintText: 'Search settings',
            hintStyle: TextStyle(color: look.upperQuietInk),
            prefixIcon: Icon(
              HugeIconsStroke.search01,
              color: look.upperQuietInk,
              size: 20,
            ),
            filled: true,
            fillColor: widget.tone.chipFill,
            contentPadding: const EdgeInsets.symmetric(vertical: 14),
            border: const OutlineInputBorder(
              borderRadius: BorderRadius.all(Radius.circular(24)),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (results.isEmpty)
          Padding(
            padding: const EdgeInsets.all(20),
            child: Text(
              'No settings match that.',
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.textSecondary, fontSize: 14),
            ),
          )
        else
          for (final d in results)
            ListTile(
              key: ValueKey('settings-result-${d.name}'),
              minVerticalPadding: 12,
              leading: Icon(d.icon, color: colors.textPrimary, size: 22),
              title: Text(
                d.title,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: (d.page ?? d.subtitle) == null
                  ? null
                  : Text(
                      d.page == null ? d.subtitle! : 'In ${d.page}',
                      style: TextStyle(color: colors.textSecondary),
                    ),
              onTap: () {
                Navigator.of(context).pop();
                d.open(widget.pageContext);
              },
            ),
      ],
    );
  }
}
