// lib/business_people/rights_screen.dart
// =============================================================================
// WHAT ONE PERSON CAN DO, by hand
//
// Never the whole list of switches at once. First the few parts of the work
// (Orders and tables, Kitchen, Money …), each saying All, Some or None; one
// part opens its own few switches. Nothing is saved until "See the changes",
// which says them in words.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_people/people_bits.dart';
import 'package:azaman/business_people/people_data.dart';
import 'package:azaman/business_people/proof.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/security/step_slider.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

IconData groupIcon(String id) => switch (id) {
  'ORDERS' => HugeIconsStroke.invoice01,
  'KITCHEN' => HugeIconsStroke.restaurant01,
  'STOCK' => HugeIconsStroke.package,
  'ROOMS' => HugeIconsStroke.bed,
  'TRIPS' => HugeIconsStroke.bus01,
  'MONEY' => HugeIconsStroke.money01,
  'PEOPLE' => HugeIconsStroke.userGroup,
  _ => HugeIconsStroke.store01,
};

class RightsScreen extends ConsumerStatefulWidget {
  const RightsScreen({
    super.key,
    required this.businessId,
    required this.personId,
  });

  final String businessId;
  final String personId;

  @override
  ConsumerState<RightsScreen> createState() => _RightsScreenState();
}

class _RightsScreenState extends ConsumerState<RightsScreen> {
  /// What the switches say now. Null until one was touched.
  Set<String>? _now;

  /// The person as read when the first switch was touched. A save is measured
  /// against this, and carries its mark.
  Person? _read;
  String? _group;
  bool _changes = false;
  bool _busy = false;
  String? _error;

  String get _id => widget.businessId;

  Person? _person() {
    for (final p in ref.read(peopleProvider(_id)).valueOrNull ?? const []) {
      if (p.id == widget.personId) return p;
    }
    return null;
  }

  void _turn(Person p, String key, bool on) => setState(() {
    _read ??= p;
    final now = {...(_now ?? p.rights)};
    on ? now.add(key) : now.remove(key);
    _now = now;
    _error = null;
  });

  int _step() => _changes
      ? 2
      : _group == null
      ? 0
      : 1;

  Future<bool> _leave() async {
    if (_busy) return false;
    if (_changes) {
      setState(() => _changes = false);
      return false;
    }
    if (_group != null) {
      setState(() => _group = null);
      return false;
    }
    final read = _read, now = _now;
    if (read == null || now == null || _same(read.rights, now)) return true;
    return await AzamanConfirmSheet.show(
          context,
          title: 'Leave without saving?',
          message: 'What you changed for ${read.name} is not saved yet.',
          confirmLabel: 'Leave',
          cancelLabel: 'Stay',
        ) ==
        true;
  }

  static bool _same(Set<String> a, Set<String> b) =>
      a.length == b.length && a.containsAll(b);

