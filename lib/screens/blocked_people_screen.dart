// =============================================================================
// BLOCKED PEOPLE — Settings > Privacy and security.
//
// Everyone this member has blocked, newest first as the server lists them, each
// with Unblock. Nobody here has been told.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/safety/blocked_people.dart';
import 'package:azaman/safety/safety_service.dart';
import 'package:azaman/safety/safety_sheets.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/az_avatar.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class BlockedPeopleScreen extends ConsumerStatefulWidget {
  const BlockedPeopleScreen({super.key});

  @override
  ConsumerState<BlockedPeopleScreen> createState() =>
      _BlockedPeopleScreenState();
}

class _BlockedPeopleScreenState extends ConsumerState<BlockedPeopleScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  Future<void> _load() => ref.read(blockedPeopleProvider.notifier).load();

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(blockedPeopleProvider);
    return AzTwoToneFrame(
      title: 'Blocked people',
      onRefresh: _load,
      upper: (context, tone) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Text(
          'People you block cannot message you, send you requests or see your '
          'stories. They are not told.',
          style: AzText.body.copyWith(color: tone.upper.textSecondary),
        ),
      ),
      lower: (context, tone) => _list(state, tone),
    );
  }

  Widget _list(BlockedPeopleState state, AzTwoTone tone) {
    final people = state.people;
    if (people == null) {
      final problem = state.problem;
      if (problem == null) {
        return Padding(
          padding: const EdgeInsets.all(AzSpace.xxxl),
          child: Center(
            child: CircularProgressIndicator(
              color: tone.lowerInk,
              strokeWidth: 2,
            ),
          ),
        );
      }
      return _Note(tone: tone, text: problem, onRetry: _load);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The list on screen may be old: say so instead of hiding it.
        if (state.problem != null)
          _Note(tone: tone, text: state.problem!, onRetry: _load),
        if (people.isEmpty)
          _Note(tone: tone, text: 'You have not blocked anyone.')
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Material(
              color: tone.lowerCard,
              shape: const ContinuousRectangleBorder(
                borderRadius: BorderRadius.all(Radius.circular(28)),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final person in people)
                    _BlockedRow(person: person, tone: tone),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _BlockedRow extends StatelessWidget {
  const _BlockedRow({required this.person, required this.tone});

  final BlockedPerson person;
  final AzTwoTone tone;

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  @override
  Widget build(BuildContext context) {
    final at = person.blockedAt?.toLocal();
    final since = at == null
        ? 'Blocked'
        : 'Blocked ${at.day} ${_months[at.month - 1]} ${at.year}';
    return Padding(
      key: ValueKey('blocked_person_${person.id}'),
      padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
      child: Row(
        children: [
          AzAvatar(imageUrl: person.avatarUrl, name: person.name, size: 44),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  person.name.isEmpty ? '—' : person.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AzText.bodyL.copyWith(
                    color: tone.lowerInk,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  since,
                  style: AzText.bodyS.copyWith(color: tone.lowerSecondaryInk),
                ),
              ],
            ),
          ),
          TextButton(
            key: ValueKey('unblock_${person.id}'),
            onPressed: () => unblockPerson(
              context,
              SafetyPerson(
                id: person.id,
                name: person.name,
                avatarUrl: person.avatarUrl,
              ),
            ),
            style: TextButton.styleFrom(
              foregroundColor: tone.lowerInk,
              minimumSize: const Size(0, 44),
            ),
            child: const Text('Unblock'),
          ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.tone, required this.text, this.onRetry});

  final AzTwoTone tone;
  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
    child: Column(
      children: [
        Text(
          text,
          textAlign: TextAlign.center,
          style: AzText.body.copyWith(color: tone.lowerSecondaryInk),
        ),
        if (onRetry != null)
          TextButton(
            onPressed: onRetry,
            style: TextButton.styleFrom(foregroundColor: tone.lowerInk),
            child: const Text('Try again'),
          ),
      ],
    ),
  );
}
