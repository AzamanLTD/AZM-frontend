// What the support pages share: opening the form, a plain note, and the
// picture beside a message being written.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/support/support_form_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// Opens the form, then the conversation it started. Completes when the person
/// is back on the page they came from.
Future<void> writeToAzaman(BuildContext context) async {
  final id = await Navigator.of(context).push<String>(
    MaterialPageRoute(builder: (context) => const SupportFormScreen()),
  );
  if (id == null || !context.mounted) return;
  await context.push(AzRoutes.supportConversation(id));
}

/// Why a message was not sent. A refusal is in the server's words; anything
/// else may have arrived, so it says that sending again is safe.
String supportSendProblem(Object error) {
  final refused =
      error is ApiException &&
      error.statusCode >= 400 &&
      error.statusCode < 500 &&
      error.statusCode != 408;
  final why = plainError(error, fallback: 'This could not be sent.');
  return refused
      ? why
      : '$why Your message is still here, and sending it again never sends it '
            'twice.';
}

/// Plain words on the lower tone, with a way to try again.
class SupportNote extends StatelessWidget {
  const SupportNote({super.key, required this.text, this.onRetry});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final tone = AzTwoToneScope.maybeOf(context)!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: AzText.body.copyWith(color: tone.lowerSecondaryInk),
          ),
          if (onRetry != null)
            TextButton(
              onPressed: onRetry,
              style: TextButton.styleFrom(
                foregroundColor: tone.lowerInk,
                minimumSize: const Size(0, 48),
              ),
              child: const Text('Try again'),
            ),
        ],
      ),
    );
  }
}

/// The chosen picture, with a way to take it off again.
class SupportPicture extends StatelessWidget {
  const SupportPicture({super.key, required this.picture, this.onRemove});

  final File picture;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final tone = AzTwoToneScope.maybeOf(context)!;
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Image.file(
            picture,
            width: 64,
            height: 64,
            cacheWidth: 192,
            fit: BoxFit.cover,
            semanticLabel: 'The picture you chose',
            errorBuilder: (context, _, _) => SizedBox.square(
              dimension: 64,
              child: Icon(HugeIconsStroke.image01, color: tone.lowerInk),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            'Picture added',
            style: AzText.body.copyWith(color: tone.lowerInk),
          ),
        ),
        IconButton(
          tooltip: 'Remove the picture',
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          onPressed: onRemove,
          icon: Icon(HugeIconsStroke.cancel01, color: tone.lowerInk),
        ),
      ],
    );
  }
}
