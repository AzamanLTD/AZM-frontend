/// The messages of one conversation, newest at the bottom.
///
/// At the bottom a new message pushes the older ones up, as in any chat. A
/// member who has scrolled up keeps their place instead: whatever arrives
/// lands below what they are reading, and a small button offers the way down.
///
/// The list is a reversed scroll view split at a pivot message. Messages newer
/// than the pivot grow downwards from it, so they never move what is above.
/// Once the member is back at the newest message, the pivot moves there.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/widgets/chat/chat_finder.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';
import 'package:azaman/widgets/az_loading.dart';

class ChatMessageList extends StatefulWidget {
  const ChatMessageList({
    super.key,
    required this.controller,
    required this.messages,
    required this.hasMore,
    required this.padding,
    required this.tone,
    required this.itemBuilder,
    this.physics,
    this.scrollKey,
    this.onNewestSeen,
    this.onIncomingSeen,
    this.finder,
  });

  final ScrollController controller;

  /// Newest first.
  final List<ChatMessage> messages;

  /// Older messages wait on the server: a spinner stands above the oldest.
  final bool hasMore;
  final EdgeInsets padding;
  final ChatTone tone;
  final ScrollPhysics? physics;

  /// Builds the row of `messages[index]`.
  final IndexedWidgetBuilder itemBuilder;

  /// Marks the scroll view itself.
  final Key? scrollKey;

  /// Called with the id of the newest stored message whenever its end is
  /// really on screen: the app in front, nothing over the chat, and the list
  /// at its newest end. It may be called again for the same message.
  final ValueChanged<String>? onNewestSeen;

  /// Only the confirmed incoming bubbles visible in this frame. Return
  /// false while the chat is still loading or its owner cannot be verified.
  final bool Function(List<String> ids)? onIncomingSeen;

  /// Asks the list to stand at one of [messages].
  final ChatFinder? finder;

  @override
  State<ChatMessageList> createState() => _ChatMessageListState();
}

