/// THE TWO-TONE FRAME.
///
/// One frame for every page that wears Home's two tones (owner, 7 Dec 2026:
/// "otherwise it will just seem like we glued different apps together"):
///
///   * the UPPER section (back, title, header buttons and the page's main
///     controls) sits on the mode's panel colour: white in light mode,
///     near-black in dark mode ([homePanelFill]);
///   * the LOWER section (the page's list) sits on the tone that follows the
///     member's card colour ([homeLowerFill]), with Home's lower ink;
///   * the two meet in a soft 22dp blend, as the chat list does;
///   * behind everything the background is split in two halves, so an
///     overscroll at either end shows the tone that belongs there;
///   * the status bar follows the upper tone;
///   * the last item clears the floating nav ([navBandClearance] plus
///     [kNavBandGap]).
///
/// The whole page is ONE scroll. Widgets on the upper part read the panel's
/// colours through [HomePanelScope] (and [AzTwoToneScope]); widgets on the
/// lower part read the lower colours the same way, so shared widgets that call
/// `HomePanelScope.maybeOf` paint for the ground they sit on.
///
/// Design rules held here so every page gets them for free: no glow, no drop
/// shadow, squircle shapes, Hugeicons.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:azaman/theme/print_field.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/theme/nav_band_clearance.dart';
import 'package:azaman/widgets/az_pull_to_refresh.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/az_fit_text.dart';
import 'package:azaman/widgets/two_tone/tone_tide.dart';

/// The colours of a two-tone page, derived from the same helpers Home and the
/// chat list use.
@immutable
class AzTwoTone {
  const AzTwoTone._({
    required this.upperFill,
    required this.lowerFill,
    required this.upper,
    required this.lower,
    required this.chipFill,
    required this.lowerCard,
    required this.lowerSecondaryInk,
    required this.lowerTrack,
  });

  /// The mode's panel colour behind the upper section.
  final Color upperFill;

  /// The card-colour ground behind the lower section.
  final Color lowerFill;

  /// Colours for widgets on the upper section.
  final AzamanColors upper;

  /// Colours for widgets on the lower section: Home's lower set, with its
  /// card re-based on [lowerCard] so shared widgets read on the ground.
  final AzamanColors lower;

  /// [lower] with every ink readable on the ground and on its cards: 4.5 to 1
  /// or better for each card colour. A red or an amber that reads on white is
  /// lost on a saturated ground, so each is moved towards black (or white in
  /// dark mode) only as far as it needs.
  AzamanColors get page => _pages[this] ??= _readable();

  static final Expando<AzamanColors> _pages = Expando<AzamanColors>();

  AzamanColors _readable() {
    final grounds = [lowerFill, lowerCard, lower.surface];
    Color ink(Color c) => readableOn(c, grounds);
    // These also stand on a pale tint of themselves: a status strip, a label.
    Color status(Color c) => readableOn(c, grounds, tint: 0.12);
    return lower.copyWith(
      accent: status(lower.accent),
      danger: status(lower.danger),
      warning: status(lower.warning),
      success: status(lower.success),
      textSecondary: ink(lower.textSecondary),
      textTertiary: ink(lower.textTertiary),
    );
  }

  /// Black or white, whichever reads better on [fill]. One of the two always
  /// stands at least 4.5 to 1 from any colour, so a filled button takes this
  /// and never a fixed ink.
  static Color inkOn(Color fill) => fill.computeLuminance() > 0.179
      ? const Color(0xFF000000)
      : const Color(0xFFFFFFFF);

