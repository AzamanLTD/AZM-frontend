// lib/business_chats/customer_chats_screen.dart
// =============================================================================
// CUSTOMER CHATS: everything customers wrote to this business, in one place
// for everybody there who may answer. Those that wait for an answer stand
// first; one answer from anybody settles it for all.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_chats/customer_chat_screen.dart';
import 'package:azaman/business_chats/customer_chats_data.dart';
import 'package:azaman/business_people/people_bits.dart' show PersonPicture;
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/screens/notifications/notification_row.dart'
    show notificationTimeLabel;
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/visual/az_light.dart' show azClockProvider;
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/chat_unread_badge.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class CustomerChatsScreen extends ConsumerStatefulWidget {
  const CustomerChatsScreen({
    super.key,
    required this.businessId,
    this.customerId,
  });

  final String businessId;

  /// The chat a notice is about: it opens on top of the list.
  final String? customerId;

  @override
  ConsumerState<CustomerChatsScreen> createState() =>
      _CustomerChatsScreenState();
}

class _CustomerChatsScreenState extends ConsumerState<CustomerChatsScreen> {
  String get _id => widget.businessId;
  bool _ended = false;

  @override
  void initState() {
    super.initState();
    _ended = ref.read(authProvider).user == null;
    ref.listenManual(authProvider.select((auth) => auth.user?.id), (_, _) {
      if (mounted) setState(() => _ended = true);
    });
    if (widget.customerId case final customer?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _open(customer);
      });
    }
  }

  Future<void> _refresh() async {
    if (_ended) return;
    ref.invalidate(customerChatsProvider(_id));
    try {
      await ref.read(customerChatsProvider(_id).future);
    } catch (_) {
      // The page says it.
    }
  }

  Future<void> _open(String customer) async {
    if (_ended) return;
    await pushWithHorizontalTransition<void>(
      context,
      CustomerChatScreen(businessId: _id, customerId: customer),
    );
    if (mounted && !_ended) ref.invalidate(customerChatsProvider(_id));
  }

  @override
  Widget build(BuildContext context) {
    if (_ended) {
      return SettingsPage(
        title: 'Customer chats',
        lower: (_, _, look) =>
            SettingsNote('Reopen customer chats from Work.', look: look),
      );
    }
    final chats = ref.watch(customerChatsProvider(_id));
    final now = ref.watch(azClockProvider)().toLocal();
    return SettingsPage(
      title: 'Customer chats',
      scrollKey: const PageStorageKey('business-chats'),
      onRefresh: _refresh,
      lower: (context, tone, look) => chats.when(
        // Riverpod retains previous rows on failed refreshes. A retry after
        // access denial must not reveal those names while it is loading.
        skipLoadingOnRefresh: !chats.hasError,
        skipError: false,
        loading: () => const Padding(
          padding: EdgeInsets.symmetric(vertical: 60),
          child: Center(child: AzTurning(size: 26)),
        ),
        error: (e, _) => Padding(
          padding: const EdgeInsets.only(top: 16),
          child: SettingsProblem(
            tone: tone,
            text: plainError(e),
            onRetry: _refresh,
          ),
        ),
        data: (all) => _list(tone, look, all, now),
      ),
    );
  }

  Widget _list(
    AzTwoTone tone,
    SettingsLook look,
    List<CustomerChat> all,
    DateTime now,
  ) {
    final waiting = [
      for (final c in all)
        if (c.waiting > 0) c,
    ];
    final settled = [
      for (final c in all)
        if (c.waiting == 0) c,
    ];
    Widget card(List<CustomerChat> chats) => SettingsCard(
      tone: tone,
      children: [
        for (final c in chats)
          _ChatRow(
            key: ValueKey('chat-${c.customerId}'),
            look: look,
            chat: c,
            now: now,
            onTap: () => _open(c.customerId),
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (all.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: SettingsNote(
              'Nobody has written yet. Customers write from your page and '
              'from what you sell, and everybody here who may answer sees it.',
              look: look,
            ),
          ),
        if (waiting.isNotEmpty) ...[
          SettingsGroupTitle('Waiting for an answer', look: look),
          card(waiting),
        ],
        if (settled.isNotEmpty) ...[
          SettingsGroupTitle(
            waiting.isEmpty ? 'All answered' : 'Answered',
            look: look,
          ),
          card(settled),
        ],
        const SizedBox(height: 12),
      ],
    );
  }
}

class _ChatRow extends StatelessWidget {
  const _ChatRow({
    super.key,
    required this.look,
    required this.chat,
    required this.now,
    required this.onTap,
  });

  final SettingsLook look;
  final CustomerChat chat;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final waits = chat.waiting > 0;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: () {
            AzamanHaptics.nav();
            onTap();
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 68),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 9, 14, 9),
              child: Row(
                children: [
                  PersonPicture(
                    name: chat.name,
                    picture: chat.picture,
                    size: 44,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          chat.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: look.ink,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (chat.last != null)
                          Text(
                            chat.last!.replaceAll(RegExp(r'\s+'), ' '),
                            maxLines: waits ? 2 : 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: waits ? look.ink : look.quietInk,
                              fontSize: 13.5,
                              height: 1.3,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (chat.at != null)
                        Text(
                          notificationTimeLabel(chat.at!, now),
                          style: TextStyle(color: look.quietInk, fontSize: 12),
                        ),
                      if (waits) ...[
                        const SizedBox(height: 5),
                        ChatUnreadBadge(
                          count: chat.waiting,
                          glow: false,
                          entrance: false,
                          color: look.solid,
                          textColor: look.onSolid,
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
