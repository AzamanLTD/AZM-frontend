// =============================================================================
// WRITE TO US — what it is about, what happened, and one picture if it helps.
//
// Closes with the id of the conversation once the server has kept it. Until
// then everything typed stays, also when the page is left.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/screens/support/support_parts.dart';
import 'package:azaman/services/support_service.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class SupportFormScreen extends ConsumerStatefulWidget {
  const SupportFormScreen({super.key});

  @override
  ConsumerState<SupportFormScreen> createState() => _SupportFormScreenState();
}

class _SupportFormScreenState extends ConsumerState<SupportFormScreen> {
  late final SupportDrafts _drafts = ref.read(supportDraftsProvider);
  late final SupportDraft _draft = _drafts.of(SupportDrafts.form);
  late final _text = TextEditingController(text: _draft.text);
  bool _sending = false;
  String? _problem;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _choosePicture() async {
    try {
      final picture = await ref.read(supportPictureProvider)();
      if (mounted && picture != null) setState(() => _draft.picture = picture);
    } catch (_) {
      if (!mounted) return;
      setState(() => _problem = 'Your pictures could not be opened.');
    }
  }

  Future<void> _send() async {
    if (_sending) return;
    final missing = _draft.topic == null
        ? 'Choose what it is about.'
        : _draft.text.trim().isEmpty
        ? 'Write what happened.'
        : null;
    setState(() {
      _sending = missing == null;
      _problem = missing;
    });
    if (missing != null) return;
    try {
      final thread = await ref.read(supportServiceProvider).open(_draft);
      _drafts.sent(SupportDrafts.form, _draft);
      if (mounted) Navigator.of(context).pop(thread.conversation.id);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _problem = supportSendProblem(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) => AzTwoToneFrame(
    title: 'Write to us',
    doodles: DoodlePage.chat,
    upper: (context, tone) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Text(
        'Tell Azaman what went wrong or what would be better. The answer comes '
        'here in the app.',
        style: AzText.body.copyWith(color: tone.upper.textSecondary),
      ),
    ),
    lower: (context, tone) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _choices(
            tone,
            SupportKind.values,
            _draft.kind,
            (kind) => kind.label,
            (kind) => _draft.kind = kind,
          ),
          const SizedBox(height: 20),
          const AzFrameSectionLabel('What it is about'),
          _choices(
            tone,
            SupportTopic.values,
            _draft.topic,
            (topic) => topic.label,
            (topic) => _draft.topic = topic,
          ),
          const SizedBox(height: 20),
          const AzFrameSectionLabel('What happened'),
          TextField(
            key: const ValueKey('support_text'),
            controller: _text,
            readOnly: _sending,
            maxLength: kSupportMessageMax,
            minLines: 5,
            maxLines: 12,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (text) => _draft.text = text,
            style: AzText.bodyL.copyWith(color: tone.lowerInk),
            cursorColor: tone.lowerInk,
            decoration: InputDecoration(
              counterText: '',
              hintText: 'Write it in your own words',
              hintStyle: AzText.bodyL.copyWith(color: tone.lowerSecondaryInk),
              filled: true,
              fillColor: tone.lowerCard,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(24),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Never write your PIN, your password or a sign-in code here.',
            style: AzText.bodyS.copyWith(color: tone.lowerSecondaryInk),
          ),
          const SizedBox(height: 12),
          if (_draft.picture case final picture?)
            SupportPicture(
              picture: picture,
              onRemove: _sending
                  ? null
                  : () => setState(() => _draft.picture = null),
            )
          else
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _sending ? null : _choosePicture,
                style: TextButton.styleFrom(
                  foregroundColor: tone.lowerInk,
                  minimumSize: const Size(0, 48),
                ),
                icon: const Icon(HugeIconsStroke.imageAdd01, size: 20),
                label: const Text('Add a picture'),
              ),
            ),
          if (_problem case final problem?)
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  problem,
                  style: AzText.body.copyWith(color: tone.lowerInk),
                ),
              ),
            ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _sending ? null : _send,
            style: FilledButton.styleFrom(
              backgroundColor: tone.lowerInk,
              foregroundColor: tone.lowerFill,
              disabledBackgroundColor: tone.lowerTrack,
              disabledForegroundColor: tone.lowerInk,
              minimumSize: const Size.fromHeight(52),
            ),
            child: Text(_sending ? 'Sending' : 'Send'),
          ),
        ],
      ),
    ),
  );

  Widget _choices<T>(
    AzTwoTone tone,
    List<T> all,
    T? chosen,
    String Function(T) label,
    void Function(T) choose,
  ) => Wrap(
    spacing: 8,
    children: [
      for (final one in all)
        ChoiceChip(
          label: Text(label(one)),
          selected: one == chosen,
          onSelected: _sending ? null : (_) => setState(() => choose(one)),
          showCheckmark: false,
          materialTapTargetSize: MaterialTapTargetSize.padded,
          backgroundColor: tone.lowerCard,
          disabledColor: tone.lowerCard,
          selectedColor: tone.lowerInk,
          side: BorderSide.none,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          labelStyle: AzText.label.copyWith(
            color: one == chosen ? tone.lowerFill : tone.lowerInk,
          ),
        ),
    ],
  );
}
