// lib/business_people/people_screen.dart
// =============================================================================
// PEOPLE: who works here, what they do, and whether they are at work.
//
// The page answers one thing at a time. A name opens the person; what waits
// for an answer (days off) is one card on top, and is not there when nothing
// waits. No codes, no email addresses, no pay in the list.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';

import 'package:azaman/business_people/job_steps.dart';
import 'package:azaman/business_people/people_bits.dart';
import 'package:azaman/business_people/people_data.dart';
import 'package:azaman/business_people/person_screen.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class PeopleScreen extends ConsumerStatefulWidget {
  const PeopleScreen({super.key, required this.businessId});

  final String businessId;

  @override
  ConsumerState<PeopleScreen> createState() => _PeopleScreenState();
}

class _PeopleScreenState extends ConsumerState<PeopleScreen> {
  String _search = '';
  bool _showLeft = false;

  /// A short list needs no search.
  static const _searchFrom = 9;

  String get _id => widget.businessId;

  Future<void> _refresh() async {
    ref.invalidate(peopleProvider(_id));
    ref.invalidate(handsProvider(_id));
    ref.invalidate(teamWordsProvider(_id));
    ref.invalidate(daysOffWaitingProvider(_id));
    try {
      await ref.read(peopleProvider(_id).future);
    } catch (_) {
      // The page says it.
    }
  }

  void _open(Person p) => pushWithHorizontalTransition<void>(
    context,
    PersonScreen(businessId: _id, personId: p.id),
  );

  @override
  Widget build(BuildContext context) {
    final hands = ref.watch(handsProvider(_id)).valueOrNull;
    final words = ref.watch(teamWordsProvider(_id)).valueOrNull;
    final people = ref.watch(peopleProvider(_id));
    final mayAnswer = hands?.can('shifts.approve_timeoff') ?? false;
    final waiting = mayAnswer
        ? ref.watch(daysOffWaitingProvider(_id)).valueOrNull ?? const []
        : const <DaysOff>[];
    return SettingsPage(
      title: 'People',
      scrollKey: const PageStorageKey('business-people'),
      onRefresh: _refresh,
      upper: waiting.isEmpty
          ? null
          : (context, tone, look) => _DaysOffCard(
              key: ValueKey('days-off-${waiting.first.id}'),
              businessId: _id,
              request: waiting.first,
              more: waiting.length - 1,
              tone: tone,
              look: look,
            ),
      lower: (context, tone, look) => people.when(
        skipLoadingOnRefresh: true,
        skipError: true,
        loading: () => const Padding(
          padding: EdgeInsets.symmetric(vertical: 60),
          child: Center(child: AzTurning(size: 26)),
        ),
        error: (e, _) => Padding(
          padding: const EdgeInsets.only(top: 16),
          child: SettingsProblem(
            tone: tone,
            text: plainError(e),
            onRetry: _refresh,
          ),
        ),
        data: (all) => _list(tone, look, all, hands, words),
      ),
    );
  }

