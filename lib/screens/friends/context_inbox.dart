import 'dart:async';
import 'dart:convert';
import 'package:azaman/config.dart';
import 'package:azaman/marketplace/shop/product_question_screen.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/chat_unread_badge.dart';
import 'package:azaman/work/team_chat.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ContextInbox extends ConsumerStatefulWidget {
  const ContextInbox({super.key, required this.work});
  final bool work;
  @override
  ConsumerState<ContextInbox> createState() => _ContextInboxState();
}

class _ContextInboxState extends ConsumerState<ContextInbox>
    with WidgetsBindingObserver {
  List<Map>? rows;
  bool locked = false, failed = false;
  Timer? timer;
  StreamSubscription<void>? updates;
  int generation = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!widget.work && !AppConfig.demoMode) {
      updates = ref.read(shopReplyEventsProvider).listen((_) {
        _load();
      });
    }
    _load();
    timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          ModalRoute.of(context)?.isCurrent == true) {
        _load();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _load();
    } else if (widget.work) {
      generation++;
      setState(() => rows = null);
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    updates?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _load() async {
    final current = ++generation;
    try {
      final res = await ref
          .read(apiClientProvider)
          .get(
            widget.work
                ? '/business-os/employees/team/inbox'
                : '/direct-messages/my-inbox',
          );
      final data = jsonDecode(utf8.decode(res.bodyBytes));
      if (data['success'] != true) throw const FormatException();
      final closed = widget.work && data['canChat'] != true;
      final list = closed
          ? <Map>[]
          : (data['conversations'] as List).cast<Map>();
      if (mounted && current == generation) {
        setState(() {
          rows = list;
          locked = closed;
          failed = false;
        });
      }
    } catch (_) {
      if (mounted && current == generation) {
        setState(() {
          rows = null;
          failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (failed) {
      return Center(
        child: TextButton(
          onPressed: _load,
          child: const Text('Could not load conversations. Retry'),
        ),
      );
    }
    final items = rows;
    if (items == null) return const Center(child: CircularProgressIndicator());
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(4, 16, 4, 140),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.all(28),
              child: Text(
                locked
                    ? 'Clock in to read your work conversations.'
                    : widget.work
                    ? 'Start a conversation in Work → Team.'
                    : 'Conversations you start with businesses appear here.',
                textAlign: TextAlign.center,
              ),
            ),
          for (final item in items) _row(item),
          if (items.length == 50)
            const Center(child: Text('Latest 50 conversations')),
        ],
      ),
    );
  }

  Widget _row(Map row) {
    final business = row['businessName'] as String;
    final id = row['businessId'] as String;
    final person = widget.work
        ? Colleague(row['member'] as Map, canChat: true)
        : null;
    final preview = widget.work
        ? row['lastMessage']['text']
        : row['lastMessagePreview'];
    final name = person?.name ?? business;
    final unread = row['unreadCount'];
    return ListTile(
      trailing: widget.work && unread is int && unread > 0
          ? ChatUnreadBadge(count: unread, glow: false, entrance: false)
          : null,
      leading: ChatAvatar(
        name: name,
        imageUrl: widget.work ? person?.avatar : row['logoUrl'] as String?,
      ),
      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${widget.work ? business : 'Marketplace'} · $preview',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () async {
        if (person != null) {
          await openTeamChat(
            context,
            Workplace(
              id: id,
              businessName: business,
              vertical: '',
              roleLabel: '',
            ),
            person,
            fromInbox: true,
          );
        } else {
          await Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => ProductQuestionScreen.support(
                businessId: id,
                name: business,
                canReply: row['canReply'] == true,
              ),
            ),
          );
        }
        if (mounted) await _load();
      },
    );
  }
}
