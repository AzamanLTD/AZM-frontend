import 'dart:async';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/safety/blocked_people.dart';
import 'package:azaman/screens/chat/media_viewer_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The message that was tapped. The list row can be recycled underneath
/// a full-screen viewer, so access comes from the thread, not its widget.
class ThreadMediaSource {
  const ThreadMediaSource({
    required this.thread,
    required this.owner,
    required this.friendId,
    required this.message,
  });

  final ChatContextParams thread;
  final String owner;
  final int? friendId;
  final ChatMessage message;
}

class ThreadMediaViewer extends ConsumerStatefulWidget {
  const ThreadMediaViewer({
    super.key,
    required this.source,
    required this.item,
    required this.heroTag,
  });

  final ThreadMediaSource source;
  final MediaViewerItem item;
  final String heroTag;

  @override
  ConsumerState<ThreadMediaViewer> createState() => _ThreadMediaViewerState();
}

class _ThreadMediaViewerState extends ConsumerState<ThreadMediaViewer> {
  bool _withdrawn = false;
  DateTime? _deadline;
  Timer? _expiry;

  bool _session(AuthProvider auth) =>
      auth.isAuthenticated &&
      !auth.sessionUnconfirmed &&
      auth.user?.id == widget.source.owner;

  void _withdraw() {
    if (!mounted || _withdrawn) return;
    _expiry?.cancel();
    // Latch even if a member rejoins or signs in again before the next frame.
    setState(() => _withdrawn = true);
  }

  void _threadChanged(PremiumChatState state) {
    if (_withdrawn) return;
    final origin = widget.source.message;
    final item = widget.item;
    final current = state.messages
        .where(
          (m) => origin.id.isNotEmpty
              ? m.id == origin.id
              : origin.localId.isNotEmpty && m.localId == origin.localId,
        )
        .firstOrNull;
    if (state.noLongerMember ||
        current == null ||
        current.isDeleted ||
        current.isEncrypted ||
        current.isExpired ||
        current.senderId != origin.senderId ||
        current.kind != origin.kind ||
        current.localFile != item.file ||
        (current.mediaUrl ?? '') != item.url ||
        (item.caption != null && current.text != item.caption)) {
      _withdraw();
      return;
    }
    final deadline = current.expiresAt;
    if (deadline == null ||
        (_deadline != null && !deadline.isBefore(_deadline!))) {
      return;
    }
    _deadline = deadline;
    _expiry?.cancel();
    _expiry = Timer(deadline.difference(DateTime.now()), _withdraw);
  }

  void _groupChanged(AsyncValue<GroupSummary?> detail) {
    if (detail.isLoading || _withdrawn) return;
    if (detail.hasError) {
      final error = detail.error;
      if (error is SessionUnconfirmedException ||
          (error is ApiException &&
              const {401, 403, 404}.contains(error.statusCode))) {
        _withdraw();
      }
      return;
    }
    final group = detail.valueOrNull;
    if (group == null ||
        group.id != widget.source.thread.contextId ||
        group.status != 'ACTIVE' ||
        !group.activeMembers.any(
          (m) => m.userId.toString() == widget.source.owner,
        )) {
      _withdraw();
    }
  }

  @override
  void initState() {
    super.initState();
    final source = widget.source;
    final thread = premiumChatProvider(source.thread);
    // Opening a viewer must never create a second chat or start a fetch.
    if (!_session(ref.read(authProvider)) || !ref.exists(thread)) {
      _withdrawn = true;
      return;
    }
    ref.listenManual(authProvider.select(_session), (_, current) {
      if (!current) _withdraw();
    });
    ref.listenManual(
      thread,
      (_, state) => _threadChanged(state),
      fireImmediately: true,
    );
    if (_withdrawn) return;
    if (source.thread.context == ChatContext.group) {
      final detail = groupDetailProvider(source.thread.contextId);
      if (ref.exists(detail)) {
        ref.listenManual(
          detail,
          (_, value) => _groupChanged(value),
          fireImmediately: true,
        );
      }
    } else if (source.friendId != null) {
      final blocked = isBlockedProvider(source.friendId!);
      if (ref.exists(blocked)) {
        ref.listenManual(blocked, (_, value) {
          if (value) _withdraw();
        }, fireImmediately: true);
      }
    }
  }

  @override
  void dispose() {
    _expiry?.cancel();
    super.dispose();
  }

  bool _canExport(MediaViewerItem item) =>
      mounted &&
      !_withdrawn &&
      identical(item, widget.item) &&
      _session(ref.read(authProvider)) &&
      (_deadline?.isAfter(DateTime.now()) ?? true);

  @override
  Widget build(BuildContext context) {
    if (_withdrawn) {
      return Scaffold(
        appBar: AppBar(leading: const BackButton()),
        body: const Center(child: Text('This media is no longer available.')),
      );
    }
    return MediaViewerScreen(
      heroTag: widget.heroTag,
      items: [widget.item],
      canExport: _canExport,
    );
  }
}
