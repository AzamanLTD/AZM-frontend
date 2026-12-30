// lib/screens/presence/presence_sheet.dart
// =============================================================================
// AZAMAN — PRESENCE SHEET (opened by the Home Presence button)
//
// One compact sheet with Home's two tones: the UPPER panel follows the mode
// (white in light, near-black in dark) and says where the member is; the
// LOWER panel follows the card colour and holds what they can do there.
//
//   customer  "You're at <venue>" + branch, then the venue's actions (menu,
//             table bill, pay, stay) and "Wrong place? Stop sharing".
//   staff     "Working at <venue>", and the store's tickets, orders and
//             shifts are reloaded.
//   nothing   "We couldn't place you", honestly, with Try again.
//   consent   what presence does, the optional "Let the place I'm at see I'm
//             here" switch (off by default), Turn on / Not now.
//
// Routes are built on the client from ids (presenceActionRoute); the sheet
// never navigates to a string the server sent.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/work/work_shell_screen.dart';
import 'package:azaman/providers/presence_session_controller.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/presence/presence_gateway.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/till_phone/till_phone_data.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_toggle.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/widgets/az_loading.dart';

part 'nearby_receipt.dart';

/// Opens the sheet and, unless [startCheck] is false, starts a check.
Future<void> showPresenceSheet(BuildContext context, {bool startCheck = true}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: (_) => PresenceSheet(startCheck: startCheck),
  );
}

class PresenceSheet extends ConsumerStatefulWidget {
  const PresenceSheet({super.key, this.startCheck = true, this.nearbyTill});

  final bool startCheck;
  final NearbyTill? nearbyTill;

  @override
  ConsumerState<PresenceSheet> createState() => _PresenceSheetState();
}

class _PresenceSheetState extends ConsumerState<PresenceSheet> {
  bool _shareWithVenue = false;
  bool _shareSeeded = false;
  bool _saving = false;
  late NearbyTill? _expectedTill = widget.nearbyTill;

  bool _restoring = false;

