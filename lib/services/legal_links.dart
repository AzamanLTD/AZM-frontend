import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:azaman/widgets/az_message.dart';

/// The public privacy policy and terms.
abstract final class LegalLinks {
  static final Uri privacy = Uri.parse('https://azaman.tech/privacy');
  static final Uri terms = Uri.parse('https://azaman.tech/terms');

  /// Test seam. Production opens the person's browser.
  @visibleForTesting
  static Future<bool> Function(Uri uri)? openOverride;

  static Future<void> open(BuildContext context, Uri uri) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    var opened = false;
    try {
      opened =
          await (openOverride?.call(uri) ??
              launchUrl(uri, mode: LaunchMode.externalApplication));
    } catch (_) {
      // No browser on this phone: the message below gives the address.
    }
    if (opened) return;
    messenger?.showSnackBar(
      azMessage(
        'Could not open the page. Visit ${uri.host}${uri.path} in your '
        'browser.',
      ),
    );
  }
}
