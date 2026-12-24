// =============================================================================
// AZAMAN — INVITE FRIENDS
//
// The member's own invite link: a code to scan, and buttons to share or copy
// it. The code is the server's (`inviteCode`: an issued code, else the
// member's username). Nothing here promises a reward: none is paid today.
// Reference: Telegram's and Revolut's invite pages (one link, one big Share).
// =============================================================================

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:share_plus/share_plus.dart';

import 'package:azaman/router/pending_deep_link.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/animated_qr_dust.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/az_loading.dart';

enum _Invite { loading, failed, noName, ready }

class ReferralScreen extends ConsumerStatefulWidget {
  const ReferralScreen({super.key, this.share});

  /// Opens the phone's share sheet. Replaced in tests.
  final Future<void> Function(String text)? share;

  @override
  ConsumerState<ReferralScreen> createState() => _ReferralScreenState();
}

class _ReferralScreenState extends ConsumerState<ReferralScreen> {
  _Invite _state = _Invite.loading;
  String _link = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_state != _Invite.loading) setState(() => _state = _Invite.loading);
    var next = _Invite.failed;
    try {
      final response = await ref.read(apiClientProvider).get('/users/profile');
      if (response.statusCode == 200) {
        final body = jsonDecode(response.body);
        final person = body is Map
            ? body['data'] ?? body['user'] ?? body
            : null;
        if (person is Map) {
          // An older server sends only an issued code.
          final code = (person['inviteCode'] ?? person['influencerCode'] ?? '')
              .toString()
              .trim();
          _link = '$kAzamanLinkBase/invite/${Uri.encodeComponent(code)}';
          next = code.isEmpty ? _Invite.noName : _Invite.ready;
        }
      }
    } catch (_) {
      // Shown as "could not load", with a way to try again.
    }
    if (mounted) setState(() => _state = next);
  }

  void _shareLink() {
    AzamanHaptics.nav();
    final text = 'Join me on Azaman: $_link';
    final share = widget.share;
    share == null ? Share.share(text) : share(text);
  }

  Future<void> _copyLink() async {
    await Clipboard.setData(ClipboardData(text: _link));
    AzamanHaptics.nav();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(azMessage('Link copied'));
  }

  @override
  Widget build(BuildContext context) => AzTwoToneFrame(
    title: 'Invite friends',
    showBack: true,
    onBack: () => Navigator.maybePop(context),
    onRefresh: _load,
    doodles: DoodlePage.home,
    upper: (context, tone) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      child: Center(child: _upper(tone)),
    ),
    lower: (context, tone) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 120),
      child: _lower(tone),
    ),
  );

  Widget _upper(AzTwoTone tone) {
    final body = AzText.body.copyWith(
      color: tone.upper.textSecondary,
      height: 1.35,
    );
    return switch (_state) {
      _Invite.loading => SizedBox(
        height: 252,
        child: Center(
          child: AzTurning(
            size: 28,
            color: tone.upper.textPrimary,
            label: 'Loading your invite link',
          ),
        ),
      ),
      _Invite.failed => Text(
        'Your invite link could not be loaded. Check your connection and try '
        'again.',
        style: body,
      ),
      _Invite.noName => Text(
        'Pick a username first. It becomes your invite link.',
        style: body,
      ),
      _Invite.ready => Column(
        children: [
          Semantics(
            image: true,
            label: 'A code of your invite link for a friend to scan',
            excludeSemantics: true,
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: const ShapeDecoration(
                color: Colors.white,
                shape: ContinuousRectangleBorder(
                  borderRadius: BorderRadius.all(Radius.circular(56)),
                ),
              ),
              child: AnimatedQrDust(
                data: _link,
                size: 188,
                inkColor: const Color(0xFF15181C),
                backgroundColor: Colors.white,
                errorCorrectLevel: 0,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            _link.replaceFirst('https://', ''),
            textAlign: TextAlign.center,
            style: AzText.body.copyWith(
              color: tone.upper.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    };
  }

  Widget _lower(AzTwoTone tone) => switch (_state) {
    _Invite.loading => const SizedBox.shrink(),
    _Invite.failed => _InviteButton(
      tone: tone,
      icon: HugeIconsStroke.refresh,
      label: 'Try again',
      onPressed: _load,
    ),
    _Invite.noName => _InviteButton(
      tone: tone,
      icon: HugeIconsStroke.userCircle,
      label: 'Open my profile',
      onPressed: () => context.push(AzRoutes.profile),
    ),
    _Invite.ready => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _InviteButton(
          tone: tone,
          icon: HugeIconsStroke.share01,
          label: 'Share link',
          onPressed: _shareLink,
        ),
        const SizedBox(height: 12),
        _InviteButton(
          tone: tone,
          icon: HugeIconsStroke.copy01,
          label: 'Copy link',
          quiet: true,
          onPressed: _copyLink,
        ),
        const SizedBox(height: 20),
        Text(
          'Your friend joins with your code already filled in.',
          textAlign: TextAlign.center,
          style: AzText.caption.copyWith(color: tone.lowerSecondaryInk),
        ),
      ],
    ),
  };
}

class _InviteButton extends StatelessWidget {
  const _InviteButton({
    required this.tone,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.quiet = false,
  });

  final AzTwoTone tone;
  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool quiet;

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    onPressed: onPressed,
    icon: Icon(icon, size: 20),
    label: Text(label),
    style: FilledButton.styleFrom(
      minimumSize: const Size.fromHeight(56),
      elevation: 0,
      backgroundColor: quiet ? tone.lowerCard : tone.lowerInk,
      foregroundColor: quiet ? tone.lowerInk : tone.lowerFill,
      textStyle: AzText.body.copyWith(fontWeight: FontWeight.w700),
      shape: const ContinuousRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(36)),
      ),
    ),
  );
}