  /// [ink], darkened or lightened until it stands 4.5 to 1 from every ground.
  /// With a [tint] it also stands on a ground that carries that much of itself.
  static Color readableOn(Color ink, List<Color> grounds, {double tint = 0}) {
    double contrast(Color a, Color b) {
      final x = a.computeLuminance() + 0.05, y = b.computeLuminance() + 0.05;
      return x > y ? x / y : y / x;
    }

    // A see-through ink is judged as it lands: its own luminance ignores how
    // much of the ground comes through.
    final solid = Color.alphaBlend(ink, grounds.first);
    final light = grounds.first.computeLuminance() > 0.179;
    final end = light ? const Color(0xFF000000) : const Color(0xFFFFFFFF);
    for (var step = 0; step < 20; step++) {
      final c = Color.lerp(solid, end, step / 20)!;
      final veil = c.withValues(alpha: tint);
      if (grounds.every(
        (g) =>
            contrast(c, g) >= 4.5 &&
            contrast(c, Color.alphaBlend(veil, g)) >= 4.5,
      )) {
        return c;
      }
    }
    return end;
  }

  /// Round header buttons and action tiles on the upper tone. In dark mode the
  /// page's soft surface is nearly the panel's own black, so it is lifted a
  /// step to stay visible (the chat list does the same).
  final Color chipFill;

  /// A card on the lower tone: a veil of white over the ground in light mode,
  /// a lifted step of the same family in dark mode. Never a grey slab, never a
  /// shadow.
  final Color lowerCard;

  /// Secondary text on the lower tone.
  final Color lowerSecondaryInk;

  /// The empty part of a progress ring on a lower card.
  final Color lowerTrack;

  /// The ink for a progress ring or a key figure on the lower tone.
  Color get lowerInk => lower.textPrimary;

  static AzTwoTone? _cache;
  static (bool, Object, String)? _cacheKey;

  factory AzTwoTone.of(ThemeProvider theme) {
    final base = theme.colors;
    final key = (base.isDark, theme.cardVariant, base.name);
    final cached = _cache;
    if (cached != null && _cacheKey == key) return cached;
    final dark = base.isDark;
    final upperFill = homePanelFill(dark);
    final lowerFill = homeLowerFill(dark, theme.cardVariant);
    final lowerCard = Color.alphaBlend(
      dark ? const Color(0x17FFFFFF) : const Color(0x73FFFFFF),
      lowerFill,
    );
    final lower = homeLowerColors(theme).copyWith(
      background: lowerFill,
      scaffoldBackground: lowerFill,
      card: lowerCard,
    );
    final tone = AzTwoTone._(
      upperFill: upperFill,
      lowerFill: lowerFill,
      upper: homePanelColors(theme),
      lower: lower,
      chipFill: dark
          ? Color.alphaBlend(const Color(0x1AFFFFFF), upperFill)
          : base.softSurface,
      lowerCard: lowerCard,
      lowerSecondaryInk: dark
          ? base.textSecondary
          : kHomeLowerInk.withValues(alpha: 0.66),
      lowerTrack: dark ? const Color(0x24FFFFFF) : const Color(0x2615181C),
    );
    _cache = tone;
    _cacheKey = key;
    return tone;
  }

  /// The same page with plain grey cards and buttons on the light panel, for
  /// pages whose upper tone is mostly cards: the card colour stays below.
  AzTwoTone get withPlainChips => upper.isDark
      ? this
      : AzTwoTone._(
          upperFill: upperFill,
          lowerFill: lowerFill,
          upper: upper,
          lower: lower,
          chipFill: const Color(0xFFE8EAEE),
          lowerCard: lowerCard,
          lowerSecondaryInk: lowerSecondaryInk,
          lowerTrack: lowerTrack,
        );
}

/// Publishes the page's [AzTwoTone] to the widgets inside the frame.
class AzTwoToneScope extends InheritedWidget {
  const AzTwoToneScope({super.key, required this.tone, required super.child});

  final AzTwoTone tone;

  static AzTwoTone? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AzTwoToneScope>()?.tone;

  @override
  bool updateShouldNotify(AzTwoToneScope oldWidget) => oldWidget.tone != tone;
}

