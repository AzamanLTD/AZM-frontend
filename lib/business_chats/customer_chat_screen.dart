// lib/business_chats/customer_chat_screen.dart
// =============================================================================
// ONE CHAT of a business with a customer.
//
// The customer stands on the left, the business on the right, and an answer of
// a colleague carries their name, so nobody answers twice. The customer only
// ever sees the business.
//
// A message stands in the chat as "Sending…" until the server has it. One that
// did not go stays, says so, and goes again with a tap: the same message, never
// a second one.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import 'package:azaman/business_chats/customer_chats_data.dart';
import 'package:azaman/business_chats/cart_questions.dart';
import 'package:azaman/business_people/people_bits.dart' show PersonPicture;
import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/visual/az_light.dart' show azClockProvider;
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/chat/conversation_cues.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/widgets/two_tone/tone_tide.dart';

/// Written here and not yet confirmed by the server.
class _Draft {
  _Draft(this.text, this.at) : localId = const Uuid().v4();

  final String text;
  final DateTime at;
  final String localId;

  /// Null while it is on its way.
  String? problem;
}

class CustomerChatScreen extends ConsumerStatefulWidget {
  const CustomerChatScreen({
    super.key,
    required this.businessId,
    required this.customerId,
  });

  final String businessId;
  final String customerId;

  @override
  ConsumerState<CustomerChatScreen> createState() => _CustomerChatScreenState();
}

