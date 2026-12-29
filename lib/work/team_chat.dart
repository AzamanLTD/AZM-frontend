import 'package:azaman/azaman_id/chat_identity.dart';
import 'dart:async';
import 'package:azaman/widgets/chat_unread_badge.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/chat/conversation_cues.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:uuid/uuid.dart';
import 'package:azaman/config.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/theme/az_sheet.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/workplace_headers.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/az_loading.dart';

/// How long an answer stands before the server is asked again. Somebody who
/// belongs to no team is asked about far less often: most people never will.
const Duration _workUnreadFresh = Duration(seconds: 45);
const Duration _workUnreadNoTeam = Duration(minutes: 15);

final workUnreadProvider = FutureProvider.autoDispose<int?>((ref) async {
  if (AppConfig.demoMode ||
      ref.watch(authProvider.select((a) => a.user?.id)) == null) {
    return null;
  }
  final response = await ref
      .watch(apiClientProvider)
      .get('/business-os/employees/team/unread');
  final data = jsonDecode(response.body);
  final inTeam = data['success'] == true && data['canChat'] == true;
  // Every page change drops the label and builds it again. Without this the
  // same question went to the server on each of them.
  final link = ref.keepAlive();
  final expiry = Timer(
    data['success'] == true && !inTeam ? _workUnreadNoTeam : _workUnreadFresh,
    link.close,
  );
  ref.onDispose(expiry.cancel);
  return inTeam ? data['unreadCount'] as int? : null;
});

class WorkUnreadLabel extends ConsumerStatefulWidget {
  const WorkUnreadLabel(this.label, {super.key});
  final Widget label;
  @override
  ConsumerState<WorkUnreadLabel> createState() => _WorkUnreadLabelState();
}

class _WorkUnreadLabelState extends ConsumerState<WorkUnreadLabel>
    with WidgetsBindingObserver {
  Timer? timer;
  bool foreground = true;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (foreground && ModalRoute.of(context)?.isCurrent == true) {
        _askAgain();
      }
    });
  }

  /// Somebody the server says is in no team is left alone until that answer
  /// runs out; everybody else gets a fresh count.
  void _askAgain() {
    final known = ref.read(workUnreadProvider);
    if (known.hasValue && !known.hasError && known.value == null) return;
    ref.invalidate(workUnreadProvider);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    setState(() => foreground = state == AppLifecycleState.resumed);
    if (foreground) _askAgain();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = foreground && ModalRoute.of(context)?.isCurrent == true
        ? ref.watch(workUnreadProvider).asData?.value
        : null;
    return withUnread(widget.label, count);
  }
}

/// [label] with how many wait beside it; alone when nothing waits or nobody
/// could say.
Widget withUnread(Widget label, int? count) => count == null || count <= 0
    ? label
    : Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          label,
          const SizedBox(width: 4),
          ChatUnreadBadge(count: count, glow: false, entrance: false),
        ],
      );

class Colleague {
  Colleague(Map m, {this.canChat = false})
    : id = m['id'] as String,
      name = m['name'] as String,
      azamanId = m['azamanId'] as String?,
      avatar = m['avatarUrl'] as String?,
      username = m['username'] as String?,
      role = (m['role'] as String).replaceAll('_', ' '),
      unreadCount = canChat ? m['unreadCount'] as int? : null,
      onDuty = m['onDuty'] as bool?,
      last = DateTime.tryParse(m['lastMessageAt']?.toString() ?? '');
  final String id, name, role;
  final String? azamanId, avatar, username;
  final bool canChat;
  final int? unreadCount;
  final bool? onDuty;
  final DateTime? last;
}

class TeamChat {
  TeamChat(this.api, this.business);
  final ApiClient api;
  final String business;
  String _path([String? id]) {
    final thread = id == null ? '' : '/${Uri.encodeComponent(id)}/messages';
    final query = AppConfig.demoMode
        ? '?workplace=${Uri.encodeQueryComponent(business)}'
        : '';
    return '/business-os/employees/team$thread$query';
  }

  Map _read(String raw) {
    final data = jsonDecode(raw) as Map;
    if (data['success'] != true) throw const FormatException();
    return data;
  }

