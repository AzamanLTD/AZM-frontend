// =============================================================================
// ONE CONVERSATION WITH AZAMAN
//
// Shows what the server has kept and nothing else: a message appears once it
// is stored, and stays in the box until then. The conversation is read again
// when an answer arrives and when the app is opened again.
// =============================================================================

import 'package:azaman/widgets/two_tone/tone_tide.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/support/support_parts.dart';
import 'package:azaman/services/support_service.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/friendly_date_time.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/image_lightbox.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/widgets/az_loading.dart';

class SupportConversationScreen extends ConsumerStatefulWidget {
  const SupportConversationScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<SupportConversationScreen> createState() =>
      _SupportConversationScreenState();
}

class _SupportConversationScreenState
    extends ConsumerState<SupportConversationScreen> {
  late final SupportDrafts _drafts = ref.read(supportDraftsProvider);
  late SupportDraft _draft = _drafts.of(widget.id);
  late final _text = TextEditingController(text: _draft.text);
  final _scroll = ScrollController();
  late final AppLifecycleListener _lifecycle;
  StreamSubscription<String>? _news;

  SupportThread? _thread;
  String? _loadProblem;
  String? _sendProblem;
  bool _sending = false;
  bool _loadingOlder = false;

  /// An answer came in while a message was on its way.
  bool _missedNews = false;

  /// Counts the reads, so a slow earlier one never replaces a later one.
  int _turn = 0;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _load);
    _news = ref.read(supportNewsProvider).listen((id) {
      if (id == widget.id) _load();
    });
    _load();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _news?.cancel();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_sending) {
      _missedNews = true;
      return;
    }
    final turn = ++_turn;
    if (_loadProblem != null) setState(() => _loadProblem = null);
    try {
      final read = await ref.read(supportServiceProvider).thread(widget.id);
      if (!mounted || turn != _turn) return;
      setState(() => _thread = read.after(_thread));
    } catch (e) {
      if (!mounted || turn != _turn) return;
      setState(() => _loadProblem = plainError(e));
    }
  }

  Future<void> _loadOlder() async {
    final cursor = _thread?.olderCursor;
    if (cursor == null || _loadingOlder) return;
    setState(() {
      _loadingOlder = true;
      _loadProblem = null;
    });
    try {
      final page = await ref
          .read(supportServiceProvider)
          .thread(widget.id, cursor: cursor);
      // Only while the conversation still starts where this page ends.
      if (mounted && _thread?.olderCursor == cursor) {
        setState(() => _thread = _thread!.withEarlier(page));
      }
    } catch (e) {
      if (mounted) setState(() => _loadProblem = plainError(e));
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  Future<void> _choosePicture() async {
    try {
      final picture = await ref.read(supportPictureProvider)();
      if (mounted && picture != null) setState(() => _draft.picture = picture);
    } catch (_) {
      if (!mounted) return;
      setState(() => _sendProblem = 'Your pictures could not be opened.');
    }
  }

  Future<void> _send() async {
    if (_sending || _draft.text.trim().isEmpty) return;
    // A read that started before this is out of date once the message is kept.
    _turn++;
    setState(() {
      _sending = true;
      _sendProblem = null;
    });
    try {
      final read = await ref
          .read(supportServiceProvider)
          .write(widget.id, _draft);
      _drafts.sent(widget.id, _draft);
      if (!mounted) return;
      _draft = _drafts.of(widget.id);
      _text.clear();
      setState(() {
        _thread = read.after(_thread);
        _loadProblem = null;
      });
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } catch (e) {
      if (mounted) setState(() => _sendProblem = supportSendProblem(e));
    } finally {
      if (mounted) {
        setState(() => _sending = false);
        if (_missedNews) {
          _missedNews = false;
          unawaited(_load());
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tone = AzTwoTone.of(ref.watch(themeProvider));
    final thread = _thread;
    return AzTwoToneScope(
      tone: tone,
      child: Scaffold(
        backgroundColor: tone.upperFill,
        appBar: AppBar(
          backgroundColor: tone.upperFill,
          foregroundColor: tone.upper.textPrimary,
          elevation: 0,
          scrolledUnderElevation: 0,
          systemOverlayStyle: tone.upper.isDark
              ? SystemUiOverlayStyle.light
              : SystemUiOverlayStyle.dark,
          title: Text(
            'Azaman support',
            style: AzText.title.copyWith(color: tone.upper.textPrimary),
          ),
          actions: [
            IconButton(
              tooltip: 'Refresh messages',
              onPressed: _load,
              icon: const Icon(HugeIconsStroke.refresh01),
            ),
          ],
        ),
        body: Stack(
          fit: StackFit.expand,
          children: [
            ToneTide.backdrop(upper: tone.upperFill, lower: tone.lowerFill),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (thread != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                    child: Text(
                      '${thread.conversation.reference}, '
                      '${thread.conversation.topic}\n'
                      '${thread.conversation.solved ? 'Solved. Write again to open it.' : thread.hours.line}',
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: AzText.bodyS.copyWith(
                        color: tone.upper.textSecondary,
                      ),
                    ),
                  ),
                Expanded(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: tone.lowerFill,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(28),
                      ),
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ToneTide(
                          upper: tone.upperFill,
                          lower: tone.lowerFill,
                          anchor: true,
                          fromTop: 0,
                        ),
                        SafeArea(
                          top: false,
                          child: thread == null
                              ? _opening(tone)
                              : _open(thread, tone),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _opening(AzTwoTone tone) => Center(
    child: _loadProblem != null
        ? SupportNote(text: _loadProblem!, onRetry: _load)
        : AzTurning(size: 28, color: tone.lowerInk),
  );

  Widget _open(SupportThread thread, AzTwoTone tone) {
    final messages = thread.messages;
    final lastSeen = messages.lastIndexWhere((m) => m.seenBySupport);
    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            controller: _scroll,
            reverse: true,
            padding: const EdgeInsets.all(16),
            itemCount: messages.length + (thread.olderCursor == null ? 0 : 1),
            itemBuilder: (context, index) {
              if (index == messages.length) {
                return TextButton(
                  onPressed: _loadingOlder ? null : _loadOlder,
                  style: TextButton.styleFrom(
                    foregroundColor: tone.lowerInk,
                    minimumSize: const Size(0, 48),
                  ),
                  child: Text(_loadingOlder ? 'Loading' : 'Show earlier'),
                );
              }
              final at = messages.length - 1 - index;
              return _Bubble(
                key: ValueKey(messages[at].id),
                message: messages[at],
                showSeen: at == lastSeen,
              );
            },
          ),
        ),
        for (final problem in [_loadProblem, _sendProblem].nonNulls)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 6, 18, 0),
              child: Text(
                problem,
                style: AzText.bodyS.copyWith(color: tone.lowerInk),
              ),
            ),
          ),
        if (_draft.picture case final picture?)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 10, 0),
            child: SupportPicture(
              picture: picture,
              onRemove: _sending
                  ? null
                  : () => setState(() => _draft.picture = null),
            ),
          ),
        _composer(tone),
      ],
    );
  }

  Widget _composer(AzTwoTone tone) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 8, 10, 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        IconButton(
          tooltip: 'Add a picture',
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          onPressed: _sending ? null : _choosePicture,
          icon: Icon(HugeIconsStroke.imageAdd01, color: tone.lowerInk),
        ),
        Expanded(
          child: TextField(
            key: const ValueKey('support_text'),
            controller: _text,
            readOnly: _sending,
            maxLength: kSupportMessageMax,
            minLines: 1,
            maxLines: 5,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (text) => setState(() => _draft.text = text),
            style: AzText.bodyL.copyWith(color: tone.lowerInk),
            cursorColor: tone.lowerInk,
            decoration: InputDecoration(
              counterText: '',
              hintText: 'Write a message',
              hintStyle: AzText.bodyL.copyWith(color: tone.lowerSecondaryInk),
              filled: true,
              fillColor: tone.lowerCard,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(24),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        IconButton.filled(
          tooltip: _sending ? 'Sending' : 'Send',
          style: IconButton.styleFrom(
            minimumSize: const Size.square(48),
            backgroundColor: tone.lowerInk,
            foregroundColor: tone.lowerFill,
            disabledBackgroundColor: tone.lowerTrack,
            disabledForegroundColor: tone.lowerSecondaryInk,
          ),
          onPressed: _sending || _draft.text.trim().isEmpty ? null : _send,
          icon: _sending
              ? AzTurning(color: tone.lowerInk, label: 'Sending')
              : const Icon(HugeIconsStroke.sent),
        ),
      ],
    ),
  );
}

class _Bubble extends StatelessWidget {
  const _Bubble({super.key, required this.message, required this.showSeen});

  final SupportMessage message;
  final bool showSeen;

  @override
  Widget build(BuildContext context) {
    final tone = AzTwoToneScope.maybeOf(context)!;
    final m = message;
    final quiet = AzText.caption.copyWith(color: tone.lowerSecondaryInk);
    return Align(
      alignment: m.fromSupport ? Alignment.centerLeft : Alignment.centerRight,
      child: FractionallySizedBox(
        widthFactor: .88,
        child: Container(
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: m.fromSupport
                ? tone.lowerCard
                : Color.alphaBlend(
                    tone.lowerInk.withValues(alpha: .10),
                    tone.lowerFill,
                  ),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                m.fromSupport ? 'Azaman support' : 'You',
                style: AzText.label.copyWith(color: tone.lowerInk),
              ),
              const SizedBox(height: 4),
              SelectableText(
                m.text,
                style: AzText.bodyL.copyWith(color: tone.lowerInk),
              ),
              if (m.imageUrl case final url?) ...[
                const SizedBox(height: 10),
                Semantics(
                  button: true,
                  label: 'Open the picture',
                  child: GestureDetector(
                    onTap: () => ImageLightbox.show(context, urls: [url]),
                    child: SizedBox(
                      width: double.infinity,
                      height: 180,
                      child: AzamanNetworkImage(
                        imageUrl: url,
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 6),
              Text(m.at == null ? '—' : friendlyDateTime(m.at!), style: quiet),
              if (showSeen) Text('Seen by support', style: quiet),
            ],
          ),
        ),
      ),
    );
  }
}
