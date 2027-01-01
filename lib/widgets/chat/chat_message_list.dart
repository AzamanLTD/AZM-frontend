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
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/chat/chat_day_navigator.dart';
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
    this.searching = false,
    this.onLoadDayPage,
    this.historyFailed = false,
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
  final bool searching;

  /// When supplied, the pinned date can page back to a real day boundary.
  final Future<void> Function()? onLoadDayPage;
  final bool historyFailed;

  /// Only a voice control the member can actually see can take part in a
  /// listening run. A sliver may have built several more rows off screen.
  static ChatMessageList? visibleVoiceThread(BuildContext control) {
    final chat = control.findAncestorStateOfType<_ChatMessageListState>();
    if (chat == null ||
        chat._aligningPivot ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        !TickerMode.valuesOf(control).enabled ||
        ModalRoute.isCurrentOf(control) == false ||
        chat._entrance?.isCompleted == false ||
        chat._covering?.isDismissed == false ||
        !chat.widget.controller.hasClients ||
        chat.widget.controller.position.isScrollingNotifier.value) {
      return null;
    }
    final box = control.findRenderObject();
    final host = chat._boxKey.currentContext?.findRenderObject();
    if (box is! RenderBox ||
        host is! RenderBox ||
        !box.attached ||
        !box.hasSize ||
        !host.hasSize) {
      return null;
    }
    final center = box.localToGlobal(
      box.size.center(Offset.zero),
      ancestor: host,
    );
    final visible = chat.widget.padding.deflateRect(Offset.zero & host.size);
    return visible.contains(center) ? chat.widget : null;
  }

  @override
  State<ChatMessageList> createState() => _ChatMessageListState();
}

