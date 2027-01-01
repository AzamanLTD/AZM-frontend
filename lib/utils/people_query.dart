/// Never put an email address in a directory URL. QR and shared profile
/// links carry handles even when an older username looks like an ID.
String? peopleQuery(String input, {bool handleOnly = false}) {
  final value = input.trim();
  final name = value.startsWith('@') ? value.substring(1) : value;
  if (!RegExp(r'^[A-Za-z0-9_. -]{2,64}$').hasMatch(name)) return null;
  if (handleOnly && name.contains(' ')) return null;
  final ambiguous = RegExp(
    r'^(?:AZM-)?[0-9]{9}$',
    caseSensitive: false,
  ).hasMatch(name);
  final query = handleOnly && ambiguous ? '@$name' : value;
  return '/friends/search?q=${Uri.encodeQueryComponent(query)}';
}