class _ChatMessageListState extends State<ChatMessageList>
    with WidgetsBindingObserver {
  /// Names the part above the pivot. A new number lays it out afresh.
  int _layout = 0;

  /// How far from the end still counts as reading the newest message.
  static const _nearEnd = 50.0;

  /// The newest message of the part above the pivot.
  String? _pivotId;
  DateTime? _pivotTime;

  final GlobalKey _boxKey = GlobalKey();
  final GlobalKey _newestEndKey = GlobalKey();
  final _incomingEnds = <String, GlobalKey>{};
  final _reported = <String>{};
  bool _readCheckQueued = false;
  Animation<double>? _entrance;
  Animation<double>? _covering;

  static String _idOf(ChatMessage m) => m.localId.isNotEmpty ? m.localId : m.id;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.addListener(_queueReadCheck);
    widget.finder?.addListener(_onAsked);
    _pivotToNewest();
    // Asked before there was a list to stand at it.
    if (widget.finder?.lit != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _onAsked());
    }
  }

  @override
  void didUpdateWidget(ChatMessageList old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_queueReadCheck);
      widget.controller.addListener(_queueReadCheck);
    }
    if (old.finder != widget.finder) {
      old.finder?.removeListener(_onAsked);
      widget.finder?.addListener(_onAsked);
    }
    final newest = widget.messages.firstOrNull;
    final sentNow =
        newest != null &&
        newest.isMe &&
        (newest.status == MessageStatus.sending ||
            newest.status == MessageStatus.waiting) &&
        !old.messages.any((m) => _idOf(m) == _idOf(newest));
    final split = _newerCount(old.messages) > 0;
    if (!split && _isNearEnd) {
      _pivotToNewest();
      return;
    }
    // The gap under the newest message moves below the pivot with the first
    // newer message, and back. The offset takes up the difference.
    final splits = _newerCount(widget.messages) > 0;
    if (split != splits && widget.controller.hasClients) {
      widget.controller.position.correctBy(
        splits ? -widget.padding.bottom : widget.padding.bottom,
      );
    }
    if (sentNow) {
      // A member who sends a message wants to see it go.
      WidgetsBinding.instance.addPostFrameCallback((_) => _toNewest());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (_entrance != route?.animation) {
      _entrance?.removeStatusListener(_onRouteMotion);
      _entrance = route?.animation?..addStatusListener(_onRouteMotion);
    }
    if (_covering != route?.secondaryAnimation) {
      _covering?.removeStatusListener(_onRouteMotion);
      _covering = route?.secondaryAnimation?..addStatusListener(_onRouteMotion);
    }
    _queueReadCheck();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _queueReadCheck();
  }

  @override
  void didChangeMetrics() => _queueReadCheck();

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.removeListener(_queueReadCheck);
    widget.finder?.removeListener(_onAsked);
    _entrance?.removeStatusListener(_onRouteMotion);
    _covering?.removeStatusListener(_onRouteMotion);
    super.dispose();
  }

  // ── The pivot ──────────────────────────────────────────────────────────

  void _pivotToNewest() {
    final newest = widget.messages.firstOrNull;
    _pivotId = newest == null ? null : _idOf(newest);
    _pivotTime = newest?.timestamp;
  }

  /// How many of [messages] are newer than the pivot.
  int _newerCount(List<ChatMessage> messages) {
    final at = messages.indexWhere((m) => _idOf(m) == _pivotId);
    if (at >= 0) return at;
    // The pivot message expired or was dropped: split where it stood.
    final time = _pivotTime;
    if (time == null) return 0;
    return math.max(0, messages.indexWhere((m) => !m.timestamp.isAfter(time)));
  }

  bool get _isNearEnd {
    if (!widget.controller.hasClients) return true;
    final position = widget.controller.position;
    if (!position.hasPixels || !position.hasContentDimensions) return true;
    // A short drag away from the newest row is already reading history.
    // Replacing the pivot under the finger would shift every visible row
    // by the height of the incoming message. Keep the idle tolerance.
    final distance = position.pixels - position.minScrollExtent;
    if (distance > 0.5 && position.isScrollingNotifier.value) return false;
    return distance <= _nearEnd;
  }

  void _toNewest() {
    if (!mounted) return;
    final controller = widget.controller;
    setState(() {
      _pivotToNewest();
      // From further up, the rows on screen know their place only by the rows
      // they were laid out with, and there are new ones before them now.
      if (controller.hasClients && controller.offset > 0) _layout++;
    });
    if (controller.hasClients) controller.jumpTo(0);
  }

  int _answered = 0;

  void _onAsked() {
    final finder = widget.finder;
    final id = finder?.lit;
    if (!mounted || id == null || _answered == finder!.asked) return;
    final message = widget.messages
        .where((m) => m.id == id || m.localId == id)
        .firstOrNull;
    if (message == null) return;
    _answered = finder.asked;
    _standAt(message);
  }

  /// Puts [message] in the middle of the page, whatever its distance: it
  /// becomes the pivot, so nothing between it and the end is measured.
  void _standAt(ChatMessage message) {
    final controller = widget.controller;
    setState(() {
      _pivotId = _idOf(message);
      _pivotTime = message.timestamp;
      _layout++;
    });
    if (!controller.hasClients) return;
    controller.jumpTo(0);
    // How far down the newer ones reach is known after they are laid out.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !controller.hasClients) return;
      final position = controller.position;
      final middle = -position.viewportDimension * 0.4;
      controller.jumpTo(math.max(position.minScrollExtent, middle));
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool _onScrollEnd(ScrollEndNotification end) {
    if (end.depth == 0 && _newerCount(widget.messages) > 0) {
      // Before the next frame is built, so the pivot and the offset move
      // together and nothing shifts on screen.
      scheduleMicrotask(() {
        if (!mounted || !widget.controller.hasClients) return;
        final position = widget.controller.position;
        if (position.pixels > position.minScrollExtent + 0.5 ||
            position.isScrollingNotifier.value) {
          return;
        }
        _toNewest();
      });
    }
    return false;
  }

  // ── Whether the newest message is really seen ──────────────────────────

  void _onRouteMotion(AnimationStatus _) => _queueReadCheck();

  /// Check once the coming frame is laid out.
  void _queueReadCheck() {
    if (_readCheckQueued ||
        (widget.onNewestSeen == null && widget.onIncomingSeen == null)) {
      return;
    }
    _readCheckQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _readCheckQueued = false;
      if (!mounted) return;
      _incomingEnds.removeWhere((_, key) => key.currentContext == null);
      if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
          ModalRoute.of(context)?.isCurrent == false ||
          _entrance?.isCompleted == false ||
          _covering?.isDismissed == false) {
        return;
      }
      if (widget.onNewestSeen != null && _endIsSeen(_newestEndKey)) {
        final newest = widget.messages
            .where((m) => m.id.isNotEmpty)
            .firstOrNull;
        if (newest != null) widget.onNewestSeen!(newest.id);
      }
      // A sent reply can sit below an incoming message. The reply being
      // visible says nothing about whether the member has seen the original.
      final incoming = widget.onIncomingSeen;
      if (incoming == null || _incomingEnds.isEmpty) return;
      final seen = [
        for (final row in _incomingEnds.entries)
          if (_endIsSeen(row.value)) row.key,
      ];
      if (seen.isNotEmpty && incoming(seen)) {
        _reported.addAll(seen);
        for (final id in seen) {
          _incomingEnds.remove(id);
        }
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool _endIsSeen(GlobalKey marker) {
    final end = marker.currentContext?.findRenderObject();
    final list = _boxKey.currentContext?.findRenderObject();
    if (end is! RenderBox ||
        list is! RenderBox ||
        !end.hasSize ||
        !list.hasSize) {
      return false;
    }
    final endY = end.localToGlobal(Offset.zero, ancestor: list).dy;
    // The list may rest a few pixels off its end, so allow a little under the
    // fold, but ask for a readable strip above it. A row kept alive off screen
    // has no position (NaN) and fails both comparisons.
    return endY <= list.size.height + 12 &&
        math.min(endY, list.size.height) >= 16;
  }

  // ── Build ──────────────────────────────────────────────────────────────

  Widget _row(BuildContext context, int index, int newestStored) {
    final row = widget.itemBuilder(context, index);
    if (widget.onNewestSeen == null && widget.onIncomingSeen == null) {
      return row;
    }
    final message = widget.messages[index];
    final incoming =
        widget.onIncomingSeen != null &&
        !message.isMe &&
        message.id.isNotEmpty &&
        !message.isDeleted &&
        !message.isExpired &&
        message.status != MessageStatus.waiting &&
        message.status != MessageStatus.sending &&
        message.status != MessageStatus.failed &&
        !_reported.contains(message.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        // Marks where the message ends; no size.
        if (widget.onNewestSeen != null && index == newestStored)
          SizedBox.shrink(key: _newestEndKey),
        if (incoming)
          SizedBox.shrink(
            key: _incomingEnds.putIfAbsent(message.id, () => GlobalKey()),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final messages = widget.messages;
    final newer = _newerCount(messages);
    final older = messages.length - newer;
    final newestStored = messages.indexWhere((m) => m.id.isNotEmpty);
    final padding = widget.padding;
    final center = ValueKey(('chat_pivot', _layout));
    final sides = EdgeInsets.only(left: padding.left, right: padding.right);
    _queueReadCheck();

    return NotificationListener<ScrollEndNotification>(
      onNotification: _onScrollEnd,
      child: Stack(
        key: _boxKey,
        children: [
          Positioned.fill(
            child: CustomScrollView(
              key: widget.scrollKey,
              controller: widget.controller,
              reverse: true,
              physics: widget.physics,
              center: center,
              slivers: [
                SliverPadding(
                  padding: newer == 0
                      ? sides
                      : sides.copyWith(bottom: padding.bottom),
                  sliver: SliverList.builder(
                    itemCount: newer,
                    itemBuilder: (context, i) =>
                        _row(context, newer - 1 - i, newestStored),
                  ),
                ),
                SliverPadding(
                  key: center,
                  padding: sides.copyWith(
                    top: padding.top,
                    bottom: newer == 0 ? padding.bottom : 0,
                  ),
                  sliver: SliverList.builder(
                    itemCount: older + (widget.hasMore ? 1 : 0),
                    itemBuilder: (context, i) => i == older
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: Center(child: AzTurning(size: 28)),
                          )
                        : _row(context, newer + i, newestStored),
                  ),
                ),
              ],
            ),
          ),
          if (newer > 0)
            Positioned(
              right: 12,
              bottom: padding.bottom + 4,
              child: _ToNewestButton(
                tone: widget.tone,
                count: messages.take(newer).where((m) => !m.isMe).length,
                onTap: _toNewest,
              ),
            ),
        ],
      ),
    );
  }
}

/// The way down to what arrived while the member was reading older messages.
class _ToNewestButton extends StatelessWidget {
  const _ToNewestButton({
    required this.tone,
    required this.count,
    required this.onTap,
  });

  final ChatTone tone;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: switch (count) {
        0 => 'Go to the newest message',
        1 => '1 new message. Go to the newest message',
        _ => '$count new messages. Go to the newest message',
      },
      excludeSemantics: true,
      child: Material(
        color: tone.incomingFill,
        shape: const StadiumBorder(),
        elevation: 2,
        child: InkWell(
          key: const ValueKey('chat_to_newest'),
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (count > 0) ...[
                  Text(
                    count > 99 ? '99+' : '$count',
                    style: TextStyle(
                      color: tone.incomingInk,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                Icon(
                  HugeIconsStroke.arrowDown01,
                  size: 20,
                  color: tone.incomingInk,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
