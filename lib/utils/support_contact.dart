import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:azaman/widgets/az_message.dart';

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
///
/// [subject] and [body] start the message; the person reads and sends it.
Future<bool> writeToSupport({String? subject, String? body}) async {
  // Uri's own query builder writes a space as "+", which mail apps show.
  final query = [
    if (subject != null) 'subject=${Uri.encodeComponent(subject)}',
    if (body != null) 'body=${Uri.encodeComponent(body)}',
  ].join('&');
  try {
    return await openMail(
      Uri(
        scheme: 'mailto',
        path: kSupportEmail,
        query: query.isEmpty ? null : query,
      ),
    );
  } catch (error) {
    debugPrint('[Support] no mail app answered: $error');
    return false;
  }
}

/// [writeToSupport], and on a phone without a mail app the address is copied
/// instead and the person is told so.
Future<void> writeToSupportOrCopy(
  BuildContext context, {
  String? subject,
  String? body,
}) async {
  if (await writeToSupport(subject: subject, body: body) || !context.mounted) {
    return;
  }
  await copySupportAddress(
    context,
    'No mail app on this phone. Address copied.',
  );
}

Future<void> copySupportAddress(BuildContext context, String said) async {
  final messenger = ScaffoldMessenger.of(context);
  await Clipboard.setData(const ClipboardData(text: kSupportEmail));
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(azMessage(said));
}
