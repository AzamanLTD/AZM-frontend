// The "Testing" tag: the shop belongs to Azaman and is there for trying
// features. It stands where a verified mark would, on cards, store pages,
// checkout and orders, so nobody mistakes the shop for a real one.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_text.dart';

/// What a screen reader says for the tag.
const kTestingBusinessLabel = 'Testing business. No real payments.';

class TestingTag extends ConsumerWidget {
  /// The colour of the words and icon where the tag does not sit on the
  /// theme's own surface (a cover, the upper tone).
  final Color? ink;

  /// The fill under the words; a light wash of [ink] when null.
  final Color? fill;

  const TestingTag({super.key, this.ink, this.fill});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final color =
        ink ?? ref.watch(themeProvider.select((t) => t.colors)).textPrimary;
    return Semantics(
      label: kTestingBusinessLabel,
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: ShapeDecoration(
          color: fill ?? color.withValues(alpha: .1),
          shape: StadiumBorder(
            side: BorderSide(color: color.withValues(alpha: .45)),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(HugeIconsStroke.labs, size: 12, color: color),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                'Testing',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AzText.caption.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A shop's name with the tag after it when the shop is a testing one; the
/// name alone otherwise, exactly as it was.
class NameWithTestingTag extends StatelessWidget {
  final Widget name;
  final bool isTesting;
  final Color? ink;

  const NameWithTestingTag({
    super.key,
    required this.name,
    required this.isTesting,
    this.ink,
  });

  @override
  Widget build(BuildContext context) => !isTesting
      ? name
      : Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            name,
            TestingTag(ink: ink),
          ],
        );
}
