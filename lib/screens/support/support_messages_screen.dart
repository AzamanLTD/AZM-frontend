// =============================================================================
// YOUR MESSAGES — every conversation this person has had with Azaman, the
// latest first.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/support/support_parts.dart';
import 'package:azaman/services/support_service.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/friendly_date_time.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/utils/support_contact.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class SupportMessagesScreen extends ConsumerStatefulWidget {
  const SupportMessagesScreen({super.key});

  @override
  ConsumerState<SupportMessagesScreen> createState() =>
      _SupportMessagesScreenState();
}

class _SupportMessagesScreenState extends ConsumerState<SupportMessagesScreen> {
  SupportList? _list;
  StreamSubscription<String>? _news;

  /// This server has no support desk.
  bool _missing = false;
  bool _loadingMore = false;
  String? _problem;

  /// Counts the reads, so a slow earlier one never replaces a later one.
  int _turn = 0;

  @override
  void initState() {
    super.initState();
    _news = ref.read(supportNewsProvider).listen((_) => _load());
    _load();
  }

  @override
  void dispose() {
    _news?.cancel();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    final turn = ++_turn;
    setState(() {
      _problem = null;
      _loadingMore = more;
    });
    try {
      final read = await ref
          .read(supportServiceProvider)
          .list(cursor: more ? _list?.nextCursor : null);
      if (!mounted || turn != _turn) return;
      setState(() {
        _missing = read == null;
        _list = more && read != null ? _list!.followedBy(read) : read;
      });
    } catch (e) {
      if (!mounted || turn != _turn) return;
      setState(() => _problem = plainError(e));
    } finally {
      if (mounted && turn == _turn) setState(() => _loadingMore = false);
    }
  }

  Future<void> _open(SupportConversation conversation) async {
    await context.push(AzRoutes.supportConversation(conversation.id));
    if (mounted) await _load();
  }

  Future<void> _write() async {
    await writeToAzaman(context);
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) => AzTwoToneFrame(
    title: 'Your messages',
    doodles: DoodlePage.chat,
    onRefresh: _load,
    upper: (context, tone) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: _list == null
          ? const SizedBox(height: 8)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _list!.hours.line,
                  style: AzText.body.copyWith(color: tone.upper.textSecondary),
                ),
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: _write,
                  style: FilledButton.styleFrom(
                    backgroundColor: tone.upper.textPrimary,
                    foregroundColor: tone.upperFill,
                    minimumSize: const Size.fromHeight(48),
                  ),
                  child: const Text('Write to us'),
                ),
              ],
            ),
    ),
    lower: _lower,
  );

  Widget _lower(BuildContext context, AzTwoTone tone) {
    if (_missing) {
      return const SupportNote(
        text:
            'You cannot write to us in the app yet. Write to $kSupportEmail '
            'instead.',
      );
    }
    final list = _list;
    if (list == null) {
      return _problem != null
          ? SupportNote(text: _problem!, onRetry: _load)
          : Padding(
              padding: const EdgeInsets.all(32),
              child: Center(
                child: CircularProgressIndicator(
                  color: tone.lowerInk,
                  strokeWidth: 2,
                ),
              ),
            );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // What is on screen may be old: say so instead of hiding it.
          if (_problem != null) SupportNote(text: _problem!, onRetry: _load),
          if (list.conversations.isEmpty)
            const SupportNote(text: 'You have not written to us yet.'),
          for (final conversation in list.conversations)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _Row(
                conversation: conversation,
                onTap: () => _open(conversation),
              ),
            ),
          if (list.nextCursor != null)
            TextButton(
              onPressed: _loadingMore ? null : () => _load(more: true),
              style: TextButton.styleFrom(
                foregroundColor: tone.lowerInk,
                minimumSize: const Size(0, 48),
              ),
              child: Text(_loadingMore ? 'Loading' : 'Show earlier'),
            ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.conversation, required this.onTap});

  final SupportConversation conversation;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tone = AzTwoToneScope.maybeOf(context)!;
    final c = conversation;
    final at = c.lastMessageAt;
    return AzFrameCard(
      key: ValueKey('support_${c.id}'),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  c.topic,
                  style: AzText.bodyL.copyWith(
                    color: tone.lowerInk,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                c.unread ? 'New answer' : c.statusLabel,
                style: AzText.label.copyWith(
                  color: c.unread ? tone.lowerInk : tone.lowerSecondaryInk,
                  fontWeight: c.unread ? FontWeight.w700 : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${c.lastFromSupport ? 'Azaman' : 'You'}: ${c.lastText}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AzText.body.copyWith(color: tone.lowerInk),
          ),
          const SizedBox(height: 6),
          Text(
            at == null
                ? c.reference
                : '${c.reference}, ${friendlyDateTime(at)}',
            style: AzText.bodyS.copyWith(color: tone.lowerSecondaryInk),
          ),
        ],
      ),
    );
  }
}
