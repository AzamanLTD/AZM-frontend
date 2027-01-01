import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';
import 'package:azaman/widgets/chat_date_header.dart';

/// Join a scroll-triggered read instead of queueing the same page twice.
Future<void> loadEarlierChatDay(WidgetRef ref, ChatContextParams params) async {
  final source = premiumChatProvider(params);
  final chat = ref.read(source.notifier);
  final before = ref.read(source);
  if (before.isLoading) {
    await chat.stream.firstWhere((s) => !s.isLoading, orElse: () => before);
  } else if (!before.hasMore && before.errorMessage != null) {
    await chat.catchUp();
  } else {
    await chat.loadMessages(loadMore: true);
  }
}

/// Only laid-out rows have anchors. No height estimates, including for photos,
/// system messages, and rows on the other side of the reversed list's pivot.
class ChatDayRows {
  final _anchors = <String, ({GlobalKey key, DateTime time})>{};
  final visible = ValueNotifier<DateTime?>(null);
  final underPill = ValueNotifier<String?>(null);
  final _calendar = ValueNotifier<int>(0);

  void refreshCalendar() => _calendar.value++;

  Widget mark(
    String id,
    DateTime time,
    Widget child, {
    required bool boundary,
  }) {
    final key = _anchors[id]?.key ?? GlobalKey();
    _anchors[id] = (key: key, time: time);
    final body = KeyedSubtree(key: key, child: child);
    if (!boundary) return body;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ValueListenableBuilder<String?>(
          valueListenable: underPill,
          child: ValueListenableBuilder<int>(
            valueListenable: _calendar,
            builder: (_, _, _) => ChatDateHeader(date: time),
          ),
          builder: (_, covered, header) => Visibility(
            maintainState: true,
            maintainAnimation: true,
            maintainSize: true,
            visible: covered != id,
            child: header!,
          ),
        ),
        body,
      ],
    );
  }

  double? topOf(String id, RenderBox host) {
    final row = _anchors[id]?.key.currentContext?.findRenderObject();
    if (row is! RenderBox || !row.attached || !row.hasSize) return null;
    final top = row.localToGlobal(Offset.zero, ancestor: host).dy;
    return top.isFinite ? top : null;
  }

  void measure(RenderBox host, {DateTime? atNewest}) {
    _anchors.removeWhere((_, row) => row.key.currentContext == null);
    var first = host.size.height;
    DateTime? date;
    String? covered;
    for (final item in _anchors.entries) {
      final row = item.value.key.currentContext?.findRenderObject();
      if (row is! RenderBox ||
          !row.attached ||
          !row.hasSize ||
          row.size.isEmpty) {
        continue;
      }
      final y = row.localToGlobal(Offset.zero, ancestor: host).dy;
      if (!y.isFinite || y >= first || y + row.size.height <= 52) continue;
      first = y;
      date = item.value.time;
      covered = y <= 88 ? item.key : null;
    }
    underPill.value = covered;
    final target = atNewest ?? date;
    if (target != null) visible.value = DateUtils.dateOnly(target.toLocal());
  }

  void dispose() {
    visible.dispose();
    underPill.dispose();
    _calendar.dispose();
  }
}

class ChatDayPill extends StatefulWidget {
  const ChatDayPill({
    super.key,
    required this.day,
    required this.tone,
    required this.onJump,
    required this.onNewDay,
  });

  final DateTime day;
  final ChatTone tone;
  final Future<void> Function(DateTime day) onJump;
  final VoidCallback onNewDay;

  @override
  State<ChatDayPill> createState() => _ChatDayPillState();
}

class _ChatDayPillState extends State<ChatDayPill> with WidgetsBindingObserver {
  Timer? _midnight;
  Object? _request;
  bool get _finding => _request != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleMidnight();
  }

  @override
  void didUpdateWidget(ChatDayPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A drag can cancel pagination in the list while its network read is
    // still pending. The newly visible date must be usable immediately.
    if (!DateUtils.isSameDay(oldWidget.day.toLocal(), widget.day.toLocal())) {
      _request = null;
    }
  }

  void _scheduleMidnight() {
    _midnight?.cancel();
    final now = DateTime.now();
    final next = DateTime(now.year, now.month, now.day + 1);
    _midnight = Timer(next.difference(now), _refresh);
  }

  void _refresh() {
    _scheduleMidnight();
    widget.onNewDay();
    setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refresh();
    } else {
      _request = null;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _midnight?.cancel();
    super.dispose();
  }

  Future<void> _jump() async {
    if (_finding) return;
    final request = Object();
    setState(() => _request = request);
    try {
      await widget.onJump(widget.day);
    } finally {
      if (mounted && identical(_request, request)) {
        setState(() => _request = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final label = chatDayLabel(widget.day);
    return Semantics(
      button: true,
      enabled: !_finding,
      label: _finding
          ? 'Finding the first message'
          : 'Go to first message on $label',
      excludeSemantics: true,
      onTap: _finding ? null : _jump,
      child: GestureDetector(
        key: const ValueKey('chat_day_jump'),
        behavior: HitTestBehavior.opaque,
        onTap: _finding ? null : _jump,
        child: Container(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                shape: const StadiumBorder(),
                color: widget.tone.systemFill,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                child: Text(
                  _finding ? 'Finding...' : label,
                  style: TextStyle(
                    color: widget.tone.groundSoftInk,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
