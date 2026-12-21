import 'package:azaman/azaman_id/chat_identity.dart';
import 'dart:async';
import 'package:azaman/widgets/chat_avatar.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:uuid/uuid.dart';
import 'package:azaman/config.dart';
import 'package:azaman/theme/az_sheet.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/workplace_headers.dart';
import 'package:azaman/widgets/azaman_sheet.dart';

class Colleague {
  Colleague(Map m, {this.canChat = false})
    : id = m['id'] as String,
      name = m['name'] as String,
      azamanId = m['azamanId'] as String?,
      avatar = m['avatarUrl'] as String?,
      username = m['username'] as String?,
      role = (m['role'] as String).replaceAll('_', ' '),
      onDuty = m['onDuty'] as bool?,
      last = DateTime.tryParse(m['lastMessageAt']?.toString() ?? '');
  final String id, name, role;
  final String? azamanId, avatar, username;
  final bool canChat;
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
    .family<List<Colleague>, String>(
      (ref, id) => TeamChat(ref.watch(apiClientProvider), id).members(),
    );

Future<void> openTeamChat(
  BuildContext context,
  Workplace workplace,
  Colleague person, {
  bool fromInbox = false,
}) async {
  if (!person.canChat) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: AzSheetSurface(
        weight: AzSheetWeight.panel,
        child: _Conversation(workplace, person, fromInbox),
      ),
    ),
  );
}

class _Conversation extends ConsumerStatefulWidget {
  const _Conversation(this.job, this.person, this.fromInbox);
  final bool fromInbox;
  final Workplace job;
  final Colleague person;
  @override
  ConsumerState<_Conversation> createState() => _ConversationState();
}

class _ConversationState extends ConsumerState<_Conversation>
    with WidgetsBindingObserver {
  final draft = TextEditingController();
  late final TeamChat chat;
  Timer? timer;
  List<WorkMessage>? messages;
  String? pendingText, requestId;
  bool busy = false, loading = false, failed = false, refused = false;
  int revision = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    chat = TeamChat(ref.read(apiClientProvider), widget.job.id);
    _load();
    _poll();
  }

  void _poll() {
    timer?.cancel();
    timer = Timer.periodic(const Duration(seconds: 12), (_) {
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
    } else {
      revision++;
      setState(() => messages = null);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    draft.dispose();
    super.dispose();
  }

  bool get active =>
      mounted &&
      (widget.fromInbox ||
          ref.read(currentWorkplaceProvider)?.id == widget.job.id);
  bool denied(Object e) =>
      e is ApiException && const {401, 403, 404}.contains(e.statusCode);
  bool offDuty = false;
  void revoke(Object error) {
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

  Future<void> _load() async {
    if (!active || busy || loading || refused) return;
    loading = true;
    final current = revision;
    try {
      final rows = await chat.history(widget.person.id);
      if (active && revision == current) {
        setState(() {
          messages = rows;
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
    if (pendingText != text || requestId == null) {
      requestId = const Uuid().v4();
    }
    revision++;
    setState(() {
      busy = true;
      pendingText = text;
    });
    try {
      final sent = await chat.send(widget.person.id, text, requestId!);
      if (!active || messages == null) return;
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
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final local = MaterialLocalizations.of(context);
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
    if ((!widget.fromInbox &&
            ref.watch(currentWorkplaceProvider)?.id != widget.job.id) ||
        refused) {
      return const SafeArea(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('This work conversation is no longer available.'),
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
                        : const CircularProgressIndicator(),
                  )
                : messages!.isEmpty
                ? Center(
                    child: Text(
                      'Start a work conversation',
                      style: TextStyle(color: colors.textSecondary),
                    ),
                  )
                : ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: messages!.length,
                    itemBuilder: (context, i) {
                      final m = messages![messages!.length - 1 - i];
                      final day = DateUtils.isSameDay(m.at, DateTime.now())
                          ? ''
                          : '${local.formatShortDate(m.at)}  ';
                      return Align(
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
                        ? const SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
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
