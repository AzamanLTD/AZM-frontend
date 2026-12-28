import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'work_guide.dart';

/// Only pass actions the current workplace has authorised. The first one is
/// the primary task and the next four are the most useful shortcuts.
class WorkAction {
  const WorkAction({
    required this.title,
    required this.icon,
    required this.onTap,
    required this.group,
    this.body,
    this.showDetail = false,
    this.tileKey,
  });
  final String title, group;
  final String? body;
  final bool showDetail;
  final IconData icon;
  final VoidCallback onTap;
  final Key? tileKey;
}

Color workVerticalTint(String vertical) => switch (vertical.toUpperCase()) {
  'EAT' || 'RESTAURANT' || 'FOOD_BEVERAGE' => const Color(0xffffb17b),
  'STAY' || 'HOTEL' || 'HOSPITALITY' => const Color(0xffa5dfce),
  'RIDE' || 'TRANSIT' || 'LOGISTICS' => const Color(0xffc6bffa),
  'FUEL' => const Color(0xffffda80),
  _ => const Color(0xffb7cafb),
};

class WorkDirectory extends StatefulWidget {
  const WorkDirectory({
    super.key,
    required this.colors,
    required this.vertical,
    required this.actions,
    this.guide,
    this.featured = true,
    this.compact = false,
  });
  final AzamanColors colors;
  final String vertical;
  final List<WorkAction> actions;
  final WorkGuideScope? guide;
  final bool featured, compact;
  @override
  State<WorkDirectory> createState() => _WorkDirectoryState();
}

class _WorkDirectoryState extends State<WorkDirectory> {
  String? query;
  bool expanded = false;
  AzamanColors get colors => widget.colors;
  Color get tint => workVerticalTint(widget.vertical);
  static const ink = Color(0xff142133);

  Widget tile(WorkAction a, {bool lead = false, Color? chip}) {
    final fg = lead ? Colors.white : colors.textPrimary;
    final mark = Container(
      width: lead ? 44 : 34,
      height: lead ? 44 : 34,
      decoration: BoxDecoration(
        color: chip ?? tint,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Icon(a.icon, color: ink, size: lead ? 24 : 20),
    );
    final name = Text(
      a.title,
      style: TextStyle(
        color: fg,
        fontSize: lead ? 18 : 15,
        fontWeight: FontWeight.w700,
      ),
    );
    final radius = BorderRadius.circular(lead ? 22 : 18);
    return Material(
      color: lead
          ? ink
          : colors.isDark
          ? colors.surface
          : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: colors.border),
      ),
      child: InkWell(
        key: a.tileKey,
        borderRadius: radius,
        onTap: () {
          FocusScope.of(context).unfocus();
          AzamanHaptics.nav();
          a.onTap();
        },
        child: Container(
          constraints: BoxConstraints(
            minHeight: lead
                ? 90
                : chip != null
                ? 94
                : 56,
          ),
          padding: EdgeInsets.all(lead ? 16 : 12),
          child: chip != null
              ? Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    mark,
                    const SizedBox(height: 8),
                    name,
                    if (a.showDetail && a.body != null)
                      Text(
                        a.body!,
                        style: TextStyle(
                          fontSize: 13,
                          color: colors.textSecondary,
                        ),
                      ),
                  ],
                )
              : Row(
                  children: [
                    if (lead) mark else Icon(a.icon, color: fg, size: 21),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          name,
                          if (a.body != null || lead) ...[
                            const SizedBox(height: 3),
                            Text(
                              a.body ?? a.group,
                              style: TextStyle(
                                fontSize: 13,
                                color: lead
                                    ? Colors.white70
                                    : colors.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    Icon(HugeIconsStroke.arrowRight01, color: fg, size: 19),
                  ],
                ),
        ),
      ),
    );
  }

  Widget heading(String text) => Text(
    text,
    style: TextStyle(
      color: colors.textPrimary,
      fontSize: 17,
      fontWeight: FontWeight.w800,
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (widget.actions.isEmpty) return const SizedBox.shrink();
    // Search the currently authorised actions, including those normally
    // behind All tools. Words may span the name, category and description.
    final terms = query?.trim().toLowerCase().split(RegExp(r'\s+'));
    final items = terms == null
        ? widget.actions
        : widget.actions.where((action) {
            final text = [
              action.title,
              action.group,
              ?action.body,
            ].join(' ').toLowerCase();
            return terms.every((word) => text.contains(word));
          }).toList();
    final feature = widget.featured && query == null;
    final quick = feature ? items.skip(1).take(4).toList() : <WorkAction>[];
    final groups = <String, List<WorkAction>>{};
    for (final item in items.skip(feature ? 1 + quick.length : 0)) {
      (groups[item.group] ??= []).add(item);
    }
    final searchButton = IconButton(
      tooltip: query == null ? 'Find a tool' : 'Close search',
      onPressed: () => setState(() => query = query == null ? '' : null),
      icon: Icon(
        query == null ? HugeIconsStroke.search01 : HugeIconsStroke.cancel01,
        color: colors.textPrimary,
      ),
    );
    final inlineSearch =
        quick.isNotEmpty && query == null && widget.actions.length > 4;
    final chips = [
      tint,
      const Color(0xffa5dfce),
      const Color(0xffc6bffa),
      const Color(0xffffda80),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.guide case final scope?
            when query == null &&
                scope.member.isNotEmpty &&
                scope.business.isNotEmpty)
          _WorkGuide(
            key: ValueKey(scope.storageKey),
            scope: scope,
            directory: widget,
          ),
        if (!inlineSearch && (widget.actions.length > 4 || query != null))
          Row(
            children: [
              Expanded(
                child: query == null
                    ? heading('Your tools')
                    : TextField(
                        autofocus: true,
                        decoration: const InputDecoration(
                          hintText: 'Find a tool',
                          isDense: true,
                        ),
                        onChanged: (v) => setState(() => query = v),
                      ),
              ),
              searchButton,
            ],
          ),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              'No matching tools',
              style: TextStyle(color: colors.textSecondary),
            ),
          ),
        if (feature) tile(items.first, lead: true),
        if (quick.isNotEmpty) ...[
          Padding(
            padding: inlineSearch
                ? EdgeInsets.zero
                : const EdgeInsets.only(top: 18, bottom: 10),
            child: inlineSearch
                ? Row(
                    children: [
                      Expanded(child: heading('Quick access')),
                      searchButton,
                    ],
                  )
                : heading('Quick access'),
          ),
          LayoutBuilder(
            builder: (context, box) {
              final columns =
                  box.maxWidth < 280 ||
                      MediaQuery.textScalerOf(context).scale(14) > 19
                  ? 1
                  : box.maxWidth >= 620
                  ? 4
                  : 2;
              return Column(
                children: [
                  for (int i = 0; i < quick.length; i += columns)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (
                              int j = i;
                              j < quick.length && j < i + columns;
                              j++
                            ) ...[
                              if (j > i) const SizedBox(width: 10),
                              Expanded(child: tile(quick[j], chip: chips[j])),
                            ],
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
        if (widget.compact && groups.isNotEmpty && feature)
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => setState(() => expanded = !expanded),
            child: Text(
              expanded ? 'Show fewer tools' : 'All tools',
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        if (!widget.compact || expanded || !feature)
          for (final group in groups.entries) ...[
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 10),
              child: heading(group.key),
            ),
            for (final action in group.value)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: tile(action),
              ),
          ],
        const SizedBox(height: 10),
      ],
    );
  }
}
