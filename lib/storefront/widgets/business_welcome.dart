import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:azaman/storefront/widgets/store_entry.dart';
import 'package:azaman/storefront/widgets/business_tide.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/merchant_identity.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/az_squircle.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/two_tone/tone_tide.dart';

/// An unavailable service keeps its explanation but has no action.
@immutable
class WelcomeChoice {
  const WelcomeChoice({
    required this.label,
    required this.detail,
    required this.icon,
    this.onTap,
  });

  final String label;
  final String detail;
  final Widget icon;
  final VoidCallback? onTap;
}

/// The host owns the selected outlet, service availability and routing.
/// All destinations are usable during the entrance, even before a logo loads.
class BusinessWelcome extends StatelessWidget {
  const BusinessWelcome({
    super.key,
    required this.name,
    this.source,
    this.location,
    this.logoUrl,
    required this.brand,
    required this.template,
    required this.motion,
    required this.question,
    required this.choices,
    this.preparing = false,
    required this.browseLabel,
    required this.onBrowse,
    required this.onBack,
  });

  final String name;
  final GlobalKey? source;
  final String? location;
  final String? logoUrl;
  final Color brand;
  final String template;
  final String motion;
  final String question;
  final List<WelcomeChoice> choices;
  final bool preparing;
  final String browseLabel;
  final VoidCallback onBrowse;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final palette = _Colors(brand);
    final entering = StoreEntrySurface.of(context);
    final title = name.trim().isEmpty ? '—' : name.trim();
    final place = location?.trim() ?? '';
    final safe = MediaQuery.paddingOf(context);
    return Material(
      color: palette.paper,
      child: AzTierBuilder(
        builder: (context, preference) {
          final tier =
              AzMotion.of(context).travel &&
                  !MediaQuery.disableAnimationsOf(context)
              ? preference
              : AzTier.still;
          final full = tier == AzTier.full;
          final duration = switch (tier) {
            // A Marketplace route already owns the rise. Start showing the
            // merchant straight away, even if the route finished while the
            // store details were in flight.
            AzTier.full =>
              entering
                  ? ToneTideHost.duration
                  : const Duration(milliseconds: 940),
            AzTier.lite => const Duration(milliseconds: 250),
            AzTier.still => Duration.zero,
          };
          return LayoutBuilder(
            builder: (context, bounds) {
              final height = (bounds.maxHeight * .47)
                  .clamp(270.0, 386.0)
                  .toDouble();
              final inset = bounds.maxWidth < 360 ? 20.0 : 26.0;
              final side = bounds.maxWidth < 360 ? 88.0 : 106.0;

              return ClipRect(
                child: TweenAnimationBuilder<double>(
                  duration: duration,
                  tween: Tween(
                    begin: tier == AzTier.still ? 1.0 : 0.0,
                    end: 1.0,
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _identity(
                          height,
                          inset,
                          side,
                          palette,
                          safe,
                          full,
                          entering,
                          duration,
                          title,
                          place,
                        ),
                        TweenAnimationBuilder<double>(
                          duration: duration,
                          tween: Tween(
                            begin: tier == AzTier.still ? 1.0 : 0.0,
                            end: 1.0,
                          ),
                          // When outlet data arrives after the entrance, ease
                          // just the choices into place. Keep the logo still
                          // and remove stale actions immediately on refresh.
                          child: AnimatedOpacity(
                            key: const ValueKey('welcome-services'),
                            opacity: preparing ? 0 : 1,
                            alwaysIncludeSemantics: true,
                            duration: switch (tier) {
                              AzTier.full => AzMotion.tokens(context).base,
                              AzTier.lite => AzMotion.tokens(context).fast,
                              AzTier.still => Duration.zero,
                            },
                            curve: AzMotion.tokens(context).decelerate,
                            child: preparing
                                ? const SizedBox.shrink()
                                : _body(palette, safe, inset),
                          ),
                          builder: (context, t, child) {
                            final shown = full
                                ? Interval(
                                    entering ? .36 : .60,
                                    entering ? .76 : .98,
                                    curve: Curves.easeOut,
                                  ).transform(t)
                                : t;
                            return Opacity(
                              alwaysIncludeSemantics: true,
                              opacity: shown,
                              child: Transform.translate(
                                offset: Offset(0, full ? 10 * (1 - shown) : 0),
                                child: child,
                              ),
                            );
                          },
                        ),
                        if (preparing)
                          Padding(
                            padding: EdgeInsets.symmetric(horizontal: inset),
                            child: _WaitingLabel(
                              'Checking available services…',
                              color: palette.muted,
                            ),
                          ),
                      ],
                    ),
                  ),
                  builder: (context, t, content) {
                    final rise = full && !entering
                        ? const Interval(
                            0,
                            .73,
                            curve: Curves.easeInOutCubic,
                          ).transform(t)
                        : 1.0;
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        if (full && rise < 1)
                          ColoredBox(
                            color: palette.ink,
                            child: CustomPaint(
                              key: const Key('welcome-fill'),
                              painter: BusinessWater(
                                level:
                                    (template == 'curtain' ? .76 : .56) *
                                        (1 - rise) -
                                    .07 * rise,
                                ink: palette.ink,
                                paper: palette.paper,
                                phase: t,
                                energy: math.sin(math.pi * rise),
                              ),
                            ),
                          ),
                        content!,
                        PositionedDirectional(
                          top: safe.top + 4,
                          start: safe.left + 10,
                          child: _entryBack(
                            context,
                            rise < .84 ? palette.paper : palette.ink,
                            onBack,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget _identity(
    double height,
    double inset,
    double side,
    _Colors palette,
    EdgeInsets safe,
    bool full,
    bool entering,
    Duration duration,
    String title,
    String place,
  ) => ConstrainedBox(
    constraints: BoxConstraints(minHeight: height),
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        inset + safe.left,
        safe.top + 54,
        inset + safe.right,
        48,
      ),
      child: Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: full ? 0.0 : 1.0, end: 1.0),
          duration: full ? duration : Duration.zero,
          builder: (context, t, child) {
            final shown = Interval(
              entering ? 0 : .37,
              .83,
              curve: Curves.easeOutCubic,
            ).transform(t);
            return Opacity(
              key: const ValueKey('welcome-identity'),
              alwaysIncludeSemantics: true,
              opacity: shown,
              child: Transform.translate(
                offset: Offset(0, (1 - shown) * 16),
                child: child,
              ),
            );
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _mark(
                full,
                entering,
                duration,
                WelcomeMark(
                  key: source,
                  paper: palette.paper,
                  ink: palette.ink,
                  child: _logo(title, palette, side),
                ),
              ),
              const SizedBox(height: 13),
              Semantics(
                header: true,
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'DMSerifDisplay',
                    fontSize: side == 106 ? 46 : 38,
                    letterSpacing: -1.6,
                    height: 1.04,
                    color: palette.ink,
                  ),
                ),
              ),
              if (place.isNotEmpty) ...[
                const SizedBox(height: 15),
                Text(
                  place.toUpperCase(),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    color: palette.ink,
                    fontSize: 11,
                    letterSpacing: 1.4,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );

  Widget _body(_Colors palette, EdgeInsets safe, double inset) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          inset + safe.left,
          39,
          inset + safe.right,
          safe.bottom + 28,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                question,
                style: TextStyle(
                  color: palette.ink,
                  fontFamily: 'Inter',
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.8,
                ),
              ),
            ),
            const SizedBox(height: 20),
            for (final choice in choices) _ChoiceRow(choice, palette),
            const SizedBox(height: 26),
            Center(
              child: TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: palette.ink,
                  minimumSize: const Size(48, 48),
                ),
                onPressed: onBrowse,
                child: Text(
                  browseLabel,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    decoration: TextDecoration.underline,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _mark(bool full, bool entering, Duration duration, Widget logo) =>
      TweenAnimationBuilder<double>(
        duration: full ? duration : Duration.zero,
        tween: Tween(begin: full ? 0.0 : 1.0, end: 1.0),
        curve: Interval(
          entering ? 0 : .33,
          .87,
          curve: motion == 'reveal'
              ? const Cubic(.2, .7, .1, 1)
              : const Cubic(.26, .79, .3, 1),
        ),
        builder: (context, t, mark) {
          if (!full || t == 1) return mark!;
          final y = t < .7 ? 14 - 16 * t / .7 : -2 * (1 - t) / .3;
          final settling = Opacity(
            opacity: t,
            child: Transform.translate(
              offset: Offset(0, y),
              child: Transform.scale(scale: 1 - y * .005, child: mark),
            ),
          );
          // On a routed visit the page already has a moving waterline. Let
          // Curtain uncover the mark itself without starting another page wipe.
          if (template == 'curtain' || motion == 'reveal') {
            return ClipPath(
              key: const ValueKey('welcome-mark-edge'),
              clipper: _Reveal(t, curtain: template == 'curtain'),
              child: motion == 'reveal' ? mark : settling,
            );
          }
          return settling;
        },
        child: logo,
      );

  Widget _logo(String title, _Colors palette, double side) {
    final url = logoUrl?.trim() ?? '';
    final initials = storefrontInitials(title);
    final fallback = Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          initials,
          style: TextStyle(
            fontFamily: 'DMSerifDisplay',
            color: palette.paper,
            fontSize: side * .45,
            height: 1,
          ),
        ),
      ),
    );
    return ExcludeSemantics(
      child: AzSquircle(
        side: side,
        color: palette.ink,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: url.isEmpty
              ? fallback
              : AzamanNetworkImage(
                  imageUrl: url,
                  width: side - 16,
                  height: side - 16,
                  fit: BoxFit.contain,
                  placeholder: (_, _) => fallback,
                  errorWidget: (_, _, _) => fallback,
                ),
        ),
      ),
    );
  }
}

class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow(this.choice, this.palette);
  final WelcomeChoice choice;
  final _Colors palette;

  @override
  Widget build(BuildContext context) {
    final enabled = choice.onTap != null;
    final color = enabled ? palette.ink : palette.muted;
    return Semantics(
      button: true,
      enabled: enabled,
      excludeSemantics: true,
      label: [
        choice.label,
        if (choice.detail.isNotEmpty) choice.detail,
      ].join('. '),
      onTap: choice.onTap,
      child: InkWell(
        onTap: choice.onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: palette.ink.withValues(alpha: .18)),
            ),
          ),
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: Row(
            children: [
              IconTheme(
                data: IconThemeData(size: 27, color: color),
                child: SizedBox.square(dimension: 28, child: choice.icon),
              ),
              const SizedBox(width: 17),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      choice.label,
                      style: TextStyle(
                        color: color,
                        fontFamily: 'Inter',
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -.45,
                      ),
                    ),
                    if (choice.detail.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        choice.detail,
                        style: TextStyle(
                          color: color,
                          fontFamily: 'Inter',
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (enabled) ...[
                const SizedBox(width: 12),
                Icon(HugeIconsStroke.arrowRight01, size: 19, color: color),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

Widget _entryBack(BuildContext context, Color ink, VoidCallback onBack) =>
    IconButton(
      onPressed: onBack,
      tooltip: MaterialLocalizations.of(context).backButtonTooltip,
      constraints: const BoxConstraints.tightFor(width: 48, height: 48),
      color: ink,
      icon: const Icon(HugeIconsStroke.arrowLeft01, size: 25),
    );

/// A quiet continuation of the rising sheet while the business resolves.
/// Fast reads never flash a spinner or expose a second loading layout.
class OpeningStore extends StatelessWidget {
  const OpeningStore({super.key});
  @override
  Widget build(BuildContext context) {
    final palette = _Colors(const Color(0xff193b36));
    return Material(
      color: palette.paper,
      child: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Align(
              alignment: AlignmentDirectional.topStart,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: 10, top: 4),
                child: _entryBack(
                  context,
                  palette.ink,
                  () => Navigator.maybePop(context),
                ),
              ),
            ),
            Center(child: _WaitingLabel('Opening store…', color: palette.ink)),
          ],
        ),
      ),
    );
  }
}

/// Keep slow connections understandable without scheduling animation frames
/// during the wait. A fast response cancels the label before it can flash.
class _WaitingLabel extends StatefulWidget {
  const _WaitingLabel(this.label, {required this.color});
  final String label;
  final Color color;

