// =============================================================================
// AZ PAPER PAGE
//
// The page a sheet of paper lies on: the shop's own colour above, a light wash
// of it below, and the sheet across both. Bills, payment details, receipts and
// the page that waits for a shop's answer share it, so they read as one thing.
//
// Also here: the small pieces printed on or under such a sheet.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/back_layers.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/theme/nav_band_clearance.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/az_logo_mark.dart';
import 'package:azaman/widgets/az_pull_to_refresh.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/paper/az_paper.dart';
import 'package:azaman/widgets/receipt/az_receipt_card.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/az_loading.dart';

/// The colours of one paper page, worked out from the shop's own colour.
@immutable
class AzPaperLook {
  const AzPaperLook._({
    required this.dark,
    required this.tone,
    required this.shop,
    required this.onShop,
    required this.ground,
    required this.print,
    required this.onGround,
  });

  factory AzPaperLook.of(String? accent, {required bool dark}) {
    final shop = shopColour(accent, dark: dark);
    final tone = AzPaperTone.of(dark: dark);
    return AzPaperLook._(
      dark: dark,
      tone: tone,
      shop: shop,
      onShop: inkOn(shop),
      ground: Color.alphaBlend(
        shop.withValues(alpha: dark ? 0.16 : 0.11),
        dark ? const Color(0xFF0E1214) : Colors.white,
      ),
      print: tone.print(shop),
      onGround: dark
          ? Colors.white
          : AzPaperTone.day.print(shopColour(accent, dark: false)),
    );
  }

  final bool dark;
  final AzPaperTone tone;

  /// The upper tone, and words on it.
  final Color shop;
  final Color onShop;

  /// The lower tone, and the shop's colour as words and buttons on it.
  final Color ground;
  final Color onGround;

  /// The shop's colour as print on the paper.
  final Color print;

  /// The shop's own colour, or Azaman blue for a shop that has none.
  static Color shopColour(String? hex, {required bool dark}) {
    final m = RegExp(r'^#?([0-9a-fA-F]{6})$').firstMatch(hex?.trim() ?? '');
    final colour = m == null
        ? AzReceiptCard.azamanBlue
        : Color(0xFF000000 | int.parse(m[1]!, radix: 16));
    if (!dark) return colour;
    final hsl = HSLColor.fromColor(colour);
    return hsl.withLightness((hsl.lightness * 0.72).clamp(0.0, 0.4)).toColor();
  }

  static Color inkOn(Color colour) =>
      colour.computeLuminance() > 0.4 ? const Color(0xFF15181C) : Colors.white;
}

class AzPaperPage extends ConsumerWidget {
  const AzPaperPage({
    super.key,
    required this.title,
    required this.accent,
    required this.builder,
    this.onRefresh,
    this.above,
    this.backKey,
  });

  final String title;

  /// The shop's colour as `#RRGGBB`, or null for Azaman's own.
  final String? accent;
  final Future<void> Function()? onRefresh;

  /// A line on the upper tone, between the title and the sheet.
  final Widget Function(AzPaperLook look)? above;
  final Widget Function(BuildContext context, AzPaperLook look) builder;
  final Key? backKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = AzPaperLook.of(
      accent,
      dark: ref.watch(themeProvider).colors.isDark,
    );
    final onStage = _OnStage.of(context);
    final face = Column(
      children: [
        _PaperBar(
          ink: look.onShop,
          title: title,
          backKey: backKey,
          buttons: !onStage,
        ),
        if (above case final above?)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 14),
            child: Align(alignment: Alignment.centerLeft, child: above(look)),
          )
        else
          const SizedBox(height: 26),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: builder(context, look),
        ),
      ],
    );
    return onStage
        ? face
        : _PaperGround(look: look, onRefresh: onRefresh, child: face);
  }
}

/// Several [AzPaperPage]s in one place. The ground, the back button and the
/// logo stay where they are, and only the paper slides on to the next step, or
/// back to the one before.
///
/// The last of [faces] is shown. The ones under it are kept as they were left,
/// so going back finds them so. Each needs a key of its own.
///
/// Full slides, Lite fades, Still changes at once.
class AzPaperStage extends ConsumerStatefulWidget {
  const AzPaperStage({
    super.key,
    required this.accent,
    required this.faces,
    required this.onBack,
    this.onRefresh,
    this.backKey,
  });

