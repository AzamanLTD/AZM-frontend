// =============================================================================
// MOBILE DATA — what the app fetches when the phone is not on Wi-Fi.
//
//   * Use less data: smaller pictures, and story videos wait for a tap.
//   * Pictures in chats: always, on Wi-Fi only, or only when tapped.
//
// Both are kept on the phone. The network is looked at only once one of them
// asks for it. Wi-Fi-only chat pictures wait until a suitable connection
// is known.
// =============================================================================

import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whether these connections mean the phone pays for its data.
bool onMobileData(List<ConnectivityResult> now) =>
    now.contains(ConnectivityResult.mobile) &&
    !now.contains(ConnectivityResult.wifi) &&
    !now.contains(ConnectivityResult.ethernet);

final networkKindProvider = StreamProvider<List<ConnectivityResult>>((
  ref,
) async* {
  final connectivity = Connectivity();
  yield await connectivity.checkConnectivity();
  yield* connectivity.onConnectivityChanged;
});

final onMobileDataProvider = Provider<bool>(
  (ref) => onMobileData(ref.watch(networkKindProvider).valueOrNull ?? const []),
);

class UseLessDataNotifier extends Notifier<bool> {
  static const kKey = 'az_use_less_data';
  bool _chosen = false;

  @override
  bool build() {
    _load();
    return false;
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!_chosen && (prefs.getBool(kKey) ?? false)) state = true;
    } catch (_) {
      // Not readable: pictures load as they always did.
    }
  }

  Future<void> set(bool value) async {
    _chosen = true;
    state = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kKey, value);
  }
}

final useLessDataProvider = NotifierProvider<UseLessDataNotifier, bool>(
  UseLessDataNotifier.new,
);

/// True while the app should fetch less: asked for, and on mobile data.
final fetchLessProvider = Provider<bool>(
  (ref) => ref.watch(useLessDataProvider) && ref.watch(onMobileDataProvider),
);

/// When pictures in chats load by themselves.
enum ChatPictures {
  always('Always'),
  wifiOnly('Wi-Fi only'),
  off('Off');

  const ChatPictures(this.label);
  final String label;
}

class ChatPicturesNotifier extends Notifier<ChatPictures> {
  static const kKey = 'az_chat_pictures';
  bool _chosen = false;

  @override
  ChatPictures build() {
    _load();
    // Never start a download on the first frame before reading the choice.
    return ChatPictures.off;
  }

  Future<void> _load() async {
    var active = true;
    ref.onDispose(() => active = false);
    ChatPictures choice;
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(kKey);
      choice = ChatPictures.values.firstWhere(
        (v) => v.name == stored,
        orElse: () => ChatPictures.always,
      );
    } catch (_) {
      // Leave automatic downloads paused if the preference cannot be read.
      return;
    }
    if (active && !_chosen && state != choice) state = choice;
  }

  Future<void> set(ChatPictures value) async {
    _chosen = true;
    state = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kKey, value.name);
  }
}

final chatPicturesProvider =
    NotifierProvider<ChatPicturesNotifier, ChatPictures>(
      ChatPicturesNotifier.new,
    );

/// Whether a picture in a chat loads by itself right now.
final chatPicturesLoadProvider = Provider<bool>(
  (ref) => switch (ref.watch(chatPicturesProvider)) {
    ChatPictures.always => true,
    ChatPictures.wifiOnly =>
      ref
              .watch(networkKindProvider)
              .asData
              ?.value
              .any(
                (kind) =>
                    kind == ConnectivityResult.wifi ||
                    kind == ConnectivityResult.ethernet,
              ) ==
          true,
    ChatPictures.off => false,
  },
);