  @override
  State<_WaitingLabel> createState() => _WaitingLabelState();
}

class _WaitingLabelState extends State<_WaitingLabel> {
  late final Timer _timer;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 720), () {
      setState(() => _visible = true);
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    label: widget.label,
    excludeSemantics: true,
    child: _visible
        ? Text(
            widget.label,
            textAlign: TextAlign.center,
            style: TextStyle(color: widget.color),
          )
        : const SizedBox.shrink(),
  );
}

class _Colors {
  _Colors(Color brand) {
    final opaque = brand.withValues(alpha: 1);
    final hue = HSVColor.fromColor(opaque).hue;
    paper = switch (hue) {
      >= 180 && < 270 => const Color(0xffeef6ff),
      >= 80 && < 180 => const Color(0xfff3efdc),
      >= 5 && < 22 => const Color(0xffffefda),
      _ => const Color(0xfffff6e7),
    };
    final light = paper.computeLuminance() + .05;
    double contrast(Color c) => light / (c.computeLuminance() + .05);
    var dark = opaque;
    while (contrast(dark) < 7) {
      dark = Color.lerp(dark, Colors.black, .1)!;
    }
    ink = dark;
    var quiet = Color.lerp(ink, paper, .28)!;
    while (contrast(quiet) < 4.5) {
      quiet = Color.lerp(quiet, ink, .1)!;
    }
    muted = quiet;
  }

  late final Color ink;
  late final Color paper;
  late final Color muted;
}

class _Reveal extends CustomClipper<Path> {
  const _Reveal(this.progress, {required this.curtain});
  final double progress;
  final bool curtain;
  @override
  Path getClip(Size size) {
    final path = Path()..moveTo(0, size.height);
    final level = size.height * (1 - progress);
    final energy = math.sin(math.pi * progress) * (curtain ? 1.3 : 1);
    final phase = progress * (curtain ? -1.75 : 1.75);
    for (var i = 0; i <= 24; i++) {
      final x = i / 24;
      final a = 6.8 * x + phase;
      path.lineTo(
        x * size.width,
        level + energy * (7 * math.sin(a) + 2 * math.sin(2 * a + .7)),
      );
    }
    return path
      ..lineTo(size.width, size.height)
      ..close();
  }

  @override
  bool shouldReclip(_Reveal old) =>
      old.progress != progress || old.curtain != curtain;
}