  Future<List<Colleague>> members() async {
    final res = await api.get(_path(), headers: workplaceHeaders(business));
    final data = _read(res.body);
    return (data['members'] as List)
        .cast<Map>()
        .map((m) => Colleague(m, canChat: data['canChat'] == true))
        .toList();
  }

  Future<int> markRead(String id, String messageId) async {
    final path = _path(id).replaceFirst('/messages', '/read');
    final res = await api.post(path, {
      'messageId': messageId,
    }, headers: workplaceHeaders(business));
    return _read(res.body)['unreadCount'] as int;
  }

  Future<List<WorkMessage>> history(String id) async {
    final res = await api.get(_path(id), headers: workplaceHeaders(business));
    return (_read(res.body)['messages'] as List)
        .cast<Map>()
        .map(WorkMessage.new)
        .toList();
  }

  Future<WorkMessage> send(String id, String text, String requestId) async {
    final res = await api.post(_path(id), {
      'text': text,
      'requestId': requestId,
    }, headers: workplaceHeaders(business));
    final sent = WorkMessage(_read(res.body)['message'] as Map);
    if (!sent.mine || sent.id.isEmpty || sent.text != text) {
      throw const FormatException();
    }
    return sent;
  }
}

class WorkMessage {
  WorkMessage(Map m)
    : id = m['id'] as String,
      text = m['text'] as String,
      mine = m['mine'] as bool,
      at = DateTime.parse(m['createdAt'] as String).toLocal();
  final String id, text;
  final bool mine;
  final DateTime at;
}

final colleaguesProvider = FutureProvider.autoDispose
    .family<List<Colleague>, String>((ref, id) {
      ref.watch(authProvider.select((auth) => auth.user?.id));
      return TeamChat(ref.watch(apiClientProvider), id).members();
    });

Future<void> openTeamChat(
  BuildContext context,
  Workplace workplace,
  Colleague person, {
  bool fromInbox = false,
}) async {
  if (!person.canChat) return;
  final account = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(authProvider).user?.id;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: AzSheetSurface(
        weight: AzSheetWeight.panel,
        child: _Conversation(workplace, person, fromInbox, account),
      ),
    ),
  );
}

class _Conversation extends ConsumerStatefulWidget {
  const _Conversation(this.job, this.person, this.fromInbox, this.account);
  final String? account;
  final bool fromInbox;
  final Workplace job;
  final Colleague person;
  @override
  ConsumerState<_Conversation> createState() => _ConversationState();
}

