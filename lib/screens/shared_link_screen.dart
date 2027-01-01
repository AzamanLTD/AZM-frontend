// lib/screens/shared_link_screen.dart
// =============================================================================
// WHERE A SHARED LINK LANDS when no other screen fits it.
//
//   /id/<number>, /user/<name>   a person: who they are, and Add friend
//   /t/<token>, /table/<token>   a restaurant table: sit down and order
//
// These links come from the website, a chat, or a phone's own camera on a
// printed code, so nothing happens until the person presses the button:
// opening a link never sends a request or opens a bill.
// =============================================================================

import 'dart:convert';

import 'package:azaman/utils/people_query.dart';
import 'package:azaman/utils/person_name.dart';
import 'package:azaman/azaman_id/azaman_id_config.dart';
import 'package:azaman/azaman_id/azaman_id_repository.dart';
import 'package:azaman/azaman_id/azaman_id_scan_result.dart';
import 'package:azaman/azaman_id/azaman_id_screen.dart' show AzamanIdAvatar;
import 'package:azaman/marketplace/experiences/restaurant/eat_table_join.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_presence_gate.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/services/presence/presence_session.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/marketplace_extensions_provider.dart';
import 'package:azaman/screens/person_profile_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/azaman_button.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:flutter/material.dart';
import 'package:azaman/widgets/team_badge.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:azaman/widgets/az_loading.dart';

const _offline = 'Could not reach Azaman. Check your connection and try again.';

/// A person from their Azaman number, or from the older username codes.
class SharedPersonScreen extends ConsumerStatefulWidget {
  const SharedPersonScreen({super.key, this.number, this.username})
    : assert((number == null) != (username == null));

  final String? number;
  final String? username;

  @override
  ConsumerState<SharedPersonScreen> createState() => _SharedPersonScreenState();
}

typedef _Person = ({
  String name,
  String? detail,
  String? avatarUrl,
  TeamBadge? badge,
  Map<String, Object> request,
});

class _SharedPersonScreenState extends ConsumerState<SharedPersonScreen> {
  _Person? _person;

  /// Why there is nobody to show; [_retry] when trying again can help.
  String? _problem;
  bool _retry = false;

  bool _sending = false;
  bool _sent = false;
  String? _refusal;

  @override
  void initState() {
    super.initState();
    _find();
  }

  Future<void> _find() async {
    setState(() {
      _problem = null;
      _retry = false;
    });
    try {
      final person = widget.number != null
          ? await _byNumber(widget.number!)
          : await _byUsername(widget.username!);
      if (mounted) setState(() => _person = person);
    } on AzamanIdScanError catch (e) {
      if (!mounted) return;
      final offline = e.reason == AzamanIdScanFailure.offline;
      setState(() {
        _problem = offline ? _offline : azamanIdScanFailureText(e.reason);
        _retry = offline;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _problem = _offline;
        _retry = true;
      });
    }
  }

  Future<_Person> _byNumber(String raw) async {
    final number = normalizeAzamanNumber(raw);
    if (number == null) {
      throw const AzamanIdScanError(AzamanIdScanFailure.malformed);
    }
    final me = ref.read(authProvider).user?.azamanId;
    if (normalizeAzamanNumber(me) == number) {
      throw const AzamanIdScanError(AzamanIdScanFailure.self);
    }
    final p = await ref.read(azamanIdRepositoryProvider).lookup(number);
    return (
      name: p.name ?? '—',
      detail: formatAzamanNumber(p.number),
      avatarUrl: p.avatarUrl,
      badge: p.badge,
      request: {'addresseeAzamanId': number},
    );
  }

