// lib/business_people/person_screen.dart
// =============================================================================
// ONE PERSON: who they are in one sentence, then only the rows the viewer may
// use. Somebody who holds more than the viewer can be read and not changed;
// the page says so in one line and offers nothing the server would refuse.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_people/job_steps.dart';
import 'package:azaman/business_people/leave_steps.dart';
import 'package:azaman/business_people/pay_steps.dart';
import 'package:azaman/business_people/people_bits.dart';
import 'package:azaman/business_people/people_data.dart';
import 'package:azaman/business_people/rights_screen.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/nav_transitions.dart';

class PersonScreen extends ConsumerStatefulWidget {
  const PersonScreen({
    super.key,
    required this.businessId,
    required this.personId,
  });

  final String businessId;
  final String personId;

  @override
  ConsumerState<PersonScreen> createState() => _PersonScreenState();
}

class _PersonScreenState extends ConsumerState<PersonScreen> {
  bool _resuming = false;

  String get _id => widget.businessId;

  Future<void> _resume(Person p) async {
    if (_resuming) return;
    setState(() => _resuming = true);
    try {
      await ref.read(peopleApiProvider(_id)).resume(p);
      if (mounted) say(context, '${p.name} can work here again.');
    } catch (e) {
      if (mounted) say(context, plainError(e), problem: true);
    }
    if (!mounted) return;
    setState(() => _resuming = false);
    ref.invalidate(peopleProvider(_id));
  }

  void _go(Widget page) => pushWithHorizontalTransition<void>(context, page);

  @override
  Widget build(BuildContext context) {
    final team = ref.watch(peopleProvider(_id));
    final hands = ref.watch(handsProvider(_id)).valueOrNull;
    final words = ref.watch(teamWordsProvider(_id)).valueOrNull;
    Person? p;
    for (final one in team.valueOrNull ?? const <Person>[]) {
      if (one.id == widget.personId) p = one;
    }
    final person = p;
    if (person == null) {
      return SettingsPage(
        title: 'People',
        lower: (context, tone, look) => Padding(
          padding: const EdgeInsets.only(top: 16),
          child: team.isLoading
              ? const Center(child: AzTurning(size: 26))
              : SettingsProblem(
                  tone: tone,
                  text: team.hasError
                      ? plainError(team.error)
                      : 'This person is not on the team.',
                  onRetry: () => ref.invalidate(peopleProvider(_id)),
                ),
        ),
      );
    }
    final job = words?.job(person.role);
    final above = hands?.above(person) ?? false;
    final left = person.state == PersonState.left;
    final mayRights = above && !left && hands!.can('employees.permissions');
    final mayStop = above && !left && hands!.can('employees.terminate');
    final mayPay = above && !left && hands!.can('payroll.process');
    final pay = _payWords(person);
    return SettingsPage(
      title: person.name,
      onRefresh: () async {
        ref.invalidate(peopleProvider(_id));
        try {
          await ref.read(peopleProvider(_id).future);
        } catch (_) {
          // What was read before stays on the page.
        }
      },
      upper: (context, tone, look) => Column(
        children: [
          PersonPicture(name: person.name, picture: person.picture, size: 76),
          const SizedBox(height: 12),
          Text(
            job == null
                ? '—'
                : '${article(job.label) == 'an' ? 'An' : 'A'} ${job.label}. '
                      '${job.sentence}',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: tone.upper.textPrimary,
              fontSize: 14.5,
              height: 1.4,
            ),
          ),
          if (stateWords(person) case final state?)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                state,
                style: TextStyle(color: look.upperQuietInk, fontSize: 13.5),
              ),
            ),
        ],
      ),
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          if (person.state == PersonState.paused && mayStop) ...[
            SettingsButton(
              key: const ValueKey('person-resume'),
              look: look,
              solid: true,
              label: 'Let ${person.name} work again',
              busy: _resuming,
              onTap: () => _resume(person),
            ),
            const SizedBox(height: 14),
          ],
          if (left && (hands?.can('employees.create') ?? false)) ...[
            SettingsButton(
              key: const ValueKey('person-return'),
              look: look,
              solid: true,
              label: 'Bring ${person.name} back',
              onTap: () =>
                  _go(JobSteps.bringBack(businessId: _id, person: person)),
            ),
            const SizedBox(height: 14),
          ],
          if (!left)
            SettingsCard(
              tone: tone,
              children: [
                SettingsRow(
                  key: const ValueKey('person-job'),
                  look: look,
                  icon: HugeIconsStroke.user,
                  title: 'Job',
                  value: job?.label ?? '—',
                  onTap: mayRights && words != null
                      ? () => _go(
                          JobSteps.change(businessId: _id, person: person),
                        )
                      : null,
                ),
                SettingsRow(
                  key: const ValueKey('person-rights'),
                  look: look,
                  icon: HugeIconsStroke.key01,
                  title: 'What they can do',
                  value: words?.against(person.role, person.rights) ?? '—',
                  onTap: mayRights && words != null
                      ? () => _go(
                          RightsScreen(businessId: _id, personId: person.id),
                        )
                      : null,
                ),
                if (mayPay || pay != null)
                  SettingsRow(
                    key: const ValueKey('person-pay'),
                    look: look,
                    icon: HugeIconsStroke.money01,
                    title: 'Pay',
                    value: pay ?? 'Not set',
                    onTap: mayPay
                        ? () => _go(PaySteps(businessId: _id, person: person))
                        : null,
                  ),
              ],
            ),
          if (mayStop) ...[
            const SizedBox(height: 14),
            SettingsCard(
              tone: tone,
              children: [
                SettingsRow(
                  key: const ValueKey('person-stop'),
                  look: look,
                  icon: HugeIconsStroke.userBlock01,
                  danger: true,
                  title: person.state == PersonState.paused
                      ? 'Remove'
                      : 'Pause or remove',
                  onTap: () => _go(LeaveSteps(businessId: _id, person: person)),
                ),
              ],
            ),
          ],
          if (hands != null && !above && !left)
            SettingsNote(
              person.leadsPeople
                  ? 'Only the owner can change this person.'
                  : 'This person can do things you cannot, so only somebody '
                        'above you can change them.',
              look: look,
            ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  static String? _payWords(Person p) {
    final amount = AzMoney.ghsExact(
      twoPlaces(p.hourly ? p.hourlyGhs : p.monthlyGhs),
    );
    if (amount == null) return null;
    return '$amount ${p.hourly ? 'an hour' : 'a month'}';
  }
}
