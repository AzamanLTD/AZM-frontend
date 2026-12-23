// =============================================================================
// "WHAT DID YOU FINISH?" — a typed way into finishing a task on My rooms.
//
//   • "Done cleaning" or "Room 204 done" is matched on the phone, only against
//     the person's own started tasks, read again from the server each time.
//   • One clear match opens the same finish sheet the task's button opens.
//     Anything less clear asks which task it is.
//   • Nothing here starts, takes or finishes a task; only "Mark done" on the
//     finish sheet does.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/hotel_staff_models.dart';
import 'package:azaman/screens/worker/hotel/hotel_work_pieces.dart';
import 'package:azaman/services/hotel_staff_service.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';

/// What the typed words point at. [sure] means exactly one task, and every
/// word was understood; otherwise [say] is shown, with [tasks] to choose from.
typedef RoomFinishAnswer = ({
  List<HousekeepingTask> tasks,
  bool sure,
  String? say,
});

const _cleaning = {
  'CHECKOUT_CLEAN',
  'DAILY_REFRESH',
  'DEEP_CLEAN',
  'GUEST_HOUSEKEEPING',
};

/// Words that name a kind of task.
const _kinds = <String, Set<String>>{
  'clean': _cleaning,
  'cleaned': _cleaning,
  'cleaning': _cleaning,
  'checkout': {'CHECKOUT_CLEAN'},
  'daily': {'DAILY_REFRESH'},
  'refresh': {'DAILY_REFRESH'},
  'deep': {'DEEP_CLEAN'},
  'towel': {'GUEST_TOWELS'},
  'towels': {'GUEST_TOWELS'},
  'inspection': {'INSPECTION'},
  'repair': {'MAINTENANCE'},
  'repaired': {'MAINTENANCE'},
  'fixed': {'MAINTENANCE'},
};

const _doneWords = {
  'done',
  'finish',
  'finished',
  'complete',
  'completed',
  'cleaned',
  'repaired',
  'fixed',
};

/// Words saying the work is not over. Any "...n't" counts too.
const _notYet = {
  'not',
  'never',
  'still',
  'yet',
  'until',
  'almost',
  'nearly',
  'half',
  'soon',
  'later',
  'tomorrow',
  'unfinished',
  'incomplete',
  'havent',
  'hasnt',
  'isnt',
  'didnt',
  'cant',
  'dont',
  'wont',
};

/// Words that change nothing.
const _filler = {
  'i',
  "i'm",
  'im',
  "i've",
  'ive',
  'am',
  'is',
  'it',
  'have',
  'just',
  'now',
  'the',
  'this',
  'my',
  'room',
  'rooms',
  'in',
  'for',
  'with',
  'and',
  'all',
  'mark',
  'as',
  'please',
  'fresh',
};

/// Matches what was typed against [rooms]: only tasks that are mine and
/// started. A word it does not know never counts as a clear match.
RoomFinishAnswer roomFinishRequest(String input, MyRooms rooms) {
  RoomFinishAnswer only(String say) => (tasks: const [], sure: false, say: say);

  var text = input
      .toLowerCase()
      .replaceAll('’', "'")
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final mine = rooms.mine.where((t) => t.mine).toList();

  // The rooms named, longest number first so "A-12" is never read as "12".
  final numbers = {for (final t in mine) ?t.room?.number.toLowerCase()}.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  final named = <String>{};
  for (final number in numbers) {
    final whole = RegExp(
      r'(?<![\p{L}\p{N}]|[\p{L}\p{N}]-)'
      '${RegExp.escape(number)}'
      r'(?![\p{L}\p{N}]|-[\p{L}\p{N}])',
      unicode: true,
    );
    if (!whole.hasMatch(text)) continue;
    named.add(number);
    text = text.replaceAll(whole, ' ');
  }

  final words = RegExp(
    r"[\p{L}\p{N}']+",
    unicode: true,
  ).allMatches(text).map((m) => m[0]!).toList();
  if (words.any((w) => _notYet.contains(w) || w.endsWith("n't"))) {
    return only('Nothing was changed. Tell me when the work is finished.');
  }
  final done = words.any(_doneWords.contains);
  if (!done && named.isEmpty) {
    return only('Try “Done cleaning”, or a room number and “done”.');
  }
  final unknown = words
      .where(
        (w) =>
            !_doneWords.contains(w) &&
            !_kinds.containsKey(w) &&
            !_filler.contains(w),
      )
      .toList();

  final started = mine.where((t) => t.underWay).toList();
  if (named.isNotEmpty) {
    final here = started
        .where((t) => named.contains(t.room?.number.toLowerCase()))
        .toList();
    if (here.isEmpty) {
      final number = mine
          .firstWhere((t) => named.contains(t.room?.number.toLowerCase()))
          .room!
          .number;
      return only('Room $number is not started. Start it on your list first.');
    }
    return _narrow(here, words, clear: unknown.isEmpty && named.length == 1);
  }
  if (started.isEmpty) {
    return only('You have no task in progress. Start one on your list first.');
  }
  if (unknown.any((w) => w.contains(RegExp(r'\p{N}', unicode: true)))) {
    return (
      tasks: started,
      sure: false,
      say: 'That room is not in progress for you. These are:',
    );
  }
  return _narrow(started, words, clear: unknown.isEmpty);
}

/// Keeps the kinds of task the words name; when none fit, asks instead.
RoomFinishAnswer _narrow(
  List<HousekeepingTask> tasks,
  List<String> words, {
  required bool clear,
}) {
  final fits = tasks
      .where((t) => words.every((w) => _kinds[w]?.contains(t.taskType) ?? true))
      .toList();
  if (clear && fits.length == 1) return (tasks: fits, sure: true, say: null);
  return (
    tasks: fits.isEmpty ? tasks : fits,
    sure: false,
    say: 'Which one did you finish?',
  );
}

