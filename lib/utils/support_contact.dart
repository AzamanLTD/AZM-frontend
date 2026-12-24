import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

/// The one address people write to for help.
const kSupportEmail = 'support@azaman.me';

/// How the message is opened; tests replace it.
@visibleForTesting
Future<bool> Function(Uri uri) openMail = launchUrl;

/// Opens the phone's mail app with a message to support. False when the phone
/// has none, so the caller can offer the address to copy.
///
/// It is tried rather than asked about first: both systems answer "no" to the
/// question for a scheme the app has not declared, even with a mail app there.
Future<bool> writeToSupport() async {
  try {
    return await openMail(Uri(scheme: 'mailto', path: kSupportEmail));
  } catch (error) {
    debugPrint('[Support] no mail app answered: $error');
    return false;
  }
}
