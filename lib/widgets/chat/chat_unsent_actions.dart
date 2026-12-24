import 'package:flutter/material.dart';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';

/// The line under a message the server has not confirmed: what became of it,
/// "Try again" and "Delete". Takes no room under any other message.
class ChatUnsentActions extends StatelessWidget {
  const ChatUnsentActions({
    super.key,
    required this.message,
    required this.tone,
    required this.onRetry,
    required this.onDelete,
    this.reason,
  });

  final ChatMessage message;
  final ChatTone tone;

  /// Null where nothing can be sent, as to a person this member blocked.
  final VoidCallback? onRetry;
  final VoidCallback onDelete;

  /// The server's own words for refusing it.
  final String? reason;

  @override
  Widget build(BuildContext context) {
    final onRetry = this.onRetry;
    final failed = message.status == MessageStatus.failed;
    if (!message.isMe || (!failed && message.status != MessageStatus.waiting)) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(left: 48, right: 10, bottom: 2),
      child: Align(
        alignment: Alignment.centerRight,
        child: Wrap(
          alignment: WrapAlignment.end,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                failed ? reason ?? 'Not sent' : 'Waiting to send',
                style: TextStyle(color: tone.groundSoftInk, fontSize: 12),
              ),
            ),
            if (onRetry != null) _action('Try again', tone.groundInk, onRetry),
            _action('Delete', tone.ground.danger, onDelete),
          ],
        ),
      ),
    );
  }

  Widget _action(String label, Color ink, VoidCallback onTap) => TextButton(
    key: ValueKey('unsent_${label == 'Delete' ? 'delete' : 'retry'}'),
    onPressed: onTap,
    style: TextButton.styleFrom(
      foregroundColor: ink,
      minimumSize: const Size(48, 40),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
    ),
    child: Text(label),
  );
}
