// lib/business_page/page_screen.dart
// =============================================================================
// YOUR PAGE: the business sees its own page as customers see it, small, and
// changes how it looks with one tool at a time under it.
//
//   * the page in the middle is the real one, drawn by the same code customers
//     get, with the goods, prices and pictures of today;
//   * a tap fills the screen with it, and a tap brings the tools back;
//   * nothing a customer sees changes before "Put it live" was confirmed by
//     the server;
//   * leaving with changes asks: keep them for later, or throw them away.
//
// The rest of the page (its pieces and their order) is made on the computer.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_kit/step_kit.dart' show say;
import 'package:azaman/business_page/page_data.dart';
import 'package:azaman/business_page/page_parts.dart';
import 'package:azaman/business_page/page_preview.dart';
import 'package:azaman/business_page/page_sketch.dart';
import 'package:azaman/business_page/page_steps.dart';
import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/theme/nav_band_clearance.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class BusinessPageScreen extends ConsumerWidget {
  const BusinessPageScreen({super.key, required this.businessId});

  final String businessId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hands = ref.watch(handsProvider(businessId)).valueOrNull;
    if (hands != null && !mayChangePage(hands)) {
      return SettingsPage(
        title: 'Your page',
        lower: (context, tone, look) => Padding(
          padding: const EdgeInsets.only(top: 16),
          child: SettingsNote(
            'You do not look after the page here. Ask the owner.',
            look: look,
          ),
        ),
      );
    }
    final read = ref.watch(pageDeskProvider(businessId));
    final desk = read.valueOrNull;
    if (desk != null) {
      return _Editor(
        key: ValueKey(desk.version),
        businessId: businessId,
        desk: desk,
      );
    }
    return SettingsPage(
      title: 'Your page',
      lower: (context, tone, look) => Padding(
        padding: const EdgeInsets.only(top: 16),
        child: read.hasError && !read.isLoading
            ? SettingsProblem(
                tone: tone,
                text: plainError(read.error!),
                onRetry: () => ref.invalidate(pageDeskProvider(businessId)),
              )
            : const Padding(
                padding: EdgeInsets.symmetric(vertical: 80),
                child: Center(child: AzTurning(size: 26)),
              ),
      ),
    );
  }
}

/// The question in front of the owner now.
enum _Tool {
  look('Look', HugeIconsStroke.layout01),
  colour('Colour', HugeIconsStroke.paintBoard),
  words('Words', HugeIconsStroke.textFont),
  parts('Parts', HugeIconsStroke.dashboardSquare01),
  pictures('Pictures', HugeIconsStroke.image01),
  first('First', HugeIconsStroke.star);

  const _Tool(this.label, this.icon);

  final String label;
  final IconData icon;
}

class _Editor extends ConsumerStatefulWidget {
  const _Editor({super.key, required this.businessId, required this.desk});

  final String businessId;
  final PageDesk desk;

  @override
  ConsumerState<_Editor> createState() => _EditorState();
}

