// =============================================================================
// DEMO CHAT PEER
//
// In demo mode there is no chat server to say "delivered", "read" or "typing".
// This plays the part of that server for ONE sent message, so a tester can see
// the whole send moment: the clock, the tick, the two ticks, the typing
// indicator and a reply landing.
//
// It only ever runs when [AppConfig.demoMode] is on. The real chat never
// reaches this file: delivery and read come from the socket events.
// =============================================================================

import 'dart:async';

import 'package:azaman/models/chat_message.dart';

typedef DemoPeerStatus = void Function(String localId, MessageStatus status);
typedef DemoPeerTyping = void Function(bool typing);
typedef DemoPeerReply = void Function(ChatMessage reply);

class DemoChatPeer {
  DemoChatPeer({
    required this.onStatus,
    required this.onTyping,
    required this.onReply,
    this.peerName = 'Bella',
    this.peerId = '2',
  });

  final DemoPeerStatus onStatus;
  final DemoPeerTyping onTyping;
  final DemoPeerReply onReply;
  final String peerName;
  final String peerId;

  final List<Timer> _timers = [];
  int _replyIndex = 0;
  bool _disposed = false;

  static const List<String> _replies = [
    'Sounds good!',
    'Ha, perfect',
    'On my way',
    'Give me ten minutes',
  ];

  /// The beats after a send. The send itself (clock to one tick) is the
  /// server acknowledging, so it is not simulated here.
  void play(String localId) {
    _at(const Duration(milliseconds: 900), () {
      onStatus(localId, MessageStatus.delivered);
    });
    _at(const Duration(milliseconds: 1800), () => onTyping(true));
    _at(const Duration(milliseconds: 4200), () {
      onTyping(false);
      onStatus(localId, MessageStatus.read);
      final text = _replies[_replyIndex++ % _replies.length];
      final now = DateTime.now();
      onReply(
        ChatMessage(
          id: 'demo-peer-${now.microsecondsSinceEpoch}',
          localId: 'demo-peer-${now.microsecondsSinceEpoch}',
          senderId: peerId,
          senderUsername: peerName,
          isMe: false,
          text: text,
          kind: MessageKind.text,
          timestamp: now,
          status: MessageStatus.read,
        ),
      );
    });
  }

  void _at(Duration after, void Function() fn) {
    _timers.add(
      Timer(after, () {
        if (!_disposed) fn();
      }),
    );
  }

  void dispose() {
    _disposed = true;
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
  }
}
