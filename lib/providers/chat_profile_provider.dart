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

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart' show ApiException;
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/services/chat_profile_service.dart';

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

class ChatProfileNotifier extends StateNotifier<ChatProfileState> {
  final String friendshipId;
  final ChatProfileService _service;

  final bool Function()? _currentAccount;

  ChatProfileNotifier(
    this.friendshipId,
    this._service, {
    bool Function()? currentAccount,
  }) : _currentAccount = currentAccount,
       super(const ChatProfileState());

  bool get _active => mounted && (_currentAccount?.call() ?? true);

  // Pull-to-refresh supersedes only the request for that section. Receipts
  // share a generation with pagination so an old page cannot append to a
  // newly refreshed first page.
  int _profile = 0;
  int _media = 0;
  int _docs = 0;
  int _receipts = 0;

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
      refreshProfile(),
      refreshMedia(),
      refreshDocsLinks(),
      refreshReceipts(),
    ]);
  }

  Future<void> refreshProfile() async {
    if (!_active || state.nicknameUpdating) return;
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
    } catch (e) {
      if (!_active || generation != _profile) return;
      if (_denied(e)) {
        _forgetProfile(plainError(e));
        return;
      }
      state = state.copyWith(profileLoading: false, error: plainError(e));
    }
  }

  // The friendship itself is no longer available. Discard even the vault
  // responses that were already on the wire when the denial arrived.
  void _forgetProfile(String error) {
    _media++;
    _docs++;
    _receipts++;
    state = ChatProfileState(error: error);
  }

  Future<void> refreshMedia() async {
    if (!_active) return;
    final generation = ++_media;
    state = state.copyWith(mediaLoading: true, clearMediaError: true);
    try {
      final page = await _service.getMedia(friendshipId);
      if (!_active || generation != _media) return;
      state = state.copyWith(mediaItems: page.items, mediaLoading: false);
    } catch (e) {
      if (!_active || generation != _media) return;
      state = state.copyWith(
        mediaItems: _denied(e) ? const [] : null,
        mediaLoading: false,
        mediaError: plainError(e),
      );
    }
  }

  Future<void> refreshDocsLinks() async {
    if (!_active) return;
    final generation = ++_docs;
    state = state.copyWith(docsLoading: true, clearDocsError: true);
    try {
      final page = await _service.getDocsAndLinks(friendshipId);
      if (!_active || generation != _docs) return;
      state = state.copyWith(docsLinkItems: page.items, docsLoading: false);
    } catch (e) {
      if (!_active || generation != _docs) return;
      state = state.copyWith(
        docsLinkItems: _denied(e) ? const [] : null,
        docsLoading: false,
        docsError: plainError(e),
      );
    }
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
    if (!_active) return;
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
      state = state.copyWith(nicknameUpdating: false, error: plainError(e));
    }
  }
}

final chatProfileServiceProvider = Provider<ChatProfileService>(
  (_) => ChatProfileService.instance,
);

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
        currentAccount: () =>
            account != null &&
            account.isNotEmpty &&
            session.user?.id == account,
      );
    });