class _ConversationState extends ConsumerState<_Conversation>
    with WidgetsBindingObserver, ConversationCues<_Conversation> {
  @override
  String get cueThread => 'work:${widget.job.id}';
  final draft = TextEditingController();
  late final TeamChat chat;
  Timer? timer;
  List<WorkMessage>? messages;
  String? pendingText, requestId;
  bool busy = false, loading = false, failed = false, refused = false;
  int revision = 0;
  final viewport = GlobalKey();
  final newestIncoming = GlobalKey();
  final scroll = ScrollController();
  Animation<double>? entrance;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = ModalRoute.of(context)?.animation;
    if (entrance != next) {
      entrance?.removeStatusListener(onEntrance);
      entrance = next;
      entrance?.addStatusListener(onEntrance);
    }
    checkVisible();
  }

  void onEntrance(AnimationStatus status) {
    if (status == AnimationStatus.completed) checkVisible();
  }

  String? acknowledged;
  bool acknowledging = false;
  String? get incoming => messages?.where((m) => !m.mine).lastOrNull?.id;
  void checkVisible() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!active ||
          refused ||
          acknowledging ||
          entrance?.isCompleted == false ||
          AppConfig.demoMode ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      final id = incoming;
      if (id == null || acknowledged == id) return;
      final row = newestIncoming.currentContext?.findRenderObject();
      final list = viewport.currentContext?.findRenderObject();
      if (row is! RenderBox ||
          list is! RenderBox ||
          !row.hasSize ||
          !list.hasSize) {
        return;
      }
      final visible = (row.localToGlobal(Offset.zero) & row.size).intersect(
        list.localToGlobal(Offset.zero) & list.size,
      );
      if (visible.height < 16 || visible.width <= 0) return;
      _acknowledge(id);
    });
  }

  Future<void> _acknowledge(String id) async {
    acknowledging = true;
    try {
      await chat.markRead(widget.person.id, id);
      if (active) {
        acknowledged = id;
        ref.invalidate(colleaguesProvider(widget.job.id));
        ref.invalidate(workUnreadProvider);
        if (incoming != id) checkVisible();
      }
    } catch (e) {
      if (active && denied(e)) {
        setState(() => revoke(e));
      }
    } finally {
      acknowledging = false;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    scroll.addListener(checkVisible);
    chat = TeamChat(ref.read(apiClientProvider), widget.job.id);
    // Inbox conversations do not depend on the selected workplace, but they
    // must still close on sign-out, including a switch back to this account.
    ref.listenManual(authProvider.select((auth) => auth.user?.id), (_, id) {
      if (id != widget.account) retire();
    });
    if (!widget.fromInbox) {
      ref.listenManual(currentWorkplaceProvider.select((job) => job?.id), (
        _,
        id,
      ) {
        if (id == null && ref.read(myWorkplacesProvider).isLoading) return;
        if (id != widget.job.id) {
          retire();
        } else if (messages == null) {
          _load();
        }
      });
    }
    if (!active) {
      retired = true;
      return;
    }
    _load();
    _poll();
  }

  bool retired = false;
  void retire() {
    if (retired || !mounted) return;
    timer?.cancel();
    revision++;
    setState(() {
      retired = true;
      messages = null;
      pendingText = null;
      requestId = null;
    });
    draft.clear();
  }

  void _poll() {
    timer?.cancel();
    timer = Timer.periodic(const Duration(seconds: 12), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          ModalRoute.of(context)?.isCurrent == true) {
        _load(live: true);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (!active || refused) return;
    if (state == AppLifecycleState.resumed) {
      _load();
    } else {
      revision++;
      reloadAfterPending = false;
      setState(() => messages = null);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    entrance?.removeStatusListener(onEntrance);
    scroll.dispose();
    draft.dispose();
    super.dispose();
  }

  bool get active =>
      mounted &&
      !retired &&
      ref.read(authProvider).user?.id == widget.account &&
      (widget.fromInbox ||
          ref.read(currentWorkplaceProvider)?.id == widget.job.id);
  bool denied(Object e) =>
      e is ApiException && const {401, 403, 404, 410}.contains(e.statusCode);
  bool offDuty = false;
  void revoke(Object error) {
    revision++;
    offDuty = error is ApiException && error.code == 'NOT_ON_DUTY';
    timer?.cancel();
    messages = null;
    refused = true;
    if (!offDuty) {
      draft.clear();
      pendingText = null;
    }
    ref.invalidate(colleaguesProvider(widget.job.id));
  }

  // A resume can occur before the old request or send finishes. In that
  // case a single fresh read should follow it, not another polling interval.
  bool reloadAfterPending = false;
  void resumeRead() {
    if (!active || refused || busy || loading || !reloadAfterPending) return;
    reloadAfterPending = false;
    unawaited(_load());
  }

  Future<void> _load({bool live = false}) async {
    if (!active || refused) return;
    if (busy || loading) {
      if (messages == null) reloadAfterPending = true;
      return;
    }
    loading = true;
    final window = cueWindow;
    final current = revision;
    try {
      final rows = await chat.history(widget.person.id);
      if (active && revision == current) {
        cueHistory(
          window,
          rows.map((m) => (id: m.id, mine: m.mine, at: m.at)),
          live: live && messages != null && !failed,
        );
        setState(() {
          messages = rows;
          checkVisible();
          failed = false;
        });
      }
    } catch (e) {
      if (active && revision == current) {
        setState(() {
          if (denied(e)) {
            revoke(e);
          } else {
            messages = null;
          }
          failed = true;
        });
      }
    } finally {
      loading = false;
      resumeRead();
    }
  }

  Future<void> _send() async {
    final text = draft.text.trim();
    if (!active ||
        busy ||
        refused ||
        text.isEmpty ||
        messages == null ||
        text.length > 1000) {
      return;
    }
    final window = cueWindow;
    final firstTry = pendingText != text;
    if (firstTry || requestId == null) {
      requestId = const Uuid().v4();
    }
    revision++;
    final current = revision;
    setState(() {
      busy = true;
      pendingText = text;
    });
    try {
      final sent = await chat.send(widget.person.id, text, requestId!);
      if (!active || messages == null) return;
      if (firstTry &&
          revision == current &&
          !messages!.any((m) => m.id == sent.id)) {
        cueConfirmed(window, sent.id, sent.at);
      }
      setState(() {
        if (!messages!.any((m) => m.id == sent.id)) {
          messages = [...messages!, sent];
        }
        draft.clear();
        pendingText = null;
        failed = false;
      });
      ref.invalidate(colleaguesProvider(widget.job.id));
    } catch (e) {
      if (active && denied(e)) setState(() => revoke(e));
      if (e is ApiException && e.statusCode == 409) requestId = null;
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
        });
        resumeRead();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final local = MaterialLocalizations.of(context);
    if (!retired &&
        !widget.fromInbox &&
        ref.watch(currentWorkplaceProvider)?.id != widget.job.id) {
      return const SafeArea(child: LinearProgressIndicator());
    }
    if (retired || (!offDuty && refused)) {
      return const SafeArea(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('This work conversation is no longer available.'),
        ),
      );
    }
    if (offDuty) {
      return SafeArea(
        child: TextButton(
          onPressed: () {
            setState(() {
              offDuty = false;
              refused = false;
            });
            _load();
            _poll();
          },
          child: const Text('Clock in here to chat. Check again'),
        ),
      );
    }
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .72,
      child: Column(
        children: [
          ListTile(
            leading: ChatAvatar(
              name: widget.person.name,
              imageUrl: widget.person.avatar,
            ),
            title: Text(
              widget.person.name,
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
            subtitle: Text(
              messages != null && messages!.length >= 50
                  ? '${widget.job.businessName} \u00b7 Latest 50 messages'
                  : widget.job.businessName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: IconButton(
              tooltip: 'Close',
              onPressed: () => Navigator.pop(context),
              icon: const Icon(HugeIconsStroke.cancel01),
            ),
          ),
          if (messages != null &&
              RegExp(r'^AZM-\d{9}$').hasMatch(widget.person.azamanId ?? ''))
            PersonalInvite(
              widget.person.azamanId!,
              widget.person.name,
              fromWork: true,
            ),
          if (failed)
            TextButton(
              onPressed: _load,
              child: const Text('Could not refresh messages. Retry'),
            ),
          Expanded(
            child: messages == null
                ? Center(
                    child: failed
                        ? const SizedBox.shrink()
                        : const AzTurning(size: 28),
                  )
                : messages!.isEmpty
                ? Center(
                    child: Text(
                      'Start a work conversation',
                      style: TextStyle(color: colors.textSecondary),
                    ),
                  )
                : ListView.builder(
                    key: viewport,
                    controller: scroll,
                    reverse: true,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: messages!.length,
                    itemBuilder: (context, i) {
                      final m = messages![messages!.length - 1 - i];
                      final day = DateUtils.isSameDay(m.at, DateTime.now())
                          ? ''
                          : '${local.formatShortDate(m.at)}  ';
                      return Align(
                        key: m.id == incoming ? newestIncoming : null,
                        alignment: m.mine
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: .84,
                          child: Align(
                            alignment: m.mine
                                ? Alignment.centerRight
                                : Alignment.centerLeft,
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.symmetric(
                                vertical: 9,
                                horizontal: 14,
                              ),
                              decoration: BoxDecoration(
                                color: m.mine
                                    ? colors.accent.withValues(alpha: .14)
                                    : colors.background,
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    m.text,
                                    style: TextStyle(color: colors.textPrimary),
                                  ),
                                  Text(
                                    '$day${local.formatTimeOfDay(TimeOfDay.fromDateTime(m.at))}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: colors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          if (pendingText != null && !busy)
            const Text('Send not confirmed. Retry the same message.'),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: draft,
                      enabled: messages != null && !busy,
                      maxLength: 1000,
                      minLines: 1,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        hintText: 'Work message',
                        counterText: '',
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Send message',
                    onPressed: busy || messages == null ? null : _send,
                    icon: busy
                        ? const AzTurning()
                        : const Icon(HugeIconsStroke.sent),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
