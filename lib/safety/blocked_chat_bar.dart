// What stands where the composer was, in a chat with someone this member has
// blocked: the plain fact, and the way back.
import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/safety/safety_service.dart';
import 'package:azaman/safety/safety_sheets.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';

class BlockedChatBar extends StatelessWidget {
  const BlockedChatBar({super.key, required this.person, required this.tone});

  final SafetyPerson person;
  final ChatTone tone;

  @override
  Widget build(BuildContext context) {
    final ink = tone.header.textPrimary;
    return ColoredBox(
      key: const ValueKey('blocked_chat_bar'),
      color: tone.headerFill,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AzSpace.lg,
            AzSpace.sm,
            AzSpace.sm,
            AzSpace.sm,
          ),
          child: Row(
            children: [
              Icon(HugeIconsStroke.userBlock01, size: 20, color: ink),
              const SizedBox(width: AzSpace.sm),
              Expanded(
                child: Text(
                  'You blocked this person',
                  style: AzText.body.copyWith(
                    color: ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              TextButton(
                key: const ValueKey('blocked_chat_unblock'),
                onPressed: () =>
                    unblockPerson(context, person, announce: false),
                style: TextButton.styleFrom(
                  foregroundColor: ink,
                  backgroundColor: tone.chipFill,
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
                  shape: const StadiumBorder(),
                ),
                child: const Text('Unblock'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
