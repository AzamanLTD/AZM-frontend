import 'dart:async';
import 'dart:convert';
import 'package:azaman/widgets/chat/chat_emoji.dart';
import 'package:azaman/widgets/inbox/inbox_preview.dart';
import 'package:azaman/widgets/inbox/inbox_entry.dart';
import 'package:azaman/business_chats/business_unread.dart';
import 'package:azaman/config.dart';
import 'package:azaman/marketplace/shop/product_question_screen.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/chat_unread_badge.dart';
import 'package:azaman/work/team_chat.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/widgets/az_loading.dart';

/// The Work or Marketplace conversations, as a sliver: the chat hub keeps one
/// scroll view (and so one story rail and one header) and swaps only its rows.
class ContextInbox extends ConsumerStatefulWidget {
  const ContextInbox({
    super.key,
    required this.work,
    this.query = '',
    this.searchRegion,
  });
  final bool work;

  /// Narrows the loaded conversations on the device; nothing is requested.
  final String query;

  /// The search field's tap region, so opening a match does not close it.
  final Object? searchRegion;
  @override
  ConsumerState<ContextInbox> createState() => ContextInboxState();
}

class ContextInboxState extends ConsumerState<ContextInbox>
    with WidgetsBindingObserver {
  List<Map>? rows;
  bool locked = false, failed = false;
  Timer? timer;
  StreamSubscription<void>? updates;
  int generation = 0;
  int _session = 0;
  bool _signedOut = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ref.listenManual(authProvider.select((auth) => auth.user?.id), (_, id) {
      ++generation;
      ++_session;
      setState(() {
        rows = null;
        locked = failed = false;
        _signedOut = id == null;
      });
      if (!_signedOut) unawaited(_load());
    });
    if (!widget.work && !AppConfig.demoMode) {
      updates = ref.read(shopReplyEventsProvider).listen((_) {
        _load();
      });
    }
    _load();
    timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          TickerMode.valuesOf(context).enabled &&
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

  /// Pull to refresh, driven by the scroll view this sliver sits in.
  Future<void> refresh() => _load();

  Future<void> _load() async {
    if (!mounted || _signedOut) return;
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
    if (_signedOut) return const SliverToBoxAdapter(child: SizedBox.shrink());
    if (failed) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Center(
            child: TextButton(
              onPressed: _load,
              child: const Text('Could not load conversations. Retry'),
            ),
          ),
        ),
      );
    }
    final items = rows;
    if (items == null) {
      return const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.all(28),
          child: AzLoadingRows(rows: 3),
        ),
      );
    }
    final query = widget.query.trim().toLowerCase();
    final shown = [
      for (final item in items)
        if (query.isEmpty || _matches(item, query)) item,
    ];
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      sliver: SliverList.list(
        children: [
          if (shown.isEmpty)
            Padding(
              padding: const EdgeInsets.all(28),
              child: Text(
                locked
                    ? 'Clock in to read your work conversations.'
                    : items.isNotEmpty
                    ? 'No conversations match your search.'
                    : widget.work
                    ? 'Start a conversation in Work → Team.'
                    : 'Conversations you start with businesses appear here.',
                textAlign: TextAlign.center,
              ),
            ),
          for (final item in shown) _row(item),
          if (items.length == 50)
            const Center(child: Text('Latest 50 conversations')),
        ],
      ),
    );
  }

  Object? _lastField(Map row, String field, String marketplaceField) {
    if (!widget.work) return row[marketplaceField];
    final message = row['lastMessage'];
    return message is Map ? message[field] : null;
  }

  String? _rawPreview(Map row) =>
      _lastField(row, 'text', 'lastMessagePreview')?.toString();

  String? _preview(Map row) {
    final text = _rawPreview(row);
    if (text == null) return null;
    return InboxPreview.of(null, text)?.text(text) ?? text;
  }

  /// The words a row shows are the words it can be found by.
  bool _matches(Map row, String query) => [
    if (widget.work) (row['member'] as Map)['name'],
    row['businessName'],
    _preview(row),
  ].any((text) => text != null && '$text'.toLowerCase().contains(query));

  Widget _row(Map row) {
    final session = _session;
    final business = row['businessName'] as String;
    final id = row['businessId'] as String;
    final person = widget.work
        ? Colleague(row['member'] as Map, canChat: true)
        : null;
    final preview = _preview(row);
    final name = person?.name ?? business;
    final unread = row['unreadCount'];
    final last = _lastField(row, 'createdAt', 'lastMessageAt');
    final time = InboxEntry.relativeTime(
      last is String ? DateTime.tryParse(last) : null,
    );
    final tile = ListTile(
      trailing: unread is int && unread > 0
          ? ChatUnreadBadge(count: unread, glow: false, entrance: false)
          : null,
      leading: ChatAvatar(
        name: name,
        imageUrl: widget.work ? person?.avatar : row['logoUrl'] as String?,
      ),
      title: Row(
        children: [
          Expanded(
            child: personLabel(
              name,
              style:
                  Theme.of(context).textTheme.titleMedium ?? const TextStyle(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (time.isNotEmpty) ...[
            const SizedBox(width: 8),
            Text(
              time,
              key: ValueKey('inbox-time-$id-${person?.id ?? "store"}'),
              style: TextStyle(
                fontSize: 11,
                fontWeight: unread is int && unread > 0
                    ? FontWeight.w600
                    : FontWeight.w500,
              ),
            ),
          ],
        ],
      ),
      subtitle: Text.rich(
        chatGlyphs(
          '${widget.work ? business : 'Marketplace'}${preview == null || preview.trim().isEmpty ? '' : ' · $preview'}',
        ),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () async {
        if (!mounted || session != _session) return;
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
        if (mounted && session == _session) {
          if (person == null) ref.invalidate(businessUnreadProvider);
          await _load();
        }
      },
    );
    return TapRegion(
      groupId: widget.query.trim().isEmpty ? null : widget.searchRegion,
      child: Material(type: MaterialType.transparency, child: tile),
    );
  }
}