// The blend occupies its own box between the two fills. All three paints
// share its midpoint, even when the upper and lower slivers scroll together.
Widget upperTide(AzTwoTone tone, {bool anchor = false}) => Positioned.fill(
  child: ToneTide(
    upper: tone.upperFill,
    lower: tone.lowerFill,
    fromBottom: -AzTwoToneFrame.blendHeight / 2,
    anchor: anchor,
  ),
);

/// A clipped join for layouts whose gradient ends precisely at the list.
Widget boundedToneBlend(AzTwoTone tone) => SizedBox(
  height: AzTwoToneFrame.blendHeight,
  child: DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [tone.upperFill, tone.lowerFill],
      ),
    ),
    child: ToneTide(
      upper: tone.upperFill,
      lower: tone.lowerFill,
      fromTop: AzTwoToneFrame.blendHeight / 2,
      anchor: true,
    ),
  ),
);

/// The resting join is shared by standard pages and branded Work headers.
class ToneSeam extends StatelessWidget {
  const ToneSeam({
    super.key,
    required this.upper,
    required this.lower,
    this.child,
  });

  final Color upper, lower;
  final Widget? child;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: AzTwoToneFrame.blendHeight,
    width: double.infinity,
    child: CustomPaint(painter: _BlendPainter(upper, lower), child: child),
  );
}

Widget toneBlend(AzTwoTone tone, {bool anchor = false}) => ToneSeam(
  key: const ValueKey('two_tone_blend'),
  upper: tone.upperFill,
  lower: tone.lowerFill,
  child: Stack(
    clipBehavior: Clip.none,
    children: [
      Positioned.fill(
        child: ToneTide(
          upper: tone.upperFill,
          lower: tone.lowerFill,
          fromTop: AzTwoToneFrame.blendHeight / 2,
          anchor: anchor,
        ),
      ),
    ],
  ),
);

Widget lowerTide(AzTwoTone tone, Widget child) => Stack(
  fit: StackFit.passthrough,
  clipBehavior: Clip.none,
  children: [
    Positioned.fill(
      child: ToneTide(
        upper: tone.upperFill,
        lower: tone.lowerFill,
        fromTop: -AzTwoToneFrame.blendHeight / 2,
      ),
    ),
    TideArrival(lower: true, child: child),
  ],
);

/// The frame itself. See the library comment.
class AzTwoToneFrame extends ConsumerWidget {
  const AzTwoToneFrame({
    super.key,
    required this.title,
    required this.upper,
    required this.lower,
    this.titleKey,
    this.actions = const <Widget>[],
    this.showBack,
    this.onBack,
    this.onRefresh,
    this.floatingAction,
    this.scrollKey,
    this.pinUpper = false,
    this.underTitle,
    this.doodles,
    this.headerBackdrop,
    this.headerSliver,
    this.plainChips = false,
  });

  /// The page's doodle pack, drawn on the upper tone only (owner, 8 Dec
  /// 2026): behind the header and the main controls as one continuous
  /// pattern, thinning out to nothing before the lower tone starts. Null:
  /// no doodles.
  final DoodlePage? doodles;

  /// Drawn behind the header only, when the page's cards leave the header as
  /// the one open part of the upper tone. Not used together with [doodles].
  final Widget? headerBackdrop;

  /// Optional first sliver for a page with its own collapsing title and
  /// controls. The rest of the page still shares one pull-to-refresh scroll.
  final Widget? headerSliver;

  /// See [AzTwoTone.withPlainChips].
  final bool plainChips;

  /// How far above the lower tone the doodles have thinned out to nothing.
  static const double doodleFade = 56;

  /// The page title, on the upper tone.
  final String title;
  final Key? titleKey;

  /// Round header buttons ([AzFrameIconButton]) after the title.
  final List<Widget> actions;

  /// Whether a back button leads the header. Null: shown when the route can
  /// pop.
  final bool? showBack;
  final VoidCallback? onBack;

  /// The page's main controls, given the tone. Painted on the upper tone.
  final Widget Function(BuildContext context, AzTwoTone tone) upper;

