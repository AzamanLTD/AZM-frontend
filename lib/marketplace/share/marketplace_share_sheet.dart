// =============================================================================
// MARKETPLACE SHARE SHEET — send a store, product or deal to an Azaman chat.
//
// The card that will be sent, then the chats. Tapping a chat only selects it;
// nothing leaves until the Send button, which names who will get it. "Sent"
// shows only after the server confirms. "Other apps" keeps the phone's own
// share sheet one tap away.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:share_plus/share_plus.dart';

import 'package:azaman/marketplace/share/marketplace_share.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_sheet.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/az_avatar.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/azaman_sheet.dart';

/// Opens the phone's own share sheet. A provider so tests can stand in for it.
final marketplaceSystemShareProvider = Provider<Future<void> Function(String)>(
  (ref) =>
      (text) async => SharePlus.instance.share(ShareParams(text: text)),
);

/// Opens the share sheet for [share].
Future<void> showMarketplaceShareSheet(
  BuildContext context,
  MarketplaceShare share,
) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  return AzamanSheet.showPanel<void>(
    context,
    initialFraction: AzSheetGeometry.panelExtendedFraction,
    builder: (_, scroll) => MarketplaceShareSheet(
      share: share,
      scrollController: scroll,
      messenger: messenger,
    ),
  );
}

class MarketplaceShareSheet extends ConsumerStatefulWidget {
  const MarketplaceShareSheet({
    super.key,
    required this.share,
    required this.scrollController,
    this.messenger,
  });

  final MarketplaceShare share;
  final ScrollController scrollController;

  /// The page's messenger: the outcome still reaches the sender when the
  /// sheet is closed while a send is on its way.
  final ScaffoldMessengerState? messenger;

  @override
  ConsumerState<MarketplaceShareSheet> createState() =>
      _MarketplaceShareSheetState();
}

