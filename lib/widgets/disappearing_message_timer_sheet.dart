// lib/widgets/disappearing_message_timer_sheet.dart
// =============================================================================
// DISAPPEARING MESSAGES — how long new messages stay in this chat.
//
// The timer belongs to the chat: it holds for everybody in it, on every phone,
// and the chat says who changed it. The sheet marks a new choice only once the
// server has it; until then the row turns, and a refusal is said here.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/azaman_sheet.dart';

/// The choices, in seconds; null is off. The server takes the same list
/// (services/chat/disappearing.js).
const List<(int?, String, IconData)> _options = [
  (null, 'Off', HugeIconsStroke.hourglassOff),
  (30, '30 seconds', HugeIconsStroke.timer02),
  (60, '1 minute', HugeIconsStroke.timer02),
  (300, '5 minutes', HugeIconsStroke.timer02),
  (3600, '1 hour', HugeIconsStroke.hourglass),
  (86400, '24 hours', HugeIconsStroke.calendar03),
  (604800, '7 days', HugeIconsStroke.calendar03),
];

/// [seconds] in words, as the list says it.
String disappearTimeLabel(int seconds) =>
    _options.where((o) => o.$1 == seconds).firstOrNull?.$2 ??
    '$seconds seconds';

void showDisappearTimerSheet(BuildContext context, ChatContextParams params) {
  // Seven choices and a heading are taller than a small sheet allows. The
  // panel moves with the scroll controller it hands over.
  AzamanSheet.showPanel<void>(
    context,
    // Tall enough that all of them show on a phone without scrolling.
    initialFraction: 0.72,
    builder: (_, scroll) => _TimerSheet(params: params, scroll: scroll),
  );
}

class _TimerSheet extends ConsumerStatefulWidget {
  const _TimerSheet({required this.params, required this.scroll});

  final ChatContextParams params;
  final ScrollController scroll;

  @override
  ConsumerState<_TimerSheet> createState() => _TimerSheetState();
}

class _TimerSheetState extends ConsumerState<_TimerSheet> {
  /// The choice the server is being asked for.
  (int?,)? _asking;
  String? _refused;

  Future<void> _choose(int? seconds) async {
    setState(() {
      _asking = (seconds,);
      _refused = null;
    });
    final refused = await ref
        .read(premiumChatProvider(widget.params).notifier)
        .changeDisappearTimer(seconds);
    if (!mounted) return;
    if (refused == null) {
      AzamanHaptics.confirm();
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _asking = null;
      _refused = refused;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = ref.watch(themeProvider).colors;
    // Watched, so the chat stays open while the sheet is.
    final now = ref.watch(
      premiumChatProvider(widget.params).select((s) => s.disappearAfterSeconds),
    );
    final group = widget.params.context == ChatContext.group;

    return SingleChildScrollView(
      controller: widget.scroll,
      padding: const EdgeInsets.only(top: AzSpace.sm, bottom: AzSpace.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AzSpace.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Disappearing messages',
                  style: AzText.title.copyWith(color: c.textPrimary),
                ),
                const SizedBox(height: AzSpace.xs),
                Text(
                  group
                      ? 'New messages go after this long, for everybody in '
                            'the group. Only an admin can change it.'
                      : 'New messages go after this long, for both of you. '
                            'Payments and bills stay.',
                  style: AzText.body.copyWith(color: c.textSecondary),
                ),
                if (_refused != null)
                  Padding(
                    padding: const EdgeInsets.only(top: AzSpace.md),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        _refused!,
                        key: const ValueKey('timer-refused'),
                        style: AzText.body.copyWith(color: c.danger),
                      ),
                    ),
                  ),
                const SizedBox(height: AzSpace.md),
              ],
            ),
          ),
          for (final (seconds, label, icon) in _options)
            ListTile(
              key: ValueKey('timer-${seconds ?? 0}'),
              enabled: _asking == null,
              selected: seconds == now,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AzSpace.xl,
              ),
              leading: Icon(
                icon,
                size: 22,
                color: seconds == now ? c.textPrimary : c.textSecondary,
              ),
              title: Text(
                label,
                style: AzText.bodyL.copyWith(
                  color: c.textPrimary,
                  fontWeight: seconds == now
                      ? FontWeight.w600
                      : FontWeight.w400,
                ),
              ),
              trailing: _asking == (seconds,)
                  ? AzTurning(size: 20, color: c.textSecondary, label: 'Saving')
                  : seconds == now
                  ? Icon(
                      HugeIconsSolid.checkmarkCircle02,
                      size: 22,
                      color: c.textPrimary,
                    )
                  : null,
              onTap: seconds == now
                  ? () => Navigator.of(context).pop()
                  : () => _choose(seconds),
            ),
        ],
      ),
    );
  }
}
