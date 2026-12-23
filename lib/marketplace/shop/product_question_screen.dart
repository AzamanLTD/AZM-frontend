import 'dart:async';
import 'dart:convert';

import 'package:azaman/services/socket_service.dart';
import 'package:azaman/config.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

final shopReplyEventsProvider = Provider<Stream<void>>(
  (ref) => ref.watch(socketServiceProvider).supportUpdates,
);

class ProductQuestionScreen extends ConsumerStatefulWidget {
  const ProductQuestionScreen({
    super.key,
    required this.business,
    required this.product,
  }) : businessId = null,
       name = null,
       canReply = true;
  const ProductQuestionScreen.support({
    super.key,
    required String this.businessId,
    required String this.name,
    required this.canReply,
  }) : business = null,
       product = null;
  final String? businessId, name;
  final bool canReply;
  final BusinessProfile? business;
  final BusinessProduct? product;
  @override
  ConsumerState<ProductQuestionScreen> createState() => _Questions();
}

typedef _Message = ({String id, String text, bool mine, DateTime at});

_Message _read(dynamic json) {
  if (json
      case {
        'id': String id,
        'text': String text,
        'createdAt': String date,
        'senderType': String role,
      }
      when id.isNotEmpty &&
          text.trim().isNotEmpty &&
          (role == 'business' || role == 'user')) {
    return (
      id: id,
      text: text,
      mine: role == 'user',
      at: DateTime.parse(date).toLocal(),
    );
  }
  throw const FormatException();
}

