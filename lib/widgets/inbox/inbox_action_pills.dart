/// The money and group actions under the chat list's search field.
///
/// One row of pills, each with a large icon on its own colour so the six
/// actions are told apart at a glance: Send, Request, Ticket, Scan, Group
/// and Susu. Send, Request and Ticket ask who it is for and then open that
/// chat with the same sheet the chat's own buttons open, so there is one
/// flow for each action, not a second copy of it here.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/theme/az_space.dart';
import 'package:azaman/widgets/inbox/inbox_tone.dart';
import 'package:azaman/widgets/scale_tap.dart';

enum InboxAction { send, request, ticket, scan, group, susu }

extension InboxActionLook on InboxAction {
  String get label => switch (this) {
    InboxAction.send => 'Send',
    InboxAction.request => 'Request',
    InboxAction.ticket => 'Ticket',
    InboxAction.scan => 'Scan',
    InboxAction.group => 'Group',
    InboxAction.susu => 'Susu',
  };

  IconData get icon => switch (this) {
    InboxAction.send => HugeIconsSolid.moneySend01,
    InboxAction.request => HugeIconsSolid.moneyReceive01,
    InboxAction.ticket => HugeIconsSolid.ticket01,
    InboxAction.scan => HugeIconsSolid.qrCode,
    InboxAction.group => HugeIconsSolid.userGroup,
    InboxAction.susu => HugeIconsSolid.coins01,
  };

  /// Each action keeps its colour in both modes; white icons read on all
  /// of them (checked in the pills test).
  Color get color => switch (this) {
    InboxAction.send => const Color(0xFF15803D),
    InboxAction.request => const Color(0xFFB45309),
    InboxAction.ticket => const Color(0xFF6D28D9),
    InboxAction.scan => const Color(0xFF0369A1),
    InboxAction.group => const Color(0xFF1D4ED8),
    InboxAction.susu => const Color(0xFFBE123C),
  };

  String get semantics => switch (this) {
    InboxAction.send => 'Send money to a friend',
    InboxAction.request => 'Request money from a friend',
    InboxAction.ticket => 'Start a ticket with a friend',
    InboxAction.scan => 'Scan a code to pay',
    InboxAction.group => 'New group',
    InboxAction.susu => 'Susu',
  };
}

class InboxActionPills extends StatelessWidget {
  const InboxActionPills({
    super.key,
    required this.tone,
    required this.onAction,
    this.actions = InboxAction.values,
  });

  final InboxTone tone;
  final ValueChanged<InboxAction> onAction;

  /// The pills to show, in order. The launch edition passes a shorter list: a
  /// feature that waits has no pill at all.
  final List<InboxAction> actions;

  /// The row's height: a 36dp icon disc inside a 48dp pill.
  static const double height = 48;
  static const double iconDisc = 36;

  @override
  Widget build(BuildContext context) {
    final colors = tone.upper;
    return SizedBox(
      key: const ValueKey('inbox_action_pills'),
      height: height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: actions.length,
        separatorBuilder: (_, _) => const SizedBox(width: AzSpace.sm),
        itemBuilder: (context, i) {
          final a = actions[i];
          return Semantics(
            button: true,
            label: a.semantics,
            excludeSemantics: true,
            child: ScaleTap(
              onTap: () {
                HapticFeedback.selectionClick();
                onAction(a);
              },
              child: Container(
                key: ValueKey('inbox_action_${a.name}'),
                height: height,
                padding: const EdgeInsets.only(left: 6, right: 16),
                decoration: BoxDecoration(
                  color: tone.chipFill,
                  borderRadius: BorderRadius.circular(height / 2),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: iconDisc,
                      height: iconDisc,
                      decoration: BoxDecoration(
                        color: a.color,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Icon(a.icon, size: 20, color: Colors.white),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      a.label,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.1,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