class _EditorState extends ConsumerState<_Editor>
    with SingleTickerProviderStateMixin {
  late PageLook _look = widget.desk.look;

  /// What the server holds for later, and its version.
  late PageLook _kept = widget.desk.look;
  late String _version = widget.desk.version;
  late PageLook? _live = widget.desk.live;
  late bool _more = widget.desk.more;
  _Tool _tool = _Tool.look;
  bool _busy = false;
  late final AnimationController _open = AnimationController(vsync: this);

  /// The page is laid out for the whole screen while it is large or moving.
  bool _large = false;

  bool get _changed => !_look.sameAs(_kept);
  bool get _isLive => _look.sameAs(_live) && !_more;

  @override
  void dispose() {
    _open.dispose();
    super.dispose();
  }

  List<_Tool> get _tools => [
    for (final t in _Tool.values)
      if (switch (t) {
        _Tool.look => true,
        _Tool.colour || _Tool.words => _look.chosen,
        _Tool.parts => _look.built,
        _Tool.pictures =>
          _look.chosen && !_look.built && (_look.ready?.pictures ?? false),
        _Tool.first => _look.chosen && _look.sells,
      })
        t,
  ];

  void _show(PageLook next) {
    AzamanHaptics.selection();
    setState(() => _look = next);
  }

  /// A ready page takes the place of what was made on the computer. Asked
  /// only when there is something to lose.
  Future<void> _wear(PageLook next) async {
    if (_look.madeOnWeb) {
      final yes = await AzamanConfirmSheet.show(
        context,
        title: 'Change to a ready page?',
        message:
            'This page was made piece by piece on the computer. A ready page '
            'puts those pieces away.',
        confirmLabel: 'Change it',
        cancelLabel: 'Keep my page',
        confirmKey: const ValueKey('page-replace'),
      );
      if (yes != true || !mounted) return;
    }
    _show(next);
  }

  Future<void> _resize({required bool large}) async {
    AzamanHaptics.nav();
    final time = AzMotion.duration(context, const Duration(milliseconds: 420));
    const curve = Curves.easeInOutCubicEmphasized;
    if (large) {
      setState(() => _large = true);
      await _open.animateTo(1, duration: time, curve: curve);
    } else {
      await _open.animateBack(0, duration: time, curve: curve);
      if (mounted && _open.value == 0) setState(() => _large = false);
    }
  }

  Future<bool> _try(Future<void> Function() act) async {
    setState(() => _busy = true);
    try {
      await act();
      return true;
    } on PageMoved {
      if (mounted) await _moved();
    } catch (e) {
      if (mounted) {
        AzamanHaptics.warn();
        say(context, plainError(e), problem: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    return false;
  }

  /// Two people changed it. Nobody's work is written over unseen.
  Future<void> _moved() async {
    AzamanHaptics.warn();
    final yes = await AzamanConfirmSheet.show(
      context,
      title: 'Somebody else changed this page',
      message:
          'It was changed on another phone or on the computer while you were '
          'here. Open the newest one to go on. What you changed here is not '
          'in it.',
      confirmLabel: 'Open the newest',
      cancelLabel: 'Stay here',
      confirmKey: const ValueKey('page-newest'),
    );
    if (yes == true && mounted) {
      ref.invalidate(pageDeskProvider(widget.businessId));
    }
  }

  Future<void> _keep() async {
    final look = _look;
    _version = await ref
        .read(pageApiProvider(widget.businessId))
        .keep(look, _version);
    _kept = look;
  }

  Future<void> _putLive() async {
    final yes = await AzamanConfirmSheet.show(
      context,
      title: 'Put it live?',
      message: [
        'Customers see it at once.',
        if (_more)
          'Other changes made to this page on the computer go live with it.',
      ].join(' '),
      confirmLabel: 'Put it live',
      cancelLabel: 'Not yet',
      confirmKey: const ValueKey('page-live-yes'),
    );
    if (yes != true || !mounted) return;
    final done = await _try(() async {
      if (_changed) await _keep();
      await ref.read(pageApiProvider(widget.businessId)).goLive(_version);
    });
    if (!done || !mounted) return;
    AzamanHaptics.success();
    ref
      ..invalidate(storefrontRenderProvider(widget.businessId))
      ..invalidate(storefrontExperienceProvider(widget.businessId))
      // Going live gives the settings a new version.
      ..invalidate(pageDeskProvider(widget.businessId));
    setState(() {
      _live = _look;
      _more = false;
    });
    say(context, 'Customers see it now.');
  }

  Future<void> _leave() async {
    if (_busy) return;
    if (_large) {
      await _resize(large: false);
      return;
    }
    final keep = await AzamanConfirmSheet.show(
      context,
      title: 'Keep your changes for later?',
      message: 'Customers go on seeing the page they see now.',
      confirmLabel: 'Keep them',
      cancelLabel: 'Throw them away',
      confirmKey: const ValueKey('page-keep'),
      cancelKey: const ValueKey('page-throw'),
    );
    if (keep == null || !mounted) return;
    if (keep) {
      if (!await _try(_keep) || !mounted) return;
      say(context, 'Kept. Only you see it.');
    } else {
      setState(() => _look = _kept);
    }
    // The page may be left only once it knows there is nothing to lose.
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.of(context).pop();
  }

  String get _state {
    if (_isLive) return 'This is what customers see.';
    if (_changed) return 'Only you see this. It is not kept yet.';
    return _live == null
        ? 'Customers do not see this look yet.'
        : 'Kept for later. Customers still see the old look.';
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_changed && !_busy && !_large,
    onPopInvokedWithResult: (went, _) {
      if (!went) _leave();
    },
    child: AzTwoTonePage(
      title: 'Your page',
      doodles: DoodlePage.settings,
      actions: [
        Builder(
          builder: (context) => ConstrainedBox(
            // Large words take a second line and leave room for the title.
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * 0.44,
            ),
            child: Opacity(
              opacity: _isLive && !_busy ? 0.45 : 1,
              child: SettingsButton(
                key: const ValueKey('page-live'),
                look: SettingsLook.of(AzTwoToneScope.maybeOf(context)!),
                solid: true,
                label: 'Put it live',
                busy: _busy,
                onTap: _isLive || _busy ? null : _putLive,
              ),
            ),
          ),
        ),
      ],
      upper: Builder(
        builder: (context) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 2, 20, 6),
          child: Semantics(
            liveRegion: true,
            child: Text(
              _state,
              key: const ValueKey('page-state'),
              style: AzText.body.copyWith(
                color: AzTwoToneScope.maybeOf(context)!.upper.textSecondary,
              ),
            ),
          ),
        ),
      ),
      body: Builder(builder: _body),
    ),
  );

  Widget _body(BuildContext context) {
    final tone = AzTwoToneScope.maybeOf(context)!;
    final look = SettingsLook.of(tone);
    final tools = _tools;
    if (!tools.contains(_tool)) _tool = _Tool.look;
    // Large words get more of the screen, and never all of it.
    final words = (MediaQuery.textScalerOf(context).scale(13) / 13).clamp(
      1.0,
      1.9,
    );
    final nav = navBandClearance(context) + 10;
    final choices = 74 + 40 * words;
    final panel = choices + 30 + 34 * words + nav;
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth, high = box.maxHeight;
        final room = (high - panel).clamp(120.0, high);
        final small = (wide * 0.66).clamp(180.0, 330.0);
        return Stack(
          children: [
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _open,
                builder: (context, page) {
                  final t = _open.value;
                  final width = small + (wide - small) * t;
                  return Align(
                    alignment: Alignment.topCenter,
                    child: SizedBox(
                      width: width,
                      height: room + (high - room) * t,
                      child: PageGlass(
                        t: t,
                        dark: look.dark,
                        // Laid out once for each size and only scaled between.
                        page: Size(
                          kPageWidth,
                          _large
                              ? high * kPageWidth / wide
                              : room * kPageWidth / small,
                        ),
                        child: page!,
                      ),
                    ),
                  );
                },
                child: PagePreview(
                  key: const ValueKey('page-preview'),
                  desk: widget.desk,
                  look: _look,
                  large: _large,
                  bottom: nav,
                  onTap: () => _resize(large: !_large),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: panel,
              child: SlideTransition(
                position: _open.drive(
                  Tween(begin: Offset.zero, end: const Offset(0, 1.1)),
                ),
                child: ExcludeSemantics(
                  excluding: _large,
                  child: IgnorePointer(
                    ignoring: _large || _busy,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: 10),
                        SizedBox(
                          height: choices,
                          child: AnimatedSwitcher(
                            duration: AzMotion.duration(
                              context,
                              const Duration(milliseconds: 220),
                            ),
                            child: KeyedSubtree(
                              key: ValueKey(_tool),
                              child: _choices(context, tone, look),
                            ),
                          ),
                        ),
                        Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(bottom: nav),
                            child: _toolRow(tone, look, tools),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _toolRow(AzTwoTone tone, SettingsLook look, List<_Tool> tools) =>
      Center(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              for (final t in tools)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: PagePick(
                    key: ValueKey('page-tool-${t.name}'),
                    tone: tone,
                    icon: t.icon,
                    label: t.label,
                    chosen: _tool == t,
                    onTap: () => setState(() => _tool = t),
                  ),
                ),
            ],
          ),
        ),
      );

  Color get _brand => Color(
    widget.desk.brand ?? ref.read(themeProvider).colors.accent.toARGB32(),
  );

  Color get _toneNow => switch (pagePalettes[_look.palette]) {
    (_, final ink, _) => Color(ink),
    null => _brand,
  };

  Widget _choices(
    BuildContext context,
    AzTwoTone tone,
    SettingsLook look,
  ) => switch (_tool) {
    _Tool.look => _strip([
      for (final b in pageBuilds[_look.kind] ?? const <PageBuild>[])
        PageTile(
          key: ValueKey('page-build-${b.key}'),
          look: look,
          name: b.name,
          chosen: _look.madeFrom == b.key,
          onTap: () => _wear(_look.from(b)),
          child: PageSketch.build(b, tone: _toneNow),
        ),
      for (final l in pageLayouts[_look.kind] ?? const <PageLayout>[])
        PageTile(
          key: ValueKey('page-look-${l.key}'),
          look: look,
          name: l.name,
          chosen: !_look.built && _look.layout == l.key,
          onTap: () => _wear(_look.wearing(l.key)),
          child: PageSketch.layout(l.key, tone: _toneNow),
        ),
    ]),
    _Tool.colour => _strip([
      for (final (key, name, ink, pale) in [
        ('brand', 'Your own', _brand, Color.lerp(Colors.white, _brand, 0.14)!),
        for (final MapEntry(:key, value: (name, ink, pale))
            in pagePalettes.entries)
          (key, name, Color(ink), Color(pale)),
      ])
        PageTile(
          key: ValueKey('page-colour-$key'),
          look: look,
          name: name,
          chosen: _look.palette == key,
          onTap: () => _show(_look.inColour(key)),
          child: PageColours(ink: ink, pale: pale),
        ),
    ]),
    _Tool.words => PageAnswer(
      look: look,
      title: _look.heading.isEmpty
          ? _look.ready?.words ?? 'Your headline'
          : _look.heading,
      under: _look.heading.isEmpty
          ? 'The words at the top. These come with the look.'
          : 'The words at the top. You wrote them.',
      button: 'Change',
      buttonKey: const ValueKey('page-words'),
      onTap: () async {
        final said = await pushWithVerticalTransition<String>(
          context,
          PageWordsStep(now: _look.heading, own: _look.ready?.words),
        );
        if (said != null && mounted) _show(_look.saying(said));
      },
    ),
    _Tool.first => PageAnswer(
      look: look,
      title: switch (_look.first.length) {
        0 => 'Nothing chosen',
        1 => '1 stands first',
        final n => '$n stand first',
      },
      under: _look.first.isEmpty
          ? 'Your page shows everything in your own order.'
          : 'Everything else comes after.',
      button: 'Choose',
      buttonKey: const ValueKey('page-first'),
      onTap: () async {
        final ids = await pushWithVerticalTransition<List<String>>(
          context,
          PageFirstStep(businessId: widget.businessId, now: _look.first),
        );
        if (ids != null && mounted) _show(_look.leadingWith(ids));
      },
    ),
    _Tool.pictures => PageGroups(
      tone: tone,
      groups: [
        (
          'Shape',
          [
            for (final e in pageShapes.entries)
              (e.value, _look.shape == e.key, () => _show(_look.shaped(e.key))),
          ],
        ),
        (
          'Space between',
          [
            for (final e in pageSpacing.entries)
              (
                e.value,
                _look.spacing == e.key,
                () => _show(_look.spaced(e.key)),
              ),
          ],
        ),
        (
          'Descriptions',
          [
            ('Show', _look.describes, () => _show(_look.describing(true))),
            ('Hide', !_look.describes, () => _show(_look.describing(false))),
          ],
        ),
      ],
    ),
    _Tool.parts => PageGroups(
      tone: tone,
      groups: [
        for (final MapEntry(key: part, value: (name, choices))
            in pageParts.entries)
          (
            name,
            [
              for (final c in choices.entries)
                (
                  c.value,
                  _look.part(part) == c.key,
                  () => _show(_look.withPart(part, c.key)),
                ),
            ],
          ),
      ],
    ),
  };

  Widget _strip(List<PageTile> all) =>
      PageStrip(key: ValueKey(('page-strip', _tool)), tiles: all);
}
