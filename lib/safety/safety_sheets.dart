// =============================================================================
// BLOCK AND REPORT — the menu, the report sheet and the block question.
//
//   showSafetyMenu     Report / Block, for a person, a group, a story, a store
//   showReportSheet    pick a reason, add a note if you like, send
//   blockPerson        asks once, then blocks
//   unblockPerson      asks once, then unblocks
//
// "Report sent" and "blocked" are said only after the server confirms, and the
// other person is never told about either.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/safety/blocked_people.dart';
import 'package:azaman/safety/safety_service.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_sheet.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/azaman_sheet.dart';

/// What came of a menu or a question.
enum SafetyOutcome { nothing, blocked, unblocked }

void _say(ScaffoldMessengerState? messenger, String text) {
  if (messenger != null && messenger.mounted) {
    messenger.showSnackBar(SnackBar(content: Text(text)));
  }
}

/// Something else a page offers in the same menu, above Report and Block.
class SafetyMenuExtra {
  const SafetyMenuExtra({
    required this.id,
    required this.icon,
    required this.label,
    required this.onChosen,
    this.danger = false,
  });

  final String id;
  final IconData icon;
  final String label;
  final VoidCallback onChosen;
  final bool danger;
}

/// Opens Report and Block for one thing. [reportWhat] finishes the sentence
/// "Report ...", for example "Bella" or "this group". Without a [person]
/// there is nobody to block, so only Report is offered.
///
/// Completes when everything it opened has closed again. [announce] is false
/// on a page that shows the change itself; a problem is always said.
Future<SafetyOutcome> showSafetyMenu(
  BuildContext context, {
  required ReportTarget target,
  required String reportWhat,
  SafetyPerson? person,
  bool announce = true,
  List<SafetyMenuExtra> extras = const [],
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final blocked =
      person != null && container.read(isBlockedProvider(person.id));
  SafetyMenuExtra? extra;
  final choice = await AzamanSheet.showWhisper<_SafetyChoice>(
    context,
    builder: (_) => _SafetyMenu(
      reportWhat: reportWhat,
      person: person,
      blocked: blocked,
      extras: extras,
      onExtra: (chosen) => extra = chosen,
    ),
  );
  if (!context.mounted) return SafetyOutcome.nothing;
  extra?.onChosen();
  if (choice == null) return SafetyOutcome.nothing;
  switch (choice) {
    case _SafetyChoice.report:
      return showReportSheet(
        context,
        target: target,
        reportWhat: reportWhat,
        person: person,
      );
    case _SafetyChoice.block:
      return await blockPerson(context, person!, announce: announce)
          ? SafetyOutcome.blocked
          : SafetyOutcome.nothing;
    case _SafetyChoice.unblock:
      return await unblockPerson(context, person!, announce: announce)
          ? SafetyOutcome.unblocked
          : SafetyOutcome.nothing;
  }
}

/// Asks once, then blocks. True only when the server confirmed it.
Future<bool> blockPerson(
  BuildContext context,
  SafetyPerson person, {
  bool announce = true,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final name = person.shownName;
  final ok = await AzamanConfirmSheet.show(
    context,
    title: 'Block $name?',
    message:
        'You will not be able to message or send requests to each other, or '
        'see each other\'s stories. In a group you are both in, you still see '
        'each other. They are not told. Money either of you owes is still '
        'owed.',
    confirmLabel: 'Block',
    destructive: true,
    icon: HugeIconsStroke.userBlock01,
  );
  if (ok != true) return false;
  try {
    await container.read(blockedPeopleProvider.notifier).block(person);
    if (announce) _say(messenger, 'You blocked $name');
    return true;
  } on SafetyException catch (e) {
    _say(messenger, e.message);
    return false;
  }
}

/// Asks once, then unblocks. True only when the server confirmed it.
Future<bool> unblockPerson(
  BuildContext context,
  SafetyPerson person, {
  bool announce = true,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final name = person.shownName;
  final ok = await AzamanConfirmSheet.show(
    context,
    title: 'Unblock $name?',
    message:
        'You will be able to message each other and see each other\'s stories '
        'again. They are not told.',
    confirmLabel: 'Unblock',
    icon: HugeIconsStroke.userCheck01,
  );
  if (ok != true) return false;
  try {
    await container.read(blockedPeopleProvider.notifier).unblock(person.id);
    if (announce) _say(messenger, 'You unblocked $name');
    return true;
  } on SafetyException catch (e) {
    _say(messenger, e.message);
    return false;
  }
}

/// Opens the report sheet. When [person] is known and not blocked yet, it
/// offers to block them once the report has been sent.
Future<SafetyOutcome> showReportSheet(
  BuildContext context, {
  required ReportTarget target,
  required String reportWhat,
  SafetyPerson? person,
}) async {
  final blocked = await AzamanSheet.showPanel<bool>(
    context,
    initialFraction: AzSheetGeometry.panelExtendedFraction,
    builder: (_, scroll) => ReportSheet(
      target: target,
      reportWhat: reportWhat,
      person: person,
      scrollController: scroll,
    ),
  );
  return blocked == true ? SafetyOutcome.blocked : SafetyOutcome.nothing;
}

enum _SafetyChoice { report, block, unblock }

class _SafetyMenu extends ConsumerWidget {
  const _SafetyMenu({
    required this.reportWhat,
    required this.person,
    required this.blocked,
    required this.extras,
    required this.onExtra,
  });

  final String reportWhat;
  final SafetyPerson? person;
  final bool blocked;
  final List<SafetyMenuExtra> extras;
  final ValueChanged<SafetyMenuExtra> onExtra;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final name = person?.shownName;
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: AzSpace.md),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final extra in extras)
            _MenuRow(
              key: ValueKey('menu_${extra.id}'),
              icon: extra.icon,
              label: extra.label,
              color: extra.danger ? colors.danger : colors.textPrimary,
              onTap: () {
                onExtra(extra);
                Navigator.pop(context);
              },
            ),
          _MenuRow(
            key: const ValueKey('safety_report'),
            icon: HugeIconsStroke.flag01,
            label: 'Report $reportWhat',
            color: colors.textPrimary,
            onTap: () => Navigator.pop(context, _SafetyChoice.report),
          ),
          if (name != null && !blocked)
            _MenuRow(
              key: const ValueKey('safety_block'),
              icon: HugeIconsStroke.userBlock01,
              label: 'Block $name',
              color: colors.danger,
              onTap: () => Navigator.pop(context, _SafetyChoice.block),
            ),
          if (name != null && blocked)
            _MenuRow(
              key: const ValueKey('safety_unblock'),
              icon: HugeIconsStroke.userCheck01,
              label: 'Unblock $name',
              color: colors.textPrimary,
              onTap: () => Navigator.pop(context, _SafetyChoice.unblock),
            ),
        ],
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: AzSpace.xl),
    leading: Icon(icon, color: color, size: 22),
    title: Text(
      label,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: AzText.bodyL.copyWith(color: color, fontWeight: FontWeight.w600),
    ),
    onTap: onTap,
  );
}