class _ChatMessageListState extends State<ChatMessageList>
    with WidgetsBindingObserver {
  /// Names the part above the pivot. A new number lays it out afresh.
  int _layout = 0;
  ({String? id, DateTime? time, DateTime? newest, double pixels})? _bookmark;

  /// How far from the end still counts as reading the newest message.
  static const _nearEnd = 50.0;

  /// The newest message of the part above the pivot.
  String? _pivotId;
  DateTime? _pivotTime;

  // A jump moves the layout pivot. It does not turn already loaded replies
  // into new arrivals on the way back down.
  DateTime? _newestBeforeJump;

  final _days = ChatDayRows();
  int _dayRequest = 0;
  bool _aligningPivot = false;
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
    // Entering search supersedes any outstanding date jump even before
    // the first search result is chosen.
    if (widget.searching && !old.searching) _dayRequest++;
    // Search jumps change the reversed sliver pivot. An offset alone would
    // return the reader to the wrong part of the conversation.
    if (widget.controller != old.controller || widget.finder != old.finder) {
      _bookmark = null;
    } else if (widget.searching &&
        !old.searching &&
        widget.controller.hasClients) {
      _bookmark = (
        id: _pivotId,
        time: _pivotTime,
        newest: _newestBeforeJump,
        pixels: widget.controller.offset,
      );
    } else if (!widget.searching && old.searching) {
      final saved = _bookmark;
      _bookmark = null;
      if (saved != null && widget.controller.hasClients) {
        _dayRequest++;
        _layout++;
        _pivotId = saved.id;
        _pivotTime = saved.time;
        _newestBeforeJump = saved.newest;
        widget.controller.position.correctBy(
          saved.pixels - widget.controller.offset,
        );
        return;
      }
    }
    if (old.controller != widget.controller) {
      _dayRequest++;
      old.controller.removeListener(_queueReadCheck);
      widget.controller.addListener(_queueReadCheck);
    }
    if (old.finder != widget.finder) {
      _dayRequest++;
      _answered = 0;
      old.finder?.removeListener(_onAsked);
      widget.finder?.addListener(_onAsked);
      if (widget.finder?.lit != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _onAsked());
      }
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
    if (state == AppLifecycleState.resumed) {
      _queueReadCheck();
    } else {
      _dayRequest++;
    }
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
    _days.dispose();
    super.dispose();
  }

  // ── The pivot ──────────────────────────────────────────────────────────

  void _pivotToNewest() {
    _newestBeforeJump = null;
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
    _dayRequest++;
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
    _dayRequest++;
    _answered = finder.asked;
    _standAt(message);
  }

  /// The oldest loaded message may be halfway through the selected day.
  /// Page until we see a different date or a confirmed end of history.
  Future<void> _goToDay(DateTime day) async {
    final request = ++_dayRequest;
    bool active() =>
        mounted &&
        request == _dayRequest &&
        ModalRoute.of(context)?.isCurrent != false;
    bool sameDay(ChatMessage m) =>
        DateUtils.isSameDay(day, m.timestamp.toLocal());
    var stalled = 0;
    for (var page = 0; active(); page++) {
      final messages = widget.messages;
      if (messages.isEmpty) return;
      if (!sameDay(messages.last) ||
          (!widget.hasMore && !widget.historyFailed)) {
        final oldest = messages.reversed.where(sameDay).firstOrNull;
        if (oldest != null) _standAt(oldest, dayRequest: request);
        return;
      }
      // Bound a single tap just like a jump to an old quoted message.
      if (page >= 40 || stalled >= 2 || widget.onLoadDayPage == null) break;
      final previous = _idOf(messages.last);
      try {
        await widget.onLoadDayPage!();
      } catch (_) {
        break;
      }
      if (!active()) return;
      // The owner of the list supplies the new page on its next build.
      await WidgetsBinding.instance.endOfFrame;
      if (!active() || widget.messages.isEmpty) return;
      if (widget.historyFailed) break;
      stalled = previous == _idOf(widget.messages.last) ? stalled + 1 : 0;
    }
    if (mounted && active()) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        azMessage(
          'Could not reach the start of this day. Tap the date to try again.',
        ),
      );
    }
  }

  /// Puts a quote in the middle, or a day's first bubble below the date.
  /// Making it the pivot skips measurement of all the intervening messages.
  void _standAt(ChatMessage message, {int? dayRequest}) {
    final controller = widget.controller;
    setState(() {
      _newestBeforeJump ??= _pivotTime;
      _pivotId = _idOf(message);
      _pivotTime = message.timestamp;
      _layout++;
    });
    if (!controller.hasClients) return;
    // Ignore the intermediate zero. Its scroll end can otherwise put us
    // back at the newest message before the replacement slivers exist.
    _aligningPivot = true;
    controller.jumpTo(0);
    final layout = _layout;
    // How far down the newer ones reach is known after they are laid out.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _aligningPivot = false;
      if (!mounted || !controller.hasClients || layout != _layout) return;
      _queueReadCheck();
      final position = controller.position;
      if (dayRequest != null) {
        if (_dayRequest != dayRequest) return;
        final host = _boxKey.currentContext?.findRenderObject();
        if (host is! RenderBox) return;
        final top = _days.topOf(_idOf(message), host);
        if (top == null) return;
        // The list is reversed. Increasing its offset moves the row down.
        final offset = position.pixels + widget.padding.top - top;
        controller.jumpTo(
          offset
              .clamp(position.minScrollExtent, position.maxScrollExtent)
              .toDouble(),
        );
        return;
      }
      final middle = -position.viewportDimension * 0.4;
      controller.jumpTo(math.max(position.minScrollExtent, middle));
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool _onScrollEnd(ScrollEndNotification end) {
    if (!_aligningPivot && end.depth == 0 && _newerCount(widget.messages) > 0) {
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
        (widget.onLoadDayPage == null &&
            widget.onNewestSeen == null &&
            widget.onIncomingSeen == null)) {
      return;
    }
    _readCheckQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _readCheckQueued = false;
      if (!mounted || _aligningPivot) return;
      if (widget.onLoadDayPage != null && widget.controller.hasClients) {
        final host = _boxKey.currentContext?.findRenderObject();
        final position = widget.controller.position;
        if (host is RenderBox &&
            host.hasSize &&
            position.hasContentDimensions) {
          _days.measure(
            host,
            atNewest: position.pixels <= position.minScrollExtent + 0.5
                ? widget.messages.firstOrNull?.timestamp
                : null,
          );
        }
      }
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
    final message = widget.messages[index];
    var row = widget.itemBuilder(context, index);
    if (widget.onLoadDayPage != null) {
      final previous = index + 1 < widget.messages.length
          ? widget.messages[index + 1]
          : null;
      row = _days.mark(
        _idOf(message),
        message.timestamp,
        row,
        boundary:
            previous != null &&
            !DateUtils.isSameDay(
              message.timestamp.toLocal(),
              previous.timestamp.toLocal(),
            ),
      );
    }
    if (widget.onNewestSeen == null && widget.onIncomingSeen == null) {
      return row;
    }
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

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification is ScrollStartNotification &&
            notification.depth == 0 &&
            notification.dragDetails != null) {
          _dayRequest++;
        }
        return notification is ScrollEndNotification &&
            _onScrollEnd(notification);
      },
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
          if (widget.onLoadDayPage != null && messages.isNotEmpty)
            Positioned(
              top: 4,
              left: 0,
              right: 0,
              child: Center(
                child: ValueListenableBuilder<DateTime?>(
                  valueListenable: _days.visible,
                  builder: (_, day, _) => ChatDayPill(
                    day: day ?? messages.first.timestamp.toLocal(),
                    tone: widget.tone,
                    onJump: _goToDay,
                    onNewDay: _days.refreshCalendar,
                  ),
                ),
              ),
            ),
          if (newer > 0)
            Positioned(
              right: 12,
              bottom: padding.bottom + 4,
              child: _ToNewestButton(
                tone: widget.tone,
                count: messages
                    .take(newer)
                    .takeWhile(
                      (m) =>
                          _newestBeforeJump == null ||
                          m.timestamp.isAfter(_newestBeforeJump!),
                    )
                    .where((m) => !m.isMe)
                    .length,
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
