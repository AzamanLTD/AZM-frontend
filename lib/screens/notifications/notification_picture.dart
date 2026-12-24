/// The picture at the start of a ticket, a card or a row: a squircle with the
/// person's or the store's photo and a small badge for what it is about.
///
/// With no photo it shows the person's initial, and with nobody to name it
/// shows the kind's own symbol (then the small badge would say the same thing
/// twice, so it is left out).
library;

import 'package:flutter/material.dart';

import 'package:azaman/screens/activity/activity_widgets.dart'
    show activitySquircle;
import 'package:azaman/widgets/azaman_network_image.dart';

/// Whose picture belongs on a row, when the app knows.
typedef NotificationFace = ({String? photoUrl, String? name});

class NotificationPicture extends StatelessWidget {
  const NotificationPicture({
    super.key,
    required this.icon,
    required this.color,
    required this.ground,
    required this.dark,
    this.photoUrl,
    this.name,
    this.child,
    this.quiet = false,
    this.size = 50,
  });

  final IconData icon;

  /// The kind's colour: the badge, or the tile when there is no picture.
  final Color color;

  /// The colour the picture sits on, drawn as a ring round the badge.
  final Color ground;
  final bool dark;
  final String? photoUrl;
  final String? name;

  /// A drawn picture (a coach, for a trip) in place of a photo.
  final Widget? child;

  /// Already read: the tile steps back.
  final bool quiet;
  final double size;

  bool get _hasPhoto => photoUrl != null && photoUrl!.trim().isNotEmpty;
  bool get _hasName => name != null && name!.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
    // Lifted in dark mode and deepened in light, so the symbol still reads on
    // a tile over any card colour.
    final ink = Color.lerp(
      color,
      dark ? Colors.white : Colors.black,
      dark ? 0.4 : 0.35,
    )!;
    // Mixed into the ground, so whatever lies under the picture is covered.
    final tile = Color.alphaBlend(
      ink.withValues(alpha: quiet ? 0.10 : 0.18),
      ground,
    );
    final initial = Center(
      child: Text(
        _hasName
            ? String.fromCharCode(name!.trim().runes.first).toUpperCase()
            : '',
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          color: ink,
          fontSize: size * 0.4,
          fontWeight: FontWeight.w700,
          decoration: TextDecoration.none,
        ),
      ),
    );
    final bare = !_hasPhoto && !_hasName && child == null;
    final face = SizedBox(
      width: size,
      height: size,
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: activitySquircle(size)),
        child: ColoredBox(
          color: tile,
          child: _hasPhoto
              ? AzamanNetworkImage(
                  imageUrl: photoUrl,
                  width: size,
                  height: size,
                  placeholder: (_, _) => const SizedBox.shrink(),
                  errorWidget: (_, _, _) => _hasName
                      ? initial
                      : Icon(icon, size: size * 0.46, color: ink),
                )
              : child ??
                    (_hasName
                        ? initial
                        : Icon(
                            icon,
                            size: size * 0.46,
                            color: quiet ? ink.withValues(alpha: 0.72) : ink,
                          )),
        ),
      ),
    );
    if (bare) return ExcludeSemantics(child: face);
    return ExcludeSemantics(
      child: SizedBox(
        width: size + 4,
        height: size + 4,
        child: Stack(
          children: [
            face,
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: ShapeDecoration(
                  color: color,
                  shape: ContinuousRectangleBorder(
                    borderRadius: BorderRadius.circular(15),
                    side: BorderSide(color: ground, width: 2),
                  ),
                ),
                child: Icon(icon, size: 12, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