  final String? accent;
  final List<Widget> faces;

  /// Back, while there is more than one face. The first one leaves the page.
  final VoidCallback onBack;

  /// Give one for the whole life of the stage, or never: adding or taking it
  /// away rebuilds the faces, and what was typed in them is lost.
  final Future<void> Function()? onRefresh;
  final Key? backKey;

  @override
  ConsumerState<AzPaperStage> createState() => _AzPaperStageState();
}

class _AzPaperStageState extends ConsumerState<AzPaperStage>
    with SingleTickerProviderStateMixin {
  static const _time = Duration(milliseconds: 340);
  late final _move = AnimationController(vsync: this, duration: _time, value: 1)
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed && _leaving != null) {
        setState(() => _leaving = null);
      }
    });
  final _scroll = ScrollController();
  AzTier _tier = AzTier.still;

  /// The face on its way out, and whether the step was a step on.
  Widget? _leaving;
  bool _on = true;

  @override
  void didUpdateWidget(AzPaperStage old) {
    super.didUpdateWidget(old);
    final was = old.faces.last, now = widget.faces.last;
    if (was.key == now.key) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _on = !old.faces.any((face) => face.key == now.key);
    if (_scroll.hasClients && _scroll.offset != 0) {
      _tier == AzTier.full
          ? _scroll.animateTo(0, duration: _time, curve: Curves.easeOutCubic)
          : _scroll.jumpTo(0);
    }
    if (_tier == AzTier.still) {
      _leaving = null;
      _move.value = 1;
    } else {
      _leaving = was;
      _move.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _move.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _tier = azTierOf(context, ref);
    final look = AzPaperLook.of(
      widget.accent,
      dark: ref.watch(themeProvider).colors.isDark,
    );
    final top = widget.faces.last;
    final leaving = _leaving;
    return AzBackLayer(
      active: widget.faces.length > 1,
      // A page that is sending answers a back before this does.
      priority: AzBackPriority.page,
      onBack: widget.onBack,
      child: _PaperGround(
        look: look,
        onRefresh: widget.onRefresh,
        scroll: _scroll,
        child: _OnStage(
          child: Stack(
            alignment: Alignment.topCenter,
            children: [
              for (final face in [
                ...widget.faces,
                if (leaving != null &&
                    !widget.faces.any((face) => face.key == leaving.key))
                  leaving,
              ])
                _face(
                  face,
                  shown: face.key == top.key,
                  leaving: face.key == leaving?.key,
                ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: _PaperBar(ink: look.onShop, backKey: widget.backKey),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _face(Widget face, {required bool shown, required bool leaving}) =>
      Offstage(
        key: ValueKey(('paper-face', face.key)),
        offstage: !shown && !leaving,
        child: TickerMode(
          enabled: shown,
          child: IgnorePointer(
            ignoring: !shown,
            child: ExcludeSemantics(
              excluding: !shown,
              child: ExcludeFocus(
                excluding: !shown,
                child: AnimatedBuilder(
                  animation: _move,
                  child: face,
                  builder: (_, child) {
                    final t = Curves.easeOutCubic.transform(_move.value);
                    final far = (shown ? 1 - t : -t) * (_on ? 1 : -1);
                    final slides = _tier == AzTier.full;
                    // Paper is solid, so a sheet that travels does not fade.
                    return Transform.translate(
                      offset: Offset(
                        slides ? far * MediaQuery.sizeOf(context).width : 0,
                        0,
                      ),
                      child: Opacity(
                        opacity: slides ? 1 : (shown ? t : 1 - t),
                        child: child,
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
}

/// Tells a page that the ground and the buttons are already there.
class _OnStage extends InheritedWidget {
  const _OnStage({required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_OnStage>() != null;

  @override
  bool updateShouldNotify(_OnStage old) => false;
}

class _PaperGround extends StatelessWidget {
  const _PaperGround({
    required this.look,
    required this.child,
    this.onRefresh,
    this.scroll,
  });

  final AzPaperLook look;
  final Widget child;
  final Future<void> Function()? onRefresh;
  final ScrollController? scroll;

  @override
  Widget build(BuildContext context) {
    final page = LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        controller: scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: ColoredBox(
            color: look.ground,
            child: Stack(
              children: [
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: 300 + MediaQuery.paddingOf(context).top,
                  child: _upperTone(
                    look,
                    clear: MediaQuery.paddingOf(context).top + 80,
                  ),
                ),
                _content(context),
              ],
            ),
          ),
        ),
      ),
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value:
          (look.onShop == Colors.white
                  ? SystemUiOverlayStyle.light
                  : SystemUiOverlayStyle.dark)
              .copyWith(statusBarColor: Colors.transparent),
      child: Scaffold(
        backgroundColor: look.ground,
        body: Stack(
          children: [
            // Pulling past either end shows the tone that belongs there.
            Positioned.fill(
              child: Column(
                children: [
                  Expanded(child: ColoredBox(color: look.shop)),
                  Expanded(child: ColoredBox(color: look.ground)),
                ],
              ),
            ),
            if (onRefresh case final refresh?)
              AzPullToRefresh(onRefresh: refresh, child: page)
            else
              page,
          ],
        ),
      ),
    );
  }

  Widget _content(BuildContext context) => SafeArea(
    bottom: false,
    child: Align(
      alignment: Alignment.topCenter,
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(
          padding: EdgeInsets.only(
            bottom: navBandClearance(context) + kNavBandGap,
          ),
          child: child,
        ),
      ),
    ),
  );

  /// The doodles keep out of the first [clear] pixels on the left, where the
  /// title is.
  static Widget _upperTone(AzPaperLook look, {required double clear}) => Stack(
    fit: StackFit.expand,
    children: [
      DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              look.shop,
              look.shop,
              Color.lerp(look.shop, look.ground, 0.5)!,
              look.ground,
            ],
            stops: const [0, 0.56, 0.82, 1],
          ),
        ),
      ),
      AzDoodleWallpaper(
        page: DoodlePage.bills,
        ink: look.onShop,
        opacity: 0.16,
        fadeBottom: 150,
      ),
      Align(
        alignment: Alignment.topCenter,
        child: Container(
          height: clear,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: AlignmentDirectional.centerStart,
              end: AlignmentDirectional.centerEnd,
              colors: [look.shop, look.shop, look.shop.withValues(alpha: 0)],
              stops: const [0, 0.5, 0.75],
            ),
          ),
        ),
      ),
    ],
  );
}

/// Back, the title and the logo. On a stage the title slides with its page and
/// the buttons stay, so the two are drawn apart.
class _PaperBar extends StatelessWidget {
  const _PaperBar({
    required this.ink,
    this.title,
    this.backKey,
    this.buttons = true,
  });

  final Color ink;
  final String? title;
  final Key? backKey;
  final bool buttons;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 6, 20, 0),
    child: Row(
      children: [
        if (!buttons)
          const SizedBox(width: 48, height: 48)
        else
          Tooltip(
            message: 'Back',
            child: Semantics(
              button: true,
              label: 'Back',
              excludeSemantics: true,
              child: ScaleTap(
                key: backKey,
                onTap: () {
                  AzamanHaptics.nav();
                  Navigator.of(context).maybePop();
                },
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: Center(
                    child: Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: ink.withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        HugeIconsStroke.arrowLeft01,
                        color: ink,
                        size: 19,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(width: 6),
        Expanded(
          child: title == null
              ? const SizedBox.shrink()
              : Semantics(
                  header: true,
                  child: Text(
                    title!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AzText.display.copyWith(color: ink, fontSize: 26),
                  ),
                ),
        ),
        if (!buttons)
          const SizedBox(width: 23, height: 22)
        else
          ExcludeSemantics(
            child: AzLogoMark(
              outlineColor: ink,
              fillColor: ink,
              fill1: 1,
              fill2: 1,
              fill3: 1,
              size: const Size(23, 22),
            ),
          ),
      ],
    ),
  );
}

/// A heading printed on the paper.
class AzPaperTitle extends StatelessWidget {
  const AzPaperTitle(
    this.text, {
    super.key,
    required this.colour,
    this.size = 25,
    this.centred = false,
  });

  final String text;
  final Color colour;
  final double size;
  final bool centred;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      text,
      textAlign: centred ? TextAlign.center : null,
      style: TextStyle(
        fontFamily: 'DMSerifDisplay',
        color: colour,
        fontSize: size,
        height: 1.15,
      ),
    ),
  );
}

/// The shop's picture, or its first letter printed in its colour.
class AzShopMark extends StatelessWidget {
  const AzShopMark({
    super.key,
    required this.name,
    required this.url,
    required this.colour,
    required this.ink,
    this.size = 44,
  });

  final String? name;
  final String? url;
  final Color colour;
  final Color ink;
  final double size;

  @override
  Widget build(BuildContext context) {
    final said = name?.trim() ?? '';
    final letter = Center(
      child: said.isEmpty
          ? Icon(HugeIconsStroke.store01, color: ink, size: size / 2)
          : Text(
              said.characters.first.toUpperCase(),
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                fontFamily: 'DMSerifDisplay',
                color: ink,
                fontSize: size * 24 / 44,
                height: 1.1,
              ),
            ),
    );
    final link = url?.trim() ?? '';
    return ExcludeSemantics(
      child: ClipPath(
        clipper: ShapeBorderClipper(
          shape: ContinuousRectangleBorder(
            borderRadius: BorderRadius.circular(size * 26 / 44),
          ),
        ),
        child: ColoredBox(
          color: colour,
          child: SizedBox.square(
            dimension: size,
            child: link.isEmpty
                ? letter
                : AzamanNetworkImage(
                    imageUrl: link,
                    width: size,
                    height: size,
                    placeholder: (_, _) => letter,
                    errorWidget: (_, _, _) => letter,
                  ),
          ),
        ),
      ),
    );
  }
}

/// A soft button in the shop's colour, at least 48 high. Without [onTap] it is
/// shown dimmed and says it is off.
class AzPaperButton extends StatelessWidget {
  const AzPaperButton({
    super.key,
    required this.label,
    required this.icon,
    required this.colour,
    required this.onTap,
    this.solid = false,
    this.busy = false,
    this.height = 48,
  });

  final String label;
  final IconData icon;
  final Color colour;
  final VoidCallback? onTap;
  final bool solid;

  /// The work this button started is still going on.
  final bool busy;
  final double height;

  @override
  Widget build(BuildContext context) {
    final ink = solid ? AzPaperLook.inkOn(colour) : colour;
    final tap = busy ? null : onTap;
    final button = Container(
      constraints: BoxConstraints(minHeight: height),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: ShapeDecoration(
        color: solid ? colour : colour.withValues(alpha: 0.11),
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(30),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (busy)
            AzTurning(size: 18, color: ink)
          else
            Icon(icon, size: 18, color: ink),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: AzText.button.copyWith(
                color: ink,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
    return Semantics(
      button: true,
      enabled: tap != null,
      label: label,
      onTap: tap,
      excludeSemantics: true,
      child: tap == null
          ? Opacity(opacity: busy ? 1 : 0.5, child: button)
          : ScaleTap(onTap: tap, child: button),
    );
  }
}

/// A number or a name. One without a space, such as a bill number, stays on
/// one line and gets smaller, so its last digit is never left on its own.
class AzPaperValue extends StatelessWidget {
  const AzPaperValue(this.text, {super.key, required this.style, this.align});

  final String text;
  final TextStyle style;
  final TextAlign? align;

  @override
  Widget build(BuildContext context) {
    final words = Text(text, textAlign: align, style: style);
    return text.contains(RegExp(r'\s'))
        ? words
        : FittedBox(
            fit: BoxFit.scaleDown,
            alignment: align == TextAlign.right
                ? Alignment.centerRight
                : Alignment.centerLeft,
            child: words,
          );
  }
}

/// One fact on the paper: what it is, and under it what it says.
class AzPaperFact extends StatelessWidget {
  const AzPaperFact({
    super.key,
    required this.look,
    required this.label,
    required this.value,
  });

  final AzPaperLook look;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AzText.bodyS.copyWith(color: look.tone.soft)),
          const SizedBox(height: 1),
          Text(
            value,
            style: AzText.bodyL.copyWith(
              color: look.tone.ink,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    ),
  );
}

/// One fact on the paper with a button that copies it.
class AzPaperCopyLine extends StatefulWidget {
  const AzPaperCopyLine({
    super.key,
    required this.label,
    required this.value,
    required this.look,
    this.copies,
    this.large = false,
    this.rule = true,
  });

  final String label;
  final String value;

  /// What goes on the clipboard when it differs from what is printed.
  final String? copies;
  final AzPaperLook look;
  final bool large;
  final bool rule;

  @override
  State<AzPaperCopyLine> createState() => _AzPaperCopyLineState();
}

class _AzPaperCopyLineState extends State<AzPaperCopyLine> {
  bool _copied = false;

  @override
  void didUpdateWidget(AzPaperCopyLine old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) _copied = false;
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.copies ?? widget.value));
    AzamanHaptics.selection();
    if (mounted) setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final tone = widget.look.tone;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: widget.rule
          ? BoxDecoration(
              border: Border(bottom: BorderSide(color: tone.rule)),
            )
          : null,
      child: Row(
        children: [
          Expanded(
            child: MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.label,
                    style: AzText.bodyS.copyWith(color: tone.soft),
                  ),
                  const SizedBox(height: 1),
                  AzPaperValue(
                    widget.value,
                    style: AzText.bodyL.copyWith(
                      color: tone.ink,
                      fontSize: widget.large ? 22 : null,
                      height: widget.large ? 1.2 : null,
                      fontWeight: widget.large
                          ? FontWeight.w800
                          : FontWeight.w600,
                      fontFeatures: AzText.tabular,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          Semantics(
            button: true,
            label: _copied ? '${widget.label} copied' : 'Copy ${widget.label}',
            onTap: _copy,
            excludeSemantics: true,
            child: AzPaperButton(
              label: _copied ? 'Copied' : 'Copy',
              icon: _copied ? HugeIconsStroke.tick02 : HugeIconsStroke.copy01,
              colour: widget.look.print,
              onTap: _copy,
            ),
          ),
        ],
      ),
    );
  }
}

/// Two or three words side by side, one of them chosen.
class AzPaperTabs extends StatelessWidget {
  const AzPaperTabs({
    super.key,
    required this.labels,
    required this.chosen,
    required this.onChoose,
    required this.look,
  });

  final List<String> labels;
  final int chosen;
  final ValueChanged<int> onChoose;
  final AzPaperLook look;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(4),
    decoration: ShapeDecoration(
      color: look.print.withValues(alpha: 0.09),
      shape: ContinuousRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
    child: Row(
      children: [
        for (final (i, label) in labels.indexed)
          Expanded(
            child: Semantics(
              button: true,
              selected: i == chosen,
              inMutuallyExclusiveGroup: true,
              label: label,
              onTap: () => onChoose(i),
              excludeSemantics: true,
              child: ScaleTap(
                onTap: () {
                  AzamanHaptics.selection();
                  onChoose(i);
                },
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: i != chosen
                      ? null
                      : ShapeDecoration(
                          color: look.print,
                          shape: ContinuousRectangleBorder(
                            borderRadius: BorderRadius.circular(22),
                          ),
                        ),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AzText.button.copyWith(
                      color: i == chosen ? look.tone.sheet : look.tone.soft,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// How a field to type in looks on the paper.
InputDecoration azPaperField(
  AzPaperLook look,
  String label, {
  String? hint,
  String? error,
}) => InputDecoration(
  labelText: label,
  hintText: hint,
  errorText: error,
  errorMaxLines: 4,
  labelStyle: AzText.body.copyWith(color: look.tone.soft),
  hintStyle: AzText.body.copyWith(color: look.tone.soft),
  errorStyle: AzText.bodyS.copyWith(color: look.tone.cancelled),
  filled: true,
  fillColor: look.print.withValues(alpha: 0.07),
  border: OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide.none,
  ),
  focusedBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide(color: look.print, width: 1.5),
  ),
  focusedErrorBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide(color: look.tone.cancelled, width: 1.5),
  ),
);
