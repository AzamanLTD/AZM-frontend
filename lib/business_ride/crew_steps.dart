// lib/business_ride/crew_steps.dart
// WHO DRIVES A TRIP, AND WHO TAKES THE TICKETS. One tap on a person puts them
// on it and they are told. The owner can drive too. Whether somebody is free
// at that time is the server's to say.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_people/people_data.dart';
import 'package:azaman/business_ride/trip_bits.dart';
import 'package:azaman/business_ride/trip_data.dart';

class CrewSteps extends ConsumerStatefulWidget {
  const CrewSteps({
    super.key,
    required this.businessId,
    required this.trip,
    required this.drives,
  });

  final String businessId;
  final Trip trip;
  final bool drives;

  @override
  ConsumerState<CrewSteps> createState() => _CrewStepsState();
}

class _CrewStepsState extends ConsumerState<CrewSteps> with SavesOnce {
  /// Whom was tapped, while it is being saved. Empty is the owner.
  String? _chosen;

  Future<void> _put(String? employeeId, String name) async {
    if (busy) return;
    setState(() => _chosen = employeeId ?? '');
    await save(
      () => ref
          .read(tripApiProvider(widget.businessId))
          .addCrew(
            widget.trip.id,
            employeeId: employeeId,
            drives: widget.drives,
          ),
      done: employeeId == null
          ? 'You ${widget.drives ? 'drive' : 'are the conductor of'} this trip.'
          : '$name ${widget.drives ? 'drives' : 'is the conductor of'} this '
                'trip and was told.',
    );
    if (mounted && error != null) setState(() => _chosen = null);
  }

  @override
  Widget build(BuildContext context) {
    final people = ref.watch(peopleProvider(widget.businessId));
    final owner =
        ref.watch(handsProvider(widget.businessId)).valueOrNull?.isOwner ??
        false;
    final ownerIsOn = widget.trip.crew.any((c) => c.isOwner);
    return AskPage(
      title: widget.trip.route,
      step: 0,
      busy: busy,
      children: (tone, look) => [
        StepQuestion(
          widget.drives ? 'Who drives?' : 'Who is the conductor?',
          look: look,
          under: '${dayAndClock(widget.trip.leaves)}. They are told at once.',
          error: error,
          errorKey: const ValueKey('crew-error'),
        ),
        if (owner && !ownerIsOn)
          ChoiceCard(
            key: const ValueKey('crew-owner'),
            tone: tone,
            title: widget.drives ? 'I drive it' : 'I do it myself',
            chosen: _chosen == '',
            onTap: () => _put(null, 'You'),
          ),
        ...readRows(
          people,
          tone: tone,
          again: () => ref.invalidate(peopleProvider(widget.businessId)),
          rows: (all) {
            final fit = [
              for (final p in all)
                if (p.state == PersonState.working &&
                    (!widget.drives ||
                        p.role == 'DRIVER' ||
                        p.role == 'MANAGER'))
                  p,
            ];
            return [
              for (final p in fit)
                ChoiceCard(
                  key: ValueKey('crew-to-${p.id}'),
                  tone: tone,
                  title: p.name,
                  words: p.atWork == true ? 'At work now' : '',
                  chosen: _chosen == p.id,
                  onTap: () => _put(p.id, p.name),
                ),
              if (fit.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                  child: Text(
                    widget.drives
                        ? 'Nobody here has the job of driver yet. Give '
                              'somebody that job on the People page.'
                        : 'Nobody works here yet. Add somebody on the People '
                              'page.',
                    style: TextStyle(
                      color: look.groundInk,
                      fontSize: 14,
                      height: 1.4,
                    ),
                  ),
                ),
            ];
          },
        ),
        if (busy) const LinearProgressIndicator(minHeight: 2),
        const SizedBox(height: 12),
      ],
    );
  }
}
