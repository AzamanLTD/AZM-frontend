// =============================================================================
// AZAMAN — Message Search Screen (Phase 3.3.4)
//
// Full-text search across all chat messages (direct + group).
// Shows results with sender info, message preview, and context.
// Tap a result to jump to the conversation.
//
// Reference: WhatsApp search, Telegram global search
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/services/message_action_service.dart';
import 'package:azaman/widgets/az_avatar.dart';
import 'package:azaman/widgets/team_badge.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';

class MessageSearchScreen extends ConsumerStatefulWidget {
  final String? conversationId;
  final String? conversationContext; // 'direct' | 'group' — to scope search

  const MessageSearchScreen({
    super.key,
    this.conversationId,
    this.conversationContext,
  });

  @override
  ConsumerState<MessageSearchScreen> createState() =>
      _MessageSearchScreenState();
}

class _MessageSearchScreenState extends ConsumerState<MessageSearchScreen> {
  final _controller = TextEditingController();
  List<Map<String, dynamic>> _results = [];
  bool _isLoading = false;
  bool _hasSearched = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onSearchChanged);
  }

  void _onSearchChanged() {
    final query = _controller.text.trim();
    if (query.length < 2) {
      setState(() {
        _results = [];
        _hasSearched = false;
      });
      return;
    }

    _performSearch(query);
  }

  void _performSearch(String query) async {
    setState(() {
      _isLoading = true;
      _hasSearched = true;
    });

    try {
      final results = await MessageActionService.searchMessages(
        query: query,
        context: widget.conversationContext ?? 'all',
        conversationId: widget.conversationId,
      );
      if (mounted) {
        setState(() {
          _results = results;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tone = AzTwoTone.of(ref.watch(themeProvider));
    return AzTwoTonePage(
      title: 'Search messages',
      doodles: DoodlePage.chat,
      upper: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
        child: TextField(
          controller: _controller,
          autofocus: true,
          style: TextStyle(color: tone.upper.textPrimary),
          decoration: InputDecoration(
            hintText: 'Search messages…',
            hintStyle: TextStyle(color: tone.upper.textSecondary),
            prefixIcon: Icon(
              HugeIconsStroke.search01,
              color: tone.upper.textSecondary,
              size: 20,
            ),
            suffixIcon: _controller.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    icon: Icon(
                      HugeIconsStroke.cancel01,
                      color: tone.upper.textPrimary,
                      size: 20,
                    ),
                    onPressed: () {
                      _controller.clear();
                      setState(() {
                        _results = [];
                        _hasSearched = false;
                      });
                    },
                  ),
            filled: true,
            fillColor: tone.chipFill,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
          ),
          textInputAction: TextInputAction.search,
        ),
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (!_hasSearched) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              HugeIconsStroke.search01,
              size: 64,
              color: Theme.of(context).disabledColor,
            ),
            const SizedBox(height: 16),
            Text(
              'Search across all your chats',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
        ),
      );
    }

    if (_isLoading) {
      return const AzLoadingRows(rows: 3);
    }

    if (_results.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              HugeIconsStroke.sad01,
              size: 48,
              color: Theme.of(context).disabledColor,
            ),
            const SizedBox(height: 12),
            Text(
              'No results found',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      itemCount: _results.length,
      itemBuilder: (context, index) {
        final msg = _results[index];
        return _SearchResultItem(message: msg);
      },
    );
  }
}

class _SearchResultItem extends StatelessWidget {
  final Map<String, dynamic> message;

  const _SearchResultItem({required this.message});

  @override
  Widget build(BuildContext context) {
    final senderName = message['senderName'] as String? ?? 'Unknown';
    final content = message['content'] as String? ?? '';
    final mediaUrl = message['mediaUrl'] as String?;
    final messageType = message['messageType'] as String? ?? 'TEXT';
    final createdAt = DateTime.tryParse(message['createdAt'] as String? ?? '');
    final groupName = message['groupName'] as String?;
    final isStarred = message['isStarred'] as bool? ?? false;

    final isMedia = messageType != 'TEXT' || mediaUrl != null;

    return ListTile(
      leading: AzAvatar(name: senderName, size: 40),
      title: Row(
        children: [
          Expanded(
            child: NameWithTeamBadge(
              badge: TeamBadge.parse(message['senderTeamBadge']),
              ink: Theme.of(context).colorScheme.onSurface,
              paper: Theme.of(context).colorScheme.surface,
              name: Text(
                senderName,
                style: const TextStyle(fontWeight: FontWeight.w600),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          if (createdAt != null) ...[
            const SizedBox(width: 8),
            Text(
              _formatDate(createdAt),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
      subtitle: Row(
        children: [
          if (isMedia) ...[
            Icon(
              _mediaIcon(messageType),
              size: 16,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(width: 4),
          ],
          Expanded(
            child: Text(
              content.isEmpty && isMedia ? _mediaLabel(messageType) : content,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          if (groupName != null) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.secondaryContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                groupName,
                style: TextStyle(
                  fontSize: 11,
                  color: Theme.of(context).colorScheme.onSecondaryContainer,
                ),
              ),
            ),
          ],
          if (isStarred) ...[
            const SizedBox(width: 4),
            Icon(
              HugeIconsSolid.star,
              size: 14,
              color: Theme.of(context).colorScheme.primary,
            ),
          ],
        ],
      ),
      onTap: () {
        // Navigate to the conversation and scroll to the message
        Navigator.of(context).pop(message);
      },
    );
  }

  IconData _mediaIcon(String type) {
    switch (type) {
      case 'IMAGE':
        return HugeIconsStroke.image01;
      case 'VIDEO':
        return HugeIconsStroke.video01;
      case 'AUDIO':
        return HugeIconsStroke.headphones;
      case 'DOCUMENT':
        return HugeIconsStroke.file02;
      case 'LINK':
        return HugeIconsStroke.link01;
      default:
        return HugeIconsStroke.attachment01;
    }
  }

  String _mediaLabel(String type) {
    switch (type) {
      case 'IMAGE':
        return 'Photo';
      case 'VIDEO':
        return 'Video';
      case 'AUDIO':
        return 'Voice message';
      case 'DOCUMENT':
        return 'Document';
      case 'LINK':
        return 'Link';
      default:
        return 'Attachment';
    }
  }

  String _formatDate(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inDays == 0) {
      return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    } else if (diff.inDays == 1) {
      return 'Yesterday';
    } else if (diff.inDays < 7) {
      return '${diff.inDays}d';
    } else {
      return '${dt.day}/${dt.month}';
    }
  }
}
