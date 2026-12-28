part of 'work_directory.dart';

/// Only completion is saved. The visible tools come from the current
/// directory on every build, so a tour cannot restore withdrawn access.
class WorkGuideScope {
  const WorkGuideScope({
    required this.member,
    required this.business,
    required this.name,
    required this.role,
    this.owner = false,
  });

  final String member, business, name, role;
  final bool owner;

  String get storageKey =>
      'work.guide.1/${Uri.encodeComponent(member)}/${Uri.encodeComponent(business)}/${owner ? "owner" : "staff"}/${Uri.encodeComponent(role)}';
}

class _WorkGuide extends StatefulWidget {
  const _WorkGuide({
    required super.key,
    required this.scope,
    required this.directory,
  });
  final WorkGuideScope scope;
  final WorkDirectory directory;

  @override
  State<_WorkGuide> createState() => _WorkGuideState();
}

class _WorkGuideState extends State<_WorkGuide> {
  int step = 0;
  bool? open;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    var seen = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      seen = prefs.getBool(widget.scope.storageKey) == true;
    } catch (_) {
      // The guide remains usable even if the phone cannot retain progress.
    }
    if (mounted) setState(() => open = !seen);
  }

  Future<void> _dismiss() async {
    final key = widget.scope.storageKey;
    setState(() => open = false);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(key, true);
    } catch (_) {
      // The next visit can offer the guide again.
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope;
    final directory = widget.directory;
    final colors = directory.colors;
    if (open == null) return const SizedBox.shrink();
    if (open == false) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => setState(() {
            step = 0;
            open = true;
          }),
          style: TextButton.styleFrom(
            minimumSize: const Size(48, 48),
            foregroundColor: colors.textPrimary,
          ),
          icon: const Icon(HugeIconsStroke.store01, size: 19),
          label: Text(scope.owner ? 'Business setup guide' : 'My work guide'),
        ),
      );
    }

    final (task, hint) = switch (directory.vertical.toUpperCase()) {
      'EAT' || 'RESTAURANT' || 'FOOD_BEVERAGE' => (
        'Menu',
        'Choose a dish and check its price and availability.',
      ),
      'STAY' || 'HOTEL' || 'HOSPITALITY' => (
        'Rooms',
        'Check your rooms, nightly rates and closed dates.',
      ),
      'RIDE' || 'LOGISTICS' || 'TRANSIT' => (
        'Routes',
        'Check the departure and arrival points before scheduling trips.',
      ),
      'FUEL' => (
        'Fuel and prices',
        'Check the station, grades and prices before opening.',
      ),
      _ => (
        'Products',
        'Check photos, prices and size options for your first product.',
      ),
    };
    final choices = directory.actions;
    final slides = <({String title, String body, WorkAction? tool})>[];
    void add(String title, String body, WorkAction? tool) {
      if (tool != null) slides.add((title: title, body: body, tool: tool));
    }

    WorkAction? find(String name) =>
        choices.where((a) => a.title == name).firstOrNull;
    if (scope.owner) {
      add(
        'Build your place',
        'Check your address, branches and opening hours.',
        find('Your place'),
      );
      add('Set up your offer', hint, find(task));
      add(
        'Bring in your team',
        'Choose a role and review its permissions before inviting someone.',
        find('People'),
      );
    } else {
      slides.add((
        title: 'Your first shift',
        body:
            'Check your workplace and role. If a tool is missing, ask your manager to review your access.',
        tool: null,
      ));
      final tools = choices
          .where(
            (a) => a.tileKey != const ValueKey('work-business-start-shift'),
          )
          .take(2);
      for (final tool in tools) {
        final description = switch (tool.title) {
          'Till' => 'Check your branch before adding items to a sale.',
          'Stock' => 'Check the outlet before reviewing stock levels.',
          'Pickups' => 'Find the order and check its collection details.',
          'Rooms' => 'Look for your assigned rooms and their current status.',
          'Front desk' => 'Review today’s arrivals before checking anyone in.',
          'Trips' => 'Find your departure and check the route.',
          'Pumps' => 'Check your station and assigned pump.',
          _ => tool.body ?? tool.group,
        };
        add(
          slides.length == 1 ? 'Start here' : 'Another useful tool',
          description,
          tool,
        );
      }
    }
    if (slides.isEmpty) return const SizedBox.shrink();
    final index = step.clamp(0, slides.length - 1);
    final slide = slides[index];
    final last = index == slides.length - 1;
    const ink = Color(0xff142133);
    final tool = slide.tool;
    final nav = TextButton.styleFrom(
      minimumSize: const Size(48, 48),
      foregroundColor: colors.textPrimary,
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: workVerticalTint(directory.vertical),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${scope.name} · ${scope.role}',
                  style: const TextStyle(
                    color: ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Semantics(
                  header: true,
                  liveRegion: true,
                  child: Text(
                    slide.title,
                    style: const TextStyle(
                      color: ink,
                      fontSize: 23,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: colors.border),
            ),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(slide.body, style: TextStyle(color: colors.textPrimary)),
                if (tool != null) ...[
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: ink,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: tool.onTap,
                    icon: Icon(tool.icon, size: 20),
                    label: Text('Open ${tool.title}'),
                  ),
                ],
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (index > 0)
                      TextButton(
                        style: nav,
                        onPressed: () => setState(() => step = index - 1),
                        child: const Text('Back'),
                      ),
                    Text(
                      '${index + 1} of ${slides.length}',
                      style: TextStyle(color: colors.textSecondary),
                    ),
                    if (!last)
                      TextButton(
                        style: nav,
                        onPressed: _dismiss,
                        child: const Text('Skip'),
                      ),
                    TextButton(
                      style: nav,
                      onPressed: last
                          ? _dismiss
                          : () => setState(() => step = index + 1),
                      child: Text(last ? 'Done' : 'Next'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
