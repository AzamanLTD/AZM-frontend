const _widths = [240, 480, 720, 1080];

/// The address of a smaller, more compressed copy of a picture shown [pixels]
/// wide, or null when the store it sits in cannot make one.
///
/// Pictures sent to Azaman sit in a store that resizes when asked in the
/// address. Only a few widths are asked for, so the same copy is used again.
String? lighterPictureUrl(String url, double pixels) {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.host != 'res.cloudinary.com') return null;
  const mark = '/image/upload/';
  final at = url.indexOf(mark);
  if (at < 0) return null;
  final rest = url.substring(at + mark.length);
  // Already asked for in a particular size, or signed: leave it alone.
  final first = rest.split('/').first;
  if (first.contains(',') ||
      first.startsWith('s--') ||
      RegExp(r'^[a-z]{1,2}_').hasMatch(first)) {
    return null;
  }
  final width = _widths.firstWhere((w) => w >= pixels, orElse: () => 1080);
  return '${url.substring(0, at + mark.length)}c_limit,w_$width,q_auto:eco/$rest';
}
