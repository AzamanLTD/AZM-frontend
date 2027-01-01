import 'package:flutter/material.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/widgets/azaman_network_image.dart';

class ChatAvatar extends StatelessWidget {
  final String? imageUrl;
  final String name;
  final double size;
  final bool isOnline;
  final bool showOnlineDot;
  final String? heroTag;

  /// NEW-K: list rows render a true circle; chat/header contexts keep the
  /// default squircle. Default false preserves every existing caller.
  final bool circular;

  /// NEW-K: story-ring stroke, used only when [storyRing] is supplied.
  final double ringStrokeWidth;

  /// NEW-K: optional session story ring drawn OUTSIDE the avatar body. Null
  /// (the default) leaves the existing rendering untouched.
  final Gradient? storyRing;

  /// When set, the avatar is a rounded square with this corner radius (the
  /// chat list and chat header squircle) instead of the default continuous
  /// curve. Null keeps every existing caller unchanged.
  final double? cornerRadius;

  /// A calm initials fallback: a flat [fallbackFill] with [fallbackInk]
  /// initials instead of the name-hashed gradient. Both must be given.
  final Color? fallbackFill;
  final Color? fallbackInk;

  const ChatAvatar({
    super.key,
    this.imageUrl,
    required this.name,
    this.size = 48,
    this.isOnline = false,
    this.showOnlineDot = false,
    this.heroTag,
    this.circular = false,
    this.ringStrokeWidth = 2.0,
    this.storyRing,
    this.cornerRadius,
    this.fallbackFill,
    this.fallbackInk,
  });

  @override
  Widget build(BuildContext context) {
    final hasImage = imageUrl != null && imageUrl!.isNotEmpty;
    final gradient = _nameGradient(name);
    final avatar = _buildAvatar(hasImage, gradient);
    if (heroTag != null && !MediaQuery.disableAnimationsOf(context)) {
      return Hero(
        tag: heroTag!,
        flightShuttleBuilder: _avatarFlightShuttle,
        child: avatar,
      );
    }
    return avatar;
  }

  Widget _buildAvatar(bool hasImage, Gradient gradient) {
    // Squircle curvature matches StoryRing's proportions (2026-07-06); the
    // circular flag switches list rows to a true circle without touching the
    // chat/header default.
    final ShapeBorder shape = circular
        ? const CircleBorder()
        : cornerRadius != null
        ? RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(cornerRadius!),
          )
        : ContinuousRectangleBorder(
            borderRadius: BorderRadius.circular(size * 0.5),
          );
    final calm = fallbackFill != null && fallbackInk != null;

    final body = SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            decoration: ShapeDecoration(
              shape: shape,
              color: !hasImage && calm ? fallbackFill : null,
              // Kept behind a picture too: the initials that stand in for one
              // that is loading or missing are white and need it.
              gradient: calm ? null : gradient,
            ),
            child: ClipPath(
              clipper: ShapeBorderClipper(shape: shape),
              child: hasImage
                  ? AzamanNetworkImage(
                      imageUrl: imageUrl!,
                      fit: BoxFit.cover,
                      width: size,
                      height: size,
                      placeholder: (_, __) => _initialsWidget(name, size),
                      errorWidget: (_, __, ___) => _initialsWidget(name, size),
                    )
                  : _initialsWidget(name, size),
            ),
          ),
          if (showOnlineDot)
            Positioned(
              bottom: size * 0.02,
              right: size * 0.02,
              child: _OnlineDot(size: size * 0.28, isOnline: isOnline),
            ),
        ],
      ),
    );

    if (storyRing == null) return body;
    return Container(
      width: size + ringStrokeWidth * 2 + 4,
      height: size + ringStrokeWidth * 2 + 4,
      decoration: BoxDecoration(
        shape: circular ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circular
            ? null
            : BorderRadius.circular((size + 8) * 0.42),
        gradient: storyRing,
      ),
      padding: EdgeInsets.all(ringStrokeWidth + 2),
      child: body,
    );
  }

  Widget _initialsWidget(String name, double size) {
    final initial = name.isNotEmpty ? name.characters.first.toUpperCase() : '?';
    final calm = fallbackFill != null && fallbackInk != null;
    final text = Center(
      child: Text(
        initial,
        style: TextStyle(
          color: calm ? fallbackInk : Colors.white,
          fontWeight: calm ? FontWeight.w600 : FontWeight.w700,
          fontSize: size * 0.38,
        ),
      ),
    );
    // The image placeholder sits inside the shape, so it carries the
    // calm fill itself.
    return calm ? ColoredBox(color: fallbackFill!, child: text) : text;
  }

  static Widget _avatarFlightShuttle(
    BuildContext flightContext,
    Animation<double> animation,
    HeroFlightDirection direction,
    BuildContext fromContext,
    BuildContext toContext,
  ) {
    final reduce = MediaQuery.disableAnimationsOf(flightContext);
    final t = Curves.easeOutCubic.transform(animation.value);
    return Opacity(
      opacity: reduce ? 1.0 : t.clamp(0.0, 1.0),
      child: fromContext.widget,
    );
  }

  LinearGradient _nameGradient(String name) {
    int hash = 0;
    for (int i = 0; i < name.length; i++) {
      hash = (hash * 31 + name.codeUnitAt(i)) & 0x7FFFFFFF;
    }
    final hue1 = (hash % 360).toDouble();
    final hue2 = ((hash ~/ 360) % 360).toDouble();
    return LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        HSLColor.fromAHSL(1.0, hue1, 0.55, 0.45).toColor(),
        HSLColor.fromAHSL(1.0, hue2, 0.50, 0.35).toColor(),
      ],
    );
  }
}

/// The presence dot. It breathes [_breaths] times when the person is seen
/// online, then rests: a dot that never stopped kept the whole conversation
/// being drawn sixty times a second for as long as it was open.
class _OnlineDot extends StatefulWidget {
  final double size;
  final bool isOnline;
  const _OnlineDot({required this.size, required this.isOnline});

  @override
  State<_OnlineDot> createState() => _OnlineDotState();
}

class _OnlineDotState extends State<_OnlineDot>
    with SingleTickerProviderStateMixin {
  static const int _breaths = 3;

  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );
  late final Animation<double> _scale = _breath.drive(
    Tween<double>(
      begin: 1,
      end: 1.3,
    ).chain(CurveTween(curve: Curves.easeInOut)),
  );
  bool _breathed = false;

  void _sync() {
    if (!widget.isOnline || !AzMotion.of(context).travel) {
      _breath.value = 0;
      _breathed = false;
    } else if (!_breathed) {
      _breathed = true;
      _breath.repeat(reverse: true, count: _breaths * 2);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_OnlineDot old) {
    super.didUpdateWidget(old);
    if (old.isOnline != widget.isOnline) _sync();
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScaleTransition(
    scale: _scale,
    child: Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        color: widget.isOnline ? const Color(0xFF02C076) : Colors.grey,
        shape: BoxShape.circle,
        border: Border.all(
          color: Theme.of(context).scaffoldBackgroundColor,
          width: 2,
        ),
      ),
    ),
  );
}
