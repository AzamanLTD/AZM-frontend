import 'dart:convert';

import 'package:azaman/external_payments/external_payments_screen.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/widgets/home/money_route_guard.dart';
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/premium_message_bubble.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

/// A server page of shared records. Never substitute ordinary chat history
/// when an older server ignores the filter.
class ChatRecordPage {
  const ChatRecordPage(this.messages, this.next);

  final List<ChatMessage> messages;
  final String? next;

  static ChatRecordPage parse(
    Map<String, dynamic> data,
    String userId,
    bool group,
    String? page,
  ) {
    if (data['success'] != true ||
        data['view'] != 'transactions' ||
        data['messages'] is! List) {
      throw const FormatException('Transaction history is unavailable.');
    }
    final raw = data['messages'] as List;
    final rows = (group ? raw : raw.reversed)
        .map(
          (m) =>
              ChatMessage.fromJson(m as Map<String, dynamic>, myUserId: userId),
        )
        .where(
          (m) =>
              m.isTransactionRecord &&
              !m.isDeleted &&
              !m.isExpired &&
              m.id.isNotEmpty,
        )
        .toList();
    final next = group
        ? data['nextCursor'] as String?
        : data['hasMore'] == true
        ? ((int.tryParse(page ?? '') ?? 1) + 1).toString()
        : null;
    if (next != null && (next.isEmpty || next == page || raw.isEmpty)) {
      throw const FormatException('Invalid transaction page.');
    }
    return ChatRecordPage(rows, next);
  }
}

class ChatTransactionsScreen extends ConsumerStatefulWidget {
  const ChatTransactionsScreen({
    super.key,
    required this.chatId,
    required this.group,
    required this.userId,
    this.peerName,
  });
  final String chatId;
  final String userId;
  final bool group;
  final String? peerName;

  static void open(
    BuildContext context, {
    required String chatId,
    bool group = false,
    String? peerName,
  }) {
    final uid = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(authProvider).user?.id;
    if (uid == null || int.tryParse(uid) == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MoneyRouteGuard(
          child: ChatTransactionsScreen(
            chatId: chatId,
            group: group,
            userId: uid,
            peerName: peerName,
          ),
        ),
      ),
    );
  }

  @override
  ConsumerState<ChatTransactionsScreen> createState() => _RecordsState();
}

class _RecordsState extends ConsumerState<ChatTransactionsScreen> {
  final _messages = <ChatMessage>[];
  String? _next;
  bool _loading = false;
  bool _failed = false;
  bool _denied = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_loading ||
        _denied ||
        ref.read(authProvider).user?.id != widget.userId) {
      return;
    }
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final base = widget.group ? '/group-chats/' : '/friends/chat/';
      final path =
          base +
          Uri.encodeComponent(widget.chatId) +
          (widget.group ? '/messages-v2' : '/messages');
      final query = Uri(
        queryParameters: {
          'view': 'transactions',
          'limit': '30',
          if (_next != null) (widget.group ? 'cursor' : 'page'): _next!,
        },
      );
      final res = await ref
          .read(apiClientProvider)
          .get(path + query.toString());
      if (!mounted || ref.read(authProvider).user?.id != widget.userId) {
        return;
      }
      if ([401, 403, 404].contains(res.statusCode)) {
        _messages.clear();
        _denied = true;
        return;
      }
      if (res.statusCode != 200) throw const FormatException();
      final page = ChatRecordPage.parse(
        jsonDecode(res.body) as Map<String, dynamic>,
        widget.userId,
        widget.group,
        _next,
      );
      final ids = _messages.map((m) => m.id).toSet();
      _messages.addAll(page.messages.where((m) => ids.add(m.id)));
      _next = page.next;
    } catch (_) {
      _failed = true;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final allowed =
        !_denied && ref.watch(authProvider).user?.id == widget.userId;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        title: const Text('Transactions'),
        backgroundColor: colors.surface,
        foregroundColor: colors.textPrimary,
      ),
      body: !allowed
          ? const Center(child: Text('This chat is unavailable.'))
          : SafeArea(
              child: ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: _messages.length + 2,
                itemBuilder: (context, i) {
                  if (i == 0) {
                    return Column(
                      children: [
                        if (!widget.group && LaunchEdition.externalRecords)
                          ListTile(
                            title: const Text('Payments with this friend'),
                            subtitle: const Text(
                              'See requests, receipts and confirmations',
                            ),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => MoneyRouteGuard(
                                  child: ExternalPaymentsScreen(
                                    friendshipId: widget.chatId,
                                    friendName: widget.peerName,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Text(
                            'Clearing saved media leaves transaction records intact. A request alone does not confirm payment.',
                            style: TextStyle(color: colors.textPrimary),
                          ),
                        ),
                      ],
                    );
                  }
                  if (i > _messages.length) {
                    if (_loading) {
                      return const Center(
                        child: AzTurning(label: 'Loading transactions'),
                      );
                    }
                    if (_failed || _next != null) {
                      return TextButton(
                        onPressed: _load,
                        child: Text(
                          _failed
                              ? 'Couldn’t load records. Try again'
                              : 'Show older records',
                        ),
                      );
                    }
                    return _messages.isEmpty
                        ? const Center(
                            child: Text('No shared transactions yet.'),
                          )
                        : const SizedBox.shrink();
                  }
                  final m = _messages[i - 1];
                  return Column(
                    key: ValueKey(m.id),
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          DateFormat.yMMMd().add_jm().format(
                            m.timestamp.toLocal(),
                          ),
                          style: TextStyle(color: colors.textPrimary),
                        ),
                      ),
                      PremiumMessageBubble(
                        message: m,
                        myUserId: int.parse(widget.userId),
                        showSenderName: widget.group,
                        peerName: widget.peerName,
                      ),
                    ],
                  );
                },
              ),
            ),
    );
  }
}