class _CustomerChatScreenState extends ConsumerState<CustomerChatScreen>
    with WidgetsBindingObserver, ConversationCues<CustomerChatScreen> {
  @override
  String get cueThread => 'business:${widget.businessId}';
  final _text = TextEditingController();
  final _scroll = ScrollController();
  final _going = <_Draft>[];
  StreamSubscription<void>? _signals;
  Timer? _timer;

  /// Null until the server answered. Oldest first.
  List<ChatLine>? _lines;
  bool _more = false;
  bool _loadingOlder = false;
  bool _asking = false;
  Object? _problem;
  int _access = 0;
  bool _denied = false;

  bool _current(int access) =>
      mounted && cueMemberUnchanged && access == _access && !_denied;

  bool _refused(Object? error) =>
      error is ApiException && const {401, 403, 404}.contains(error.statusCode);

  // All requests and drafts belong to this particular access window.
  // A later successful retry cannot make an old receipt valid again.
  void _revoke(Object reason) {
    if (!mounted || _denied) return;
    _access++;
    takeCueRefresh();
    _text.clear();
    setState(() {
      _denied = true;
      _lines = null;
      _going.clear();
      _problem = reason;
      _more = _loadingOlder = _asking = false;
    });
  }

  void _retry() {
    if (!cueMemberUnchanged) return;
    ref.invalidate(handsProvider(widget.businessId));
    if (_denied) {
      ref.invalidate(customerChatsProvider(widget.businessId));
      setState(() {
        _denied = false;
        _problem = null;
      });
    }
    unawaited(_load());
  }

  CustomerChatsApi get _api =>
      ref.read(customerChatsApiProvider(widget.businessId));
  CartThread get _cartThread =>
      (store: widget.businessId, customer: widget.customerId);

  @override
  void initState() {
    super.initState();
    ref.listenManual(authProvider.select((auth) => auth.user?.id), (_, _) {
      _signals?.cancel();
      _timer?.cancel();
      _revoke(StateError('Your account changed.'));
    });
    WidgetsBinding.instance.addObserver(this);
    _signals = ref
        .read(customerChatSignalsProvider)
        .listen((_) => _load(live: true));
    // The signal can be missed: a phone that lost its line looks for itself.
    _timer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused &&
          ModalRoute.of(context)?.isCurrent == true) {
        _load(live: true);
      }
    });
    _scroll.addListener(_onScroll);
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed && _current(_access)) {
      ref.invalidate(handsProvider(widget.businessId));
      reloadCartQuestions(ref, _cartThread);
      _load();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _signals?.cancel();
    _timer?.cancel();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scroll.position.extentAfter < 300) unawaited(_older());
  }

  /// [found] and what is known already, each message once, oldest first.
  List<ChatLine> _joined(List<ChatLine> found) {
    final all = {
      for (final l in _lines ?? const <ChatLine>[]) l.id: l,
      for (final l in found) l.id: l,
    }.values.toList();
    return all..sort((a, b) => a.at.compareTo(b.at));
  }

  Future<void> _load({bool live = false}) async {
    final access = _access;
    if (!_current(access)) return;
    if (_asking) {
      queueCueRefresh(live: live && _lines != null && _problem == null);
      return;
    }
    _asking = true;
    final window = cueWindow;
    try {
      final hands = await ref.read(handsProvider(widget.businessId).future);
      if (!_current(access)) return;
      if (!hands.can('customers.messages')) {
        _revoke(ApiException(statusCode: 403, message: 'Chat access ended.'));
        return;
      }
      final part = await _api.lines(widget.customerId);
      if (!_current(access)) return;
      cueHistory(
        window,
        part.lines.map((l) => (id: l.id, mine: l.ours, at: l.at)),
        live: live && _lines != null && _problem == null,
      );
      if (_lines?.lastOrNull?.id != part.lines.lastOrNull?.id) {
        reloadCartQuestions(ref, _cartThread);
      }
      setState(() {
        final known = _lines;
        // After a long time away there may be a hole between what is known and
        // what came: then only the newest part stands.
        final joins =
            known != null &&
            (!part.more ||
                part.lines.any((l) => known.any((k) => k.id == l.id)));
        if (joins) {
          _lines = _joined(part.lines);
        } else {
          _lines = part.lines;
          _more = part.more;
        }
        _problem = null;
      });
    } catch (e) {
      if (!_current(access)) return;
      if (_refused(e)) {
        _revoke(e);
      } else {
        setState(() => _problem = e);
      }
    } finally {
      if (_current(access)) {
        _asking = false;
        final queued = takeCueRefresh();
        if (queued != null) unawaited(_load(live: queued));
      }
    }
  }

  Future<void> _older() async {
    final access = _access;
    if (!_current(access)) return;
    final lines = _lines;
    if (!_more || _loadingOlder || lines == null || lines.isEmpty) return;
    setState(() => _loadingOlder = true);
    try {
      final part = await _api.lines(widget.customerId, before: lines.first.at);
      if (!_current(access) || _lines == null) return;
      setState(() {
        _lines = _joined(part.lines);
        _more = part.more;
      });
    } catch (e) {
      if (_current(access) && _refused(e)) _revoke(e);
    } finally {
      if (_current(access)) setState(() => _loadingOlder = false);
    }
  }

  void _write() {
    final text = _text.text.trim();
    if (text.isEmpty || _lines == null) return;
    AzamanHaptics.nav();
    final draft = _Draft(text, ref.read(azClockProvider)());
    setState(() => _going.add(draft));
    _text.clear();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    unawaited(_send(draft));
  }

  Future<void> _send(_Draft draft) async {
    final access = _access;
    if (!_current(access) || !_going.contains(draft)) return;
    final window = cueWindow;
    final firstTry = draft.problem == null;
    // A poll can see our saved reply before its receipt reaches this phone.
    // History is replaced on refresh and never plays a sent sound.
    final beforeSend = _lines;
    if (beforeSend == null) return;
    setState(() => draft.problem = null);
    final attempt = beginSendCue();
    String? confirmedId;
    try {
      final line = await _api.send(
        widget.customerId,
        draft.text,
        draft.localId,
      );
      if (!_current(access)) return;
      if (_lines != null) confirmedId = '';
      if (firstTry &&
          _lines != null &&
          line.ours &&
          line.by == null &&
          line.text == draft.text &&
          !beforeSend.any((l) => l.id == line.id)) {
        confirmedId = line.id;
      }
      setState(() {
        _going.remove(draft);
        // A delayed receipt must not reopen a chat after access was denied.
        if (_lines != null) _lines = _joined([line]);
      });
    } catch (e) {
      if (!_current(access)) return;
      if (_refused(e)) {
        _revoke(e);
      } else {
        setState(() => draft.problem = plainError(e));
      }
    } finally {
      finishSendCue(window, attempt, confirmedId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tone = AzTwoTone.of(ref.watch(themeProvider));
    final look = SettingsLook.of(tone);
    final inbox = customerChatsProvider(widget.businessId);
    if (_current(_access)) {
      ref.listen(handsProvider(widget.businessId), (_, next) {
        if (_refused(next.error)) {
          _revoke(next.error!);
        } else if (next.asData?.value.can('customers.messages') == false) {
          _revoke(ApiException(statusCode: 403, message: 'Chat access ended.'));
        }
      });
      ref.listen(inbox, (_, next) {
        if (_refused(next.error)) _revoke(next.error!);
      });
    }
    final chat = _lines == null
        ? null
        : ref
              .watch(inbox)
              .valueOrNull
              ?.where((c) => c.customerId == widget.customerId)
              .firstOrNull;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value:
          (tone.upper.isDark
                  ? SystemUiOverlayStyle.light
                  : SystemUiOverlayStyle.dark)
              .copyWith(statusBarColor: Colors.transparent),
      child: Scaffold(
        backgroundColor: tone.lowerFill,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Top(tone: tone, name: chat?.name, picture: chat?.picture),
            boundedToneBlend(tone),
            Expanded(child: lowerTide(tone, _body(tone, look))),
            if (_lines != null)
              _Writer(tone: tone, look: look, text: _text, onSend: _write),
          ],
        ),
      ),
    );
  }

  Widget _body(AzTwoTone tone, SettingsLook look) {
    if (!cueMemberUnchanged) {
      return Center(
        child: SettingsNote('Reopen this chat from Work.', look: look),
      );
    }
    final lines = _lines;
    if (lines == null) {
      return _problem == null
          ? const Center(child: AzTurning(size: 26))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                SettingsProblem(
                  tone: tone,
                  text: plainError(_problem!),
                  onRetry: _retry,
                ),
              ],
            );
    }
    final today = ref.watch(azClockProvider)().toLocal();
    final all = lines.length + _going.length;
    if (all == 0) {
      return Center(
        child: SettingsNote('No messages in this chat yet.', look: look),
      );
    }
    return ListView.builder(
      controller: _scroll,
      reverse: true,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      itemCount: all + (_more ? 1 : 0),
      itemBuilder: (context, i) {
        if (i == all) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: AzTurning(size: 20)),
          );
        }
        if (i < _going.length) {
          final draft = _going[_going.length - 1 - i];
          return _Bubble(
            key: ValueKey('draft-${draft.localId}'),
            tone: tone,
            look: look,
            ours: true,
            text: draft.text,
            under: draft.problem == null
                ? 'Sending…'
                : 'Not sent. ${draft.problem} Tap to try again.',
            trouble: draft.problem != null,
            onTap: draft.problem == null ? null : () => _send(draft),
          );
        }
        final at = lines.length - 1 - (i - _going.length);
        final line = lines[at];
        final before = at == 0 ? null : lines[at - 1];
        final newDay = before == null
            ? !_more
            : !DateUtils.isSameDay(before.at, line.at);
        final sameHand =
            !newDay && before?.ours == line.ours && before?.by == line.by;
        return Column(
          key: ValueKey('line-${line.id}'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (newDay) _DayWords(line.at, today: today, look: look),
            _Bubble(
              tone: tone,
              look: look,
              ours: line.ours,
              by: sameHand ? null : line.by,
              text: line.text,
              under: DateFormat('HH:mm').format(line.at),
            ),
            if (!line.ours)
              CartQuestionLink(
                thread: _cartThread,
                message: line.id,
                tone: tone,
              ),
          ],
        );
      },
    );
  }
}