  Widget _list(
    AzTwoTone tone,
    SettingsLook look,
    List<Person> all,
    Hands? hands,
    TeamWords? words,
  ) {
    bool matches(Person p) =>
        _search.isEmpty || p.name.toLowerCase().contains(_search.toLowerCase());
    int order(Person p) => p.state != PersonState.working
        ? 2
        : p.atWork == true
        ? 0
        : 1;
    final here = [
      for (final p in all)
        if (p.state != PersonState.left && matches(p)) p,
    ];
    // Those at work first, those paused last; names in between.
    here.sort((a, b) {
      final by = order(a).compareTo(order(b));
      return by != 0
          ? by
          : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    final left = [
      for (final p in all)
        if (p.state == PersonState.left && matches(p)) p,
    ];
    String job(Person p) => words?.jobLabel(p.role) ?? '—';
    Widget card(List<Person> rows) => SettingsCard(
      tone: tone,
      children: [
        for (final p in rows)
          PersonRow(
            key: ValueKey('person-${p.id}'),
            look: look,
            person: p,
            job: job(p),
            onTap: () => _open(p),
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        if (all.length >= _searchFrom)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: TextField(
              key: const ValueKey('people-search'),
              onChanged: (v) => setState(() => _search = v.trim()),
              style: TextStyle(color: look.ink, fontSize: 16),
              cursorColor: look.ink,
              decoration: InputDecoration(
                hintText: 'Search by name',
                hintStyle: TextStyle(color: look.quietInk),
                prefixIcon: Icon(
                  HugeIconsStroke.search01,
                  color: look.quietInk,
                  size: 20,
                ),
                filled: true,
                fillColor: tone.lowerCard,
                border: const OutlineInputBorder(
                  borderRadius: BorderRadius.all(Radius.circular(24)),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
        if (here.isEmpty)
          SettingsNote(
            _search.isNotEmpty
                ? 'Nobody here has that name.'
                : 'Nobody works here yet. Add the first person, choose their '
                      'job, and they see their work in this app.',
            look: look,
          )
        else
          card(here),
        if (hands?.can('employees.create') ?? false)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: SettingsButton(
              key: const ValueKey('people-add'),
              look: look,
              solid: true,
              icon: HugeIconsStroke.userAdd01,
              label: 'Add a person',
              onTap: () => pushWithHorizontalTransition<void>(
                context,
                JobSteps.add(businessId: _id),
              ),
            ),
          ),
        if (left.isNotEmpty) ...[
          const SizedBox(height: 14),
          SettingsCard(
            tone: tone,
            children: [
              SettingsRow(
                key: const ValueKey('people-left'),
                look: look,
                icon: HugeIconsStroke.userRemove01,
                title: left.length == 1
                    ? '1 person who left'
                    : '${left.length} people who left',
                trailing: Icon(
                  _showLeft
                      ? HugeIconsStroke.arrowUp01
                      : HugeIconsStroke.arrowDown01,
                  size: 16,
                  color: look.quietInk,
                ),
                onTap: () => setState(() => _showLeft = !_showLeft),
              ),
              if (_showLeft)
                for (final p in left)
                  PersonRow(
                    key: ValueKey('person-${p.id}'),
                    look: look,
                    person: p,
                    job: job(p),
                    onTap: () => _open(p),
                  ),
            ],
          ),
        ],
        const SizedBox(height: 12),
      ],
    );
  }
}

/// One request at a time: who, which days, and two answers.
class _DaysOffCard extends ConsumerStatefulWidget {
  const _DaysOffCard({
    super.key,
    required this.businessId,
    required this.request,
    required this.more,
    required this.tone,
    required this.look,
  });

  final String businessId;
  final DaysOff request;
  final int more;
  final AzTwoTone tone;
  final SettingsLook look;

  @override
  ConsumerState<_DaysOffCard> createState() => _DaysOffCardState();
}

class _DaysOffCardState extends ConsumerState<_DaysOffCard> {
  bool? _sending;

  static final _day = DateFormat('EEE d MMM');

  String get _days {
    final r = widget.request;
    final first = _day.format(r.first.toUtc());
    final last = _day.format(r.last.toUtc());
    return first == last ? first : '$first to $last';
  }

  Future<void> _answer(bool yes) async {
    if (_sending != null) return;
    setState(() => _sending = yes);
    final name = widget.request.name;
    try {
      await ref
          .read(peopleApiProvider(widget.businessId))
          .answerDaysOff(widget.request.id, yes: yes);
      if (mounted) {
        say(context, yes ? '$name has those days off.' : '$name was told no.');
      }
    } catch (e) {
      // The list is read again below: it says what the server knows.
      if (mounted) say(context, plainError(e), problem: true);
    }
    if (!mounted) return;
    setState(() => _sending = null);
    ref.invalidate(daysOffWaitingProvider(widget.businessId));
  }

  @override
  Widget build(BuildContext context) {
    final upper = widget.tone.upper;
    final r = widget.request;
    return Material(
      color: widget.tone.chipFill,
      shape: settingsShape(28),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                PersonPicture(name: r.name, picture: r.picture, size: 42),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${r.name} asks for days off',
                        style: TextStyle(
                          color: upper.textPrimary,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        [_days, if (r.reason != null) r.reason!].join(' · '),
                        style: TextStyle(
                          color: widget.look.upperQuietInk,
                          fontSize: 13.5,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: SettingsButton(
                    key: const ValueKey('days-off-yes'),
                    look: widget.look,
                    solid: true,
                    label: 'Approve',
                    busy: _sending == true,
                    onTap: _sending != null ? null : () => _answer(true),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SettingsButton(
                    key: const ValueKey('days-off-no'),
                    look: widget.look,
                    fill: upper.textPrimary.withValues(alpha: 0.08),
                    ink: upper.textPrimary,
                    label: 'Not this time',
                    busy: _sending == false,
                    onTap: _sending != null ? null : () => _answer(false),
                  ),
                ),
              ],
            ),
            if (widget.more > 0)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  widget.more == 1
                      ? '1 more waits'
                      : '${widget.more} more wait',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: widget.look.upperQuietInk,
                    fontSize: 12.5,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