  /// Keep short form instructions with the title above the scrolling fields.
  final bool pinUpper;

  /// Stands under the title and stays there while the page scrolls, such as
  /// the deck of cards on the pages before Home. Keep it small: with the
  /// keyboard up it shares what is left with the field.
  final Widget? underTitle;

  /// The page's list, given the tone. Painted on the lower tone.
  final Widget Function(BuildContext context, AzTwoTone tone) lower;

  /// Pull-to-refresh, when the page can reload.
  final RefreshCallback? onRefresh;

  /// A floating action, kept clear of the nav band. Prefer a real action in
  /// the upper section; this exists for pages that need one over the list.
  final Widget? floatingAction;

  /// The key of the page's one scroll view.
  final Key? scrollKey;

  /// Height of the soft blend where the tones meet.
  static const double blendHeight = 22;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    final tone = plainChips
        ? AzTwoTone.of(theme).withPlainChips
        : AzTwoTone.of(theme);
    final overlay = tone.upper.isDark
        ? SystemUiOverlayStyle.light
        : SystemUiOverlayStyle.dark;
    final canBack = showBack ?? (ModalRoute.of(context)?.canPop ?? false);

    // With very little space, leave the title visible and allow the full
    // instructions to scroll, so enlarged text cannot trap the last field.
    final available =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom -
        MediaQuery.paddingOf(context).top;
    final fixed =
        pinUpper &&
        available >= 380 * MediaQuery.textScalerOf(context).scale(1);
    Widget scroll = CustomScrollView(
      key: scrollKey,
      controller: headerSliver == null
          ? null
          : PrimaryScrollController.maybeOf(context),
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        ?headerSliver,
        if (!fixed)
          SliverToBoxAdapter(
            child: ColoredBox(
              key: const ValueKey('two_tone_upper'),
              color: tone.upperFill,
              child: Stack(
                fit: doodles == null ? StackFit.passthrough : StackFit.loose,
                clipBehavior: Clip.none,
                children: [
                  upperTide(tone),
                  if (doodles != null)
                    Positioned.fill(
                      child: _HeaderHeight.listen(
                        (context, headerHeight) => AzDoodleWallpaper(
                          page: doodles!,
                          ink: tone.upper.textPrimary,
                          originY: headerHeight,
                          fadeBottom: doodleFade,
                        ),
                      ),
                    ),
                  _onUpper(tone, Builder(builder: (c) => upper(c, tone))),
                ],
              ),
            ),
          ),
        // The controls above may be empty. The blend always has an extent.
        SliverToBoxAdapter(child: toneBlend(tone, anchor: true)),
        DecoratedSliver(
          key: const ValueKey('two_tone_lower'),
          decoration: BoxDecoration(color: tone.lowerFill),
          sliver: SliverMainAxisGroup(
            slivers: [
              SliverToBoxAdapter(
                child: lowerTide(
                  tone,
                  _onLower(
                    tone,
                    PrintField(child: Builder(builder: (c) => lower(c, tone))),
                  ),
                ),
              ),
              SliverPadding(
                key: const ValueKey('two_tone_nav_clearance'),
                padding: EdgeInsets.only(
                  bottom:
                      navBandClearance(context) +
                      kNavBandGap +
                      (floatingAction == null ? 0 : 72),
                ),
              ),
              // A short page still ends on the lower tone.
              const SliverFillRemaining(
                hasScrollBody: false,
                child: SizedBox.shrink(),
              ),
            ],
          ),
        ),
      ],
    );
    if (onRefresh != null) {
      scroll = AzPullToRefresh(
        color: tone.upper.textPrimary,
        onRefresh: onRefresh!,
        child: scroll,
      );
    }

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlay.copyWith(statusBarColor: Colors.transparent),
      child: AzTwoToneScope(
        tone: tone,
        child: _HeaderHeight(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            floatingActionButton: floatingAction,
            body: Stack(
              children: [
                // Behind everything: the upper tone over the top half and the
                // lower tone over the bottom half.
                Positioned.fill(
                  child: IgnorePointer(
                    child: Column(
                      children: [
                        Expanded(child: ColoredBox(color: tone.upperFill)),
                        Expanded(child: ColoredBox(color: tone.lowerFill)),
                      ],
                    ),
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (headerSliver == null)
                      ColoredBox(
                        color: tone.upperFill,
                        child: _HeaderHeight.measure(
                          child: Stack(
                            children: [
                              if (headerBackdrop != null)
                                Positioned.fill(child: headerBackdrop!),
                              if (doodles != null)
                                Positioned.fill(
                                  child: AzDoodleWallpaper(
                                    page: doodles!,
                                    ink: tone.upper.textPrimary,
                                  ),
                                ),
                              SafeArea(
                                bottom: false,
                                child: _onUpper(
                                  tone,
                                  Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      _Header(
                                        title: title,
                                        titleKey: titleKey,
                                        actions: actions,
                                        showBack: canBack,
                                        onBack: onBack,
                                      ),
                                      ?underTitle,
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (fixed)
                      ColoredBox(
                        key: const ValueKey('two_tone_upper'),
                        color: tone.upperFill,
                        child: Stack(
                          fit: StackFit.passthrough,
                          clipBehavior: Clip.none,
                          children: [
                            upperTide(tone),
                            _onUpper(
                              tone,
                              Builder(builder: (c) => upper(c, tone)),
                            ),
                          ],
                        ),
                      ),
                    Expanded(
                      child: Stack(
                        children: [
                          Positioned.fill(child: scroll),
                          // Content scrolling up eases under the header
                          // instead of meeting it at a hard edge.
                          if (headerSliver == null)
                            Positioned(
                              top: 0,
                              left: 0,
                              right: 0,
                              height: 14,
                              child: IgnorePointer(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        tone.upperFill,
                                        tone.upperFill.withValues(alpha: 0),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static Widget _onUpper(AzTwoTone tone, Widget child) => HomePanelScope(
    colors: tone.upper,
    child: TideArrival(child: child),
  );

  static Widget _onLower(AzTwoTone tone, Widget child) =>
      HomePanelScope(colors: tone.lower, child: child);
}

/// The same two tones for a page whose body scrolls by itself: a lazy list,
/// tabs, a form with a button under it, a code in the middle of the page.
///
/// [AzTwoToneFrame] is one scroll and builds its whole list at once. This one
/// keeps the title, and [upper] when there is one, on the panel colour and
/// gives everything below the blend to [body]. Text, lists and buttons in the
/// body that read [Theme] get the lower tone's colours. A page that hands its
/// own colours down takes them from `AzTwoTone.of(theme).page`.
class AzTwoTonePage extends ConsumerWidget {
  const AzTwoTonePage({
    super.key,
    required this.title,
    required this.body,
    this.upper,
    this.titleKey,
    this.actions = const <Widget>[],
    this.showBack,
    this.onBack,
    this.doodles,
    this.floatingActionButton,
    this.bottomNavigationBar,
    this.resizeToAvoidBottomInset,
  });

  final String title;
  final Key? titleKey;

  /// Header buttons after the title: [AzFrameIconButton].
  final List<Widget> actions;

  /// Whether a back button leads the header. Null: shown when the route can
  /// pop.
  final bool? showBack;
  final VoidCallback? onBack;

  /// Controls that stay with the title: a search field, tabs.
  final Widget? upper;

  /// The rest of the page, on the lower tone.
  final Widget body;

  /// See [AzTwoToneFrame.doodles].
  final DoodlePage? doodles;
  final Widget? floatingActionButton;
  final Widget? bottomNavigationBar;
  final bool? resizeToAvoidBottomInset;

  /// [Theme] for widgets that sit on [colors].
  static ThemeData themeOn(ThemeData theme, AzamanColors colors) =>
      theme.copyWith(
        colorScheme: theme.colorScheme.copyWith(
          primary: colors.accent,
          surface: colors.surface,
          onSurface: colors.textPrimary,
          onSurfaceVariant: colors.textSecondary,
          outlineVariant: colors.divider,
        ),
        textTheme: theme.textTheme.apply(
          bodyColor: colors.textPrimary,
          displayColor: colors.textPrimary,
        ),
        dividerColor: colors.divider,
        iconTheme: theme.iconTheme.copyWith(color: colors.textPrimary),
        listTileTheme: theme.listTileTheme.copyWith(
          textColor: colors.textPrimary,
          iconColor: colors.textPrimary,
        ),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tone = AzTwoTone.of(ref.watch(themeProvider));
    final theme = Theme.of(context);
    final overlay = tone.upper.isDark
        ? SystemUiOverlayStyle.light
        : SystemUiOverlayStyle.dark;
    final canBack = showBack ?? (ModalRoute.of(context)?.canPop ?? false);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlay.copyWith(statusBarColor: Colors.transparent),
      child: AzTwoToneScope(
        tone: tone,
        child: Scaffold(
          backgroundColor: tone.lowerFill,
          resizeToAvoidBottomInset: resizeToAvoidBottomInset,
          floatingActionButton: floatingActionButton,
          bottomNavigationBar: bottomNavigationBar,
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ColoredBox(
                key: const ValueKey('two_tone_upper'),
                color: tone.upperFill,
                child: Stack(
                  children: [
                    upperTide(tone, anchor: true),
                    if (doodles != null)
                      Positioned.fill(
                        child: AzDoodleWallpaper(
                          page: doodles!,
                          ink: tone.upper.textPrimary,
                        ),
                      ),
                    SafeArea(
                      bottom: false,
                      child: Theme(
                        data: themeOn(theme, tone.upper),
                        child: HomePanelScope(
                          colors: tone.upper,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _Header(
                                title: title,
                                titleKey: titleKey,
                                actions: actions,
                                showBack: canBack,
                                onBack: onBack,
                              ),
                              if (upper != null) TideArrival(child: upper!),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              toneBlend(tone),
              Expanded(
                key: const ValueKey('two_tone_lower'),
                child: MediaQuery.removePadding(
                  context: context,
                  removeTop: true,
                  child: lowerTide(
                    tone,
                    PrintField(
                      child: Theme(
                        data: themeOn(theme, tone.page),
                        child: DefaultTextStyle.merge(
                          style: TextStyle(color: tone.page.textPrimary),
                          child: HomePanelScope(colors: tone.page, child: body),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.title,
    required this.titleKey,
    required this.actions,
    required this.showBack,
    required this.onBack,
  });

  final String title;
  final Key? titleKey;
  final List<Widget> actions;
  final bool showBack;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final tone = AzTwoToneScope.maybeOf(context)!;
    return Padding(
      // The round buttons are 48dp targets around a 40dp disc, so the
      // padding gives up the same 4dp the target takes: the header keeps
      // its height and the discs keep their places.
      padding: EdgeInsets.fromLTRB(showBack ? 8 : 20, 6, 12, 2),
      child: Row(
        children: [
          if (showBack) ...[
            AzFrameIconButton(
              key: const ValueKey('two_tone_back'),
              icon: HugeIconsStroke.arrowLeft01,
              label: 'Back',
              onTap: onBack ?? () => Navigator.of(context).maybePop(),
            ),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: Semantics(
              header: true,
              child: AzFitText(
                title,
                key: titleKey,
                style: AzText.display.copyWith(
                  color: tone.upper.textPrimary,
                  fontSize: showBack ? 26 : 30,
                ),
              ),
            ),
          ),
          for (var i = 0; i < actions.length; i++) ...[
            if (i > 0) const SizedBox(width: 0),
            actions[i],
          ],
        ],
      ),
    );
  }
}

/// A round header button on the upper tone.
class AzFrameIconButton extends StatelessWidget {
  const AzFrameIconButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;

  /// What a screen reader hears, and the tooltip.
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tone = AzTwoToneScope.maybeOf(context)!;
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: ScaleTap(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          // A 48dp target around the 40dp disc.
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: tone.chipFill,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(icon, color: tone.upper.textPrimary, size: 19),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One quick action on the upper tone: a squircle with an icon and a short
/// label under it. The [primary] action is drawn in the panel's ink so the
/// one thing the page is for stands out without colour or glow.
class AzFrameAction extends StatelessWidget {
  const AzFrameAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.primary = false,
    this.semanticLabel,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool primary;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final tone = AzTwoToneScope.maybeOf(context)!;
    final ink = tone.upper.textPrimary;
    final enabled = onTap != null;
    final fill = primary ? ink : tone.chipFill;
    final iconInk = primary ? tone.upperFill : ink;
    return Semantics(
      button: true,
      enabled: enabled,
      label: semanticLabel ?? label,
      excludeSemantics: true,
      child: ScaleTap(
        onTap: enabled
            ? () {
                HapticFeedback.selectionClick();
                onTap!();
              }
            : null,
        child: Opacity(
          opacity: enabled ? 1 : 0.45,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: ShapeDecoration(
                  color: fill,
                  shape: ContinuousRectangleBorder(
                    borderRadius: BorderRadius.circular(34),
                  ),
                ),
                alignment: Alignment.center,
                child: Icon(icon, color: iconInk, size: 22),
              ),
              const SizedBox(height: 8),
              AzFitText(
                label,
                textAlign: TextAlign.center,
                style: AzText.label.copyWith(
                  color: tone.upper.textPrimary,
                  fontSize: 12,
                  letterSpacing: 0,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A row of [AzFrameAction]s, spread evenly across the width.
class AzFrameActionRow extends StatelessWidget {
  const AzFrameActionRow({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [for (final c in children) Expanded(child: c)],
    );
  }
}

/// A small upper-case label above a group on the lower tone.
class AzFrameSectionLabel extends StatelessWidget {
  const AzFrameSectionLabel(this.text, {super.key, this.trailing, this.color});

  final String text;
  final String? trailing;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tone = AzTwoToneScope.maybeOf(context)!;
    final ink = color ?? tone.lowerSecondaryInk;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text.toUpperCase(),
              style: AzText.eyebrow.copyWith(color: ink),
            ),
          ),
          if (trailing != null)
            Text(trailing!, style: AzText.label.copyWith(color: ink)),
        ],
      ),
    );
  }
}

/// A card on the lower tone: a squircle veil, no border, no shadow.
class AzFrameCard extends StatelessWidget {
  const AzFrameCard({
    super.key,
    required this.child,
    this.onTap,
    this.semanticLabel,
    this.padding = const EdgeInsets.all(16),
    this.outline,
  });

  final Widget child;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final EdgeInsets padding;

  /// A hairline in a state colour (a frozen group, a failed payment). Null:
  /// none.
  final Color? outline;

  @override
  Widget build(BuildContext context) {
    final tone = AzTwoToneScope.maybeOf(context)!;
    final shape = ContinuousRectangleBorder(
      borderRadius: BorderRadius.circular(40),
      side: outline == null
          ? BorderSide.none
          : BorderSide(color: outline!, width: 1),
    );
    final body = Padding(padding: padding, child: child);
    return Material(
      color: tone.lowerCard,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: onTap == null
          ? Semantics(
              container: semanticLabel != null,
              label: semanticLabel,
              child: body,
            )
          : InkWell(
              onTap: onTap,
              customBorder: shape,
              child: Semantics(button: true, label: semanticLabel, child: body),
            ),
    );
  }
}

/// A progress ring. [progress] null: the track only, no figure is implied.
class AzProgressRing extends StatelessWidget {
  const AzProgressRing({
    super.key,
    required this.progress,
    required this.color,
    required this.track,
    this.size = 52,
    this.stroke = 4.5,
    this.child,
  });

  final double? progress;
  final Color color;
  final Color track;
  final double size;
  final double stroke;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _RingPainter(
          progress: progress?.clamp(0.0, 1.0),
          color: color,
          track: track,
          stroke: stroke,
        ),
        child: Center(child: child),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.progress,
    required this.color,
    required this.track,
    required this.stroke,
  });

  final double? progress;
  final Color color;
  final Color track;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final arc = rect.deflate(stroke / 2);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = track;
    canvas.drawArc(arc, 0, math.pi * 2, false, base);
    final p = progress;
    if (p == null || p <= 0) return;
    final fg = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawArc(arc, -math.pi / 2, math.pi * 2 * p, false, fg);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress ||
      old.color != color ||
      old.track != track ||
      old.stroke != stroke;
}

/// The fixed header's height, shared with the scrolling upper section so the
/// two draw one continuous doodle pattern. Measured after layout (it follows
/// the text size), so it is right from the second frame on.
class _HeaderHeight extends StatefulWidget {
  const _HeaderHeight({required this.child});
  final Widget child;

  /// Reports [child]'s height as the header's.
  static Widget measure({required Widget child}) =>
      _HeaderMeasure(child: child);

  /// Rebuilds [builder] with the header's height.
  static Widget listen(
    Widget Function(BuildContext context, double headerHeight) builder,
  ) => Builder(
    builder: (context) {
      final notifier = context
          .dependOnInheritedWidgetOfExactType<_HeaderHeightScope>()
          ?.notifier;
      if (notifier == null) return builder(context, 0);
      return ValueListenableBuilder<double>(
        valueListenable: notifier,
        builder: (context, h, _) => builder(context, h),
      );
    },
  );

  @override
  State<_HeaderHeight> createState() => _HeaderHeightState();
}

class _HeaderHeightState extends State<_HeaderHeight> {
  final ValueNotifier<double> _height = ValueNotifier<double>(0);

  @override
  void dispose() {
    _height.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _HeaderHeightScope(notifier: _height, child: widget.child);
}

class _HeaderHeightScope extends InheritedWidget {
  const _HeaderHeightScope({required this.notifier, required super.child});
  final ValueNotifier<double> notifier;

  @override
  bool updateShouldNotify(_HeaderHeightScope old) => old.notifier != notifier;
}

class _HeaderMeasure extends SingleChildRenderObjectWidget {
  const _HeaderMeasure({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderHeaderMeasure(
    context.dependOnInheritedWidgetOfExactType<_HeaderHeightScope>()?.notifier,
  );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderHeaderMeasure renderObject,
  ) {
    renderObject.notifier = context
        .dependOnInheritedWidgetOfExactType<_HeaderHeightScope>()
        ?.notifier;
  }
}

class _RenderHeaderMeasure extends RenderProxyBox {
  _RenderHeaderMeasure(this.notifier);
  ValueNotifier<double>? notifier;

  @override
  void performLayout() {
    super.performLayout();
    final n = notifier;
    final h = size.height;
    if (n != null && n.value != h) {
      // Never notify during layout: listeners rebuild next frame.
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (n.value != h) n.value = h;
      });
    }
  }
}

/// The soft join of the two tones. It reaches a little over both neighbours:
/// where a tone ends between two of the screen's dots, each side covers half
/// a dot, and a hairline of what lies behind would show through.
class _BlendPainter extends CustomPainter {
  _BlendPainter(this._upper, this._lower);

  final Color _upper;
  final Color _lower;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    canvas.drawRect(
      Rect.fromLTRB(0, -1, size.width, size.height + 1),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_upper, _lower],
        ).createShader(box),
    );
  }

  @override
  bool shouldRepaint(_BlendPainter old) =>
      old._upper != _upper || old._lower != _lower;
}