/// The quiet line on My rooms that opens the question. [onTask] gets the one
/// task the person meant, and opens its finish sheet.
class RoomFinishEntry extends ConsumerWidget {
  const RoomFinishEntry({
    super.key,
    required this.ink,
    required this.onTask,
    this.accent,
  });
  final Color ink;
  final Color? accent;
  final void Function(BuildContext context, WidgetRef ref, HousekeepingTask)
  onTask;

  Future<void> _ask(BuildContext context, WidgetRef ref) async {
    final task = await showModalBottomSheet<HousekeepingTask>(
      context: context,
      isScrollControlled: true,
      shape: const ContinuousRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(48)),
      ),
      builder: (ctx) => stayActionSheet(ctx, accent, const _RoomFinishSheet()),
    );
    if (!context.mounted) return;
    // The list behind may be older than what the sheet has just read.
    ref.invalidate(myRoomsProvider);
    if (task != null) onTask(context, ref, task);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: TextButton.icon(
      key: const ValueKey('rooms-finish-ask'),
      style: TextButton.styleFrom(
        foregroundColor: ink,
        minimumSize: const Size(48, 48),
        textStyle: AzText.button,
      ),
      onPressed: () => _ask(context, ref),
      icon: const Icon(HugeIconsStroke.checkmarkCircle02, size: 18),
      label: const Text('Tell us what you finished'),
    ),
  );
}

class _RoomFinishSheet extends ConsumerStatefulWidget {
  const _RoomFinishSheet();

  @override
  ConsumerState<_RoomFinishSheet> createState() => _RoomFinishSheetState();
}

class _RoomFinishSheetState extends ConsumerState<_RoomFinishSheet> {
  final _words = TextEditingController();
  bool _busy = false;
  String? _say;
  List<HousekeepingTask> _choices = const [];

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  void _answer(String? say, [List<HousekeepingTask> choices = const []]) =>
      setState(() {
        _busy = false;
        _say = say;
        _choices = choices;
      });

  /// Reads my tasks again, then matches the words, or checks that the task
  /// picked ([pickedId]) is still mine and in progress.
  Future<void> _look({String? pickedId}) async {
    if (_busy) return;
    if (pickedId == null && _words.text.trim().isEmpty) {
      return _answer('Type what you finished.');
    }
    setState(() => _busy = true);
    final job = RoomJob.of(context, may: (a) => a.canKeepRooms);
    final route = ModalRoute.of(context);
    try {
      final rooms = await job.service.myRooms();
      // Closed while it was reading: a pop now would close the page below.
      if (!mounted || route?.isActive == false) return;
      // The service belongs to one workplace; another one's tasks are no use.
      final changed = job.changed;
      if (changed != null) return _answer('$changed Please try again.');
      // Something opened over the sheet: open nothing on top of it.
      if (route?.isCurrent == false) return _answer(null);
      if (pickedId != null) {
        final task = rooms.mine
            .where((t) => t.id == pickedId && t.mine && t.underWay)
            .firstOrNull;
        if (task == null) {
          return _answer('That task is no longer in progress for you.');
        }
        return Navigator.of(context).pop(task);
      }
      final answer = roomFinishRequest(_words.text, rooms);
      if (answer.sure) return Navigator.of(context).pop(answer.tasks.single);
      _answer(answer.say, answer.tasks);
    } catch (e) {
      if (mounted) {
        _answer(staffSaid(e, 'Your tasks did not load. Please try again.'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        AzSpace.lg,
        AzSpace.lg,
        AzSpace.lg,
        AzSpace.lg + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: const Text('What did you finish?', style: AzText.title),
          ),
          const SizedBox(height: 4),
          Text(
            'You check the task and mark it done on the next page.',
            style: AzText.body.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: AzSpace.sm),
          TextField(
            key: const Key('rooms-finish-words'),
            controller: _words,
            autofocus: true,
            readOnly: _busy,
            maxLength: 120,
            textInputAction: TextInputAction.done,
            onChanged: (_) {
              if (_say != null || _choices.isNotEmpty) _answer(null);
            },
            onSubmitted: (_) => _look(),
            decoration: const InputDecoration(
              labelText: 'Your task or room',
              hintText: 'Done cleaning',
            ),
          ),
          if (_say != null)
            Semantics(
              container: true,
              liveRegion: true,
              child: Text(
                _say!,
                key: const Key('rooms-finish-say'),
                style: AzText.bodyL,
              ),
            ),
          for (final t in _choices)
            ListTile(
              key: ValueKey('rooms-finish-pick-${t.id}'),
              contentPadding: EdgeInsets.zero,
              minTileHeight: 56,
              enabled: !_busy,
              title: Text('Room ${t.room?.number ?? '—'}'),
              subtitle: Text(
                [
                  t.label,
                  if (t.needsRework) 'Sent back',
                  ?t.description,
                ].join(' · '),
              ),
              trailing: const Icon(HugeIconsStroke.arrowRight01),
              onTap: () => _look(pickedId: t.id),
            ),
          const SizedBox(height: AzSpace.md),
          FilledButton(
            key: const Key('rooms-finish-look'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(48, 52),
              visualDensity: VisualDensity.standard,
              backgroundColor: scheme.primary,
              foregroundColor: scheme.onPrimary,
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(28),
              ),
            ),
            onPressed: _busy ? null : _look,
            child: Text(_busy ? 'Checking your tasks…' : 'Continue'),
          ),
        ],
      ),
    );
  }
}
