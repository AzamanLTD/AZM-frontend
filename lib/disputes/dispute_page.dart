// =============================================================================
// ONE DISPUTE — what it is about, where it stands, and what to do next.
//
// A notice about a dispute lands here. The page always has a way on: the
// order, trip or stay itself, and a message to Azaman that already carries
// the dispute's number.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';

import 'package:azaman/disputes/dispute.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/utils/support_contact.dart';
import 'package:azaman/widgets/az_skeleton.dart';

class DisputePage extends ConsumerWidget {
  const DisputePage({super.key, required this.disputeId});

  final String disputeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final read = ref.watch(disputeProvider(disputeId));
    final dispute = read.asData?.value;
    return SettingsPage(
      title: 'Dispute',
      onRefresh: () async {
        ref.invalidate(disputeProvider(disputeId));
        try {
          await ref.read(disputeProvider(disputeId).future);
        } catch (_) {
          // The page itself says so.
        }
      },
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (dispute != null) ...[
            SettingsCard(
              tone: tone,
              children: [
                SettingsRow(
                  look: look,
                  icon: dispute.decided
                      ? HugeIconsStroke.checkmarkCircle02
                      : HugeIconsStroke.clock01,
                  title: dispute.decided ? 'Decided' : 'Being looked at',
                  subtitle: disputeStanding(dispute),
                ),
              ],
            ),
            SettingsGroupTitle('What it is about', look: look),
            SettingsCard(
              tone: tone,
              children: [
                SettingsRow(
                  look: look,
                  icon: _icon(dispute.about),
                  title: _name(dispute),
                  subtitle: dispute.businessName,
                ),
                SettingsRow(
                  look: look,
                  icon: HugeIconsStroke.coins01,
                  title: dispute.decided ? 'Amount' : 'Amount held',
                  value: AzMoney.ghsExact(dispute.amountGhs) ?? '—',
                ),
                SettingsRow(
                  look: look,
                  icon: HugeIconsStroke.calendar03,
                  title: 'Opened',
                  subtitle: dispute.openedByMe ? 'By you' : 'By the other side',
                  value: _day(dispute.openedAt),
                ),
                if (dispute.reason != null)
                  SettingsRow(
                    look: look,
                    icon: HugeIconsStroke.message01,
                    title: 'What you told us',
                    subtitle: dispute.reason,
                  ),
                if (dispute.decided)
                  SettingsRow(
                    look: look,
                    icon: HugeIconsStroke.calendar03,
                    title: 'Decided',
                    value: _day(dispute.decidedAt),
                  ),
              ],
            ),
          ] else if (read.isLoading)
            const AzSkeleton(height: 180, borderRadius: 30)
          else if (read.hasError)
            SettingsProblem(
              tone: tone,
              text: 'Check your connection. Nothing about the dispute changed.',
              onRetry: () => ref.invalidate(disputeProvider(disputeId)),
            )
          else
            SettingsCard(
              tone: tone,
              children: [
                SettingsRow(
                  look: look,
                  icon: HugeIconsStroke.alert02,
                  title: 'We cannot show this dispute',
                  subtitle:
                      'It is not on this account, or it is not ready to read '
                      'here yet. Write to us and we will look it up.',
                ),
              ],
            ),
          SettingsGroupTitle('What you can do', look: look),
          SettingsCard(
            tone: tone,
            children: [
              if (dispute != null)
                if (disputePlace(dispute) case (final label, final place))
                  SettingsRow(
                    key: const ValueKey('dispute-open'),
                    look: look,
                    icon: _icon(dispute.about),
                    title: label,
                    onTap: () => context.push(place),
                  ),
              SettingsRow(
                key: const ValueKey('dispute-write'),
                look: look,
                icon: HugeIconsStroke.mail01,
                title: 'Write to Azaman',
                subtitle: 'Add anything that helps, such as a photo.',
                onTap: () => writeToSupportOrCopy(
                  context,
                  subject: 'Dispute about ${dispute?.reference ?? disputeId}',
                  body: '\n\nDispute number: $disputeId',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _day(DateTime? when) =>
      when == null ? '—' : DateFormat('d MMM y').format(when);

  static IconData _icon(DisputeAbout about) => switch (about) {
    DisputeAbout.order => HugeIconsStroke.deliveryBox01,
    DisputeAbout.reservation => HugeIconsStroke.bed,
    DisputeAbout.trip => HugeIconsStroke.bus01,
    DisputeAbout.table => HugeIconsStroke.restaurant01,
    DisputeAbout.agreement => HugeIconsStroke.agreement01,
  };

  static String _name(Dispute dispute) {
    final thing = switch (dispute.about) {
      DisputeAbout.order => 'Order',
      DisputeAbout.reservation => 'Reservation',
      DisputeAbout.trip => 'Trip',
      DisputeAbout.table => 'Table bill',
      DisputeAbout.agreement => 'An agreement in a chat',
    };
    final number = dispute.reference;
    return number == null ? thing : '$thing $number';
  }
}

/// Where the money is, in one or two sentences.
@visibleForTesting
String disputeStanding(Dispute dispute) {
  if (!dispute.decided) {
    return 'Azaman is hearing both sides. Neither side gets the money until '
        'it is decided, and we will tell you when it is.';
  }
  final business = dispute.businessName;
  final other = dispute.iPaid ? (business ?? 'the seller') : 'the customer';
  switch (dispute.outcome) {
    case DisputeOutcome.refunded:
      return dispute.iPaid
          ? 'The money goes back to you.'
          : 'The money goes back to the customer.';
    case DisputeOutcome.paidOut:
      return dispute.iPaid
          ? 'The money goes to $other.'
          : 'The money goes to you.';
    case DisputeOutcome.split:
      final mine = dispute.iPaid ? dispute.payerPercent : dispute.payeePercent;
      final theirs = dispute.iPaid
          ? dispute.payeePercent
          : dispute.payerPercent;
      if (mine == null || theirs == null) continue unsaid;
      return '${_percent(mine)} of the money goes to you and '
          '${_percent(theirs)} to $other.';
    unsaid:
    case null:
      return 'Write to us if you want to know more about the decision.';
  }
}

String _percent(num value) =>
    '${value == value.roundToDouble() ? value.round() : value}%';

/// The page of the thing itself, on the reader's own side of it.
@visibleForTesting
(String, String)? disputePlace(Dispute dispute) {
  final id = dispute.aboutId;
  if (!dispute.iPaid) {
    return switch (dispute.about) {
      DisputeAbout.trip => ('Open your trips', '/marketplace/business/trips'),
      DisputeAbout.agreement => null,
      _ => ('Open your business', '/business-market/dashboard'),
    };
  }
  switch (dispute.about) {
    case DisputeAbout.order when id != null:
      final number = dispute.reference;
      return (
        'Open the order',
        Uri(
          path: '/orders/${Uri.encodeComponent(id)}/tracking',
          queryParameters: number == null ? null : {'orderRef': number},
        ).toString(),
      );
    case DisputeAbout.table when id != null:
      return (
        'Open the table bill',
        '/business-market/dine-in/${Uri.encodeComponent(id)}',
      );
    case DisputeAbout.trip:
      return ('Open your trips', '/bookings?tab=trips');
    case DisputeAbout.reservation:
      return ('Open your reservations', '/bookings?tab=reservations');
    case DisputeAbout.order:
      return ('Open your orders', '/bookings?tab=orders');
    case DisputeAbout.table || DisputeAbout.agreement:
      return null;
  }
}
