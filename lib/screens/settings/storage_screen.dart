// =============================================================================
// STORAGE AND DATA — what the app keeps on this phone, a way to give the room
// back, and what it fetches on mobile data.
// =============================================================================

import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart'
    show DefaultCacheManager;
import 'package:path_provider/path_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/config.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/sticker_sheet.dart' show StickerStorage;
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/services/chat_picture_index.dart';
import 'package:azaman/services/chat_picture_removal.dart';
import 'package:azaman/services/chat_document_download.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/services/direct_history.dart';
import 'package:azaman/services/recent_chats.dart';
import 'package:azaman/screens/friends/friend_chat_screen.dart';
import 'package:azaman/screens/group_chat/group_chat_screen.dart';
import 'package:azaman/widgets/inbox/inbox_entry.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/providers/data_use_provider.dart';
import 'package:azaman/screens/settings/settings_controls.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/phone_storage.dart';
import 'package:azaman/services/sticker_delivery.dart';
import 'package:azaman/services/picture_cache.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

typedef _HistorySize = ({int chats, int messages, int bytes});

final _historySize = FutureProvider.autoDispose<_HistorySize?>((ref) async {
  final owner = ref.watch(phoneStorageOwnerProvider);
  if (owner == null) return null;
  return ref.watch(directHistoryProvider).deviceUsage(owner);
});

class StorageScreen extends ConsumerStatefulWidget {
  const StorageScreen({super.key}) : _browser = kIsWeb;

  @visibleForTesting
  const StorageScreen.browser({super.key}) : _browser = true;

  final bool _browser;

  @override
  ConsumerState<StorageScreen> createState() => _StorageScreenState();
}

class _StorageScreenState extends ConsumerState<StorageScreen> {
  bool _clearing = false;
  bool _manageStickers = false;
  bool _clearingHistory = false;
  int _session = 0;

  Future<void> _clearHistory(String owner, int session) async {
    bool current() =>
        mounted &&
        session == _session &&
        ref.read(phoneStorageOwnerProvider) == owner;
    if (_clearingHistory || !current()) return;
    setState(() => _clearingHistory = true);
    try {
      final confirmed = await AzamanConfirmSheet.show(
        context,
        title: 'Clear offline messages?',
        message:
            'Remove saved personal or group texts for this account from this phone? '
            'Original messages, media and transaction records stay. '
            'Available messages may download again when you open a chat.',
        confirmLabel: 'Clear offline copies',
        destructive: true,
      );
      if (confirmed != true || !current()) return;
      var cleared = false;
      try {
        cleared = await ref
            .read(directHistoryProvider)
            .clearDeviceHistory(owner);
        if (cleared && current()) ref.invalidate(offlineGroupsProvider);
        if (cleared && current() && ref.exists(friendProvider)) {
          ref.read(friendProvider).discardOfflineList();
        }
      } catch (_) {
        // A storage failure can leave part of the history on this phone.
      }
      if (!mounted || !current()) return;
      ref.invalidate(_historySize);
      ref.invalidate(phoneStorageProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        azMessage(
          cleared
              ? 'Offline copies cleared.'
              : 'Could not clear all offline copies. Try again.',
        ),
      );
    } finally {
      if (current()) setState(() => _clearingHistory = false);
    }
  }

  Future<void> _clear(int session) async {
    if (_clearing || session != _session) return;
    final current = ref.read(phoneStorageProvider).unwrapPrevious().valueOrNull;
    if (current == null || current.pictures == 0) return;
    setState(() => _clearing = true);
    String said;
    try {
      // The room it really freed, measured.
      said = clearedWords(await ref.read(clearSavedPicturesProvider)());
    } catch (e) {
      said = plainError(e, fallback: 'Could not clear the saved pictures.');
    }
    if (!mounted) return;
    ref.invalidate(cachedChatPictureProvider);
    ref.invalidate(phoneStorageProvider);
    setState(() => _clearing = false);
    if (session != _session) return;
    ScaffoldMessenger.of(context).showSnackBar(azMessage(said));
  }