  Future<void> _save(TeamWords words) async {
    final p = _read, now = _now;
    if (_busy || p == null || now == null) return;
    if (reachesFar(now.difference(p.rights)) &&
        !await proveBeforeGiving(
          context,
          name: p.name,
          job: '${article(words.jobLabel(p.role))} ${words.jobLabel(p.role)}',
        )) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(peopleApiProvider(_id)).setRights(p, now);
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      ref.invalidate(peopleProvider(_id));
      final outdated = e is ApiException && e.code == 'RIGHTS_CHANGED';
      setState(() {
        _busy = false;
        _error = plainError(e);
        if (outdated) {
          // Somebody else saved first. Start again from what they left.
          _now = null;
          _read = null;
          _changes = false;
          _group = null;
        }
      });
      return;
    }
    if (!mounted) return;
    AzamanHaptics.confirm();
    ref.invalidate(peopleProvider(_id));
    say(context, 'Saved. ${p.name} has been told.');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final team = ref.watch(peopleProvider(_id));
    final hands = ref.watch(handsProvider(_id)).valueOrNull;
    final words = ref.watch(teamWordsProvider(_id)).valueOrNull;
    final p = _person();
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) async {
        if (popped) return;
        final go = await _leave();
        if (go && context.mounted) Navigator.of(context).pop();
      },
      child: SettingsPage(
        title: p?.name ?? 'What they can do',
        lower: (context, tone, look) =>
            p == null || hands == null || words == null
            ? Padding(
                padding: const EdgeInsets.only(top: 16),
                child: team.hasError
                    ? SettingsProblem(
                        tone: tone,
                        text: plainError(team.error),
                        onRetry: () => ref.invalidate(peopleProvider(_id)),
                      )
                    : const Center(child: AzTurning(size: 26)),
              )
            : StepSlider(
                step: _step(),
                child: _changes
                    ? _changesPage(tone, look, words)
                    : _group == null
                    ? _groupsPage(tone, look, p, hands, words)
                    : _switchesPage(tone, look, p, hands, words),
              ),
      ),
    );
  }

  Widget _title(SettingsLook look, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 18, 4, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            text,
            style: TextStyle(
              color: look.ink,
              fontSize: 21,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
            ),
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                key: const ValueKey('rights-error'),
                style: TextStyle(
                  color: look.danger,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _bar(SettingsLook look, Person p, TeamWords words) {
    final read = _read, now = _now;
    final count = read == null || now == null
        ? 0
        : words.changesBetween(read.rights, now).count;
    if (count == 0) return const SizedBox(height: 12);
    return StepButtons(
      nextKey: const ValueKey('rights-review'),
      look: look,
      label: count == 1 ? 'See the change' : 'See the $count changes',
      onNext: () => setState(() => _changes = true),
    );
  }

  Widget _groupsPage(
    AzTwoTone tone,
    SettingsLook look,
    Person p,
    Hands hands,
    TeamWords words,
  ) {
    final now = _now ?? p.rights;
    final rows = <Widget>[];
    for (final g in words.groups) {
      final inGroup = [
        for (final r in words.rights)
          if (r.group == g.id) r.key,
      ];
      final has = inGroup.where(now.contains).length;
      // A part this kind of business does not have shows only when the person
      // holds something of it, so it can be taken back.
      if (inGroup.isEmpty || (!g.fits(hands.kind) && has == 0)) continue;
      rows.add(
        SettingsRow(
          key: ValueKey('rights-${g.id}'),
          look: look,
          icon: groupIcon(g.id),
          title: g.label,
          value: has == 0
              ? 'None'
              : has == inGroup.length
              ? 'All'
              : 'Some',
          onTap: () => setState(() => _group = g.id),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title(look, 'What can ${p.name} do?'),
        SettingsCard(tone: tone, children: rows),
        _bar(look, p, words),
      ],
    );
  }

  Widget _switchesPage(
    AzTwoTone tone,
    SettingsLook look,
    Person p,
    Hands hands,
    TeamWords words,
  ) {
    final now = _now ?? p.rights;
    final group = words.groups.firstWhere((g) => g.id == _group);
    final mine = [
      for (final r in words.rights)
        if (r.group == group.id) r,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title(look, group.label),
        SettingsCard(
          tone: tone,
          children: [
            for (final r in mine)
              SettingsSwitchRow(
                key: ValueKey('right-${r.key}'),
                look: look,
                tone: tone,
                icon: groupIcon(group.id),
                title: r.label,
                subtitle: hands.can(r.key)
                    ? r.sentence
                    : '${r.sentence} You cannot give this.',
                value: now.contains(r.key),
                // Nobody gives what they do not hold; taking it away is
                // refused by the server for the same reason.
                onChanged: hands.can(r.key)
                    ? (on) => _turn(p, r.key, on)
                    : null,
              ),
          ],
        ),
        const SizedBox(height: 14),
        SettingsButton(
          key: const ValueKey('rights-back'),
          look: look,
          label: 'Back to everything they can do',
          onTap: () => setState(() => _group = null),
        ),
        _bar(look, p, words),
      ],
    );
  }

  Widget _changesPage(AzTwoTone tone, SettingsLook look, TeamWords words) {
    final p = _read!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title(look, 'Is this right for ${p.name}?'),
        ChangesView(tone: tone, changes: words.changesBetween(p.rights, _now!)),
        StepButtons(
          nextKey: const ValueKey('rights-save'),
          look: look,
          label: 'Save',
          busy: _busy,
          onBack: () => setState(() => _changes = false),
          onNext: () => _save(words),
        ),
      ],
    );
  }
}
