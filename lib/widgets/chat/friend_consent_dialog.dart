import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/services/e2ee/friend_consent.dart';
import 'package:flutter/material.dart';

/// Confirms a review locally. The caller still needs to submit this exact
/// pair of devices and recheck the server's consent state.
Future<bool> showFriendConsentDialog(
  BuildContext context,
  FriendReview review,
) async {
  final changed = review.change != PhoneChange.none;
  final blocked = review.change == PhoneChange.afterSession;
  var compared = false;
  final answer = await AzamanSheet.showWhisper<bool>(
    context,
    builder: (dialog) => StatefulBuilder(
      builder: (context, update) {
        final theme = Theme.of(context);
        final buttonStyle = TextButton.styleFrom(
          minimumSize: const Size(48, 48),
        );
        return Padding(
          padding: const EdgeInsets.all(20),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    changed
                        ? 'A phone’s identity changed'
                        : 'Check both phones',
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  blocked
                      ? 'These phones no longer match this encrypted chat. Sending is paused. Contact your friend in person or on a trusted call. You cannot switch phones in this chat.'
                      : 'Compare these fingerprints in person or on a trusted call. Your code must match what your friend sees for you, and theirs must match what you see for them.',
                ),
                for (final pair in [
                  ('Your phone', review.mine.fingerprint),
                  ('Their phone', review.theirs.fingerprint),
                ]) ...[
                  const SizedBox(height: 16),
                  Text(pair.$1, style: theme.textTheme.titleSmall),
                  const SizedBox(height: 4),
                  Text(
                    pair.$2,
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      height: 1.45,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                const Text(
                  'Only new text messages on these two phones are covered. One phone per person. No backups. Losing your phone or reinstalling the app can mean losing access to messages.',
                ),
                const SizedBox(height: 12),
                if (changed && !blocked)
                  const Text(
                    'These phones differ from the pair you confirmed. Check both fingerprints again before you continue.',
                  )
                else if (!changed && review.ready)
                  const Text('Both of you have confirmed these phones.')
                else if (!changed && review.consented)
                  const Text(
                    'You confirmed these phones. Waiting for your friend.',
                  ),
                if (!blocked) ...[
                  const Text(
                    'After you confirm, sending pauses until your friend confirms too. If a code differs, cancel.',
                  ),
                  CheckboxListTile(
                    key: const ValueKey('friend-fingerprints-match'),
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: const Text(
                      'I compared both fingerprints and they match.',
                    ),
                    value: compared,
                    onChanged: (value) =>
                        update(() => compared = value == true),
                  ),
                  FilledButton(
                    key: const ValueKey('friend-consent-confirm'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: compared
                        ? () => Navigator.pop(dialog, true)
                        : null,
                    child: Text(
                      review.consented ? 'Reconfirm phones' : 'Confirm phones',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
                TextButton(
                  style: buttonStyle,
                  onPressed: () => Navigator.pop(dialog, false),
                  child: Text(blocked || review.consented ? 'Close' : 'Cancel'),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
  return !blocked && answer == true;
}
