// The text of a message with its links ready to tap, and what a tap does.
//
// The words are drawn exactly as they were written: a link is only underlined,
// never shortened or renamed. Holding a link still opens the message menu.

import 'chat_emoji.dart';
import 'package:azaman/widgets/group_chat/group_mentions.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:azaman/utils/chat_links.dart';
import 'package:azaman/widgets/chat_product_preview.dart';
import 'package:azaman/widgets/az_message.dart';

class ChatLinkText extends StatefulWidget {
  const ChatLinkText(
    this.text, {
    super.key,
    required this.style,
    this.onDoubleTap,
  });

  final String text;
  final TextStyle style;
  final VoidCallback? onDoubleTap;

  @override
  State<ChatLinkText> createState() => _ChatLinkTextState();
}

class _ChatLinkTextState extends State<ChatLinkText> {
  List<ChatLink> _links = const [];
  final _taps = <TapGestureRecognizer>[];

  @override
  void initState() {
    super.initState();
    _find();
  }

  @override
  void didUpdateWidget(ChatLinkText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _find();
  }

  @override
  void dispose() {
    _drop();
    super.dispose();
  }

  void _drop() {
    for (final tap in _taps) {
      tap.dispose();
    }
    _taps.clear();
  }

  void _find() {
    _drop();
    _links = findChatLinks(widget.text);
    for (final link in _links) {
      _taps.add(
        TapGestureRecognizer()..onTap = () => openChatLink(context, link),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.text;
    final mentions = text.contains('@') ? GroupMentions.of(context) : null;
    TextSpan plain(String range) =>
        mentions?.span(
          range,
          widget.style.color ??
              DefaultTextStyle.of(context).style.color ??
              Theme.of(context).colorScheme.onSurface,
        ) ??
        chatGlyphs(range);
    if (_links.isEmpty) {
      final glyphs = plain(text);
      final label = glyphs.children == null
          ? Text(text, style: widget.style)
          : Text.rich(glyphs, style: widget.style);
      if (widget.onDoubleTap == null) return label;
      // Link taps below must never wait for a second tap.
      return GestureDetector(onDoubleTap: widget.onDoubleTap, child: label);
    }
    final spans = <InlineSpan>[];
    var at = 0;
    for (final (i, link) in _links.indexed) {
      if (link.start > at) {
        spans.add(plain(text.substring(at, link.start)));
      }
      spans.add(
        TextSpan(
          text: text.substring(link.start, link.end),
          recognizer: _taps[i],
          style: TextStyle(
            decoration: TextDecoration.underline,
            decorationColor: widget.style.color,
          ),
        ),
      );
      at = link.end;
    }
    if (at < text.length) spans.add(plain(text.substring(at)));
    final label = Text.rich(TextSpan(children: spans), style: widget.style);
    // A wrapped address can end halfway across the last line. The empty
    // part of that line belongs to the same target only for a lone URL.
    if (_links.length == 1 &&
        _links.single.start == 0 &&
        _links.single.end == text.length &&
        _links.single.kind == ChatLinkKind.web) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: _taps.single.onTap,
        child: label,
      );
    }
    return label;
  }
}

/// Opens [link]: our own pages inside the app, everything else in the app the
/// phone uses for it. An address built to mislead is shown and confirmed first.
Future<void> openChatLink(BuildContext context, ChatLink link) async {
  if (link.kind == ChatLinkKind.web) {
    final ours = azamanLink(link.uri);
    if (ours != null) {
      if (await openChatListing(context, ours)) return;
      if (!context.mounted) return;
      if (ours.path.startsWith('/business/') &&
          ours.queryParametersAll.containsKey('collection')) {
        _say(context, 'This collection link is invalid or unsupported.');
        return;
      }
      final location = azamanLocation(ours);
      final router = GoRouter.maybeOf(context);
      if (location != null && router != null) {
        router.push(location);
        return;
      }
      if (ours.path.startsWith('/invite/')) {
        _say(context, 'This invite is for someone who is new to Azaman.');
        return;
      }
    }
    if (link.needsCare) {
      final go = await _confirm(context, link);
      if (go != true || !context.mounted) return;
    }
  }
  final opened = await _launch(link.uri);
  if (opened || !context.mounted) return;
  _say(context, switch (link.kind) {
    ChatLinkKind.web => 'No app on this phone can open that link.',
    ChatLinkKind.email => 'No app on this phone can write an email.',
    ChatLinkKind.phone => 'This device cannot make calls.',
  });
}

Future<bool> _launch(Uri uri) async {
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

void _say(BuildContext context, String words) =>
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(azMessage(words));

Future<bool?> _confirm(BuildContext context, ChatLink link) => showDialog<bool>(
  context: context,
  builder: (dialog) => AlertDialog(
    title: const Text('Check this address'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('This link opens:'),
          const SizedBox(height: 6),
          Text(
            link.host,
            textDirection: TextDirection.ltr,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          if (!link.isAzaman) ...[
            const SizedBox(height: 12),
            const Text(
              'It is not an Azaman address. Never enter your PIN or password '
              'there.',
            ),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(dialog, false),
        child: const Text('Cancel'),
      ),
      TextButton(
        onPressed: () => Navigator.pop(dialog, true),
        child: const Text('Open anyway'),
      ),
    ],
  ),
);
