// lib/widgets/disappearing_message_timer_sheet.dart
// AZAMAN PREMIUM — Disappearing Message Timer Bottom Sheet
//
// Presented from the chat app bar's timer icon.
// Lets the user pick a TTL for messages in the current conversation.
// The selection is stored in PremiumChatState.disappearAfterSeconds and
// every new outgoing message includes it in the socket payload.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/premium_chat_provider.dart';
import 'azaman_sheet.dart';
import 'package:hugeicons_pro/hugeicons.dart';

/// Pre-defined timer options (seconds, label, icon)
const List<({int seconds, String label, IconData icon})> _kDisappearOptions = [
  (seconds: 0, label: 'Off', icon: HugeIconsStroke.hourglassOff),
  (seconds: 30, label: '30 seconds', icon: HugeIconsStroke.timer02),
  (seconds: 60, label: '1 minute', icon: HugeIconsStroke.timer02),
  (seconds: 300, label: '5 minutes', icon: HugeIconsStroke.timer02),
  (seconds: 3600, label: '1 hour', icon: HugeIconsStroke.hourglass),
  (seconds: 86400, label: '24 hours', icon: HugeIconsStroke.calendar03),
  (seconds: 604800, label: '7 days', icon: HugeIconsStroke.calendar03),
];

/// Show the disappearing message timer sheet.
/// Pass the active [ChatContextParams] so the sheet reads/writes the right
/// provider instance.
void showDisappearTimerSheet(BuildContext context, ChatContextParams params) {
  // NEW-B: Panel weight, decided by AzSheetGeometry.classify — seven options
  // plus a header and description measure ~510px against a 45% ceiling of
  // ~380px on a 390×844 phone, so this is a panel and not a whisper.
  //
  // The body scrolls through the controller the sheet hands it. A Panel whose
  // child ignores that controller has no way to move its detent, so the drag
  // silently does nothing.
  AzamanSheet.showPanel<void>(
    context,
    builder: (_, scrollController) => Consumer(
      builder: (ctx, ref, _) {
        final theme = Theme.of(ctx);
        final cs = theme.colorScheme;
        final currentTimer = ref
            .watch(premiumChatProvider(params))
            .disappearAfterSeconds;

        return SingleChildScrollView(
          controller: scrollController,
          padding: const EdgeInsets.only(top: 8, bottom: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Title row
              Padding(
                padding: const EdgeInsets.only(left: 24, right: 24, bottom: 4),
                child: Row(
                  children: [
                    Icon(HugeIconsStroke.timer02, size: 22, color: cs.primary),
                    const SizedBox(width: 8),
                    Text(
                      'Disappearing Messages',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              // Description
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 4,
                ),
                child: Text(
                  'New messages sent in this chat will disappear after the '
                  'selected time. The timer starts when the message is sent.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
              const Divider(height: 24),
              // Options
              ..._kDisappearOptions.map((opt) {
                final isSelected = (currentTimer ?? 0) == opt.seconds;
                return ListTile(
                  selected: isSelected,
                  selectedColor: cs.onSurface,
                  leading: Icon(
                    opt.icon,
                    size: 22,
                    color: isSelected ? cs.primary : cs.onSurfaceVariant,
                  ),
                  title: Text(opt.label),
                  trailing: isSelected
                      ? Icon(HugeIconsSolid.checkmarkCircle02, size: 22, color: cs.primary)
                      : null,
                  onTap: () {
                    ref
                        .read(premiumChatProvider(params).notifier)
                        .setDisappearTimer(
                          opt.seconds == 0 ? null : opt.seconds,
                        );
                    Navigator.of(ctx).pop();
                  },
                );
              }),
            ],
          ),
        );
      },
    ),
  );
}