  Future<_Person> _byUsername(String raw) async {
    final path = peopleQuery(raw, handleOnly: true);
    if (path == null) {
      throw const AzamanIdScanError(AzamanIdScanFailure.notFound);
    }
    final name = raw.trim().replaceFirst(RegExp(r'^@'), '');
    if (name.toLowerCase() ==
        ref.read(authProvider).user?.username.toLowerCase()) {
      throw const AzamanIdScanError(AzamanIdScanFailure.self);
    }
    final res = await ref.read(apiClientProvider).get(path);
    final users = (jsonDecode(res.body) as Map)['users'] as List? ?? const [];
    for (final u in users.whereType<Map>()) {
      final id = int.tryParse('${u['id']}');
      if ('${u['username']}'.toLowerCase() != name.toLowerCase()) continue;
      if (id == null) break;
      return (
        name: PersonName.of(u) ?? name,
        detail: null,
        avatarUrl: u['profilePictureUrl']?.toString(),
        badge: TeamBadge.parse(u['teamBadge']),
        request: {'addresseeId': id},
      );
    }
    throw const AzamanIdScanError(AzamanIdScanFailure.notFound);
  }

  Future<void> _addFriend() async {
    setState(() {
      _sending = true;
      _refusal = null;
    });
    String? refusal;
    try {
      await ref.read(apiClientProvider).post('/friends/request', {
        ..._person!.request,
        'message': 'Added from a shared link',
      });
    } on ApiException catch (e) {
      refusal = e.message;
    } catch (_) {
      refusal = _offline;
    }
    if (!mounted) return;
    refusal == null ? AzamanHaptics.confirm() : AzamanHaptics.warn();
    setState(() {
      _sending = false;
      _sent = refusal == null;
      _refusal = refusal;
    });
  }

  @override
  Widget build(BuildContext context) {
    final person = _person;
    final id = person?.request['addresseeId'];
    // Their own page knows whether you are friends already.
    if (id is int) {
      return PersonProfileScreen(userId: id, username: person!.name);
    }
    return _SharedLinkPage(
      title: 'Add a friend',
      doodles: DoodlePage.chat,
      busy: person == null && _problem == null,
      problem: _problem,
      onRetry: _retry ? _find : null,
      notice: _sent ? 'Friend request sent.' : _refusal,
      content: person == null
          ? null
          : (tone) => [
              Center(
                child: AzamanIdAvatar(
                  url: person.avatarUrl,
                  name: person.name,
                  size: 96,
                  ink: tone.upper.textPrimary,
                ),
              ),
              const SizedBox(height: 14),
              _Heading(person.name, tone, badge: person.badge),
              if (person.detail != null) _Body(person.detail!, tone),
            ],
      action: person == null || _sent
          ? null
          : AzamanButton(
              label: 'Add friend',
              fullWidth: true,
              size: AzamanButtonSize.large,
              isLoading: _sending,
              onPressed: _sending ? null : _addFriend,
            ),
    );
  }
}

/// A restaurant table, from the code on it.
class SharedTableScreen extends ConsumerStatefulWidget {
  const SharedTableScreen({super.key, required this.token});

  final String token;

  @override
  ConsumerState<SharedTableScreen> createState() => _SharedTableScreenState();
}

class _SharedTableScreenState extends ConsumerState<SharedTableScreen> {
  String? get _token =>
      eatTableToken('azaman://table/${Uri.encodeComponent(widget.token)}');

  PresenceSession? _session;
  bool _joining = false;
  String? _refusal;

  void _reset() {
    _session = null;
    _joining = false;
    _refusal = null;
  }

