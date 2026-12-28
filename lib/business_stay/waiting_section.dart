// lib/business_stay/waiting_section.dart
// =============================================================================
// THE REQUESTS THAT WAIT, on top of the hotel's work: the owner's front desk,
// a worker's, and the first page of Work. Nothing is drawn when nothing waits,
// or when this person may not see requests.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_stay/desk_data.dart';
import 'package:azaman/business_stay/request_screen.dart';
import 'package:azaman/models/stay_when.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class WaitingSection extends ConsumerWidget {
  const WaitingSection({
    super.key,
    required this.businessId,
    required this.tone,
    required this.onAnswered,
  });

  final String businessId;
  final AzTwoTone tone;

  /// The desk's own lists are read again: an accepted request joins them.
  final VoidCallback onAnswered;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final read = ref.watch(waitingProvider(businessId));
    final look = SettingsLook.of(tone);
    final all = read.asData?.value;
    if (all == null) {
      final e = read.error;
      if (e == null || (e is ApiException && e.statusCode == 403)) {
        return const SizedBox.shrink();
      }
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: SettingsCard(
          tone: tone,
          children: [
            SettingsRow(
              key: const ValueKey('waiting-again'),
              look: look,
              icon: HugeIconsStroke.alert02,
              title: 'The requests did not come',
              subtitle: 'Tap to try again',
              onTap: () => ref.invalidate(waitingProvider(businessId)),
            ),
          ],
        ),
      );
    }
    final yours = [
      for (final r in all)
        if (!r.forGuest) r,
    ];
    final guests = [
      for (final r in all)
        if (r.forGuest) r,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ..._group(
          context,
          look,
          yours.length == 1
              ? '1 request waits for you'
              : '${yours.length} requests wait for you',
          yours,
        ),
        ..._group(context, look, 'Waiting for the guest', guests),
      ],
    );
  }

  List<Widget> _group(
    BuildContext context,
    SettingsLook look,
    String title,
    List<StayRequest> rows,
  ) => rows.isEmpty
      ? const []
      : [
          const SizedBox(height: 14),
          SettingsGroupTitle(title, look: look),
          SettingsCard(
            tone: tone,
            children: [
              for (final r in rows)
                SettingsRow(
                  key: ValueKey('waiting-${r.id}'),
                  look: look,
                  icon: r.when?.forDay ?? false
                      ? HugeIconsStroke.sun03
                      : HugeIconsStroke.calendar03,
                  title: r.guest,
                  subtitle: [
                    r.asks,
                    if (r.other case final other?)
                      'You offered ${other.when.words}'
                    else if (!r.forGuest)
                      ?answerWords(r.answerBy),
                  ].join('\n'),
                  onTap: () async {
                    final done = await pushWithHorizontalTransition<Object?>(
                      context,
                      RequestScreen(businessId: businessId, requestId: r.id),
                    );
                    if (done == true) onAnswered();
                  },
                ),
            ],
          ),
        ];
}