class _Top extends StatelessWidget {
  const _Top({required this.tone, required this.name, required this.picture});

  final AzTwoTone tone;

  /// Null until it is known.
  final String? name;
  final String? picture;

  @override
  Widget build(BuildContext context) {
    final ink = tone.upper.textPrimary;
    return ColoredBox(
      color: tone.upperFill,
      child: Stack(
        children: [
          upperTide(tone),
          TideArrival(
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 6, 16, 6),
                child: Row(
                  children: [
                    IconButton(
                      key: const ValueKey('chat-back'),
                      tooltip: 'Back',
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: Icon(HugeIconsStroke.arrowLeft01, color: ink),
                    ),
                    PersonPicture(
                      name: name ?? 'Customer',
                      picture: picture,
                      size: 40,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          name ?? 'Customer',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: ink,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DayWords extends StatelessWidget {
  const _DayWords(this.day, {required this.today, required this.look});

  final DateTime day;
  final DateTime today;
  final SettingsLook look;

  @override
  Widget build(BuildContext context) {
    final days = DateUtils.dateOnly(
      today,
    ).difference(DateUtils.dateOnly(day)).inDays;
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 14, 0, 6),
      child: Text(
        switch (days) {
          0 => 'Today',
          1 => 'Yesterday',
          _ => DateFormat(
            day.year == today.year ? 'EEEE d MMMM' : 'd MMMM y',
          ).format(day),
        },
        textAlign: TextAlign.center,
        style: TextStyle(
          color: look.groundInk,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    super.key,
    required this.tone,
    required this.look,
    required this.ours,
    required this.text,
    required this.under,
    this.by,
    this.trouble = false,
    this.onTap,
  });

  final AzTwoTone tone;
  final SettingsLook look;
  final bool ours;
  final String text;
  final String under;
  final String? by;
  final bool trouble;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ink = ours ? look.onSolid : look.ink;
    final quiet = ours ? look.onSolidQuiet : look.quietInk;
    return Align(
      alignment: ours ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.78,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Column(
            crossAxisAlignment: ours
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              if (by != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 3),
                  child: Text(
                    by!,
                    style: TextStyle(
                      color: look.groundInk,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              MergeSemantics(
                child: Semantics(
                  button: onTap != null,
                  child: Material(
                    color: ours ? look.solid : tone.lowerCard,
                    shape: settingsShape(20),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: onTap,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 9, 14, 8),
                        child: Column(
                          crossAxisAlignment: ours
                              ? CrossAxisAlignment.end
                              : CrossAxisAlignment.start,
                          children: [
                            Text(
                              text,
                              style: TextStyle(
                                color: ink,
                                fontSize: 15.5,
                                height: 1.35,
                              ),
                            ),
                            if (!trouble)
                              Text(
                                under,
                                style: TextStyle(color: quiet, fontSize: 11.5),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (trouble)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                  child: Text(
                    under,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      color: readableInk(look.danger, tone.lowerFill),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Writer extends StatelessWidget {
  const _Writer({
    required this.tone,
    required this.look,
    required this.text,
    required this.onSend,
  });

  final AzTwoTone tone;
  final SettingsLook look;
  final TextEditingController text;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Material(
              color: tone.lowerCard,
              shape: settingsShape(24),
              child: TextField(
                key: const ValueKey('chat-text'),
                controller: text,
                minLines: 1,
                maxLines: 5,
                maxLength: 4000,
                textCapitalization: TextCapitalization.sentences,
                style: TextStyle(color: look.ink, fontSize: 15.5),
                decoration: InputDecoration(
                  hintText: 'Write an answer',
                  hintStyle: TextStyle(color: look.quietInk),
                  counterText: '',
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 13,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          ValueListenableBuilder(
            valueListenable: text,
            builder: (context, value, _) {
              final can = value.text.trim().isNotEmpty;
              return Material(
                color: can ? look.solid : tone.lowerCard,
                shape: settingsShape(20),
                clipBehavior: Clip.antiAlias,
                child: IconButton(
                  key: const ValueKey('chat-send'),
                  tooltip: 'Send',
                  constraints: const BoxConstraints.tightFor(
                    width: 48,
                    height: 48,
                  ),
                  onPressed: can ? onSend : null,
                  icon: Icon(
                    HugeIconsStroke.sent,
                    size: 21,
                    color: can ? look.onSolid : look.quietInk,
                  ),
                ),
              );
            },
          ),
        ],
      ),
    ),
  );
}