  @override
  void didUpdateWidget(SharedTableScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.token != oldWidget.token) _reset();
  }

  Future<void> _join() async {
    final session = _session;
    if (_joining || session == null || _token == null) return;
    if (!eatPresenceMatches(session, session.businessId, session.locationId)) {
      setState(() {
        _reset();
        _refusal = 'Your Presence check expired. Scan again to continue.';
      });
      return;
    }
    setState(() {
      _joining = true;
      _refusal = null;
    });
    String refusal;
    try {
      final tab = await joinTableByToken(
        ref.read(apiClientProvider),
        _token!,
        presenceSessionId: session.id,
      );
      if (!mounted || !identical(session, _session)) return;
      if (tab.businessProfileId != session.businessId ||
          tab.locationId != session.locationId ||
          tab.isRoomBill) {
        throw const FormatException('The bill did not match the branch.');
      }
      ref.invalidate(myDineInTabsProvider);
      AzamanHaptics.confirm();
      context.pushReplacement('/business-market/dine-in/${tab.id}');
      return;
    } on ApiException catch (e) {
      refusal = eatTableJoinRefusal(e.code, e.message);
    } catch (_) {
      refusal = 'Could not open your table. Please ask a waiter.';
    }
    if (!mounted || !identical(session, _session)) return;
    AzamanHaptics.warn();
    setState(() {
      _reset();
      _refusal = refusal;
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      authProvider.select(
        (a) => (a.user?.id, a.isAuthenticated, a.sessionUnconfirmed),
      ),
      (_, _) => setState(_reset),
    );
    ref.listen(
      moneyAccessProvider.select((a) => a.canViewMoney),
      (_, _) => setState(_reset),
    );
    final session = _session;
    return _SharedLinkPage(
      title: 'Your table',
      doodles: DoodlePage.marketplace,
      problem: _token == null ? 'That is not an Azaman table code.' : null,
      notice: _refusal,
      content: (tone) => [
        if (session == null) ...[
          _Heading('Confirm your restaurant', tone),
          const SizedBox(height: 12),
          EatPresenceGate.forTableCode(
            key: ValueKey(widget.token),
            onVerified: (verified) => setState(() {
              _session = verified;
              _refusal = null;
            }),
          ),
        ] else ...[
          _Heading('Azaman Presence detected', tone),
          if (session.venueName.isNotEmpty)
            _Body(session.venueName, tone, strong: true),
          _Body(
            'Open your table code to start or return to your bill here.',
            tone,
          ),
          TextButton(
            onPressed: _joining ? null : () => setState(_reset),
            child: const Text('Scan again'),
          ),
        ],
      ],
      action: session == null
          ? null
          : AzamanButton(
              label: 'Open my table',
              fullWidth: true,
              size: AzamanButtonSize.large,
              isLoading: _joining,
              onPressed: _joining ? null : _join,
            ),
    );
  }
}

class _SharedLinkPage extends StatelessWidget {
  const _SharedLinkPage({
    required this.title,
    required this.doodles,
    this.busy = false,
    this.problem,
    this.onRetry,
    this.notice,
    this.content,
    this.action,
  });

  final String title;
  final DoodlePage doodles;
  final bool busy;

  /// Replaces the content: the link leads to nothing.
  final String? problem;
  final VoidCallback? onRetry;

  /// Said under the content, such as a refusal.
  final String? notice;
  final List<Widget> Function(AzTwoTone tone)? content;
  final Widget? action;

  @override
  Widget build(BuildContext context) => AzTwoToneFrame(
    title: title,
    doodles: doodles,
    // A link can be the first page of the app; back then goes Home.
    showBack: true,
    onBack: () => context.canPop() ? context.pop() : context.go('/home'),
    upper: (context, tone) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: problem != null
            ? [_Body(problem!, tone, strong: true)]
            : busy
            ? [
                Center(
                  child: AzTurning(
                    size: 28,
                    color: tone.upper.textSecondary,
                    label: 'Loading',
                  ),
                ),
              ]
            : content!(tone),
      ),
    ),
    lower: (context, tone) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (notice != null && problem == null)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  notice!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14.5,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                    color: tone.lowerInk,
                  ),
                ),
              ),
            ),
          if (onRetry != null)
            AzamanButton(
              label: 'Try again',
              fullWidth: true,
              size: AzamanButtonSize.large,
              onPressed: onRetry,
            )
          else if (problem == null && action != null)
            action!,
        ],
      ),
    ),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.text, this.tone, {this.badge});
  final String text;
  final AzTwoTone tone;
  final TeamBadge? badge;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      children: [
        Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 22,
            height: 1.25,
            fontWeight: FontWeight.w800,
            color: tone.upper.textPrimary,
          ),
        ),
        if (badge case final badge?)
          TeamBadgePill(
            badge,
            ink: tone.upper.textPrimary,
            paper: tone.upperFill,
          ),
      ],
    ),
  );
}

class _Body extends StatelessWidget {
  const _Body(this.text, this.tone, {this.strong = false});
  final String text;
  final AzTwoTone tone;
  final bool strong;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 15,
        height: 1.45,
        color: strong ? tone.upper.textPrimary : tone.upper.textSecondary,
      ),
    ),
  );
}
