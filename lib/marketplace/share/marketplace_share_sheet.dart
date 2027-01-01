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
import 'package:azaman/widgets/chat/listing_actions.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/chat_sounds.dart';
import 'package:azaman/services/open_conversations.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_sheet.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/az_avatar.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/chat/conversation_cues.dart';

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
  // Keep the card choices within thumb reach on tall screens. The same
  // panel can still expand for a long recipient list or larger text.
  final size = MediaQuery.sizeOf(context);
  final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
  final height =
      (share.isProduct ? 602.0 : 530.0) +
      MediaQuery.paddingOf(context).bottom +
      (scale - 1).clamp(0.0, 2.0) * 260;
  return AzamanSheet.showPanel<void>(
    context,
    initialFraction: (share.isProduct || share.isStore) && size.width >= 350
        ? (height / size.height).clamp(
            AzSheetGeometry.panelRestFraction,
            AzSheetGeometry.panelExtendedFraction,
          )
        : AzSheetGeometry.panelExtendedFraction,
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

class _MarketplaceShareSheetState extends ConsumerState<MarketplaceShareSheet>
    with WidgetsBindingObserver, ConversationCues<MarketplaceShareSheet> {
  ShareRecipients? _recipients;
  ShareRecipient? _chosen;
  String _query = '';
  bool _sending = false;
  ListingShortcut? _shortcut;
  String? _problem;
  @override
  late String cueThread;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Use the flags already returned by the recipient list and any newer
  // in-memory mute. Opening a share must not load another conversation.
  bool _quiet(ShareRecipient to) {
    if (to.quiet) return true;
    if (to.isGroup && ref.exists(groupListProvider)) {
      final group = ref
          .read(groupListProvider)
          .valueOrNull
          ?.where((g) => g.id == to.id)
          .firstOrNull;
      return group?.muted ?? false;
    }
    return !to.isGroup && quietFriend(to.id);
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
    // Use the chat's normal deduplication key, not the share sheet's row key.
    cueThread = to.isGroup
        ? OpenConversations.group(to.id)
        : OpenConversations.friend(to.id);
    final window = cueWindow;
    final auth = ref.read(authProvider);
    final senderId = auth.user?.id;
    final attempt =
        auth.isAuthenticated && !auth.sessionUnconfirmed && !_quiet(to)
        ? beginSendCue()
        : null;
    String? confirmedId;
    final result = await ref
        .read(marketplaceShareServiceProvider)
        .send(
          widget.share.forChat(shortcut: _shortcut ?? ListingShortcut.none),
          to,
          senderId: senderId,
          onConfirmed: (id) => confirmedId = id,
        );
    final current = mounted ? ref.read(authProvider) : null;
    if (attempt != null &&
        current != null &&
        (current.user?.id != senderId ||
            !current.isAuthenticated ||
            current.sessionUnconfirmed ||
            _quiet(to))) {
      ChatSounds.finishWaiting(ChatCue.sent, attempt, CueOutcome.quietChat);
    } else {
      finishSendCue(window, attempt, confirmedId);
    }
    // Never show the previous member's recipient on somebody else's page.
    if (senderId != null &&
        (!cueMemberUnchanged || (current ?? auth).user?.id != senderId)) {
      if (mounted && ModalRoute.isCurrentOf(context) == true) {
        Navigator.of(context).pop();
      }
      return;
    }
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
      messenger.showSnackBar(azMessage(outcome));
    }
  }

  /// Opens the preview + publish confirmation for adding this product to the
  /// signed-in person's own story. Nothing is posted until the person confirms
  /// inside the sheet; "Added to your story" shows only after the server
  /// returns a story id.
  Future<void> _addToStory() async {
    if (_sending) return;
    final messenger = widget.messenger;
    final result = await AzamanSheet.showPanel<StoryShareResult>(
      context,
      initialFraction: .78,
      builder: (_, controller) =>
          _AddToStoryConfirm(share: widget.share, scroll: controller),
    );
    if (!mounted || result == null) return; // dismissed without publishing
    final outcome = switch (result) {
      StoryShareResult.added => 'Added to your story',
      StoryShareResult.refused =>
        'Not added. This product can’t be shared right now.',
      StoryShareResult.unconfirmed =>
        'We could not confirm this was added. Check your story before '
            'trying again.',
    };
    if (result != StoryShareResult.added) {
      setState(() => _problem = outcome);
      return;
    }
    if (ModalRoute.of(context)?.isCurrent ?? false) {
      Navigator.of(context).pop();
    }
    if (messenger != null && messenger.mounted) {
      messenger.showSnackBar(azMessage(outcome));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final loaded = _recipients;
    final card = widget.share.isStore || widget.share.isProduct
        ? ListingCard.parse(content: widget.share.link)
        : null;
    final recipient = _chosen;
    final reviewing = recipient != null && card != null;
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
                if (recipient != null && card != null)
                  SliverPadding(
                    padding: AzSpace.pageH,
                    sliver: SliverList.list(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Share with ${recipient.name}',
                                style: AzText.titleL.copyWith(
                                  color: colors.textPrimary,
                                ),
                              ),
                            ),
                            TextButton(
                              key: const Key('market-share-change'),
                              style: TextButton.styleFrom(
                                foregroundColor: colors.textPrimary,
                                minimumSize: const Size(48, 48),
                              ),
                              onPressed: _sending
                                  ? null
                                  : () {
                                      setState(() {
                                        _chosen = null;
                                        _query = '';
                                        _shortcut = null;
                                        _problem = null;
                                      });
                                    },
                              child: const Text('Change'),
                            ),
                          ],
                        ),
                        const SizedBox(height: AzSpace.sm),
                        _SharePreview(
                          share: widget.share,
                          colors: colors,
                          shortcut: _shortcut ?? card.shortcut,
                        ),
                        const SizedBox(height: AzSpace.lg),
                        Text(
                          'Extra button on the card',
                          style: AzText.bodyS.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                        RadioGroup<ListingShortcut>(
                          groupValue: _shortcut ?? card.shortcut,
                          onChanged: (value) {
                            if (_sending || value == null) return;
                            setState(() => _shortcut = value);
                          },
                          child: Column(
                            children: [
                              for (final action in [
                                if (card.product) ...[
                                  ListingShortcut.save,
                                  ListingShortcut.store,
                                ] else
                                  ListingShortcut.chat,
                                ListingShortcut.none,
                              ])
                                RadioListTile<ListingShortcut>(
                                  key: Key(
                                    action == ListingShortcut.store
                                        ? 'market-share-shortcut'
                                        : 'market-share-${action.name}',
                                  ),
                                  value: action,
                                  enabled: !_sending,
                                  minTileHeight: 52,
                                  controlAffinity:
                                      ListTileControlAffinity.trailing,
                                  contentPadding: EdgeInsets.zero,
                                  activeColor: colors.accent,
                                  title: Text(
                                    _actionTitle(action),
                                    style: AzText.body.copyWith(
                                      color: colors.textPrimary,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  )
                else ...[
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
                              icon: const Icon(
                                HugeIconsStroke.share01,
                                size: 18,
                              ),
                              label: const Text('Other apps'),
                            ),
                          ],
                        ),
                        const SizedBox(height: AzSpace.sm),
                        _SharePreview(share: widget.share, colors: colors),
                        if (widget.share.canAddToStory) ...[
                          const SizedBox(height: AzSpace.md),
                          OutlinedButton.icon(
                            key: const Key('market-share-to-story'),
                            onPressed: _sending ? null : _addToStory,
                            icon: const Icon(
                              HugeIconsStroke.addCircle,
                              size: 18,
                            ),
                            label: const Text('Add to your story'),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(48),
                              foregroundColor: colors.textPrimary,
                              side: BorderSide(color: colors.divider),
                            ),
                          ),
                        ],
                        const SizedBox(height: AzSpace.lg),
                        TextField(
                          key: const Key('market-share-search'),
                          onChanged: (v) => setState(() => _query = v),
                          style: AzText.body.copyWith(
                            color: colors.textPrimary,
                          ),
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
                            child: AzLoadingRows(rows: 3),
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
                          style: AzText.bodyL.copyWith(
                            color: colors.textPrimary,
                          ),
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
                        onTap: () {
                          FocusScope.of(context).unfocus();
                          if (card != null &&
                              widget.scrollController.hasClients) {
                            widget.scrollController.jumpTo(0);
                          }
                          setState(() {
                            _chosen = chat;
                            _shortcut = card?.shortcut;
                            _problem = null;
                          });
                        },
                      );
                    },
                  ),
                ],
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
                Row(
                  children: [
                    if (reviewing) ...[
                      TextButton(
                        key: const Key('market-share-cancel'),
                        style: TextButton.styleFrom(
                          backgroundColor: colors.softSurface,
                          foregroundColor: colors.textPrimary,
                          minimumSize: const Size(48, 52),
                        ),
                        onPressed: _sending
                            ? null
                            : () => Navigator.of(context).pop(),
                        child: const Text('Cancel'),
                      ),
                      const SizedBox(width: AzSpace.sm),
                    ],
                    Expanded(
                      child: FilledButton(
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
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Preview + publish confirmation for adding a product to your own story.
///
/// Shows exactly what will be posted (the product's public photo, name and
/// price) and an optional note, then publishes only on an explicit tap. The
/// story is personal — the sheet says so — and nothing posts until the server
/// confirms. Pops with the [StoryShareResult]; dismissing pops null.
class _AddToStoryConfirm extends ConsumerStatefulWidget {
  const _AddToStoryConfirm({required this.share, required this.scroll});
  final ScrollController scroll;

  final MarketplaceShare share;

  @override
  ConsumerState<_AddToStoryConfirm> createState() => _AddToStoryConfirmState();
}

class _AddToStoryConfirmState extends ConsumerState<_AddToStoryConfirm> {
  final TextEditingController _note = TextEditingController();
  bool _publishing = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _publish() async {
    if (_publishing) return;
    setState(() => _publishing = true);
    final result = await ref
        .read(marketplaceShareServiceProvider)
        .addProductToMyStory(widget.share, note: _note.text);
    if (mounted) Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    return SingleChildScrollView(
      controller: widget.scroll,
      padding: EdgeInsets.fromLTRB(
        AzSpace.lg,
        AzSpace.md,
        AzSpace.lg,
        AzSpace.lg + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Add to your story',
            style: AzText.titleL.copyWith(color: colors.textPrimary),
          ),
          const SizedBox(height: AzSpace.sm),
          _SharePreview(share: widget.share, colors: colors),
          const SizedBox(height: AzSpace.sm),
          Text(
            'Your viewers can open this product from your story for 24 hours.',
            style: AzText.bodyS.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: AzSpace.md),
          TextField(
            textCapitalization: TextCapitalization.sentences,
            key: const Key('market-share-story-note'),
            controller: _note,
            enabled: !_publishing,
            maxLength: 500,
            minLines: 1,
            maxLines: 3,
            style: AzText.body.copyWith(color: colors.textPrimary),
            decoration: InputDecoration(
              hintText: 'Say something about this (optional)',
              hintStyle: AzText.body.copyWith(color: colors.textTertiary),
              counterText: '',
              filled: true,
              fillColor: colors.softSurface,
              border: const OutlineInputBorder(
                borderRadius: AzRadius.brLg,
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: AzSpace.md),
          FilledButton(
            key: const Key('market-share-story-publish'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              backgroundColor: colors.textPrimary,
              foregroundColor: colors.background,
              disabledBackgroundColor: colors.softSurface,
              disabledForegroundColor: colors.textSecondary,
            ),
            onPressed: _publishing ? null : _publish,
            child: Text(
              _publishing ? 'Publishing…' : 'Publish to your story',
              style: AzText.button,
            ),
          ),
        ],
      ),
    );
  }
}

String _actionTitle(ListingShortcut action) => switch (action) {
  ListingShortcut.none => 'None',
  ListingShortcut.store => 'Open store',
  ListingShortcut.save => 'Save',
  ListingShortcut.chat => 'Chat',
};

class _SharePreview extends StatelessWidget {
  const _SharePreview({
    required this.share,
    required this.colors,
    this.shortcut,
  });

  final ListingShortcut? shortcut;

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
    if (shortcut case final action?) {
      final draft = share.forChat(shortcut: action);
      final card = ListingCard.parse(content: draft.link);
      if (card != null) {
        return Consumer(
          builder: (context, ref, _) {
            final tone = ChatTone.of(ref.watch(themeProvider));
            return Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Container(
                key: const Key('market-share-preview'),
                padding: const EdgeInsets.all(AzSpace.md),
                decoration: BoxDecoration(
                  color: tone.outgoingFill,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Semantics(
                  liveRegion: true,
                  excludeSemantics: true,
                  label: [
                    'Card preview',
                    draft.title,
                    draft.summary,
                    if (action != ListingShortcut.none) _actionTitle(action),
                    draft.isProduct ? 'View item' : 'Open store',
                  ].join(', '),
                  child: ExcludeFocus(
                    child: IgnorePointer(
                      key: const Key('market-share-preview-actions'),
                      child: ListingActions(
                        card,
                        isMe: true,
                        preview: draft.preview,
                        photo: draft.imageUrl == null
                            ? null
                            : AzamanNetworkImage(
                                imageUrl: draft.imageUrl,
                                fit: BoxFit.cover,
                                errorWidget: (_, __, ___) => fallback,
                              ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      }
    }
    return Container(
      key: const Key('market-share-preview'),
      padding: const EdgeInsets.all(AzSpace.md),
      decoration: BoxDecoration(
        color: colors.softSurface,
        borderRadius: AzRadius.brLg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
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
                        style: AzText.bodyS.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
