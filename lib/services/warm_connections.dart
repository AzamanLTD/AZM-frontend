import 'dart:io';

/// Keeps an unused connection open for a minute.
///
/// Dart closes it after 15 seconds. Somebody who reads a page for longer than
/// that would wait for a new handshake at the next tap, which on mobile data
/// can take most of a second. The server's own limit is longer than this.
class WarmConnections extends HttpOverrides {
  static const idle = Duration(seconds: 60);

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)..idleTimeout = idle;
}
