// lib/photo_studio/photo_studio.dart
// =============================================================================
// Product Photo Studio: the way in.
//
//   final photo = await openProductPhotoStudio(context, accent: colors.accent);
//
// asks where the photo comes from (camera or gallery), opens the editor, and
// when staff tap Done uploads the finished picture and its cut-out. It
// returns the uploaded [ProductPhoto], or null when they backed out. The
// editor stays open if the upload fails, so the edit is never lost to a bad
// connection.
// =============================================================================

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../services/api_client.dart';
import '../services/business_service.dart';
import 'photo_studio_screen.dart';
import 'studio_canvas.dart';
import 'studio_export.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:hugeicons_pro/hugeicons.dart';

/// A product picture made in the studio, uploaded.
class ProductPhoto {
  const ProductPhoto({
    required this.imageUrl,
    this.cutoutUrl,
    this.edit = const {},
  });

  /// The finished picture: first in the product's `imageUrls`.
  final String imageUrl;

  /// The product alone on a transparent background, when one was made.
  final String? cutoutUrl;

  /// The record of the edit.
  final Map<String, dynamic> edit;

  /// What is saved in the product's `media`.
  Map<String, dynamic> get media => {
    if (cutoutUrl != null) 'cutoutUrl': cutoutUrl,
    'studio': edit,
  };

  /// [existing] with this picture put first (and not repeated), at most ten.
  List<String> firstAmong(List<String> existing) =>
      [imageUrl, ...existing.where((u) => u != imageUrl)].take(10).toList();
}

/// Uploads a file and returns its address. Swapped out in tests.
typedef StudioUpload = Future<String> Function(File file);

/// The address an upload answered with. An answer without a usable one (the
/// business service turns a missing address into the word "null") is a failed
/// upload, not a photo.
String _uploadedAddress(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null ||
      uri.host.isEmpty ||
      !(uri.isScheme('https') || uri.isScheme('http'))) {
    throw const StudioSaveFailure(
      'The server did not confirm your photo. Tap Done again. Your edit is still here.',
    );
  }
  return url;
}

/// Uploads what the editor made, then removes the files from this phone (a
/// second try makes them again). Throws [StudioSaveFailure] with a sentence
/// for staff when it did not work.
Future<ProductPhoto> uploadStudioOutput(
  StudioOutput output,
  StudioUpload upload,
) async {
  try {
    final imageUrl = _uploadedAddress(await upload(output.picture));
    String? cutoutUrl;
    final cutout = output.cutout;
    if (cutout != null) {
      try {
        cutoutUrl = _uploadedAddress(await upload(cutout));
      } catch (_) {
        // The picture is what customers see; the cut-out is an extra. A
        // picture that uploaded is not thrown away because its cut-out did
        // not.
        cutoutUrl = null;
      }
    }
    return ProductPhoto(
      imageUrl: imageUrl,
      cutoutUrl: cutoutUrl,
      edit: output.edit,
    );
  } on StudioSaveFailure {
    rethrow;
  } catch (e) {
    final status = refusalStatus(e);
    throw StudioSaveFailure(
      status == 403
          ? 'You are not allowed to upload product photos for this business. Ask the owner for the product photos right.'
          : status == 413 || status == 415
          ? 'This picture was refused by the server. Try a different photo.'
          : 'Your photo could not be uploaded. Check your connection and tap Done again. Your edit is still here.',
    );
  } finally {
    await output.deleteFiles();
  }
}

/// The HTTP status behind [error], when it came from the server (the
/// business service and the API client each have their own error type).
int? refusalStatus(Object error) => switch (error) {
  BusinessServiceException e => e.statusCode,
  ApiException e => e.statusCode,
  _ => null,
};

/// Asks where the product photo comes from.
Future<ImageSource?> showStudioSourceSheet(
  BuildContext context, {
  required Color accent,
}) {
  Widget option(
    BuildContext context,
    String key,
    IconData icon,
    String title,
    String body,
    ImageSource source,
  ) => MergeSemantics(
    child: Semantics(
      button: true,
      child: InkWell(
        key: ValueKey(key),
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.of(context).pop(source),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: StudioPalette.raised,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: StudioPalette.line),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: StudioPalette.text,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      body,
                      style: const TextStyle(
                        color: StudioPalette.textDim,
                        fontSize: 12.5,
                        height: 1.3,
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
  );

  return showModalBottomSheet<ImageSource>(
    context: context,
    backgroundColor: StudioPalette.panel,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: StudioPalette.line,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Product photo',
              style: TextStyle(
                color: StudioPalette.text,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'For the cleanest cut-out: one product, in good light, on a surface that is a different colour from it.',
              style: TextStyle(
                color: StudioPalette.textDim,
                fontSize: 13,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 14),
            option(
              context,
              'studio-source-camera',
              HugeIconsStroke.camera01,
              'Take a photo',
              'Use this phone\'s camera now.',
              ImageSource.camera,
            ),
            const SizedBox(height: 10),
            option(
              context,
              'studio-source-gallery',
              HugeIconsStroke.image02,
              'Choose a photo',
              'Pick one already on this phone.',
              ImageSource.gallery,
            ),
          ],
        ),
      ),
    ),
  );
}

/// The whole flow: where from, edit, upload. Returns null when staff backed
/// out at any point.
Future<ProductPhoto?> openProductPhotoStudio(
  BuildContext context, {
  required Color accent,
  StudioUpload? upload,
  StudioPickPhoto pickPhoto = pickStudioPhoto,
  String title = 'Photo Studio',
}) async {
  final source = await showStudioSourceSheet(context, accent: accent);
  if (source == null || !context.mounted) return null;
  final String? path;
  try {
    path = await pickPhoto(source);
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        azMessage(
          source == ImageSource.camera
              ? 'The camera could not be opened. Allow camera access for Azaman in this phone\'s settings.'
              : 'Your photos could not be opened. Allow photo access for Azaman in this phone\'s settings.',
        ),
      );
    }
    return null;
  }
  if (path == null || !context.mounted) return null;
  final send =
      upload ??
      (File file) =>
          BusinessService().uploadBusinessImage(file, folder: 'products');
  final result = await Navigator.of(context).push<Object?>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => PhotoStudioScreen(
        photoPath: path,
        accent: accent,
        title: title,
        pickPhoto: pickPhoto,
        onSave: (output) => uploadStudioOutput(output, send),
      ),
    ),
  );
  return result is ProductPhoto ? result : null;
}