  @override
  void initState() {
    super.initState();
    if (!widget.startCheck) return;
    final visit = _controller.session;
    final hint = _expectedTill;
    _restoring =
        visit != null &&
        visit.receiptLocation &&
        visit.expiresAt!.isAfter(DateTime.now()) &&
        (hint == null ||
            (hint.businessId == visit.businessId &&
                hint.locationId == visit.locationId)) &&
        ref.read(tillMemberProvider) != null &&
        ref.read(presenceVisibleProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_start(visit));
    });
  }

  // Resolving a new beacon observation ends the previous visit. Let an
  // outstanding offer survive a trip to the menu or a closed sheet.
  Future<void> _start(PresenceSession? visit) async {
    if (_restoring && visit != null) {
      final member = ref.read(tillMemberProvider);
      var keep = false;
      try {
        keep = await ref.read(tillPhoneApiProvider).nearby(visit.id) != null;
      } catch (error) {
        // Preserve the visit on a lost answer. The existing receipt panel
        // can retry that read without issuing a new visit or a second grant.
        keep = error is! ApiException || error.code != 'NEARBY_UNAVAILABLE';
      }
      if (!mounted) return;
      setState(() => _restoring = false);
      if (keep ||
          member != ref.read(tillMemberProvider) ||
          !_sameVisit(visit) ||
          ModalRoute.isCurrentOf(context) != true) {
        return;
      }
    }
    await _controller.rescan(requestBluetooth: _expectedTill != null);
  }

  bool _sameVisit(PresenceSession visit) =>
      ref.read(presenceVisibleProvider) &&
      identical(visit, _controller.session);

  PresenceSessionController get _controller =>
      ref.read(presenceSessionControllerProvider.notifier);

  void _close() => Navigator.of(context).maybePop();

  void _open(String route, {PresenceSession? session}) {
    AzamanHaptics.nav();
    if (session != null) _controller.recordActionOpened(session);
    final router = GoRouter.maybeOf(context);
    Navigator.of(context).pop();
    router?.push(route);
  }

  Future<void> _retry() async {
    AzamanHaptics.nav();
    await _controller.rescan(requestBluetooth: true);
  }

  Future<void> _stop() async {
    AzamanHaptics.confirm();
    await _controller.end();
  }

  Future<void> _turnOn() async {
    if (_saving) return;
    AzamanHaptics.confirm();
    setState(() => _saving = true);
    await _controller.giveConsent(shareWithVenue: _shareWithVenue);
    if (mounted) setState(() => _saving = false);
  }

  void _notNow() {
    AzamanHaptics.nav();
    _controller.declineConsent();
    _close();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeProvider);
    final dark = theme.colors.isDark;
    final tone = _SheetTone(
      upperFill: homePanelFill(dark),
      lowerFill: homeLowerFill(dark, theme.cardVariant),
      upper: homePanelColors(theme),
      lower: homeLowerColors(theme),
      dark: dark,
    );
    final state = ref.watch(presenceSessionControllerProvider);
    ref.listen(tillMemberProvider, (_, _) {
      if (ModalRoute.isCurrentOf(context) == true) _close();
    });

    // Presence went off while the sheet was open: close quietly.
    ref.listen<PresenceSessionState>(presenceSessionControllerProvider, (
      _,
      next,
    ) {
      if (next is PresenceSessionOff) _close();
      if (next is PresenceSessionPlaced || next is PresenceSessionWorking) {
        AzamanHaptics.success();
      }
    });

    if (state is PresenceSessionNeedsConsent && !_shareSeeded) {
      _shareSeeded = true;
      _shareWithVenue = state.current?.shareWithVenue ?? false;
    }

    final (upper, lower) = _content(
      _restoring ? const PresenceSessionChecking() : state,
      tone,
    );
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final duration = MotionTokens.accessibleDuration(
      context,
      const Duration(milliseconds: 220),
    );

    return Semantics(
      container: true,
      label: 'Presence',
      child: ClipRRect(
        key: const ValueKey('presence-sheet'),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        child: AnimatedSize(
          duration: duration,
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ColoredBox(
                  key: const ValueKey('presence-sheet-upper'),
                  color: tone.upperFill,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Container(
                            width: 36,
                            height: 4,
                            decoration: BoxDecoration(
                              color: tone.upper.border,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        upper,
                      ],
                    ),
                  ),
                ),
                ColoredBox(
                  key: const ValueKey('presence-sheet-lower'),
                  color: tone.lowerFill,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + bottomInset),
                    child: lower,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  (Widget, Widget) _content(PresenceSessionState state, _SheetTone tone) {
    switch (state) {
      case PresenceSessionPlaced(:final session):
        final hint = _expectedTill;
        if (hint != null &&
            (!session.receiptLocation ||
                session.businessId != hint.businessId ||
                session.locationId != hint.locationId ||
                !session.expiresAt!.isAfter(DateTime.now()))) {
          return (
            _Headline(
              tone: tone,
              icon: HugeIconsStroke.locationOffline01,
              title: 'We couldn’t confirm this branch',
              subtitle:
                  _controller.bluetoothIssue ??
                  'Try again near the till or show your shopping code.',
            ),
            _PrimaryButton(
              key: const ValueKey('presence-retry'),
              tone: tone,
              label: 'Try again',
              onTap: _retry,
            ),
          );
        }
        return (
          _Identity(
            tone: tone,
            session: session,
            eyebrow: 'You’re at',
            detail: _branchLine(session),
          ),
          _CustomerActions(
            tone: tone,
            session: session,
            onOpen: (route) => _open(route, session: session),
            onReview: (id) => _open(AzRoutes.tillBasket(id)),
            onCheckTill: () {
              if (!identical(_controller.session, session) ||
                  !ref.read(presenceVisibleProvider) ||
                  ref.read(tillMemberProvider) == null) {
                return;
              }
              _expectedTill = (
                businessId: session.businessId,
                locationId: session.locationId,
              );
              unawaited(_retry());
            },
            onStop: _stop,
          ),
        );
      case PresenceSessionWorking(:final session, :final refreshed):
        return (
          _Identity(
            tone: tone,
            session: session,
            eyebrow: 'Working at',
            detail: _staffLine(session),
          ),
          _StaffPanel(
            tone: tone,
            refreshed: refreshed,
            onRefresh: _retry,
            onOpenHub: () {
              AzamanHaptics.nav();
              final root = Navigator.of(context, rootNavigator: true);
              Navigator.of(context).pop();
              openWorkMode(root.context);
            },
            onStop: _stop,
          ),
        );
      case PresenceSessionNotPlaced(:final scannerSupported):
        return (
          _Headline(
            tone: tone,
            icon: HugeIconsStroke.locationOffline01,
            title: 'We couldn’t place you',
            subtitle: _expectedTill == null
                ? 'No Azaman place matched where you are right now.'
                : _controller.bluetoothIssue ??
                      'Try again near the till or show your shopping code.',
          ),
          _NotPlacedPanel(
            tone: tone,
            scannerSupported: scannerSupported,
            onRetry: _retry,
          ),
        );
      case PresenceSessionNeedsConsent():
        return (
          _Headline(
            tone: tone,
            icon: HugeIconsStroke.radar03,
            title: 'See what you can do here',
            subtitle:
                'Azaman can tell which place you’re at, so its menu, your '
                'table bill or your stay are one tap away.',
          ),
          _ConsentPanel(
            tone: tone,
            shareWithVenue: _shareWithVenue,
            saving: _saving,
            onShareChanged: (v) {
              AzamanHaptics.toggle();
              setState(() => _shareWithVenue = v);
            },
            onTurnOn: _turnOn,
            onNotNow: _notNow,
          ),
        );
      case PresenceSessionFailed(:final message):
        return (
          _Headline(
            tone: tone,
            icon: HugeIconsStroke.radar03,
            title: 'That didn’t work',
            subtitle: message,
          ),
          _PrimaryButton(tone: tone, label: 'Try again', onTap: _retry),
        );
      case PresenceSessionEnded():
        return (
          _Headline(
            tone: tone,
            icon: HugeIconsStroke.checkmarkCircle02,
            title: 'Stopped',
            subtitle: 'The place no longer sees you here.',
          ),
          _PrimaryButton(tone: tone, label: 'Done', onTap: _close),
        );
      case PresenceSessionIdle():
      case PresenceSessionChecking():
      case PresenceSessionOff():
        return (
          _Headline(
            tone: tone,
            icon: HugeIconsStroke.radar03,
            title: 'Checking where you are',
            subtitle: 'This takes a moment.',
          ),
          _CheckingPanel(tone: tone),
        );
    }
  }

  static String? _branchLine(PresenceSession s) {
    final branch = (s.branchName ?? '').trim();
    if (branch.isEmpty || branch == s.venueName) return null;
    return branch;
  }

  static String? _staffLine(PresenceSession s) {
    final parts = <String>[
      if ((s.branchName ?? '').trim().isNotEmpty &&
          s.branchName!.trim() != s.venueName)
        s.branchName!.trim(),
      if ((s.staff?.title ?? '').trim().isNotEmpty) s.staff!.title!.trim(),
      if (s.staff != null) s.staff!.onShift ? 'On shift' : 'Not on shift',
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }
}

// ── Tone ────────────────────────────────────────────────────────────────────

class _SheetTone {
  const _SheetTone({
    required this.upperFill,
    required this.lowerFill,
    required this.upper,
    required this.lower,
    required this.dark,
  });

  final Color upperFill;
  final Color lowerFill;
  final AzamanColors upper;
  final AzamanColors lower;
  final bool dark;

  /// The grouped rows on the lower tone: a light veil of the ground.
  Color get group => dark
      ? Color.alphaBlend(const Color(0x14FFFFFF), lowerFill)
      : Color.alphaBlend(const Color(0x8CFFFFFF), lowerFill);

  /// The calm fill behind a glyph or initials on the upper tone.
  Color get muted => dark ? const Color(0xFF232323) : const Color(0xFFF1F1F3);

  /// The calm fill behind a row glyph on the lower tone.
  Color get rowGlyphFill => dark
      ? const Color(0x1AFFFFFF)
      : Color.alphaBlend(const Color(0x1415181C), group);

  Color get hairline =>
      dark ? const Color(0x1FFFFFFF) : const Color(0x1F15181C);
}

// ── Upper panel pieces ──────────────────────────────────────────────────────

/// A squircle: the logo, else the initials, else a glyph.
class _Squircle extends StatelessWidget {
  const _Squircle({required this.tone, this.logoUrl, this.initials, this.icon});

  final _SheetTone tone;
  final String? logoUrl;
  final String? initials;
  final IconData? icon;

  static const double size = 52;

  @override
  Widget build(BuildContext context) {
    final shape = ContinuousRectangleBorder(
      borderRadius: BorderRadius.circular(size * 0.5),
    );
    final url = (logoUrl ?? '').trim();
    final Widget inner;
    if (url.isNotEmpty) {
      inner = AzamanNetworkImage(
        imageUrl: url,
        width: size,
        height: size,
        placeholder: (_, _) => _fallback(),
        errorWidget: (_, _, _) => _fallback(),
      );
    } else {
      inner = _fallback();
    }
    return ClipPath(
      clipper: ShapeBorderClipper(shape: shape),
      child: SizedBox(width: size, height: size, child: inner),
    );
  }

  Widget _fallback() => ColoredBox(
    color: tone.muted,
    child: Center(
      child: icon != null
          ? Icon(icon, size: size * 0.44, color: tone.upper.textPrimary)
          : Text(
              initials ?? '',
              style: TextStyle(
                color: tone.upper.textPrimary,
                fontSize: size * 0.34,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
              ),
            ),
    ),
  );
}

class _Identity extends StatelessWidget {
  const _Identity({
    required this.tone,
    required this.session,
    required this.eyebrow,
    this.detail,
  });

  final _SheetTone tone;
  final PresenceSession session;
  final String eyebrow;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final name = session.venueName;
    return Row(
      children: [
        _Squircle(
          tone: tone,
          logoUrl: session.logoUrl,
          initials: _initials(name),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                eyebrow,
                style: TextStyle(
                  color: tone.upper.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                name,
                key: const ValueKey('presence-venue-name'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: tone.upper.textPrimary,
                  fontSize: 20,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                ),
              ),
              if (detail != null) ...[
                const SizedBox(height: 2),
                Text(
                  detail!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: tone.upper.textSecondary,
                    fontSize: 13,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  static String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '';
    final first = parts.first.characters.first;
    final second = parts.length > 1 ? parts[1].characters.first : '';
    return '$first$second'.toUpperCase();
  }
}

class _Headline extends StatelessWidget {
  const _Headline({
    required this.tone,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final _SheetTone tone;
  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Squircle(tone: tone, icon: icon),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 2),
              Text(
                title,
                style: TextStyle(
                  color: tone.upper.textPrimary,
                  fontSize: 20,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: TextStyle(
                  color: tone.upper.textSecondary,
                  fontSize: 14,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ── Lower panel pieces ──────────────────────────────────────────────────────

class _Group extends StatelessWidget {
  const _Group({required this.tone, required this.children});

  final _SheetTone tone;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        rows.add(
          Padding(
            padding: const EdgeInsets.only(left: 62),
            child: Container(height: 0.5, color: tone.hairline),
          ),
        );
      }
      rows.add(children[i]);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: ColoredBox(
        color: tone.group,
        child: Column(mainAxisSize: MainAxisSize.min, children: rows),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.tone,
    required this.icon,
    required this.label,
    this.detail,
    this.onTap,
    this.trailing,
  });

  final _SheetTone tone;
  final IconData icon;
  final String label;
  final String? detail;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final ink = tone.lower.textPrimary;
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          ClipPath(
            clipper: ShapeBorderClipper(
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            child: Container(
              width: 36,
              height: 36,
              color: tone.rowGlyphFill,
              alignment: Alignment.center,
              child: Icon(icon, size: 19, color: ink),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (detail != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    detail!,
                    style: TextStyle(
                      color: tone.lower.textSecondary.withValues(alpha: 0.78),
                      fontSize: 13,
                      height: 1.3,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null)
            trailing!
          else if (onTap != null)
            Icon(
              HugeIconsStroke.arrowRight01,
              size: 18,
              color: ink.withValues(alpha: 0.55),
            ),
        ],
      ),
    );
    if (onTap == null) return row;
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: row,
      ),
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({
    super.key,
    required this.tone,
    required this.label,
    required this.onTap,
    this.busy = false,
  });

  final _SheetTone tone;
  final String label;
  final VoidCallback? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final fill = tone.lower.textPrimary;
    final ink = tone.dark ? const Color(0xFF111111) : Colors.white;
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: busy ? null : onTap,
        child: Container(
          height: 50,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(16),
          ),
          alignment: Alignment.center,
          child: busy
              ? AzTurning(size: 18, color: ink)
              : Text(
                  label,
                  style: TextStyle(
                    color: ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
        ),
      ),
    );
  }
}

class _QuietButton extends StatelessWidget {
  const _QuietButton({
    super.key,
    required this.tone,
    required this.label,
    required this.onTap,
  });

  final _SheetTone tone;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          height: 44,
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: tone.lower.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CustomerActions extends ConsumerWidget {
  const _CustomerActions({
    required this.tone,
    required this.session,
    required this.onOpen,
    required this.onReview,
    required this.onCheckTill,
    required this.onStop,
  });

  final _SheetTone tone;
  final PresenceSession session;
  final ValueChanged<String> onOpen;
  final ValueChanged<String> onReview;
  final VoidCallback onCheckTill;
  final VoidCallback onStop;

  static IconData _icon(PresenceActionType type) => switch (type) {
    PresenceActionType.menu => HugeIconsStroke.menuRestaurant,
    PresenceActionType.tab => HugeIconsStroke.invoice01,
    PresenceActionType.pay => HugeIconsStroke.wallet01,
    PresenceActionType.stay => HugeIconsStroke.bed,
    PresenceActionType.storefront => HugeIconsStroke.store01,
  };

  static String _defaultLabel(PresenceActionType type) => switch (type) {
    PresenceActionType.menu => 'Menu',
    PresenceActionType.tab => 'Your table bill',
    PresenceActionType.pay => 'Pay',
    PresenceActionType.stay => 'Your stay',
    PresenceActionType.storefront => 'Open the store',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rows = <Widget>[];
    for (final action in session.actions) {
      final route = presenceActionRoute(action, session);
      if (route == null) continue; // never a dead or unsafe row
      final label = action.label.trim().isEmpty
          ? _defaultLabel(action.type)
          : action.label.trim();
      rows.add(
        _Row(
          key: ValueKey('presence-action-${action.type.wireName}'),
          tone: tone,
          icon: _icon(action.type),
          label: label,
          onTap: () => onOpen(route),
        ),
      );
    }
    if (rows.isEmpty) {
      final route = presenceActionRoute(
        const PresenceAction(
          type: PresenceActionType.storefront,
          label: 'Open the store',
        ),
        session,
      );
      if (route != null) {
        rows.add(
          _Row(
            key: const ValueKey('presence-action-STOREFRONT'),
            tone: tone,
            icon: HugeIconsStroke.store01,
            label: 'Open the store',
            onTap: () => onOpen(route),
          ),
        );
      }
    }
    final member =
        session.customerAtBranch &&
            session.expiresAt!.isAfter(DateTime.now()) &&
            ref.watch(presenceVisibleProvider)
        ? ref.watch(tillMemberProvider)
        : null;
    final signedIn = member != null && member.trim().isNotEmpty;
    if (signedIn && session.method != PresenceMatchMethod.beacon) {
      rows.add(
        _Row(
          key: const ValueKey('presence-check-till'),
          tone: tone,
          icon: HugeIconsStroke.radar03,
          label: 'Check this till',
          detail: 'Use Bluetooth to check this branch for a digital receipt.',
          onTap: onCheckTill,
        ),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (rows.isNotEmpty) _Group(tone: tone, children: rows),
        if (signedIn && session.receiptLocation)
          _NearbyReceipt(
            key: ValueKey((member, session)),
            member: member,
            session: session,
            tone: tone,
            onReview: onReview,
          ),
        const SizedBox(height: 6),
        _QuietButton(
          key: const ValueKey('presence-stop'),
          tone: tone,
          label: 'Wrong place? Stop sharing',
          onTap: onStop,
        ),
      ],
    );
  }
}

class _StaffPanel extends StatelessWidget {
  const _StaffPanel({
    required this.tone,
    required this.refreshed,
    required this.onRefresh,
    required this.onOpenHub,
    required this.onStop,
  });

  final _SheetTone tone;
  final bool refreshed;
  final VoidCallback onRefresh;
  final VoidCallback onOpenHub;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Group(
          tone: tone,
          children: [
            _Row(
              key: const ValueKey('presence-tickets-refreshed'),
              tone: tone,
              icon: refreshed
                  ? HugeIconsStroke.checkmarkCircle02
                  : HugeIconsStroke.radar03,
              label: refreshed ? 'Tickets refreshed' : 'Refresh tickets',
              detail: refreshed
                  ? 'Your store’s orders, tickets and shifts are reloading.'
                  : 'Reload this store’s orders, tickets and shifts.',
              onTap: refreshed ? null : onRefresh,
            ),
            _Row(
              key: const ValueKey('presence-staff-hub'),
              tone: tone,
              icon: HugeIconsStroke.briefcase01,
              label: 'Open staff hub',
              onTap: onOpenHub,
            ),
          ],
        ),
        const SizedBox(height: 6),
        _QuietButton(
          key: const ValueKey('presence-stop'),
          tone: tone,
          label: 'Wrong place? Stop sharing',
          onTap: onStop,
        ),
      ],
    );
  }
}

class _NotPlacedPanel extends StatelessWidget {
  const _NotPlacedPanel({
    required this.tone,
    required this.scannerSupported,
    required this.onRetry,
  });

  final _SheetTone tone;
  final bool scannerSupported;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 2, 4, 14),
          child: Text(
            scannerSupported
                ? 'We looked for the place’s Azaman tag, your open tabs, '
                      'check-ins and shifts, and your location.'
                : 'Place tags aren’t read on this phone yet, so we checked '
                      'your open tabs, check-ins, shifts and location.',
            style: TextStyle(
              color: tone.lower.textSecondary.withValues(alpha: 0.85),
              fontSize: 13,
              height: 1.4,
            ),
          ),
        ),
        _PrimaryButton(
          key: const ValueKey('presence-retry'),
          tone: tone,
          label: 'Try again',
          onTap: onRetry,
        ),
      ],
    );
  }
}

