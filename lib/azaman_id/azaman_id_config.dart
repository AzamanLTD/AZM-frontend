// The Azaman ID's public identifiers.
//
// The Azaman number is the identity a QR code and a share link carry, so a
// handle rename can never break a printed or shared code. The number is
// never re-issued (owner, 14 Dec 2026): everyone keeps the one they have, and
// only the way it is written on screen is grouped for reading.

/// The website domain that share links live on. One value, so the domain can
/// change later without touching a screen.
const String kAzamanShareDomain = 'azaman.me';

/// The path on [kAzamanShareDomain] that holds a person's ID page.
const String kAzamanShareIdPath = 'id';

/// The scheme and host of the in-app QR payload.
const String kAzamanIdQrPrefix = 'azaman://id/';

final RegExp _numberPattern = RegExp(r'^AZM-\d{9}$');

/// The canonical form of an Azaman number (`AZM-123456789`), or null when
/// [raw] is not one. Accepts the grouped display form and stray spaces.
String? normalizeAzamanNumber(String? raw) {
  if (raw == null) return null;
  var t = raw.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');
  if (!t.startsWith('AZM-')) return null;
  t = 'AZM-${t.substring(4).replaceAll('-', '')}';
  return _numberPattern.hasMatch(t) ? t : null;
}

/// The number written for reading: `AZM-123-456-789`. A number the server has
/// not sent is "—", and one that is not in the known shape is shown exactly as
/// the server sent it (nothing is invented or trimmed).
String formatAzamanNumber(String? number) {
  final t = number?.trim() ?? '';
  if (t.isEmpty) return '—';
  final canonical = normalizeAzamanNumber(t);
  if (canonical == null) return t;
  final d = canonical.substring(4);
  return 'AZM-${d.substring(0, 3)}-${d.substring(3, 6)}-${d.substring(6)}';
}

/// What the QR code on a person's ID holds: their Azaman number.
String azamanIdQrPayload(String number) => '$kAzamanIdQrPrefix$number';

/// The link a person shares, on the website domain.
String azamanIdShareLink(String number) =>
    'https://$kAzamanShareDomain/$kAzamanShareIdPath/'
    '${Uri.encodeComponent(number)}';

/// The Azaman number inside a scanned code or a pasted share link, or null
/// when [raw] is neither. Reservation, table and other codes are not ours to
/// resolve here.
String? azamanNumberFromPayload(String raw) {
  final t = raw.trim();
  if (t.toLowerCase().startsWith(kAzamanIdQrPrefix)) {
    return normalizeAzamanNumber(Uri.decodeComponent(
      t.substring(kAzamanIdQrPrefix.length),
    ));
  }
  final uri = Uri.tryParse(t);
  if (uri != null &&
      (uri.scheme == 'https' || uri.scheme == 'http') &&
      (uri.host == kAzamanShareDomain || uri.host == 'www.$kAzamanShareDomain') &&
      uri.pathSegments.length == 2 &&
      uri.pathSegments.first == kAzamanShareIdPath) {
    return normalizeAzamanNumber(uri.pathSegments[1]);
  }
  return null;
}
