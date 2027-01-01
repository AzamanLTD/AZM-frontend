// =============================================================================
// AZAMAN — Inline Link Preview
//
// The preview joined to a message that holds a web link: the exact host, the page's
// title, one line about it and its picture (POST /chat/link-preview).
//
// The host comes from the address in the message, never from the page or the
// sender, so a page cannot call itself something else. The card has its full
// size from the first frame and only its words and picture change when the
// preview arrives, so the chat never moves under the reader.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/data_use_provider.dart';
import 'package:azaman/services/picture_cache.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';

import 'package:azaman/router/pending_deep_link.dart';
import 'package:azaman/marketplace/share/marketplace_share.dart';
import 'package:azaman/widgets/chat/listing_actions.dart';
import 'package:azaman/services/chat_media_service.dart' show LinkPreview;
import 'package:azaman/services/link_previews.dart';
import 'package:azaman/utils/chat_links.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/chat/chat_link_text.dart';

/// The first web address in [text], or null if there is none.
String? extractUrl(String text) => firstWebLink(text)?.uri.toString();

class InlineLinkPreview extends StatefulWidget {
  final String text;
  final bool isMe;
  final bool joined;
  final ChatTone? tone;
  final BorderRadius? runRadius;
  final bool forwarded;

  const InlineLinkPreview({
    super.key,
    required this.text,
    required this.isMe,
    this.joined = false,
    this.tone,
    this.runRadius,
    this.forwarded = false,
  });

  @override
  State<InlineLinkPreview> createState() => _InlineLinkPreviewState();
}

class _InlineLinkPreviewState extends State<InlineLinkPreview> {
  ChatLink? _link;
  LinkPreview? _preview;

  /// The title of one of our own pages, known without asking.
  String? _ownTitle;

  @override
  void initState() {
    super.initState();
    _reset();
  }

  @override
  void didUpdateWidget(covariant InlineLinkPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) _reset();
  }

  void _reset() {
    final link = _link = firstWebLink(widget.text);
    _preview = null;
    _ownTitle = null;
    if (link == null) return;
    final ours = azamanLink(link.uri);
    final listing = ours == null ? null : marketplaceLocation(ours);
    if (listing != null) {
      final target = Uri.parse(listing);
      final label = target.pathSegments.first == 'ride'
          ? 'departure'
          : target.queryParameters.containsKey('room')
          ? 'room'
          : target.queryParameters.containsKey('product')
          ? 'item'
          : target.queryParameters.containsKey('collection')
          ? 'collection'
          : 'store';
      _ownTitle = 'Preview $label';
      return;
    }
    if (ours != null &&
        ours.path.startsWith('/business/') &&
        ours.queryParametersAll.containsKey('collection')) {
      _ownTitle = 'Collection link unavailable';
      return;
    }
    // The card of an address that hides where it leads carries no words of
    // the page, only the host.
    if (link.needsCare) return;
    _preview = LinkPreviews.instance.known(link.uri);
    if (_preview != null) return;
    LinkPreviews.instance.of(link.uri).then((preview) {
      if (!mounted || _link != link || preview == null) return;
      setState(() => _preview = preview);
    });
  }

  @override
  Widget build(BuildContext context) {
    final link = _link;
    if (link == null) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    final tone = widget.tone ?? ChatToneScope.maybeOf(context);
    final fill =
        (widget.isMe ? tone?.outgoingQuoteFill : tone?.incomingQuoteFill) ??
        colors.surfaceContainerHighest;
    final ink =
        (widget.isMe ? tone?.outgoingInk : tone?.incomingInk) ??
        colors.onSurface;
    final muted = ink.withValues(alpha: 0.80);
    final scaler = MediaQuery.textScalerOf(context);
    final preview = _preview;
    final title =
        _ownTitle ?? _words(preview?.title) ?? _words(preview?.description);
    final about = title == null || title == preview?.description
        ? null
        : _words(preview?.description);
    final image = _words(preview?.image);
    final icon = Icon(HugeIconsStroke.link01, size: 20, color: muted);

    // A line keeps its height while it has nothing to say yet.
    Widget line(String text, double size, TextStyle style) => SizedBox(
      height: scaler.scale(size) * 1.35,
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style.copyWith(fontSize: size, height: 1.35),
      ),
    );

    final previewCard = Semantics(
      container: true,
      link: true,
      label: [
        if (widget.forwarded) 'Forwarded',
        'Open ${link.host}',
        ?title,
        ?about,
      ].join('. '),
      onTap: () => openChatLink(context, link),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => openChatLink(context, link),
        child: Container(
          key: const ValueKey('chat_link_card'),
          width: 260,
          margin: widget.joined
              ? const EdgeInsets.only(bottom: 2)
              : const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: widget.joined
                ? BorderRadius.only(
                    topLeft:
                        widget.runRadius?.topLeft ?? const Radius.circular(18),
                    topRight:
                        widget.runRadius?.topRight ?? const Radius.circular(18),
                    bottomLeft: const Radius.circular(6),
                    bottomRight: const Radius.circular(6),
                  )
                : BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox.square(
                  dimension: 52,
                  child: ColoredBox(
                    color: ink.withValues(alpha: 0.08),
                    child: image == null
                        ? icon
                        : _PreviewPhoto(url: image, fallback: icon),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.forwarded) ForwardedLabel(ink: muted),
                    // Whole, whatever its length: a cut host hides the end,
                    // and the end says whose address it is.
                    Text(
                      link.host,
                      textDirection: TextDirection.ltr,
                      style: TextStyle(
                        color: muted,
                        fontSize: 11.5,
                        height: 1.35,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    line(
                      title ??
                          (link.needsCare
                              ? 'Check this address'
                              : 'Open this link'),
                      13,
                      TextStyle(color: ink, fontWeight: FontWeight.w800),
                    ),
                    line(
                      about ??
                          (azamanLocation(link.uri) == null
                              ? 'Opens in your browser'
                              : 'Opens in Azaman'),
                      11,
                      TextStyle(color: muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final listing = ListingCard.parse(content: widget.text);
    if (listing == null) return previewCard;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [ListingActions(listing, isMe: widget.isMe)],
    );
  }

  static String? _words(String? value) {
    final words = value?.trim() ?? '';
    return words.isEmpty ? null : words;
  }
}

/// Forwarded attribution never names the original writer.
class ForwardedLabel extends StatelessWidget {
  const ForwardedLabel({super.key, required this.ink});

  final Color ink;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(HugeIconsStroke.share01, size: 14, color: ink),
      const SizedBox(width: 5),
      Flexible(
        child: Text(
          'Forwarded',
          style: TextStyle(
            color: ink,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ],
  );
}

/// Only the thumbnail listens for data-use changes. A blocked download
/// must not cause the surrounding card to jump or the link to stop working.
class _PreviewPhoto extends ConsumerWidget {
  const _PreviewPhoto({required this.url, required this.fallback});

  final String url;
  final Widget fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(chatPicturesLoadProvider)) {
      final saved = ref.watch(cachedChatPictureProvider(url)).asData?.value;
      if (saved == null) return fallback;
      return Image(
        image: ResizeImage.resizeIfNeeded(
          (52 * MediaQuery.devicePixelRatioOf(context)).round(),
          null,
          saved,
        ),
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback,
      );
    }
    return AzamanNetworkImage(
      imageUrl: url,
      fit: BoxFit.cover,
      errorWidget: (_, _, _) => fallback,
    );
  }
}