class _ConsentPanel extends StatelessWidget {
  const _ConsentPanel({
    required this.tone,
    required this.shareWithVenue,
    required this.saving,
    required this.onShareChanged,
    required this.onTurnOn,
    required this.onNotNow,
  });

  final _SheetTone tone;
  final bool shareWithVenue;
  final bool saving;
  final ValueChanged<bool> onShareChanged;
  final VoidCallback onTurnOn;
  final VoidCallback onNotNow;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Group(
          tone: tone,
          children: [
            _Row(
              tone: tone,
              icon: HugeIconsStroke.radar03,
              label: 'Only when you press',
              detail: 'Nothing runs in the background.',
            ),
            _Row(
              tone: tone,
              icon: HugeIconsStroke.location01,
              label: 'Tags, tabs and location',
              detail:
                  'The place’s Azaman tag, your open tabs and check-ins, '
                  'and your location if you allow it.',
            ),
            _Row(
              key: const ValueKey('presence-share-with-venue'),
              tone: tone,
              icon: HugeIconsStroke.store01,
              label: 'Let the place I’m at see I’m here',
              detail: 'Off unless you turn it on.',
              trailing: AzToggle(
                value: shareWithVenue,
                onChanged: onShareChanged,
                colors: tone.lower,
                semanticLabel: 'Let the place I’m at see I’m here',
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        _PrimaryButton(
          key: const ValueKey('presence-consent-turn-on'),
          tone: tone,
          label: 'Turn on',
          busy: saving,
          onTap: onTurnOn,
        ),
        const SizedBox(height: 2),
        _QuietButton(
          key: const ValueKey('presence-consent-not-now'),
          tone: tone,
          label: 'Not now',
          onTap: onNotNow,
        ),
      ],
    );
  }
}

class _CheckingPanel extends StatelessWidget {
  const _CheckingPanel({required this.tone});

  final _SheetTone tone;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 6, 4, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              minHeight: 3,
              color: tone.lower.textPrimary,
              backgroundColor: tone.group,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Looking at place tags, open tabs, check-ins and shifts.',
            style: TextStyle(
              color: tone.lower.textSecondary.withValues(alpha: 0.85),
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}
