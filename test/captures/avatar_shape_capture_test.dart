// Pictures of the people and shops that were round, in the house shape.
//
//   $env:AZ_CAPTURE=1; flutter test test/captures/avatar_shape_capture_test.dart --update-goldens
//
// writes PNGs to docs/screenshots/avatar_shape/.

import 'dart:io';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/profile/az_profile_header.dart';
import 'package:azaman/widgets/review_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'capture_kit.dart';

/// Set to `before` to draw the pictures of an older checkout.
final _when = Platform.environment['AZ_WHEN'] ?? 'after';

void main() {
  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';
    final colors = ThemeProvider.getColors(
      dark ? AzamanTheme.dark : AzamanTheme.light,
    );
    testWidgets('avatars $mode', (tester) async {
      await capturePage(
        tester,
        file: 'avatar_shape/${_when}_$mode.png',
        dark: dark,
        size: const Size(360, 640),
        page: Scaffold(
          backgroundColor: colors.background,
          body: ListView(
            padding: EdgeInsets.zero,
            children: [
              const AzProfileHeader(
                name: 'Ama Serwaa',
                seed: 3,
                handle: '@ama',
              ),
              const SizedBox(height: 16),
              for (final (name, day) in const [
                ('Kofi Mensah', 'Yesterday, 18:20'),
                ('Efua Boateng', 'Monday, 09:05'),
              ])
                ListTile(
                  leading: AzamanRoundPicture(
                    radius: 26,
                    imageUrl: null,
                    backgroundColor: colors.accentSurface,
                    fallback: Text(
                      name[0],
                      style: TextStyle(fontSize: 20, color: colors.accent),
                    ),
                  ),
                  title: Text(name),
                  subtitle: Text(day),
                ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: ReviewCard(
                  review: BusinessReview(
                    id: 'r1',
                    businessProfileId: 'b1',
                    reviewerId: 1,
                    rating: 5,
                    sourceType: 'ORDER',
                    createdAt: DateTime.now().subtract(const Duration(days: 2)),
                    reviewerUsername: 'yaw',
                    comment: 'Waakye was still hot when it came.',
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }, skip: !capturing);
  }
}
