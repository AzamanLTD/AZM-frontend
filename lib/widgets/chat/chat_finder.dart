/// Takes a conversation to one message and lights it up for a moment.
///
/// Search, the starred list and a tap on a quoted message all ask it. An old
/// message is fetched first ([PremiumChatNotifier.bringIn]); the list then
/// stands at it ([ChatMessageList.finder]).
library;

import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:azaman/providers/premium_chat_provider.dart';

class ChatFinder extends ChangeNotifier {
  ChatFinder({this.lightFor = const Duration(milliseconds: 2400)});

  /// How long the message stays lit once the list stands at it.
  final Duration lightFor;

  Timer? _timer;
  String? _lit;
  int _asked = 0;

  /// The id of the message that is lit now.
  String? get lit => _lit;

  /// Goes up with every [show], so asking for the same message again works.
  int get asked => _asked;

  void show(String id) {
    if (id.isEmpty) return;
    _asked++;
    _lit = id;
    _timer?.cancel();
    _timer = Timer(lightFor, () {
      _lit = null;
      notifyListeners();
    });
    notifyListeners();
  }

  /// Fetches the message [id] of [chat] when it is an old one, then goes to it.
  /// [say] tells the member when it takes a while or cannot be done.
  Future<void> find(
    PremiumChatNotifier chat,
    String id, {
    required void Function(String words) say,
  }) async {
    final slow = Timer(
      const Duration(milliseconds: 900),
      () => say('Looking for the message…'),
    );
    final found = await chat.bringIn(id);
    slow.cancel();
    if (_closed || !chat.mounted) return;
    switch (found) {
      case FoundMessage.here:
        // The list has to hold it before it can stand at it.
        await WidgetsBinding.instance.endOfFrame;
        if (!_closed) show(id);
      case FoundMessage.gone:
        say('That message is no longer here.');
      case FoundMessage.notRead:
        say("Couldn't reach that message. Check your internet and try again.");
    }
  }

  bool _closed = false;

  @override
  void dispose() {
    _closed = true;
    _timer?.cancel();
    super.dispose();
  }
}