class _Questions extends ConsumerState<ProductQuestionScreen> {
  final _draft = TextEditingController();
  final _scroll = ScrollController();
  List<_Message>? _history;
  StreamSubscription<void>? _updates;
  bool _pendingRefresh = false;
  bool _busy = false;
  bool _check = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (!AppConfig.demoMode) {
      _updates = ref.read(shopReplyEventsProvider).listen((_) {
        if (!mounted || _check) return;
        if (_busy) {
          _pendingRefresh = true;
        } else {
          _request();
        }
      });
    }
    _request();
  }

  @override
  void dispose() {
    _updates?.cancel();
    _draft.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _request({bool send = false}) async {
    if (AppConfig.demoMode) {
      setState(() {
        _history = [];
        _error = 'Preview only. Drafts stay here and are not sent to a shop.';
      });
      return;
    }
    final text = _draft.text.trim();
    if (_busy || (send && (text.isEmpty || _history == null || _check))) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final api = ref.read(apiClientProvider);
      final id = widget.businessId ?? widget.business!.id;
      final response = send
          ? await api.post(
              widget.product == null
                  ? '/direct-messages/my-thread'
                  : '/direct-messages/product-question',
              {
                'businessId': id,
                if (widget.product != null) 'productId': widget.product!.id,
                'text': text,
              },
            )
          : await api.get(
              '/direct-messages/my-thread?businessId=${Uri.encodeQueryComponent(id)}',
            );
      if (!mounted) return;
      if (response.statusCode != 200) {
        throw ApiException(
          message: 'Request failed',
          statusCode: response.statusCode,
        );
      }
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (body['success'] != true) throw const FormatException();
      if (send) {
        final message = _read(body['message']);
        if (!message.mine) throw const FormatException();
        _history = [..._history!, message];
        _draft.clear();
        if (_scroll.hasClients) _scroll.jumpTo(0);
      } else {
        _history = (body['messages'] as List).map(_read).toList();
        if (_check) {
          _error = 'Check the latest messages before sending your draft again.';
        }
        _check = false;
      }
    } catch (e) {
      if (!mounted) return;
      final code = e is ApiException ? e.statusCode : 0;
      if (send && (code < 400 || code >= 500 || code == 408)) _check = true;
      _error = switch (code) {
        403 => 'You cannot ask this shop a question from this account.',
        404 => 'This shop or item is no longer available.',
        409 => 'An older conversation with this shop cannot be continued here.',
        _ =>
          _check
              ? 'Delivery unknown. Refresh to check before sending again.'
              : send
              ? 'Question not sent. Your draft is here.'
              : 'Could not load messages. Tap refresh to try again.',
      };
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
        if (_pendingRefresh) {
          _pendingRefresh = false;
          if (!_check) unawaited(_request());
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ref.watch(themeProvider).colors;
    final history = _history;
    final shop = widget.name ?? widget.business!.businessName;
    final compact =
        MediaQuery.sizeOf(context).height -
            MediaQuery.viewInsetsOf(context).bottom <
        380;
    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        foregroundColor: c.textPrimary,
        title: Text(shop, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Refresh messages',
            onPressed: _busy ? null : () => _request(),
            icon: const Icon(HugeIconsStroke.refresh01),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            if (widget.product != null)
              Padding(
                padding: EdgeInsets.fromLTRB(18, 0, 18, compact ? 4 : 16),
                child: Row(
                  children: [
                    if (!compact) ...[
                      AzamanNetworkImage(
                        imageUrl: widget.product!.primaryImage,
                        width: 52,
                        height: 52,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (!compact)
                            Text(
                              'Asking about',
                              style: TextStyle(
                                color: c.textSecondary,
                                fontSize: 13,
                              ),
                            ),
                          Text(
                            widget.product!.name,
                            maxLines: compact ? 1 : 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: c.textPrimary,
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(28),
                  ),
                ),
                child: history == null
                    ? (_busy
                          ? const Center(child: CircularProgressIndicator())
                          : const SizedBox.shrink())
                    : history.isEmpty
                    ? ListView(
                        padding: const EdgeInsets.all(22),
                        children: [
                          Text(
                            'Start a conversation',
                            style: TextStyle(
                              color: c.textPrimary,
                              fontWeight: FontWeight.bold,
                              fontSize: 20,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            widget.product == null
                                ? 'No messages yet.'
                                : 'Questions and replies for all your items from this shop appear here.',
                            style: TextStyle(color: c.textSecondary),
                          ),
                          if (_draft.text.isEmpty)
                            for (final prompt in [
                              'Is this available for pickup?',
                              'What options are in stock?',
                            ])
                              Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton(
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(0, 48),
                                    foregroundColor: c.textPrimary,
                                  ),
                                  onPressed: _busy
                                      ? null
                                      : () {
                                          _draft.value = TextEditingValue(
                                            text: prompt,
                                            selection: TextSelection.collapsed(
                                              offset: prompt.length,
                                            ),
                                          );
                                          setState(() {});
                                        },
                                  child: Text(prompt),
                                ),
                              ),
                        ],
                      )
                    : ListView.builder(
                        controller: _scroll,
                        reverse: true,
                        padding: const EdgeInsets.all(16),
                        itemCount: history.length,
                        itemBuilder: (context, index) {
                          final m = history[history.length - index - 1];
                          final date = MaterialLocalizations.of(context);
                          return Align(
                            key: ValueKey(m.id),
                            alignment: m.mine
                                ? Alignment.centerRight
                                : Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: .88,
                              child: Container(
                                margin: const EdgeInsets.only(top: 10),
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: m.mine
                                      ? Color.alphaBlend(
                                          c.accent.withValues(alpha: .12),
                                          c.surface,
                                        )
                                      : c.background,
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      m.mine ? 'You' : shop,
                                      style: TextStyle(
                                        color: c.textPrimary,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      m.text,
                                      style: TextStyle(
                                        color: c.textPrimary,
                                        fontSize: 16,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      '${date.formatShortDate(m.at)}  ${TimeOfDay.fromDateTime(m.at).format(context)}',
                                      style: TextStyle(
                                        color: c.textSecondary,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ),
            ColoredBox(
              color: c.surface,
              child: Column(
                children: [
                  if (_error != null)
                    Semantics(
                      liveRegion: true,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Text(
                          _error!,
                          style: TextStyle(color: c.textPrimary),
                        ),
                      ),
                    ),
                  if (_busy && history != null) const LinearProgressIndicator(),
                  if (!widget.canReply)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('Replies are unavailable for this business.'),
                    )
                  else if (history != null)
                    Padding(
                      padding: const EdgeInsets.all(10),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _draft,
                              readOnly: _busy,
                              maxLength: 1000,
                              minLines: 1,
                              maxLines: compact ? 1 : 4,
                              onChanged: (_) => setState(() {}),
                              style: TextStyle(color: c.textPrimary),
                              decoration: InputDecoration(
                                counterText: '',
                                hintText: widget.product == null
                                    ? 'Reply to $shop'
                                    : 'Ask about this item',
                                filled: true,
                                fillColor: c.background,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(24),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton.filled(
                            tooltip: widget.product == null
                                ? 'Send reply'
                                : 'Send question',
                            style: IconButton.styleFrom(
                              minimumSize: const Size.square(48),
                              backgroundColor: c.accent,
                              foregroundColor:
                                  ThemeData.estimateBrightnessForColor(
                                        c.accent,
                                      ) ==
                                      Brightness.dark
                                  ? Colors.white
                                  : Colors.black,
                            ),
                            onPressed:
                                AppConfig.demoMode ||
                                    _busy ||
                                    _check ||
                                    _draft.text.trim().isEmpty
                                ? null
                                : () => _request(send: true),
                            icon: const Icon(HugeIconsStroke.sent),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