/// The report itself: a reason, an optional note, Send. Pops true when the
/// person was also blocked from here.
class ReportSheet extends ConsumerStatefulWidget {
  const ReportSheet({
    super.key,
    required this.target,
    required this.reportWhat,
    required this.scrollController,
    this.person,
  });

  final ReportTarget target;
  final String reportWhat;
  final SafetyPerson? person;
  final ScrollController scrollController;

  @override
  ConsumerState<ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends ConsumerState<ReportSheet> {
  final _note = TextEditingController();
  ReportReason? _reason;
  bool _working = false;
  bool _sent = false;
  bool _blocked = false;
  String? _problem;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() work, VoidCallback onDone) async {
    if (_working) return;
    setState(() {
      _working = true;
      _problem = null;
    });
    try {
      await work();
      if (!mounted) return;
      AzamanHaptics.confirm();
      setState(onDone);
    } on SafetyException catch (e) {
      if (mounted) setState(() => _problem = e.message);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  void _send() {
    final reason = _reason;
    if (reason == null) return;
    FocusScope.of(context).unfocus();
    _run(
      () => ref
          .read(safetyServiceProvider)
          .report(widget.target, reason: reason, details: _note.text),
      () => _sent = true,
    );
  }

  void _block() => _run(
    () => ref.read(blockedPeopleProvider.notifier).block(widget.person!),
    () => _blocked = true,
  );

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: _sent ? _done(colors) : _form(colors),
    );
  }