  @override
  Widget build(BuildContext context) {
    if (widget._browser) {
      return SettingsPage(
        title: 'Storage and data',
        upper: (context, tone, look) => Text(
          'Your browser manages cached files. To free up space, clear cached images and files in your browser settings.',
          style: TextStyle(
            color: tone.upper.textPrimary,
            fontSize: 14.5,
            height: 1.35,
          ),
        ),
        lower: (context, tone, look) =>
            SettingsCard(tone: tone, children: [_pictureControls(look)]),
      );
    }
    ref.listen(phoneStorageOwnerProvider, (_, _) {
      _session++;
      _manageStickers = false;
      _clearingHistory = false;
    });
    final owner = AppConfig.demoMode
        ? null
        : ref.watch(phoneStorageOwnerProvider);
    final canManageStickers = owner != null;
    // Suppress stale measurements during an account change or a fresh read.
    final history = owner == null
        ? null
        : ref.watch(_historySize).unwrapPrevious().valueOrNull;
    if (canManageStickers && _manageStickers) {
      ref.listen(stickerStorageInfoProvider, (before, after) {
        // The header includes these files in the phone's cache directory.
        final changed = after.asData?.value;
        if (changed != null && before?.valueOrNull?.bytes != changed.bytes) {
          ref.invalidate(phoneStorageProvider);
        }
      });
    }
    final session = _session;
    final storage = ref.watch(phoneStorageProvider);
    // A reload can carry the previous account's measurements.
    final known = storage.unwrapPrevious().valueOrNull;
    final nothing = known != null && known.pictures == 0;
    return SettingsPage(
      title: 'Storage and data',
      upper: (context, tone, look) => _Sizes(
        tone: tone,
        look: look,
        storage: known,
        failed: storage.hasError && !storage.isLoading,
        onRetry: () => ref.invalidate(phoneStorageProvider),
      ),
      lower: (context, tone, look) {
        final button = SettingsButton(
          look: look,
          label: known == null || nothing
              ? 'Clear'
              : 'Clear ${sizeWords(known.pictures)}',
          busy: _clearing,
          onTap: known == null || nothing ? null : () => _clear(session),
        );
        final stack = settingsStacks(context);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 4),
            SettingsCard(
              tone: tone,
              dividers: false,
              children: [
                SettingsRow(
                  look: look,
                  icon: HugeIconsStroke.clean,
                  title: 'Clear saved pictures',
                  subtitle: nothing
                      ? 'There are none on this phone.'
                      : 'They load again when you open them. Your chats stay.',
                  trailing: stack ? null : button,
                ),
                if (stack)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                    child: button,
                  ),
              ],
            ),
            if (known != null && known.chats.isNotEmpty && !storage.isLoading)
              _ChatSizes(tone: tone, look: look, usage: known.chats),
            if (canManageStickers) ...[
              const SizedBox(height: 12),
              SettingsCard(
                tone: tone,
                children: [
                  Semantics(
                    expanded: _manageStickers,
                    child: SettingsRow(
                      look: look,
                      icon: HugeIconsStroke.download01,
                      trailing: Icon(
                        _manageStickers
                            ? HugeIconsStroke.arrowUp01
                            : HugeIconsStroke.arrowDown01,
                        size: 18,
                        color: look.quietInk,
                      ),
                      title: _manageStickers
                          ? 'Hide sticker controls'
                          : 'Manage sticker packs',
                      subtitle: _manageStickers
                          ? null
                          : 'Check sizes and remove downloaded copies.',
                      onTap: () =>
                          setState(() => _manageStickers = !_manageStickers),
                    ),
                  ),
                  if (_manageStickers) const StickerStorage(inline: true),
                ],
              ),
            ],
            if (owner != null && history != null) ...[
              const SizedBox(height: 12),
              SettingsCard(
                tone: tone,
                children: [
                  SettingsRow(
                    look: look,
                    icon: HugeIconsStroke.message01,
                    title: 'Offline messages',
                    subtitle: history.messages == 0
                        ? 'No personal or group texts saved on this phone.'
                        : '${history.messages} ${history.messages == 1 ? 'message' : 'messages'} '
                              'in ${history.chats} ${history.chats == 1 ? 'chat' : 'chats'}',
                    value: sizeWords(history.bytes),
                  ),
                  if (history.messages > 0)
                    SettingsRow(
                      look: look,
                      icon: HugeIconsStroke.clean,
                      title: _clearingHistory
                          ? 'Checking offline copies…'
                          : 'Clear offline messages',
                      subtitle: 'Keep original chats, media and transactions.',
                      onTap: _clearingHistory
                          ? null
                          : () => _clearHistory(owner, session),
                    ),
                ],
              ),
            ],
            SettingsGroupTitle('Mobile data', look: look),
            SettingsCard(
              tone: tone,
              children: [
                SettingsSwitchRow(
                  key: const ValueKey('storage-less-data'),
                  look: look,
                  tone: tone,
                  icon: HugeIconsStroke.cellularNetwork,
                  title: 'Use less data',
                  subtitle: 'Smaller pictures, and videos wait for a tap',
                  value: ref.watch(useLessDataProvider),
                  onChanged: ref.read(useLessDataProvider.notifier).set,
                ),
                _pictureControls(look),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _pictureControls(SettingsLook look) {
    final saved = ref.watch(chatPicturesProvider);
    // The browser connectivity adapter calls every online connection Wi-Fi.
    // Reflect the actual behaviour of an old choice without rewriting it.
    final current = widget._browser && saved == ChatPictures.wifiOnly
        ? ChatPictures.always
        : saved;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsControlTitle(
          'Pictures in chats',
          subtitle: switch (current) {
            ChatPictures.always => 'They load on their own.',
            ChatPictures.wifiOnly =>
              'On mobile data, tap a picture to load it.',
            ChatPictures.off => 'Tap a picture to load it.',
          },
          look: look,
        ),
        SettingsSegments<ChatPictures>(
          key: const ValueKey('storage-chat-pictures'),
          look: look,
          name: 'Pictures in chats',
          choices: widget._browser
              ? const [
                  (ChatPictures.always, 'Automatic'),
                  (ChatPictures.off, 'Tap to load'),
                ]
              : [for (final v in ChatPictures.values) (v, v.label)],
          value: current,
          onChanged: ref.read(chatPicturesProvider.notifier).set,
        ),
      ],
    );
  }
}

class _Sizes extends StatelessWidget {
  const _Sizes({
    required this.tone,
    required this.look,
    required this.storage,
    required this.failed,
    required this.onRetry,
  });

