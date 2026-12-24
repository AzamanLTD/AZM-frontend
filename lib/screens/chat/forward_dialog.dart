// =============================================================================
// AZAMAN — Forward Message Dialog
//
// Lists every friend and active group the user can send to. Tapping a chat
// only selects it; nothing leaves until the Forward button, which names who
// will get it. "Forwarded" shows only after the server confirms the copy.
//
// Reference: WhatsApp and Telegram forward pickers
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/share/marketplace_share.dart'
    show ShareRecipient, ShareRecipients, marketplaceShareServiceProvider;
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/message_action_service.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_sheet.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/az_avatar.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/az_loading.dart';

class ForwardDialog {
  /// Shows the forward dialog as a modal bottom sheet.
  ///
  /// Returns true when the server confirmed the forward while the sheet was
  /// open. If the user closes the sheet while a forward is on its way, this
  /// returns false and the outcome is announced on the page instead.
  static Future<bool> show({
    required BuildContext context,
    required String messageId,
    required String fromContext,
  }) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final result = await AzamanSheet.showPanel<bool>(
      context,
      initialFraction: AzSheetGeometry.panelExtendedFraction,
      builder: (context, scrollController) => _ForwardSheet(
        messageId: messageId,
        fromContext: fromContext,
        scrollController: scrollController,
        messenger: messenger,
      ),
    );
    return result ?? false;
  }
}

/// What to tell the user when a forward to [name] did not come back
/// confirmed. The server cannot recognise a repeat, so an answer that never
/// arrived is never reported as "not sent".
String forwardProblemText(Object error, String name) {
  if (error is ApiException &&
      error.statusCode >= 400 &&
      error.statusCode < 500 &&
      error.statusCode != 408) {
    if (error.code == 'MESSAGE_NOT_FORWARDABLE') {
      return 'This message can’t be forwarded.';
    }
    return switch (error.statusCode) {
      401 => 'Not forwarded. Sign in again to continue.',
      403 => 'Not forwarded. You can no longer send to $name.',
      404 => 'Not forwarded. This message is no longer available.',
      429 => 'Not forwarded. Wait a moment, then try again.',
      _ => 'Not forwarded. The message was not accepted.',
    };
  }
  return 'We could not confirm this was forwarded. Check your chat with $name '
      'before trying again.';
}

class _ForwardSheet extends ConsumerStatefulWidget {
  const _ForwardSheet({
    required this.messageId,
    required this.fromContext,
    required this.scrollController,
    required this.messenger,
  });

  final String messageId;
  final String fromContext;

  /// The sheet's own ScrollController. A Panel builder must scroll through
  /// this one — constructing a private ListView controller would silently
  /// detach the drag from the detent.
  final ScrollController scrollController;

  /// The page's messenger: the outcome still reaches the user when the sheet
  /// is closed while a forward is on its way.
  final ScaffoldMessengerState? messenger;

  @override
  ConsumerState<_ForwardSheet> createState() => _ForwardSheetState();
}

class _ForwardSheetState extends ConsumerState<_ForwardSheet> {
  /// Null while loading.
  ShareRecipients? _recipients;
  ShareRecipient? _chosen;
  String _query = '';
  bool _forwarding = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Every page of friends, then the active groups, so search covers them all.
  Future<void> _load() async {
    final loaded = await ref.read(marketplaceShareServiceProvider).recipients();
    if (mounted) setState(() => _recipients = loaded);
  }

  void _retryLoad() {
    setState(() => _recipients = null);
    _load();
  }

  Future<void> _forward() async {
    final to = _chosen;
    if (to == null || _forwarding) return;
    final messenger = widget.messenger;
    setState(() {
      _forwarding = true;
      _problem = null;
    });

    String? problem;
    try {
      await MessageActionService.forwardMessage(
        messageId: widget.messageId,
        fromContext: widget.fromContext,
        toContext: to.isGroup ? 'group' : 'direct',
        toConversationId: to.id,
      );
    } catch (e) {
      problem = forwardProblemText(e, to.name);
    }

    if (mounted && problem != null) {
      setState(() {
        _forwarding = false;
        _problem = problem;
      });
      return;
    }
    // Not when the sheet is already closing: that would close the page too.
    if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
      Navigator.of(context).pop(true);
    }
    if (messenger != null && messenger.mounted) {
      messenger.showSnackBar(azMessage(problem ?? 'Forwarded to ${to.name}'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final loaded = _recipients;
    final query = _query.trim().toLowerCase();
    final chats = [
      for (final chat in loaded?.chats ?? const <ShareRecipient>[])
        if (chat.name.toLowerCase().contains(query)) chat,
    ];

    return Padding(
      // Keeps the Forward button above the keyboard while searching.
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
                      Text(
                        'Forward to…',
                        style: AzText.titleL.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: AzSpace.md),
                      TextField(
                        key: const Key('forward-search'),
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
                                key: const Key('forward-retry'),
                                style: TextButton.styleFrom(
                                  foregroundColor: colors.textPrimary,
                                  minimumSize: const Size(48, 48),
                                ),
                                onPressed: _forwarding ? null : _retryLoad,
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
                                  ? 'Add a friend or join a group to forward '
                                        'messages.'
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
                      key: ValueKey('forward-to-${chat.key}'),
                      minTileHeight: 64,
                      selected: selected,
                      enabled: !_forwarding,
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
                      key: const Key('forward-problem'),
                      style: AzText.bodyS.copyWith(color: colors.danger),
                    ),
                  ),
                  const SizedBox(height: AzSpace.sm),
                ],
                FilledButton(
                  key: const Key('forward-confirm'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    backgroundColor: colors.textPrimary,
                    foregroundColor: colors.background,
                    disabledBackgroundColor: colors.softSurface,
                    disabledForegroundColor: colors.textSecondary,
                  ),
                  onPressed: _chosen == null || _forwarding ? null : _forward,
                  child: Text(
                    _forwarding
                        ? 'Forwarding…'
                        : _chosen == null
                        ? 'Choose a chat'
                        : 'Forward to ${_chosen!.name}',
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