  Widget _form(AzamanColors colors) => Column(
    children: [
      Expanded(
        child: ListView(
          key: const ValueKey('report_form'),
          controller: widget.scrollController,
          padding: const EdgeInsets.fromLTRB(
            AzSpace.xl,
            AzSpace.sm,
            AzSpace.xl,
            AzSpace.lg,
          ),
          children: [
            Text(
              'Report ${widget.reportWhat}',
              style: AzText.titleL.copyWith(color: colors.textPrimary),
            ),
            const SizedBox(height: AzSpace.xs),
            Text(
              'What is wrong? Only our team sees your report.',
              style: AzText.body.copyWith(color: colors.textSecondary),
            ),
            const SizedBox(height: AzSpace.md),
            for (final reason in ReportReason.values)
              _ReasonRow(
                reason: reason,
                chosen: reason == _reason,
                colors: colors,
                onTap: _working
                    ? null
                    : () {
                        AzamanHaptics.selection();
                        setState(() => _reason = reason);
                      },
              ),
            const SizedBox(height: AzSpace.md),
            TextField(
              key: const ValueKey('report_note'),
              controller: _note,
              enabled: !_working,
              maxLength: kReportNoteLimit,
              minLines: 2,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              style: AzText.body.copyWith(color: colors.textPrimary),
              decoration: InputDecoration(
                hintText: 'Add a note (optional)',
                hintStyle: AzText.body.copyWith(color: colors.textTertiary),
                counterStyle: AzText.caption.copyWith(
                  color: colors.textTertiary,
                ),
                filled: true,
                fillColor: colors.softSurface,
                border: const OutlineInputBorder(
                  borderRadius: AzRadius.brMd,
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ],
        ),
      ),
      _Bottom(
        problem: _problem,
        colors: colors,
        children: [
          _BigButton(
            key: const ValueKey('report_send'),
            label: 'Send report',
            colors: colors,
            busy: _working,
            onTap: _reason == null ? null : _send,
          ),
        ],
      ),
    ],
  );

  Widget _done(AzamanColors colors) {
    final person = widget.person;
    // Already blocked before this report: nothing to offer.
    final offer =
        person != null && !_blocked && !ref.watch(isBlockedProvider(person.id));
    final name = person?.shownName;
    return Column(
      children: [
        Expanded(
          child: ListView(
            key: const ValueKey('report_done'),
            controller: widget.scrollController,
            padding: const EdgeInsets.fromLTRB(
              AzSpace.xl,
              AzSpace.xxl,
              AzSpace.xl,
              AzSpace.lg,
            ),
            children: [
              Icon(
                HugeIconsSolid.checkmarkCircle02,
                size: 52,
                color: colors.success,
              ),
              const SizedBox(height: AzSpace.md),
              Semantics(
                liveRegion: true,
                child: Text(
                  'Report sent',
                  textAlign: TextAlign.center,
                  style: AzText.titleL.copyWith(color: colors.textPrimary),
                ),
              ),
              const SizedBox(height: AzSpace.xs),
              Text(
                'Thank you. Our team will look at it.',
                textAlign: TextAlign.center,
                style: AzText.body.copyWith(color: colors.textSecondary),
              ),
              if (offer) ...[
                const SizedBox(height: AzSpace.xl),
                Text(
                  'Block $name as well? You will not be able to message each '
                  'other or see each other\'s stories. They are not told.',
                  textAlign: TextAlign.center,
                  style: AzText.body.copyWith(color: colors.textPrimary),
                ),
              ],
              if (_blocked) ...[
                const SizedBox(height: AzSpace.xl),
                Text(
                  'You blocked $name',
                  textAlign: TextAlign.center,
                  style: AzText.body.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        ),
        _Bottom(
          problem: _problem,
          colors: colors,
          children: [
            if (offer) ...[
              _BigButton(
                key: const ValueKey('report_block'),
                label: 'Block $name',
                colors: colors,
                danger: true,
                busy: _working,
                onTap: _block,
              ),
              const SizedBox(height: AzSpace.xs),
            ],
            TextButton(
              key: const ValueKey('report_close'),
              onPressed: () => Navigator.pop(context, _blocked),
              style: TextButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                foregroundColor: colors.textPrimary,
              ),
              child: Text(offer ? 'Not now' : 'Done'),
            ),
          ],
        ),
      ],
    );
  }
}

class _ReasonRow extends StatelessWidget {
  const _ReasonRow({
    required this.reason,
    required this.chosen,
    required this.colors,
    required this.onTap,
  });

  final ReportReason reason;
  final bool chosen;
  final AzamanColors colors;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: chosen,
    label: reason.label,
    excludeSemantics: true,
    child: InkWell(
      key: ValueKey('report_reason_${reason.name}'),
      onTap: onTap,
      borderRadius: AzRadius.brMd,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 13),
        child: Row(
          children: [
            Expanded(
              child: Text(
                reason.label,
                style: AzText.bodyL.copyWith(
                  color: colors.textPrimary,
                  fontWeight: chosen ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
            Icon(
              chosen
                  ? HugeIconsSolid.checkmarkCircle02
                  : HugeIconsStroke.circle,
              size: 22,
              color: chosen ? colors.textPrimary : colors.textTertiary,
            ),
          ],
        ),
      ),
    ),
  );
}

/// The buttons, always in reach, with the last problem above them.
class _Bottom extends StatelessWidget {
  const _Bottom({
    required this.problem,
    required this.colors,
    required this.children,
  });

  final String? problem;
  final AzamanColors colors;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AzSpace.xl,
      AzSpace.sm,
      AzSpace.xl,
      AzSpace.md,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (problem != null)
          Padding(
            padding: const EdgeInsets.only(bottom: AzSpace.sm),
            child: Semantics(
              liveRegion: true,
              child: Text(
                problem!,
                key: const ValueKey('report_problem'),
                textAlign: TextAlign.center,
                style: AzText.body.copyWith(color: colors.danger),
              ),
            ),
          ),
        ...children,
      ],
    ),
  );
}

class _BigButton extends StatelessWidget {
  const _BigButton({
    super.key,
    required this.label,
    required this.colors,
    required this.busy,
    required this.onTap,
    this.danger = false,
  });

  final String label;
  final AzamanColors colors;
  final bool busy;
  final bool danger;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final fill = danger ? colors.danger : colors.textPrimary;
    final ink = danger ? Colors.white : colors.surface;
    return FilledButton(
      onPressed: busy ? null : onTap,
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(50),
        backgroundColor: fill,
        foregroundColor: ink,
        disabledBackgroundColor: colors.softSurface,
        disabledForegroundColor: colors.textTertiary,
        shape: const RoundedRectangleBorder(borderRadius: AzRadius.brMd),
      ),
      child: busy
          ? SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: colors.textTertiary,
              ),
            )
          : Text(label, style: AzText.button),
    );
  }
}
