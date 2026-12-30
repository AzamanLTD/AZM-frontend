// =============================================================================
// CHAT PROFILE PROVIDER — Phase UI-5 (2026-05-26)
//
// Riverpod state for the Chat Profile + Vault screen. One family per
// friendship; auto-disposes when the screen pops.
//
// Owns:
//   • profile         — identity tier + my nickname for the friend
//   • mediaItems      — vault tab 1 (images + videos, mixed direct + ticket)
//   • docsLinkItems   — vault tab 2 (documents + link previews)
//   • receiptItems    — vault tab 4 (P2P transfer receipts)
//
// Tickets (vault tab 3) are served by the existing `ticketDashboardProvider`
// from Phase UI-4 — this provider doesn't duplicate the state.
// =============================================================================

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/config.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart'
    show groupDetailProvider;
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/services/api_client.dart'
    show ApiException, SessionUnconfirmedException;
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/services/chat_profile_service.dart';
import 'package:azaman/services/chat_picture_index.dart';

class ChatProfileState {
  final ChatProfileResponse? profile;
  final List<VaultItem> mediaItems;
  final List<VaultItem> docsLinkItems;
  final List<ReceiptItem> receiptItems;
  final bool profileLoading;
  final bool mediaLoading;
  final bool docsLoading;
  final bool receiptsLoading;
  final bool nicknameUpdating;
  // Phase UI-POLISH: cursor pagination on the receipts vault tab.
  final bool groupAccess;
  final bool mediaHasMore;
  final bool docsHasMore;
  final bool mediaLoadingMore;
  final bool docsLoadingMore;
  final bool receiptsHasMore;
  final String? receiptsNextCursor;
  final bool receiptsLoadingMore;
  final String? mediaError;
  final String? docsError;
  final String? receiptsError;
  final String? error;

  const ChatProfileState({
    this.profile,
    this.mediaItems = const [],
    this.docsLinkItems = const [],
    this.receiptItems = const [],
    this.profileLoading = false,
    this.mediaLoading = false,
    this.docsLoading = false,
    this.receiptsLoading = false,
    this.nicknameUpdating = false,
    this.groupAccess = false,
    this.mediaHasMore = false,
    this.docsHasMore = false,
    this.mediaLoadingMore = false,
    this.docsLoadingMore = false,
    this.receiptsHasMore = false,
    this.receiptsNextCursor,
    this.receiptsLoadingMore = false,
    this.mediaError,
    this.docsError,
    this.receiptsError,
    this.error,
  });

  ChatProfileState copyWith({
    ChatProfileResponse? profile,
    List<VaultItem>? mediaItems,
    List<VaultItem>? docsLinkItems,
    List<ReceiptItem>? receiptItems,
    bool? profileLoading,
    bool? mediaLoading,
    bool? docsLoading,
    bool? receiptsLoading,
    bool? nicknameUpdating,
    bool? groupAccess,
    bool? mediaHasMore,
    bool? docsHasMore,
    bool? mediaLoadingMore,
    bool? docsLoadingMore,
    bool? receiptsHasMore,
    String? receiptsNextCursor,
    bool? receiptsLoadingMore,
    bool clearReceiptsCursor = false,
    String? mediaError,
    bool clearMediaError = false,
    String? docsError,
    bool clearDocsError = false,
    String? receiptsError,
    bool clearReceiptsError = false,
    String? error,
    bool clearError = false,
  }) {
    return ChatProfileState(
      profile: profile ?? this.profile,
      mediaItems: mediaItems ?? this.mediaItems,
      docsLinkItems: docsLinkItems ?? this.docsLinkItems,
      receiptItems: receiptItems ?? this.receiptItems,
      profileLoading: profileLoading ?? this.profileLoading,
      mediaLoading: mediaLoading ?? this.mediaLoading,
      docsLoading: docsLoading ?? this.docsLoading,
      receiptsLoading: receiptsLoading ?? this.receiptsLoading,
      nicknameUpdating: nicknameUpdating ?? this.nicknameUpdating,
      groupAccess: groupAccess ?? this.groupAccess,
      mediaHasMore: mediaHasMore ?? this.mediaHasMore,
      docsHasMore: docsHasMore ?? this.docsHasMore,
      mediaLoadingMore: mediaLoadingMore ?? this.mediaLoadingMore,
      docsLoadingMore: docsLoadingMore ?? this.docsLoadingMore,
      receiptsHasMore: receiptsHasMore ?? this.receiptsHasMore,
      receiptsNextCursor: clearReceiptsCursor
          ? null
          : (receiptsNextCursor ?? this.receiptsNextCursor),
      receiptsLoadingMore: receiptsLoadingMore ?? this.receiptsLoadingMore,
      mediaError: clearMediaError ? null : (mediaError ?? this.mediaError),
      docsError: clearDocsError ? null : (docsError ?? this.docsError),
      receiptsError: clearReceiptsError
          ? null
          : (receiptsError ?? this.receiptsError),
      error: clearError ? null : (error ?? this.error),
    );
  }
}

