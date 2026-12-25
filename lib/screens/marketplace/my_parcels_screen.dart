// lib/screens/marketplace/my_parcels_screen.dart
// =============================================================================
// THE PARCELS SOMEBODY SENT OR COLLECTS: where each one is, and the code the
// receiver says to get it. They are found by the phone number a person has
// proved is theirs, so there is nothing to add here.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_kit/step_kit.dart' show StepQuestion;
import 'package:azaman/business_ride/parcel_data.dart';
import 'package:azaman/business_ride/parcels_screen.dart' show ParcelHistory;
import 'package:azaman/business_ride/trip_bits.dart';
import 'package:azaman/business_ride/trip_data.dart' show dayAndClock, many;
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

String _where(MyParcel p) =>
    '${p.iCollect ? 'From ${p.sender}' : 'To ${p.receiver}'} · ${p.words}';

/// Above somebody's trips. Nothing when they have no parcel, or when the
/// parcels did not come: the trips are what the page is for.
class MyParcelsRow extends ConsumerWidget {
  const MyParcelsRow({super.key, required this.tone});

  final AzTwoTone tone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(myParcelsProvider).valueOrNull ?? const [];
    if (all.isEmpty) return const SizedBox.shrink();
    final open = [...all.where((p) => !p.state.over)];
    final one = open.length == 1 ? open.first : null;
    return SettingsCard(
      tone: tone,
      children: [
        SettingsRow(
          key: const ValueKey('my-parcels'),
          look: SettingsLook.of(tone),
          icon: HugeIconsStroke.package,
          title: one?.what ?? 'Parcels',
          subtitle: one != null
              ? _where(one)
              : open.isEmpty
              ? 'All of them were handed over'
              : '${many(open.length, 'parcel')} on the way',
          onTap: () => pushWithHorizontalTransition<void>(
            context,
            one == null
                ? const MyParcelsScreen()
                : MyParcelScreen(parcelId: one.id),
          ),
        ),
      ],
    );
  }
}

class MyParcelsScreen extends ConsumerWidget {
  const MyParcelsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => SettingsPage(
    title: 'Parcels',
    onRefresh: () async {
      ref.invalidate(myParcelsProvider);
      try {
        await ref.read(myParcelsProvider.future);
      } catch (_) {
        // The page says it.
      }
    },
    lower: (context, tone, look) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        ...readRows(
          ref.watch(myParcelsProvider),
          tone: tone,
          again: () => ref.invalidate(myParcelsProvider),
          rows: (all) => [
            if (all.isEmpty)
              SettingsNote(
                'No parcels yet. One shows here when an operator takes it in '
                'with your phone number.',
                look: look,
              )
            else
              SettingsCard(
                tone: tone,
                children: [
                  for (final p in all)
                    SettingsRow(
                      key: ValueKey('my-parcel-${p.id}'),
                      look: look,
                      icon: HugeIconsStroke.package,
                      title: p.what,
                      subtitle: _where(p),
                      onTap: () => pushWithHorizontalTransition<void>(
                        context,
                        MyParcelScreen(parcelId: p.id),
                      ),
                    ),
                ],
              ),
          ],
        ),
        const SizedBox(height: 12),
      ],
    ),
  );
}

class MyParcelScreen extends ConsumerWidget {
  const MyParcelScreen({super.key, required this.parcelId});

  final String parcelId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final read = ref.watch(myParcelsProvider);
    void again() => ref.invalidate(myParcelsProvider);
    return SettingsPage(
      title: 'Parcel',
      onRefresh: () async => again(),
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...readRows(
            read,
            tone: tone,
            again: again,
            rows: (all) {
              final p = all.where((p) => p.id == parcelId).firstOrNull;
              return p == null
                  ? [
                      const SizedBox(height: 16),
                      SettingsProblem(
                        tone: tone,
                        text: 'This parcel is not here any more.',
                        onRetry: again,
                      ),
                    ]
                  : _about(tone, look, p);
            },
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  static List<Widget> _about(AzTwoTone tone, SettingsLook look, MyParcel p) => [
    StepQuestion(p.what, look: look, under: p.words),
    if (p.code case final code?) ...[
      SettingsCard(
        tone: tone,
        children: [
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              children: [
                Text(
                  p.iCollect
                      ? 'Say this code to collect it'
                      : 'Give this code to ${p.receiver}',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: look.quietInk, fontSize: 14),
                ),
                SelectableText(
                  code,
                  key: const ValueKey('my-parcel-code'),
                  style: TextStyle(
                    color: look.ink,
                    fontSize: 34,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 6,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      SettingsNote(
        'Whoever says this code gets the parcel. Tell it to nobody else.',
        look: look,
      ),
      rideGap,
    ],
    SettingsCard(
      tone: tone,
      children: [
        SettingsRow(
          look: look,
          icon: HugeIconsStroke.user,
          title: p.iCollect ? 'From ${p.sender}' : 'To ${p.receiver}',
        ),
        SettingsRow(
          look: look,
          icon: HugeIconsStroke.bus01,
          title: p.route,
          subtitle: '${p.operatorName}, ${dayAndClock(p.leaves)}',
        ),
        SettingsRow(
          look: look,
          icon: HugeIconsStroke.package,
          title: 'Number on the parcel',
          value: p.number ?? '—',
        ),
      ],
    ),
    SettingsGroupTitle('What happened', look: look),
    ParcelHistory(tone: tone, look: look, steps: p.steps),
  ];
}