  final AzTwoTone tone;
  final SettingsLook look;
  final PhoneStorage? storage;
  final bool failed;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final ink = tone.upper.textPrimary;
    final s = storage;
    if (failed) {
      return Row(
        children: [
          Expanded(
            child: Text(
              'We could not measure what is on this phone.',
              style: TextStyle(color: ink, fontSize: 14.5, height: 1.35),
            ),
          ),
          const SizedBox(width: 10),
          SettingsButton(
            look: look,
            label: 'Try again',
            fill: tone.chipFill,
            ink: ink,
            onTap: onRetry,
          ),
        ],
      );
    }
    final parts = s == null
        ? const <(String, int, double)>[]
        : [
            ('Chat pictures', s.chat, 1.0),
            if (s.chatDocuments > 0) ('Chat documents', s.chatDocuments, 0.8),
            ('Stories', s.stories, 0.6),
            ('Other', s.other, 0.3),
          ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          s == null ? 'Measuring…' : '${sizeWords(s.total)} on this phone',
          style: TextStyle(
            color: ink,
            fontSize: 22,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 12),
        ExcludeSemantics(
          child: ClipRSuperellipse(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              height: 16,
              child: s == null || s.total == 0
                  ? ColoredBox(
                      color: tone.chipFill,
                      child: const SizedBox.expand(),
                    )
                  : Row(
                      children: [
                        for (final (_, size, strength) in parts)
                          if (size > 0)
                            Expanded(
                              // Never too thin to be seen.
                              flex: (size * 1000 ~/ s.total).clamp(12, 1000),
                              child: ColoredBox(
                                color: ink.withValues(alpha: strength),
                                child: const SizedBox.expand(),
                              ),
                            ),
                      ],
                    ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 16,
          runSpacing: 6,
          children: [
            for (final (name, size, strength) in parts)
              MergeSemantics(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: ink.withValues(alpha: strength),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(
                        '$name ${sizeWords(size)}',
                        style: TextStyle(
                          color: tone.upper.textSecondary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Resolve names from the current inbox, never from old cache metadata.
class _ChatSizes extends ConsumerStatefulWidget {
  const _ChatSizes({
    required this.tone,
    required this.look,
    required this.usage,
  });

  final AzTwoTone tone;
  final SettingsLook look;
  final List<ChatPictureUsage> usage;

  @override
  ConsumerState<_ChatSizes> createState() => _ChatSizesState();
}

class _ChatSizesState extends ConsumerState<_ChatSizes> {
  String? expanded;
  bool showAll = false;

  bool _removing = false;

  String? _selecting;
  bool _documents = false;

  void _toggleSelection(String chat, {required bool documents}) {
    setState(() {
      _selecting = _selecting == chat ? null : chat;
      _documents = documents;
      _selected.clear();
      _visible = 12;
    });
  }

  final _selected = <String>{};
  int _visible = 12;
  Set<String> _available = const {};

  Future<void> _removeCopies(
    String owner,
    ChatPictureUsage usage, {
    bool pictures = false,
  }) async {
    if (_removing || ref.read(phoneStorageOwnerProvider) != owner) return;
    final session = ref.read(chatDocumentDownloadsProvider);
    final selecting = _selecting == usage.chat;
    final chosen = _selected.intersection(
      pictures ? usage.copies.keys.toSet() : usage.documents,
    );
    if (selecting && chosen.isEmpty) return;
    final expected = selecting
        ? chosen.fold<int>(0, (sum, key) => sum + usage.sizes[key]!)
        : usage.documentBytes;
    final removeDocs = session.prepareRemoval(
      owner,
      selecting ? chosen : usage.documents,
    );
    setState(() => _removing = true);
    bool current() =>
        mounted &&
        _available.contains(usage.chat) &&
        ref.read(phoneStorageOwnerProvider) == owner &&
        identical(ref.read(chatDocumentDownloadsProvider), session);
    try {
      final ok = await AzamanConfirmSheet.show(
        context,
        title: selecting
            ? 'Remove selected copies?'
            : 'Remove downloaded documents?',
        message: pictures
            ? 'Remove ${sizeWords(expected)} of saved pictures and video previews from this phone? Messages and transaction records stay. You may need data to load pictures again, and expired or deleted files may be unavailable.'
            : selecting
            ? 'Remove ${sizeWords(expected)} of selected documents from this phone? Messages and transaction records stay. Expired or deleted files may be unavailable to download again.'
            : 'Only copies from this chat on this phone will be removed. Messages and transaction records stay. If a file expires or is deleted, you may not be able to download it again.',
        confirmLabel: 'Remove copies',
        destructive: true,
      );
      if (ok != true || !current()) return;
      final bytes = pictures
          ? await removeChatPictures(owner, usage, current, selected: chosen)
          : await removeDocs();
      if (!mounted || !current()) return;
      if (pictures) {
        ref.invalidate(cachedChatPictureProvider);
      }
      if (selecting) {
        _selected.clear();
        _selecting = null;
      }
      ref.invalidate(phoneStorageProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        azMessage(
          bytes == 0
              ? 'No copies were removed.'
              : bytes < expected
              ? 'Freed ${sizeWords(bytes)}. Some copies remain.'
              : clearedWords(bytes),
        ),
      );
    } catch (_) {
      if (mounted && current()) {
        ref.invalidate(phoneStorageProvider);
        ScaffoldMessenger.of(context).showSnackBar(
          azMessage(
            'Could not finish clearing copies. Check storage and try again.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _removing = false);
    }
  }

  void _open(String owner, InboxEntry chat, String messageId) {
    if (ref.read(phoneStorageOwnerProvider) != owner) return;
    pushWithVerticalTransition(
      context,
      chat.kind == InboxKind.group
          ? GroupChatScreen(groupId: chat.id, messageId: messageId)
          : FriendChatScreen(
              friendshipId: chat.id,
              friendUsername: chat.title,
              friendId: chat.friendId!,
              messageId: messageId,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final owner = ref.watch(phoneStorageOwnerProvider);
    if (owner == null || owner.isEmpty) return const SizedBox.shrink();
    final friends = ref.watch(friendProvider);
    final groups = ref.watch(groupListProvider).asData?.value;
    final names = <String, InboxEntry>{};
    void add(InboxEntry chat) {
      if (chat.id.isEmpty || chat.title.trim().isEmpty) return;
      if (chat.kind == InboxKind.friend && chat.friendId == null) return;
      names[ChatPictureIndex.chatKey(owner, chat.kind.name, chat.id)] = chat;
    }

    if (friends.friendsRead && !friends.friendsFailed) {
      for (final friend in friends.friends) {
        if (friend['blockedByMe'] == true || friend['blockedMe'] == true) {
          continue;
        }
        add(InboxEntry.fromFriend(friend));
      }
    }
    if (groups != null) {
      for (final group in groups) {
        if (!group.activeMembers.any((m) => m.userId.toString() == owner)) {
          continue;
        }
        add(InboxEntry.fromGroup(group));
      }
    }
    _available = names.keys.toSet();
    final current = widget.usage
        .where((u) => names.containsKey(u.chat))
        .toList();
    if (current.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroupTitle('Saved media by chat', look: widget.look),
        SettingsCard(
          tone: widget.tone,
          children: [
            for (final usage in current.take(showAll ? current.length : 5)) ...[
              SettingsRow(
                look: widget.look,
                icon: names[usage.chat]!.kind == InboxKind.group
                    ? HugeIconsStroke.userGroup
                    : HugeIconsStroke.bubbleChat,
                title: names[usage.chat]!.title,
                subtitle: _summary(usage),
                value: sizeWords(usage.bytes),
                onTap: () => setState(() {
                  expanded = expanded == usage.chat ? null : usage.chat;
                  _selected.clear();
                  _selecting = null;
                }),
              ),
              if (expanded == usage.chat) ...[
                ..._preview(owner, usage, names[usage.chat]!),
                if (_selecting == usage.chat)
                  SettingsRow(
                    look: widget.look,
                    icon: HugeIconsStroke.cancel01,
                    title: 'Cancel selection',
                    onTap: _removing
                        ? null
                        : () => _toggleSelection(usage.chat, documents: false),
                  )
                else ...[
                  if (usage.pictureBytes > 0)
                    SettingsRow(
                      look: widget.look,
                      icon: HugeIconsStroke.image01,
                      title: 'Select saved pictures and previews',
                      onTap: _removing
                          ? null
                          : () =>
                                _toggleSelection(usage.chat, documents: false),
                    ),
                  if (usage.documents.length > 1)
                    SettingsRow(
                      look: widget.look,
                      icon: HugeIconsStroke.file01,
                      title: 'Select downloaded documents',
                      onTap: _removing
                          ? null
                          : () => _toggleSelection(usage.chat, documents: true),
                    ),
                ],
                if (_selecting == usage.chat && _selected.isNotEmpty)
                  SettingsRow(
                    look: widget.look,
                    icon: HugeIconsStroke.delete02,
                    title: 'Remove selected copies (${_selected.length})',
                    onTap: _removing
                        ? null
                        : () => _removeCopies(
                            owner,
                            usage,
                            pictures: !_documents,
                          ),
                  ),
                if (usage.documentBytes > 0 && _selecting != usage.chat)
                  SettingsRow(
                    look: widget.look,
                    icon: HugeIconsStroke.file01,
                    title: usage.documents.length > 1
                        ? 'Remove all downloaded documents'
                        : 'Remove downloaded documents',
                    value: sizeWords(usage.documentBytes),
                    onTap: _removing ? null : () => _removeCopies(owner, usage),
                  ),
              ],
            ],
            if (current.length > 5)
              SettingsRow(
                look: widget.look,
                icon: HugeIconsStroke.bubbleChat,
                title: showAll ? 'Show fewer chats' : 'Show all chats',
                onTap: () => setState(() => showAll = !showAll),
              ),
          ],
        ),
        SettingsNote(
          'Videos and voice notes stream. Only saved pictures, video previews and downloaded documents count here. Clearing pictures keeps documents, messages and transaction records.',
          look: widget.look,
        ),
      ],
    );
  }

  String _summary(ChatPictureUsage usage) {
    final frames = usage.videoPreviews.length;
    final documents = usage.documents.length;
    final photos = usage.sizes.length - frames - documents;
    return [
      if (photos > 0) photos == 1 ? '1 picture' : '$photos pictures',
      if (frames > 0)
        frames == 1 ? '1 video preview' : '$frames video previews',
      if (documents > 0) documents == 1 ? '1 document' : '$documents documents',
    ].join(' · ');
  }

  /// Show sizes here. Only a still-available, recently opened message can
  /// link back to the original, through the chat's usual permission checks.
  List<Widget> _preview(String owner, ChatPictureUsage usage, InboxEntry chat) {
    final recent = ref
        .watch(recentChatsProvider)
        .of(
          ChatContextParams(
            context: chat.kind == InboxKind.group
                ? ChatContext.group
                : ChatContext.friend,
            contextId: chat.id,
          ),
        );
    final ids = <String, String>{};
    if (recent != null) {
      for (final m in recent.messages) {
        final key = ChatPictureIndex.mediaKey(owner, m);
        if (key != null) ids.putIfAbsent(key, () => m.id);
      }
    }
    final selecting = _selecting == usage.chat;
    final items =
        usage.sizes.entries
            .where(
              (item) =>
                  !selecting ||
                  (_documents
                      ? usage.documents.contains(item.key)
                      : usage.copies.containsKey(item.key)),
            )
            .toList()
          ..sort((a, b) => b.value.compareTo(a.value));
    return [
      for (final item in items.take(selecting ? _visible : 3))
        SettingsRow(
          look: widget.look,
          icon: usage.documents.contains(item.key)
              ? HugeIconsStroke.file01
              : usage.videoPreviews.contains(item.key)
              ? HugeIconsStroke.film01
              : HugeIconsStroke.image01,
          title: selecting
              ? '${_selected.contains(item.key) ? "Selected" : "Select"} · ${sizeWords(item.value)}'
              : sizeWords(item.value),
          subtitle: selecting
              ? _documents
                    ? 'Downloaded document'
                    : (usage.videoPreviews.contains(item.key)
                          ? 'Video preview'
                          : 'Saved picture')
              : usage.documents.contains(item.key)
              ? (ids.containsKey(item.key)
                    ? 'Document · View in chat'
                    : 'Downloaded document')
              : usage.videoPreviews.contains(item.key)
              ? (ids.containsKey(item.key)
                    ? 'Video preview · View in chat'
                    : 'Video preview')
              : (ids.containsKey(item.key) ? 'View in chat' : 'Saved picture'),
          trailing:
              !kIsWeb &&
                  ids.containsKey(item.key) &&
                  usage.previewFiles.containsKey(item.key)
              ? _CachedPhoto(
                  key: ValueKey(item.key),
                  name: usage.previewFiles[item.key]!,
                )
              : null,
          onTap: selecting
              ? (_removing
                    ? null
                    : () => setState(() {
                        if (!_selected.add(item.key)) {
                          _selected.remove(item.key);
                        }
                      }))
              : ids.containsKey(item.key)
              ? () => _open(owner, chat, ids[item.key]!)
              : null,
        ),
      if (selecting && items.length > _visible)
        SettingsRow(
          look: widget.look,
          icon: _documents ? HugeIconsStroke.file01 : HugeIconsStroke.image01,
          title: 'Show more copies',
          onTap: () => setState(() => _visible += 12),
        ),
    ];
  }
}

/// Do not pass through the network image loader. An evicted image stays gone.
class _CachedPhoto extends StatefulWidget {
  const _CachedPhoto({required super.key, required this.name});
  final String name;
  @override
  State<_CachedPhoto> createState() => _CachedPhotoState();
}

class _CachedPhotoState extends State<_CachedPhoto> {
  late final _temp = getTemporaryDirectory();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Directory>(
      future: _temp,
      builder: (context, snapshot) {
        final folder = snapshot.data;
        if (folder == null) return const SizedBox.shrink();
        final file = File(
          [
            folder.path,
            DefaultCacheManager.key,
            widget.name,
          ].join(Platform.pathSeparator),
        );
        return ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.file(
            file,
            width: 40,
            height: 40,
            fit: BoxFit.cover,
            cacheWidth: 112,
            cacheHeight: 112,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        );
      },
    );
  }
}
