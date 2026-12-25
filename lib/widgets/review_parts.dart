// lib/widgets/review_parts.dart
// The stars of a review and the pictures in it, drawn the same for the
// customer who reads the reviews and the business that answers them.

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/screens/chat/media_viewer_screen.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/nav_transitions.dart';

/// One to five stars, spoken once.
class ReviewStars extends StatelessWidget {
  const ReviewStars({
    super.key,
    required this.stars,
    required this.ink,
    this.size = 15,
  });

  final int stars;
  final Color ink;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: stars == 1 ? '1 star of 5' : '$stars stars of 5',
    child: ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 5; i++)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 1.5),
              child: Icon(
                i < stars ? HugeIconsSolid.star : HugeIconsStroke.star,
                size: size,
                color: i < stars ? ink : ink.withValues(alpha: 0.4),
              ),
            ),
        ],
      ),
    ),
  );
}

/// The pictures a customer put in a review. A tap opens them large.
class ReviewPictures extends StatelessWidget {
  const ReviewPictures({super.key, required this.pictures, required this.id});

  final List<String> pictures;

  /// The review they belong to.
  final String id;

  static const _side = 76.0;

  void _open(BuildContext context, int at) => pushWithScaledTransition<void>(
    context,
    MediaViewerScreen(
      items: [
        for (final url in pictures) MediaViewerItem(url: url, type: 'IMAGE'),
      ],
      initialIndex: at,
      heroTag: 'review-$id',
    ),
  );

  @override
  Widget build(BuildContext context) => SizedBox(
    height: _side,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: pictures.length,
      separatorBuilder: (_, _) => const SizedBox(width: 8),
      itemBuilder: (context, i) => Semantics(
        button: true,
        image: true,
        label: 'Picture ${i + 1} of ${pictures.length}. Opens it large.',
        child: GestureDetector(
          key: ValueKey('review-picture-$id-$i'),
          onTap: () => _open(context, i),
          child: ClipRSuperellipse(
            borderRadius: BorderRadius.circular(20),
            child: AzamanNetworkImage(
              imageUrl: pictures[i],
              width: _side,
              height: _side,
            ),
          ),
        ),
      ),
    ),
  );
}