// Each tab owns its in-flight read and history of continuation tokens.
// A refresh only replaces those tokens after a valid first page arrives.
class _PageTrail {
  int request = 0;
  String? next;
  final seen = <String>{};
  void reset() {
    seen.clear();
    next = null;
  }
}

class ChatProfileNotifier extends StateNotifier<ChatProfileState> {
  /// The family key is a group ID for groupFilesProvider. Friend and group
  /// keys have separate providers, even if they have the same string value.
  final String friendshipId;
  final bool isGroup;
  bool _revoked = false;
  bool _suspended = false;
  String get _source => isGroup ? 'GROUP' : 'DIRECT';

  bool _belongs(VaultItem item) => isGroup
      ? item.source == 'GROUP' &&
            item.groupId == friendshipId &&
            item.friendshipId == null &&
            item.ticketId == null
      : item.source != 'GROUP' &&
            item.groupId == null &&
            (item.friendshipId == null || item.friendshipId == friendshipId);

  final ChatProfileService _service;

  final bool Function()? _currentAccount;
  final String? Function()? _storageOwner;
  final DateTime Function() _now;

  ChatProfileNotifier(
    this.friendshipId,
    this._service, {
    bool Function()? currentAccount,
    String? Function()? storageOwner,
    this.isGroup = false,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now,
       _currentAccount = currentAccount,
       _storageOwner = storageOwner,
       super(const ChatProfileState());

  bool get _active => mounted && !_revoked && (_currentAccount?.call() ?? true);

  String get _kind => isGroup ? 'group' : 'friend';

  void _indexFiles(Iterable<VaultItem> items) {
    final owner = _storageOwner?.call();
    if (owner == null ||
        !_active ||
        _suspended ||
        !(isGroup
            ? state.groupAccess
            : state.profile?.friendshipStatus == 'ACCEPTED')) {
      return;
    }
    unawaited(
      ChatPictureIndex.recordShared(
        owner,
        _kind,
        friendshipId,
        items,
        stillCurrent: () => _storageOwner?.call() == owner,
      ),
    );
  }

  // Pull-to-refresh supersedes only the request for that section. Receipts
  // share a generation with pagination so an old page cannot append to a
  // newly refreshed first page.
  int _profile = 0;
  final _media = _PageTrail();
  final _docs = _PageTrail();
  Timer? _expiry;

  // Friend-room edits and removals also arrive in the member's own room.
  // IDs are unique within DirectMessage, but a ticket can have the same ID.
  // These are invalidations only. Never insert content from a socket payload.
  final _deleted = <String>{};
  final _changedLinks = <String>{};
  final _off = <Function>[];

  void _listen() {
    SocketService.instance.socketChanges.addListener(_rebind);
    _rebind();
  }

  void _detach() {
    for (final unsubscribe in _off) {
      unsubscribe();
    }
    _off.clear();
  }

  void _rebind() {
    _detach();
    final socket = SocketService.instance.rawSocket;
    if (socket == null) return;
    if (isGroup) {
      _off.add(
        socket.on('group_changed', (data) {
          if (identical(socket, SocketService.instance.rawSocket) &&
              data is Map &&
              data['groupId']?.toString() == friendshipId &&
              data['member'] == false) {
            _revokeGroup();
          }
        }),
      );
    }
    void invalidate(dynamic data, {required bool edit}) {
      if (!_active ||
          data is! Map ||
          data['context'] != (isGroup ? 'group' : 'friend') ||
          !identical(socket, SocketService.instance.rawSocket)) {
        return;
      }
      final id = data['messageId'];
      if (id is! String || id.isEmpty || id.length > 128) return;
      final owner = _storageOwner?.call();
      if (!edit && owner != null) {
        unawaited(
          ChatPictureIndex.forgetMessage(owner, _kind, friendshipId, id),
        );
      }
      final pending =
          state.mediaLoading ||
          state.docsLoading ||
          state.mediaLoadingMore ||
          state.docsLoadingMore;
      bool keep(VaultItem item) =>
          item.source != _source ||
          item.id != id ||
          (edit && item.type != 'LINK');
      final photos = state.mediaItems.where(keep).toList(growable: false);
      final docs = state.docsLinkItems.where(keep).toList(growable: false);
      final removed =
          photos.length != state.mediaItems.length ||
          docs.length != state.docsLinkItems.length;
      if (!removed && !pending) return;
      // An older response must not bring a withdrawn row back. Edits can
      // reappear only as the fresh link returned by a later first-page read.
      (edit ? _changedLinks : _deleted).add(id);
      if (removed) {
        state = state.copyWith(mediaItems: photos, docsLinkItems: docs);
        _armExpiry();
      }
    }

    _off.add(
      socket.on('message_deleted', (data) => invalidate(data, edit: false)),
    );
    _off.add(
      socket.on('message_edited', (data) => invalidate(data, edit: true)),
    );
  }

  /// Removal can happen while the socket is asleep. Drop this visit's
  /// grants and in-flight pages before allowing another export.
  void suspendGroup() {
    if (!isGroup || !_active || _suspended) return;
    _suspended = true;
    _forgetProfile(null);
  }

  Future<void> resumeGroup() async {
    if (!isGroup || !_active) return;
    if (!_suspended) {
      discardExpired();
      return;
    }
    _suspended = false;
    await primeAll();
  }

  void _revokeGroup() {
    if (!isGroup || !_active) return;
    _revoked = true;
    _forgetProfile('These group files are no longer available.');
  }

  int _receipts = 0;

  // A failed session refresh also carries HTTP 401. Hide protected rows
  // immediately, but allow a fresh visit without treating it as removal.
  void _sessionUnknown() {
    if (!_active) return;
    const message = 'Reconnect to check access.';
    _forgetProfile(isGroup ? null : message);
    if (isGroup) {
      state = state.copyWith(mediaError: message, docsError: message);
    }
  }

  bool _denied(Object error) {
    final status = switch (error) {
      ChatProfileServiceException e => e.statusCode,
      ApiException e => e.statusCode,
      _ => null,
    };
    return status == 401 || status == 403 || status == 404;
  }

  /// Each request publishes its own result, even when another tab is slow.
  Future<void> primeAll() async {
    if (!_active || state.profileLoading) return;
    await Future.wait([
      if (!isGroup) refreshProfile(),
      refreshMedia(),
      refreshDocsLinks(),
      if (!isGroup) refreshReceipts(),
    ]);
  }

  Future<void> refreshProfile() async {
    if (isGroup || !_active || state.nicknameUpdating) return;
    final generation = ++_profile;
    state = state.copyWith(profileLoading: true, clearError: true);
    try {
      final profile = await _service.getProfile(friendshipId);
      if (!_active || generation != _profile) return;
      if (profile.friendshipId != friendshipId) {
        _forgetProfile('This conversation is unavailable.');
        return;
      }
      state = state.copyWith(profile: profile, profileLoading: false);
      // Either tab may have arrived before the friendship was confirmed.
      _indexFiles(state.mediaItems.followedBy(state.docsLinkItems));
    } catch (e) {
      if (!_active || generation != _profile) return;
      if (e is SessionUnconfirmedException) return _sessionUnknown();
      if (_denied(e)) {
        _forgetProfile(plainError(e));
        return;
      }
      state = state.copyWith(profileLoading: false, error: plainError(e));
    }
  }

  // The friendship itself is no longer available. Discard even the vault
  // responses that were already on the wire when the denial arrived.
  void _forgetProfile(String? error) {
    final owner = _storageOwner?.call();
    if (_revoked && owner != null) {
      unawaited(ChatPictureIndex.forget(owner, _kind, friendshipId));
    }
    _profile++;
    _expiry?.cancel();
    for (final tab in [_media, _docs]) {
      tab.request++;
      tab.reset();
    }
    _receipts++;
    state = ChatProfileState(error: error);
  }

  Future<void> refreshMedia() => _page(_media);
  Future<void> refreshDocsLinks() => _page(_docs);
  Future<void> loadMoreMedia() => _page(_media, append: true);
  Future<void> loadMoreDocsLinks() => _page(_docs, append: true);

  Future<void> _page(_PageTrail tab, {bool append = false}) async {
    if (!_active || _suspended) return;
    final media = identical(tab, _media);
    final busy = media
        ? state.mediaLoading || state.mediaLoadingMore
        : state.docsLoading || state.docsLoadingMore;
    if (append && (busy || tab.next == null)) return;
    final cursor = append ? tab.next : null;
    final generation = ++tab.request;
    if (!media && !append) _changedLinks.clear();

    void publish({
      List<VaultItem>? items,
      bool loading = false,
      String? error,
    }) {
      state = media
          ? state.copyWith(
              groupAccess: isGroup && (state.groupAccess || items != null),
              mediaItems: items,
              mediaLoading: loading && !append,
              mediaLoadingMore: loading && append,
              mediaHasMore: tab.next != null,
              mediaError: error,
              clearMediaError: error == null,
            )
          : state.copyWith(
              groupAccess: isGroup && (state.groupAccess || items != null),
              docsLinkItems: items,
              docsLoading: loading && !append,
              docsLoadingMore: loading && append,
              docsHasMore: tab.next != null,
              docsError: error,
              clearDocsError: error == null,
            );
    }

    publish(loading: true);
    try {
      final read = switch ((isGroup, media)) {
        (true, true) => _service.getGroupMedia,
        (true, false) => _service.getGroupDocsAndLinks,
        (false, true) => _service.getMedia,
        (false, false) => _service.getDocsAndLinks,
      };
      final page = await read(friendshipId, cursor: cursor);
      if (!_active || tab.request != generation) return;
      if (!append) tab.reset();
      final token = page.nextCursor;
      tab.next =
          page.hasMore &&
              token != null &&
              token.trim().isNotEmpty &&
              tab.seen.add(token)
          ? token
          : null;
      final ids = <(String, String)>{};
      final current = media ? state.mediaItems : state.docsLinkItems;
      final now = _now();
      publish(
        items: [
          for (final item in [
            ...(append ? current : const <VaultItem>[]),
            ...page.items,
          ])
            if (item.id.isNotEmpty &&
                _belongs(item) &&
                (item.source != _source ||
                    (!_deleted.contains(item.id) &&
                        (item.type != 'LINK' ||
                            !_changedLinks.contains(item.id)))) &&
                (item.expiresAt?.isAfter(now) ?? true) &&
                ids.add((item.source, item.id)))
              item,
        ],
      );
      final visible = media ? state.mediaItems : state.docsLinkItems;
      _indexFiles(
        append ? visible.where(page.items.toSet().contains) : visible,
      );
      _armExpiry();
    } catch (e) {
      if (!_active || tab.request != generation) return;
      final invalid = switch (e) {
        ChatProfileServiceException error => error.code == 'INVALID_CURSOR',
        ApiException error => error.code == 'INVALID_CURSOR',
        _ => false,
      };
      if (append && invalid) {
        tab.reset();
        return _page(tab);
      }
      if (e is SessionUnconfirmedException) return _sessionUnknown();
      final denied = _denied(e);
      if (denied && isGroup) {
        _revokeGroup();
        return;
      }
      if (denied) tab.reset();
      publish(items: denied ? const [] : null, error: plainError(e));
      if (denied) _armExpiry();
    }
  }

  /// A single deadline serves both tabs, including when the last visible item
  /// expires but a continuation still points at older shared files.
  void _armExpiry() {
    _expiry?.cancel();
    if (!_active) return;
    DateTime? next;
    for (final item in state.mediaItems.followedBy(state.docsLinkItems)) {
      final at = item.expiresAt;
      if (at != null && (next == null || at.isBefore(next))) next = at;
    }
    if (next != null) {
      final wait = next.difference(_now());
      // Keep timer delays in range on web for very long retention periods.
      const day = Duration(days: 1);
      _expiry = Timer(wait > day ? day : wait, discardExpired);
    }
  }

  void discardExpired() {
    if (!_active) return;
    final now = _now();
    bool keep(VaultItem item) => item.expiresAt?.isAfter(now) ?? true;
    final photos = state.mediaItems.where(keep).toList(growable: false);
    final docs = state.docsLinkItems.where(keep).toList(growable: false);
    if (photos.length != state.mediaItems.length ||
        docs.length != state.docsLinkItems.length) {
      state = state.copyWith(mediaItems: photos, docsLinkItems: docs);
    }
    _armExpiry();
  }

  @override
  void dispose() {
    SocketService.instance.socketChanges.removeListener(_rebind);
    _detach();
    _expiry?.cancel();
    super.dispose();
  }

  Future<void> refreshReceipts() => _receiptPage();

  Future<void> loadMoreReceipts() async {
    if (!_active ||
        !state.receiptsHasMore ||
        state.receiptsLoading ||
        state.receiptsLoadingMore ||
        state.receiptsNextCursor == null) {
      return;
    }
    await _receiptPage(cursor: state.receiptsNextCursor);
  }

  Future<void> _receiptPage({String? cursor}) async {
    if (isGroup || !_active) return;
    final generation = ++_receipts;
    state = state.copyWith(
      receiptsLoading: cursor == null,
      receiptsLoadingMore: cursor != null,
      clearReceiptsError: true,
    );
    try {
      final page = await _service.getReceipts(friendshipId, cursor: cursor);
      if (!_active || generation != _receipts) return;
      final ids = <String>{};
      final next = page.nextCursor;
      final more =
          page.hasMore && next != null && next.isNotEmpty && next != cursor;
      state = state.copyWith(
        receiptItems: [
          for (final item in [
            if (cursor != null) ...state.receiptItems,
            ...page.items,
          ])
            if (item.friendshipId == friendshipId &&
                item.id.isNotEmpty &&
                ids.add(item.id))
              item,
        ],
        receiptsHasMore: more,
        receiptsNextCursor: next,
        clearReceiptsCursor: !more,
        receiptsLoading: false,
        receiptsLoadingMore: false,
      );
    } catch (e) {
      if (!_active || generation != _receipts) return;
      if (e is SessionUnconfirmedException) return _sessionUnknown();
      final denied = _denied(e);
      state = state.copyWith(
        receiptItems: denied ? const [] : null,
        receiptsHasMore: denied ? false : null,
        clearReceiptsCursor: denied,
        receiptsLoading: false,
        receiptsLoadingMore: false,
        receiptsError: plainError(e),
      );
    }
  }

  /// Use the server's normalized name. An older profile read must not undo it.
  Future<void> setNickname(String? nickname) async {
    if (!_active || state.profile == null || state.nicknameUpdating) return;
    final profile = state.profile!;
    final cleaned = nickname?.trim() ?? '';
    final generation = ++_profile;
    state = state.copyWith(
      nicknameUpdating: true,
      profileLoading: false,
      clearError: true,
    );
    try {
      final saved = await _service.setNickname(
        friendshipId,
        cleaned.isEmpty ? null : cleaned,
      );
      if (!_active || generation != _profile) return;
      state = state.copyWith(
        profile: ChatProfileResponse(
          friendshipId: profile.friendshipId,
          friendSince: profile.friendSince,
          friendshipStatus: profile.friendshipStatus,
          friend: profile.friend,
          myNicknameForFriend: saved,
          mutualTradesCompleted: profile.mutualTradesCompleted,
        ),
        nicknameUpdating: false,
      );
    } catch (e) {
      if (!_active || generation != _profile) return;
      if (e is SessionUnconfirmedException) return _sessionUnknown();
      if (_denied(e)) return _forgetProfile(plainError(e));
      state = state.copyWith(nicknameUpdating: false, error: plainError(e));
    }
  }
}

final chatProfileServiceProvider = Provider<ChatProfileService>(
  (_) => ChatProfileService.instance,
);

String? _storageOwnerFor(AuthProvider session, String? account) =>
    !AppConfig.demoMode &&
        session.isAuthenticated &&
        !session.sessionUnconfirmed &&
        session.user?.id == account
    ? account
    : null;

final chatProfileProvider = StateNotifierProvider.family
    .autoDispose<ChatProfileNotifier, ChatProfileState, String>((
      ref,
      friendshipId,
    ) {
      final account = ref.watch(authProvider.select((auth) => auth.user?.id));
      final session = ref.read(authProvider);
      return ChatProfileNotifier(
        friendshipId,
        ref.watch(chatProfileServiceProvider),
        storageOwner: () => _storageOwnerFor(session, account),
        currentAccount: () =>
            account != null &&
            account.isNotEmpty &&
            session.user?.id == account,
      ).._listen();
    });

final groupFilesProvider = StateNotifierProvider.family
    .autoDispose<ChatProfileNotifier, ChatProfileState, String>((ref, id) {
      final account = ref.watch(authProvider.select((auth) => auth.user?.id));
      final session = ref.read(authProvider);
      final files = ChatProfileNotifier(
        id,
        ref.watch(chatProfileServiceProvider),
        isGroup: true,
        storageOwner: () => _storageOwnerFor(session, account),
        currentAccount: () =>
            account != null &&
            account.isNotEmpty &&
            session.user?.id == account,
      ).._listen();
      // The host profile owns the detail request. Only a resolved loss of
      // access revokes this visit. A transient network error is retryable.
      ref.listen(groupDetailProvider(id), (old, next) {
        if (next.isLoading) return;
        if (next.hasError) {
          if (next.error is SessionUnconfirmedException) {
            files._sessionUnknown();
          } else if (files._denied(next.error!)) {
            files._revokeGroup();
          }
          return;
        }
        final group = next.valueOrNull;
        if (group == null ||
            group.id != id ||
            group.status != 'ACTIVE' ||
            !group.activeMembers.any((m) => m.userId.toString() == account)) {
          files._revokeGroup();
        }
      });
      return files;
    });
