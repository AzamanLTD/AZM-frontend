/// The server checks membership for every selected business. A malformed
/// selection must never silently fall back to the oldest employment.
Map<String, String>? workplaceHeaders(String? id) {
  if (id == null) return null;
  if (!RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(id)) {
    throw const FormatException('Choose a valid workplace.');
  }
  return {'x-azaman-business': id};
}
