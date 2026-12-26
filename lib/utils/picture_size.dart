// The one place that decides how big a remote picture is asked for.
//
// Photos are uploaded at the size the camera made them. Showing one in a
// 44-point avatar or a half-width card does not need all of it, so a picture
// held on Cloudinary is asked for at the width the screen will use, in the
// lightest format the phone can read and at a quality chosen for the picture.
// Pictures from anywhere else are downloaded as they are and only decoded
// smaller.
//
// Widths go up in steps. A few known sizes are made once and then served from
// the cache for every phone; an exact width per screen would make a new copy
// for each one and miss the phone's own cache whenever a layout changed a
// little.

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/painting.dart';

/// The widths a picture is asked for, in device pixels.
const List<int> kPictureSteps = [
  96,
  160,
  240,
  320,
  480,
  640,
  800,
  1080,
  1440,
  2048,
];

/// The most pixels across that a picture is decoded at when it is shown whole
/// for zooming: past any phone screen, short of the size that a graphics chip
/// refuses.
const int kFullPictureWidth = 4096;

/// Sent with a sized request, so the picture service knows it may answer in
/// WebP. A browser sends its own.
const Map<String, String>? kPictureHeaders = kIsWeb
    ? null
    : {'Accept': 'image/webp,image/*;q=0.9,*/*;q=0.5'};

final RegExp _cloudinary = RegExp(
  r'^(https?://res\.cloudinary\.com/[^/]+/image/upload/)(.+)$',
);
final RegExp _version = RegExp(r'^v\d+$');

/// A segment such as `c_fill,w_400`: this address already asks for a size.
final RegExp _alreadySized = RegExp(
  r'^[a-z]{1,3}_[^/,_]+(,[a-z]{1,3}_[^/,]+)*$',
);

/// Moving and drawn pictures are left as they are.
final RegExp _leaveAlone = RegExp(
  r'\.(gif|svg|ico|pdf)$',
  caseSensitive: false,
);

/// The step that covers [pixels].
int pictureStep(num pixels) => kPictureSteps.firstWhere(
  (s) => s >= pixels,
  orElse: () => kPictureSteps.last,
);

/// [url] asked for at [pixelWidth] device pixels across, or [url] itself when
/// it is not a plain Cloudinary picture. A small picture is never enlarged.
///
/// [less] saves mobile data: half the width and a stronger squeeze.
String sizedPictureUrl(String url, num pixelWidth, {bool less = false}) {
  final match = _cloudinary.firstMatch(url);
  if (match == null || !pixelWidth.isFinite || pixelWidth <= 0) return url;
  final rest = match.group(2)!;
  if (_leaveAlone.hasMatch(rest.split('?').first)) return url;
  final first = rest.split('/').first;
  // Signed addresses break when they are changed.
  if (first.startsWith('s--')) return url;
  if (!_version.hasMatch(first) &&
      rest.contains('/') &&
      _alreadySized.hasMatch(first)) {
    return url;
  }
  final width = pictureStep(less ? pixelWidth / 2 : pixelWidth);
  final quality = less ? 'q_auto:eco' : 'q_auto';
  return '${match.group(1)}c_limit,f_auto,$quality,w_$width/$rest';
}

final RegExp _cloudinaryVideo = RegExp(
  r'^(https?://res\.cloudinary\.com/[^/]+/video/upload/)(v\d+/)?([^?]+)\.\w{2,4}$',
);

/// The first picture of a video held on Cloudinary, or null when the address
/// is anything else.
String? videoStillUrl(String url, {bool less = false}) {
  final match = _cloudinaryVideo.firstMatch(url);
  if (match == null) return null;
  final rest = match.group(3)!;
  final first = rest.split('/').first;
  // Signed, or already asking for something of its own.
  if (match.group(2) == null &&
      (first.startsWith('s--') ||
          rest.contains('/') && _alreadySized.hasMatch(first))) {
    return null;
  }
  final look = less ? 'q_auto:eco,w_320' : 'q_auto,w_800';
  return '${match.group(1)}so_0,c_limit,$look/${match.group(2) ?? ''}$rest.jpg';
}

/// A provider for the few places that paint a picture without a widget. It
/// asks for, and decodes, [pixelWidth] device pixels across.
ImageProvider sizedPictureProvider(
  String url,
  num pixelWidth, {
  bool less = false,
}) {
  final sized = sizedPictureUrl(url, pixelWidth, less: less);
  return ResizeImage(
    CachedNetworkImageProvider(
      sized,
      headers: sized == url ? null : kPictureHeaders,
    ),
    // Exactly what [AzamanNetworkImage] decodes for the same width, so a
    // picture made ready here is the one it shows.
    width: pixelWidth.round(),
  );
}
