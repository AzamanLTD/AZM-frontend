// lib/business_kit/paper_photo.dart
// =============================================================================
// PHOTOGRAPHING A PAPER: from the camera or the gallery, sharp enough to read
// and small enough to send.
// =============================================================================

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:image_picker/image_picker.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

typedef Photograph =
    Future<File?> Function(BuildContext context, ImageSource source);

Future<File?> pickPaper(BuildContext context, ImageSource source) async {
  final picked = await ImagePicker().pickImage(
    source: source,
    maxWidth: 2400,
    imageQuality: 90,
  );
  return picked == null ? null : File(picked.path);
}

/// Camera or gallery. Null when the sheet was closed.
Future<ImageSource?> askPaperSource(BuildContext context, String title) =>
    AzamanSheet.showWhisper<ImageSource>(
      context,
      builder: (sheet) => Consumer(
        builder: (sheet, ref, _) {
          final look = SettingsLook.of(AzTwoTone.of(ref.watch(themeProvider)));
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: look.ink,
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                SettingsRow(
                  key: const ValueKey('paper-camera'),
                  look: look,
                  icon: HugeIconsStroke.camera01,
                  title: 'Take a picture',
                  subtitle: 'The whole paper, in good light',
                  onTap: () => Navigator.of(sheet).pop(ImageSource.camera),
                ),
                SettingsRow(
                  key: const ValueKey('paper-gallery'),
                  look: look,
                  icon: HugeIconsStroke.image01,
                  title: 'Choose one from the phone',
                  onTap: () => Navigator.of(sheet).pop(ImageSource.gallery),
                ),
              ],
            ),
          );
        },
      ),
    );