class _MarketplaceShareSheetState extends ConsumerState<MarketplaceShareSheet> {
  ShareRecipients? _recipients;
  ShareRecipient? _chosen;
  String _query = '';
  bool _sending = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final loaded = await ref.read(marketplaceShareServiceProvider).recipients();
    if (mounted) setState(() => _recipients = loaded);
  }

  void _retryLoad() {
    setState(() => _recipients = null);
    _load();
  }

  Future<void> _send() async {
    final to = _chosen;
    if (to == null || _sending) return;
    final messenger = widget.messenger;
    setState(() {
      _sending = true;
      _problem = null;
    });
    final result = await ref
        .read(marketplaceShareServiceProvider)
        .send(widget.share, to);
    final outcome = switch (result) {
      ShareSendResult.sent => 'Sent to ${to.name}',
      ShareSendResult.refused =>
        'Not sent. This chat did not accept the message.',
      ShareSendResult.unconfirmed =>
        'We could not confirm this was sent. Check your chat with ${to.name} '
            'before sending again.',
    };
    if (mounted && result != ShareSendResult.sent) {
      setState(() {
        _sending = false;
        _problem = outcome;
      });
      return;
    }
    // Not when the sheet is already closing: that would close the page too.
    if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
      Navigator.of(context).pop();
    }
    if (messenger != null && messenger.mounted) {
      messenger.showSnackBar(SnackBar(content: Text(outcome)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final loaded = _recipients;
    final query = _query.trim().toLowerCase();
    final chats = [
      for (final c in loaded?.chats ?? const <ShareRecipient>[])
        if (c.name.toLowerCase().contains(query)) c,
    ];

    return Padding(
      // Keeps Send above the keyboard while searching.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        children: [
          Expanded(
            child: CustomScrollView(
              controller: widget.scrollController,
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
                  sliver: SliverList.list(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Send to a chat',
                              style: AzText.titleL.copyWith(
                                color: colors.textPrimary,
                              ),
                            ),
                          ),
                          TextButton.icon(
                            key: const Key('market-share-other-apps'),
                            style: TextButton.styleFrom(
                              foregroundColor: colors.textPrimary,
                              minimumSize: const Size(48, 48),
                            ),
                            onPressed: () => ref.read(
                              marketplaceSystemShareProvider,
                            )(widget.share.text),
                            icon: const Icon(HugeIconsStroke.share01, size: 18),
                            label: const Text('Other apps'),
                          ),
                        ],
                      ),
                      const SizedBox(height: AzSpace.sm),
                      _SharePreview(share: widget.share, colors: colors),
                      const SizedBox(height: AzSpace.lg),
                      TextField(
                        key: const Key('market-share-search'),
                        onChanged: (v) => setState(() => _query = v),
                        style: AzText.body.copyWith(color: colors.textPrimary),
                        decoration: InputDecoration(
                          hintText: 'Search friends and groups',
                          hintStyle: AzText.body.copyWith(
                            color: colors.textTertiary,
                          ),
                          prefixIcon: Icon(
                            HugeIconsStroke.search01,
                            color: colors.textSecondary,
                          ),
                          filled: true,
                          fillColor: colors.softSurface,
                          border: const OutlineInputBorder(
                            borderRadius: AzRadius.brLg,
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                      const SizedBox(height: AzSpace.sm),
                      if (loaded == null)
                        const Padding(
                          padding: EdgeInsets.all(AzSpace.xxxl),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else ...[
                        if (loaded.incomplete)
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Some chats could not be loaded.',
                                  style: AzText.bodyS.copyWith(
                                    color: colors.textSecondary,
                                  ),
                                ),
                              ),
                              TextButton(
                                key: const Key('market-share-retry'),
                                style: TextButton.styleFrom(
                                  foregroundColor: colors.textPrimary,
                                  minimumSize: const Size(48, 48),
                                ),
                                onPressed: _sending ? null : _retryLoad,
                                child: const Text('Try again'),
                              ),
                            ],
                          ),
                        if (chats.isEmpty &&
                            (query.isNotEmpty || !loaded.incomplete))
                          Padding(
                            padding: const EdgeInsets.all(AzSpace.xxl),
                            child: Text(
                              query.isEmpty
                                  ? 'Add a friend or join a group to send '
                                        'this in Azaman.'
                                  : 'No chat matches your search.',
                              textAlign: TextAlign.center,
                              style: AzText.body.copyWith(
                                color: colors.textSecondary,
                              ),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
                SliverList.builder(
                  itemCount: chats.length,
                  itemBuilder: (_, i) {
                    final chat = chats[i];
                    final selected = chat.key == _chosen?.key;
                    return ListTile(
                      key: ValueKey('market-share-to-${chat.key}'),
                      minTileHeight: 64,
                      selected: selected,
                      enabled: !_sending,
                      selectedTileColor: colors.softSurface,
                      leading: AzAvatar(
                        imageUrl: chat.imageUrl,
                        name: chat.name,
                        size: 44,
                      ),
                      title: Text(
                        chat.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AzText.bodyL.copyWith(color: colors.textPrimary),
                      ),
                      subtitle: chat.isGroup
                          ? Text(
                              'Group',
                              style: AzText.bodyS.copyWith(
                                color: colors.textSecondary,
                              ),
                            )
                          : null,
                      trailing: selected
                          ? Icon(
                              HugeIconsStroke.checkmarkCircle01,
                              color: colors.textPrimary,
                            )
                          : null,
                      onTap: () => setState(() {
                        _chosen = chat;
                        _problem = null;
                      }),
                    );
                  },
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(AzSpace.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_problem != null) ...[
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _problem!,
                      key: const Key('market-share-problem'),
                      style: AzText.bodyS.copyWith(color: colors.danger),
                    ),
                  ),
                  const SizedBox(height: AzSpace.sm),
                ],
                FilledButton(
                  key: const Key('market-share-send'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    backgroundColor: colors.textPrimary,
                    foregroundColor: colors.background,
                    disabledBackgroundColor: colors.softSurface,
                    disabledForegroundColor: colors.textSecondary,
                  ),
                  onPressed: _chosen == null || _sending ? null : _send,
                  child: Text(
                    _sending
                        ? 'Sending…'
                        : _chosen == null
                        ? 'Choose a chat'
                        : 'Send to ${_chosen!.name}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AzText.button,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SharePreview extends StatelessWidget {
  const _SharePreview({required this.share, required this.colors});

  final MarketplaceShare share;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    final fallback = Center(
      child: Icon(
        share.isDeparture
            ? HugeIconsStroke.bus01
            : HugeIconsStroke.shoppingBag01,
        color: colors.textTertiary,
      ),
    );
    return Container(
      key: const Key('market-share-preview'),
      padding: const EdgeInsets.all(AzSpace.md),
      decoration: BoxDecoration(
        color: colors.softSurface,
        borderRadius: AzRadius.brLg,
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: AzRadius.brMd,
            child: SizedBox.square(
              dimension: 64,
              child: ColoredBox(
                color: colors.card,
                child: share.imageUrl == null && share.localArtwork == null
                    ? fallback
                    : AzamanNetworkImage(
                        imageUrl: share.imageUrl ?? share.localArtwork,
                        fit: BoxFit.cover,
                        errorWidget: (_, _, _) => fallback,
                      ),
              ),
            ),
          ),
          const SizedBox(width: AzSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  share.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AzText.title.copyWith(color: colors.textPrimary),
                ),
                const SizedBox(height: AzSpace.xxs),
                Text(
                  share.summary,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AzText.bodyS.copyWith(color: colors.textSecondary),
                ),
                if (!share.isStore) ...[
                  const SizedBox(height: AzSpace.xxs),
                  Text(
                    share.isDeparture
                        ? 'Opens the latest seat map. No seat is reserved.'
                        : Uri.parse(
                            share.link,
                          ).queryParameters.containsKey('product')
                        ? 'Opens the current product listing.'
                        : Uri.parse(
                            share.link,
                          ).queryParameters.containsKey('room')
                        ? 'Opens the room without your dates or guest details.'
                        : 'The link opens the store.',
                    style: AzText.bodyS.copyWith(color: colors.textSecondary),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
