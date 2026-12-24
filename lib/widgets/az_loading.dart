import 'package:flutter/material.dart';

import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart'
    show AzTwoToneScope;

/// The two ways the app says "wait".
///
/// * [AzLoadingRows] for a page or a section that has nothing to show yet: the
///   shape of what is coming, so the page does not jump when it arrives.
/// * [AzTurning] for one thing that is busy: a button that was pressed, the
///   next lot of a long list, a code being made.
///
/// Do not draw a spinner by hand. A thing whose progress is known uses a bar
/// or a ring with a value instead.

/// A small turning mark. It takes the ink of the words around it, so inside a
/// button it is always readable on the button's own fill.
class AzTurning extends StatelessWidget {
  const AzTurning({
    super.key,
    this.size = 20,
    this.color,
    this.label = 'Loading',
  });

  final double size;

  /// Defaults to the ink of the surrounding text.
  final Color? color;

  /// What a screen reader says.
  final String label;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CircularProgressIndicator(
      strokeWidth: size < 24 ? 2 : 2.6,
      strokeCap: StrokeCap.round,
      color: color ?? DefaultTextStyle.of(context).style.color,
      semanticsLabel: label,
    ),
  );
}

/// The shape of a list that is still on its way: a picture and two lines, a
/// few times. It breathes slowly, and stands still for less motion.
///
/// It can stand anywhere a list or a spinner stood: as a page's body, inside a
/// scrolling page, or in a short box, where the rows that do not fit are cut.
class AzLoadingRows extends StatefulWidget {
  const AzLoadingRows({
    super.key,
    this.rows = 5,
    this.pictures = true,
    this.ink,
    this.label = 'Loading',
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
  });

  final int rows;

  /// Whether each row starts with a picture, as people and shops do.
  final bool pictures;

  /// Defaults to the ink of the lower tone, or of the surrounding text on a
  /// page without two tones.
  final Color? ink;

  /// What a screen reader says, once for all the rows.
  final String label;

  final EdgeInsets padding;

  @override
  State<AzLoadingRows> createState() => _AzLoadingRowsState();
}

class _AzLoadingRowsState extends State<AzLoadingRows>
    with SingleTickerProviderStateMixin {
  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
    value: 1,
  );
  late final Animation<double> _fade = _breath.drive(
    Tween<double>(
      begin: 0.5,
      end: 1,
    ).chain(CurveTween(curve: Curves.easeInOut)),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!AzMotion.of(context).travel) {
      _breath
        ..stop()
        ..value = 1;
    } else if (!_breath.isAnimating) {
      _breath.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ink =
        widget.ink ??
        AzTwoToneScope.maybeOf(context)?.lower.textPrimary ??
        DefaultTextStyle.of(context).style.color ??
        Theme.of(context).colorScheme.onSurface;
    final fill = ink.withValues(alpha: 0.12);
    Widget bar(double part, double height) => FractionallySizedBox(
      widthFactor: part,
      child: Container(
        height: height,
        decoration: BoxDecoration(color: fill, borderRadius: AzRadius.brXs),
      ),
    );
    return Semantics(
      container: true,
      label: widget.label,
      child: ExcludeSemantics(
        child: SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          primary: false,
          child: RepaintBoundary(
            child: FadeTransition(
              opacity: _fade,
              child: Padding(
                padding: widget.padding,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < widget.rows; i++)
                      Padding(
                        padding: EdgeInsets.only(top: i == 0 ? 0 : 18),
                        child: Row(
                          children: [
                            if (widget.pictures) ...[
                              Container(
                                width: 44,
                                height: 44,
                                decoration: ShapeDecoration(
                                  color: fill,
                                  shape: const ContinuousRectangleBorder(
                                    borderRadius: BorderRadius.all(
                                      Radius.circular(26),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                            ],
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // Uneven, as names are.
                                  bar(const [0.52, 0.4, 0.6][i % 3], 13),
                                  const SizedBox(height: 9),
                                  bar(const [0.8, 0.66, 0.72][i % 3], 11),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
