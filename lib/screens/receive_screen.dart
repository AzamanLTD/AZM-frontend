// =============================================================================
// AZAMAN — RECEIVE & REQUEST
//
// Receive owns the destination (Fiat/Azaman ID or Crypto/Polygon). The Request
// composer is a second resting state of this same full-page surface, driven by
// the same resisted snap curve used by Home Recent. Normal requests are sent
// to the standalone payment-request API; this screen deliberately does not use
// FriendService.requestFunds, because that operation is chat-oriented.
// =============================================================================

import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/amount_input.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/money_stage/money_stage.dart';
import 'package:azaman/widgets/amount_keypad.dart';
import 'package:azaman/widgets/odometer_number.dart';
import 'package:azaman/widgets/pull_down_dismissible_surface.dart';
import 'package:azaman/widgets/send/send_party.dart' show AzSquircleAvatar;
import 'package:azaman/widgets/home/activity_doorway.dart'
    show ActivityHandoffPhysics;
import 'package:azaman/screens/deposit_screen.dart' show CryptoReceivePanel;
import 'package:go_router/go_router.dart' show GoRouterHelper;

enum _ReceiveTab { fiat, crypto }

class ReceiveScreen extends ConsumerStatefulWidget {
  const ReceiveScreen({super.key, this.skyPhaseForCaptures = 0});

  /// Pins the sky's drift phase so visual captures are deterministic.
  final double skyPhaseForCaptures;

  @override
  ConsumerState<ReceiveScreen> createState() => _ReceiveScreenState();
}

class _ReceiveScreenState extends ConsumerState<ReceiveScreen>
    with TickerProviderStateMixin {
  _ReceiveTab _tab = _ReceiveTab.fiat;
  late final AnimationController _requestProgress;
  String _amountRaw = '';
  Map<String, dynamic>? _selectedRecipient;
  bool _creatingRequest = false;
  String? _requestError;
  double _dragStartValue = 0;
  double _dragPx = 0;
  double _armedDepth = 0;
  bool _armedHapticFired = false;
  Map<String, dynamic>? _lastCreatedRequest;
  String? _lastCreatedFingerprint;
  bool? _pendingLinkOnly;

  static const double _flingVelocity = 700;

  bool get _requestOpen => _requestProgress.value >= 0.5;
  bool get _requestOperationUnresolved => _requestOperation.operationId != null;
  double? get _amountValue => AmountInput.value(_amountRaw);
  bool get _reduceMotion => MediaQuery.of(context).disableAnimations;

  @override
  void initState() {
    super.initState();
    _requestProgress = AnimationController(
      vsync: this,
      duration: MotionTokens.emphasized,
      value: 0,
    )..addListener(_handleProgressTick);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final contacts = ref.read(friendProvider);
      if (contacts.friends.isEmpty && !contacts.isLoading) {
        contacts.fetchFriends();
      }
    });
  }

  void _handleProgressTick() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _requestProgress
      ..removeListener(_handleProgressTick)
      ..dispose();
    super.dispose();
  }

  void _closeSurface() {
    AzamanHaptics.navigation();
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AzRoutes.shell);
    }
  }

  void _snapRequest(bool open) {
    _requestProgress.stop();
    _armedDepth = 0;
    _armedHapticFired = false;
    final target = open ? 1.0 : 0.0;
    if (_reduceMotion) {
      _requestProgress.value = target;
      return;
    }
    const spring = SpringDescription(mass: 1, stiffness: 480, damping: 40);
    _requestProgress.animateWith(
      SpringSimulation(spring, _requestProgress.value, target, 0),
    );
  }

  void _toggleRequest() {
    AzamanHaptics.nav();
    _snapRequest(!_requestOpen);
  }

  void _onRequestDragStart(DragStartDetails _) {
    _requestProgress.stop();
    _dragStartValue = _requestProgress.value;
    _dragPx = 0;
    _armedDepth = 0;
    _armedHapticFired = false;
  }

  void _onRequestDragUpdate(DragUpdateDetails details) {
    // Pull UP to open; pull DOWN from the selected header to return to Receive.
    final direction = _dragStartValue < 0.5 ? -1.0 : 1.0;
    _dragPx += details.delta.dy * direction;
    final raw = ActivityHandoffPhysics.progressFor(_dragPx);
    final curved = ActivityHandoffPhysics.revealFor(raw);
    _requestProgress.value = _dragStartValue < 0.5 ? curved : 1.0 - curved;

    _armedDepth = ActivityHandoffPhysics.armedFor(raw);
    if (!_armedHapticFired && ActivityHandoffPhysics.commits(raw)) {
      _armedHapticFired = true;
      AzamanHaptics.threshold();
    } else if (!ActivityHandoffPhysics.commits(raw)) {
      _armedHapticFired = false;
    }
  }

  void _onRequestDragEnd(DragEndDetails details) {
    final opening = _dragStartValue < 0.5;
    final directionalVelocity = opening
        ? -details.velocity.pixelsPerSecond.dy
        : details.velocity.pixelsPerSecond.dy;
    final commits =
        ActivityHandoffPhysics.commits(
          ActivityHandoffPhysics.progressFor(_dragPx),
        ) ||
        directionalVelocity >= _flingVelocity;
    _snapRequest(commits ? opening : !opening);
  }

  void _selectTab(_ReceiveTab next) {
    if (next == _tab) return;
    AzamanHaptics.toggle();
    if (next == _ReceiveTab.crypto) _snapRequest(false);
    setState(() {
      _tab = next;
      _requestError = null;
    });
  }

  void _copyAzamanId(String azamanId) {
    if (azamanId.trim().isEmpty) return;
    Clipboard.setData(ClipboardData(text: azamanId));
    AzamanHaptics.confirm();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Azaman ID copied')));
  }

  void _setAmount(String raw) {
    if (_requestOperationUnresolved) return;
    setState(() {
      _amountRaw = raw;
      _requestError = null;
      _lastCreatedRequest = null;
      _lastCreatedFingerprint = null;
    });
  }

  void _onAmountKey(String key) {
    _setAmount(AmountInput.applyKey(_amountRaw, key));
  }

  Map<String, dynamic> _recipientUser(Map<String, dynamic> row) {
    final nested = row['friend'] ?? row['user'];
    return nested is Map ? Map<String, dynamic>.from(nested) : row;
  }

  String _recipientName(Map<String, dynamic> user) {
    final person = _recipientUser(user);
    final value =
        person['username'] ??
        person['displayName'] ??
        person['name'] ??
        user['friendUsername'] ??
        user['username'];
    return value?.toString().trim().isNotEmpty == true
        ? value.toString()
        : 'Azaman contact';
  }

  String _recipientId(Map<String, dynamic> user) {
    // Friends-list rows have a top-level friendship id; the recipient account
    // id lives under the nested friend object. Never submit the relationship
    // id as recipientUserId when the nested user object is available.
    final person = _recipientUser(user);
    final nestedId = person['userId'] ?? person['id'];
    if (nestedId != null && nestedId.toString().trim().isNotEmpty) {
      return nestedId.toString();
    }
    return (user['userId'] ?? user['friendId'] ?? user['id'] ?? '').toString();
  }

  /// Opens the searchable single-choice contact picker. The compact
  /// composer row shows the outcome; exactly one contact can be selected
  /// (tapping a row pops the sheet and records the choice).
  Future<void> _chooseRecipient() async {
    if (_requestOperationUnresolved || _creatingRequest) return;
    AzamanHaptics.navigation();
    final colors = ref.read(themeProvider).colors;
    final recipient = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: colors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => _ContactPickerSheet(colors: colors),
    );
    if (!mounted || recipient == null) return;
    AzamanHaptics.toggle();
    setState(() {
      _selectedRecipient = recipient;
      _requestError = null;
      _lastCreatedRequest = null;
      _lastCreatedFingerprint = null;
    });
  }

  Future<Map<String, dynamic>> _createRequest({required bool linkOnly}) async {
    final amount = _amountValue;
    final recipient = _selectedRecipient;
    if (amount == null) {
      throw StateError('Enter an amount greater than zero.');
    }
    if (!linkOnly && (recipient == null || _recipientId(recipient).isEmpty)) {
      throw StateError('Choose an Azaman contact to request money from.');
    }

    // Contract for the standalone request API (implemented by AZM-backend
    // PR #332): POST /api/payment-requests with `amount` as an EXACT
    // two-decimal GHS string, `currency: GHS`, `requestMode: DIRECT|LINK`
    // and a numeric Azaman account id as `recipientUserId` for DIRECT
    // (never a friendship-row id). The canonical LINK `shareUrl` comes
    // from this create response only. There is NO pay/accept-and-pay
    // endpoint and NO PAID transition — GHS settlement is a separate,
    // still-missing dependency, so this composer never fakes success.
    final response = await ref
        .read(apiClientProvider)
        .postFinancial(
          '/payment-requests',
          {
            'amount': amount.toStringAsFixed(2),
            'currency': 'GHS',
            'requestMode': linkOnly ? 'LINK' : 'DIRECT',
            if (!linkOnly &&
                recipient != null &&
                _recipientId(recipient).isNotEmpty)
              'recipientUserId': _recipientId(recipient),
          },
          operationType: 'payment.request.create',
          ref: _requestOperation,
        );
    final decoded = jsonDecode(response.body);
    final root = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    final data = root['data'] is Map<String, dynamic>
        ? root['data'] as Map<String, dynamic>
        : root;
    final request = data['request'] is Map<String, dynamic>
        ? Map<String, dynamic>.from(data['request'] as Map<String, dynamic>)
        : Map<String, dynamic>.from(data);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(
        message: (root['message'] ?? 'Could not create the payment request.')
            .toString(),
        statusCode: response.statusCode,
        code: root['code']?.toString(),
      );
    }
    return request;
  }

  final FinancialOperationRef _requestOperation = FinancialOperationRef();

  Future<void> _submitRequest({required bool linkOnly}) async {
    if (_creatingRequest) return;
    setState(() {
      _creatingRequest = true;
      _requestError = null;
    });

    try {
      final fingerprint =
          '${_amountValue!.toStringAsFixed(2)}|GHS|${linkOnly ? 'LINK' : 'DIRECT'}|${_selectedRecipient == null ? '' : _recipientId(_selectedRecipient!)}';
      final reuseCreatedRequest =
          _lastCreatedRequest != null && _lastCreatedFingerprint == fingerprint;
      if (!reuseCreatedRequest) {
        if (_requestOperationUnresolved && _pendingLinkOnly != linkOnly) {
          throw StateError(
            'An earlier request may still be processing. Retry the same action before starting a different one.',
          );
        }
        if (!_requestOperationUnresolved) _pendingLinkOnly = linkOnly;
      }

      final request = reuseCreatedRequest
          ? _lastCreatedRequest!
          : await _createRequest(linkOnly: linkOnly);
      if (!mounted) return;
      _lastCreatedRequest = request;
      _lastCreatedFingerprint = fingerprint;
      _pendingLinkOnly = null;
      final shareUrl = (request['shareUrl'] ?? request['requestUrl'] ?? '')
          .toString();
      if (linkOnly) {
        if (shareUrl.isEmpty) {
          throw StateError(
            'The server created the request but did not return its share link.',
          );
        }
        await Share.share('Pay my request on Azaman: $shareUrl');
      } else {
        await _showCreatedRequest(request, shareUrl);
      }
    } catch (error) {
      if (!mounted) return;
      final unresolved = _requestOperationUnresolved;
      if (!unresolved) _pendingLinkOnly = null;
      setState(() {
        _requestError = unresolved
            ? 'We could not confirm the result. Retry the same action before changing this request.'
            : error is StateError
            ? error.message
            : error is ApiException
            ? error.message
            : 'Could not create the request. Please try again.';
      });
    } finally {
      if (mounted) setState(() => _creatingRequest = false);
    }
  }

  Future<void> _showCreatedRequest(
    Map<String, dynamic> request,
    String shareUrl,
  ) async {
    final colors = ref.read(themeProvider).colors;
    final amount =
        request['amount']?.toString() ?? _amountValue?.toStringAsFixed(2) ?? '';
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colors.card,
        title: Text(
          'Request created',
          style: AzText.title.copyWith(color: colors.textPrimary),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'GH₵ $amount',
              style: AzText.titleXl.copyWith(color: colors.textPrimary),
            ),
            const SizedBox(height: AzSpace.sm),
            Text(
              'Your request exists independently of chat. You can share its '
              'dedicated link without creating a chat message.',
              style: AzText.body.copyWith(color: colors.textSecondary),
            ),
            if (shareUrl.isNotEmpty) ...[
              const SizedBox(height: AzSpace.md),
              SelectableText(
                shareUrl,
                style: AzText.body.copyWith(color: colors.accent),
              ),
            ],
          ],
        ),
        actions: [
          if (shareUrl.isNotEmpty)
            TextButton(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: shareUrl));
                Navigator.of(dialogContext).pop();
              },
              child: const Text('Copy link'),
            ),
          if (shareUrl.isNotEmpty)
            TextButton(
              onPressed: () {
                Share.share('Pay my request on Azaman: $shareUrl');
                Navigator.of(dialogContext).pop();
              },
              child: const Text('Share link'),
            ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider).user;
    final azamanId = user?.azamanId?.trim() ?? '';
    final progress = _tab == _ReceiveTab.fiat
        ? _requestProgress.value.clamp(0.0, 1.0).toDouble()
        : 0.0;
    // The sky tells you which mode you are in: lagoon while receiving,
    // blush once the Request composer has been drawn up (cross-faded).
    final mood = progress > 0.5 ? AzMoneyMood.request : AzMoneyMood.receive;
    final baseColors = ref.watch(themeProvider).colors;
    final colors = AzStageSkin.adapt(baseColors, mood);
    final armed = _reduceMotion ? 0.0 : _armedDepth;
    final scale = _reduceMotion ? 1.0 : 1.0 + 0.14 * progress + 0.045 * armed;
    final wobble = _reduceMotion
        ? 0.0
        : ActivityHandoffPhysics.wobbleFor(armed);

    return Scaffold(
      backgroundColor: baseColors.surface,
      // This surface holds no direct text input (the contact search lives
      // in its own modal sheet route with its own keyboard handling), so it
      // must NOT resize under the system keyboard: resizing would overflow
      // the resting composer geometry behind the sheet.
      resizeToAvoidBottomInset: false,
      body: AzMoneyStage(
        mood: mood,
        skyPhase: widget.skyPhaseForCaptures,
        child: SafeArea(
        bottom: false,
        child: PullDownDismissibleSurface(
          onDismiss: _closeSurface,
          canDismiss: () => !_requestOpen,
          onDismissRejected: () => _snapRequest(false),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Fiat | Crypto is the stage's context pill, between the
              // close and the payment-requests corner buttons.
              _ReceiveHeader(
                colors: colors,
                onClose: _closeSurface,
                onOpenRequests: () => context.push(AzRoutes.paymentRequests),
                center: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: colors.softSurface,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: colors.divider, width: 0.6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _ReceiveTabButton(
                        label: 'Fiat',
                        selected: _tab == _ReceiveTab.fiat,
                        colors: colors,
                        onTap: () => _selectTab(_ReceiveTab.fiat),
                      ),
                      _ReceiveTabButton(
                        label: 'Crypto',
                        selected: _tab == _ReceiveTab.crypto,
                        colors: colors,
                        onTap: () => _selectTab(_ReceiveTab.crypto),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              // The stage's quiet title, as on Send, Add money and Withdraw.
              Center(
                child: Text(
                  'Receive',
                  style: AzStageType.stageTitle(colors.textSecondary),
                ),
              ),
              const SizedBox(height: 6),
              Expanded(
                child: _tab == _ReceiveTab.crypto
                    ? const CryptoReceivePanel()
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          final top = ui.lerpDouble(
                            constraints.maxHeight - 58,
                            4,
                            progress,
                          )!;
                          final panelTop = 58.0 * progress;
                          final panelBottom = 68.0 * (1.0 - progress);

                          return Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Positioned.fill(
                                child: Padding(
                                  padding: EdgeInsets.fromLTRB(
                                    AzSpace.lg,
                                    panelTop,
                                    AzSpace.lg,
                                    panelBottom,
                                  ),
                                  child: Stack(
                                    children: [
                                      IgnorePointer(
                                        ignoring: progress > 0.15,
                                        child: Opacity(
                                          opacity: 1.0 - progress,
                                          child: _buildReceiveDetails(
                                            colors,
                                            azamanId,
                                          ),
                                        ),
                                      ),
                                      IgnorePointer(
                                        ignoring: progress < 0.85,
                                        child: Opacity(
                                          opacity: progress,
                                          child: _buildRequestComposer(
                                            colors,
                                            constraints.maxHeight,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              Positioned(
                                top: top,
                                left: 0,
                                right: 0,
                                child: Center(
                                  child: GestureDetector(
                                    key: const ValueKey(
                                      'receive-request-toggle',
                                    ),
                                    behavior: HitTestBehavior.opaque,
                                    onTap: _toggleRequest,
                                    onVerticalDragStart: _onRequestDragStart,
                                    onVerticalDragUpdate: _onRequestDragUpdate,
                                    onVerticalDragEnd: _onRequestDragEnd,
                                    child: Transform.rotate(
                                      angle: wobble,
                                      child: Transform.scale(
                                        scale: scale,
                                        child: _RequestBubble(
                                          colors: colors,
                                          progress: progress,
                                          selected: _requestOpen,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
        ),
      ),
    );
  }

  Widget _buildReceiveDetails(AzamanColors colors, String azamanId) {
    final idAvailable = azamanId.isNotEmpty;
    final user = ref.watch(authProvider).user;
    final handle = user?.username.trim() ?? '';
    // The one card a member shows: who they are, the code, the number.
    // Squircle, two tones only: the white tile is the QR's own paper.
    return SingleChildScrollView(
      padding: EdgeInsets.only(
        top: AzSpace.md,
        bottom: AzSpace.md + MediaQuery.of(context).padding.bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          AzSquircleAvatar(
            name: handle.isEmpty ? 'You' : handle,
            url: user?.profilePictureUrl,
            size: 72,
          ),
          const SizedBox(height: 10),
          Text(
            handle.isEmpty ? 'Your Azaman ID' : '@$handle',
            key: const ValueKey('receive-handle'),
            style: AzText.title.copyWith(color: colors.textPrimary),
          ),
          const SizedBox(height: 2),
          Text(
            'Show this code to get paid',
            style: AzText.bodyS.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: AzSpace.lg),
          Container(
            key: const ValueKey('receive-qr-tile'),
            width: 220,
            height: 220,
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              color: Colors.white,
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(56),
                side: BorderSide(color: colors.divider, width: 0.6),
              ),
            ),
            child: idAvailable
                ? QrImageView(
                    data: azamanId,
                    version: QrVersions.auto,
                    size: 176,
                    padding: EdgeInsets.zero,
                    eyeStyle: const QrEyeStyle(
                      eyeShape: QrEyeShape.square,
                      color: Colors.black,
                    ),
                    dataModuleStyle: const QrDataModuleStyle(
                      dataModuleShape: QrDataModuleShape.square,
                      color: Colors.black,
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.all(AzSpace.lg),
                    child: Text(
                      'Your Azaman ID is not available yet.',
                      style: AzText.body.copyWith(color: Colors.black54),
                      textAlign: TextAlign.center,
                    ),
                  ),
          ),
          const SizedBox(height: AzSpace.md),
          SelectableText(
            idAvailable ? azamanId : '—',
            style: AzText.title.copyWith(
              color: colors.textPrimary,
              fontFeatures: AzText.tabular,
            ),
          ),
          const SizedBox(height: AzSpace.md),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _ReceiveAction(
                key: const ValueKey('receive-copy'),
                icon: HugeIconsStroke.copy01,
                label: 'Copy ID',
                colors: colors,
                onTap: idAvailable ? () => _copyAzamanId(azamanId) : null,
              ),
              const SizedBox(width: AzSpace.md),
              _ReceiveAction(
                key: const ValueKey('receive-share'),
                icon: HugeIconsStroke.share01,
                label: 'Share',
                colors: colors,
                onTap: idAvailable
                    ? () => Share.share('Pay me on Azaman: $azamanId')
                    : null,
              ),
            ],
          ),
          const SizedBox(height: AzSpace.md),
          Text(
            'For a set amount, use Request below.',
            style: AzText.bodyS.copyWith(color: colors.textTertiary),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildRequestComposer(AzamanColors colors, double availableHeight) {
    final compact = availableHeight < 680;
    final amountDisplay = AmountInput.display(_amountRaw);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AzSpace.md),
        Text(
          'Request money',
          style: AzText.titleXl.copyWith(color: colors.textPrimary),
        ),
        const SizedBox(height: 4),
        Text(
          'Choose an amount and who should receive the request.',
          style: AzText.bodyS.copyWith(color: colors.textSecondary),
        ),
        const SizedBox(height: AzSpace.sm),
        Center(
          child: OdometerNumber(
            value: 'GH₵ $amountDisplay',
            style: AzText.display.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w800,
            ),
            textAlign: TextAlign.center,
            semanticsLabel: 'Request amount, Ghanaian cedis $amountDisplay',
          ),
        ),
        const SizedBox(height: AzSpace.sm),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: AzSpace.sm,
          runSpacing: 4,
          children: [
            for (final amount in const [10, 20, 50, 100])
              ActionChip(
                label: Text('GH₵ $amount'),
                onPressed: (_creatingRequest || _requestOperationUnresolved)
                    ? null
                    : () => _setAmount(amount.toString()),
                visualDensity: VisualDensity.compact,
                // Glass pills on the stage (M3 chips ignore a plain
                // backgroundColor once enabled, so the colour is pinned).
                color: WidgetStatePropertyAll(colors.softSurface),
                shape: const StadiumBorder(),
                side: BorderSide(color: colors.divider, width: 0.6),
                labelStyle: AzText.bodyS.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
          ],
        ),
        const SizedBox(height: AzSpace.xs),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: AmountKeypad(
            onKey: _onAmountKey,
            enabled: !_creatingRequest && !_requestOperationUnresolved,
            rowHeight: compact ? 34 : 40,
          ),
        ),
        const SizedBox(height: AzSpace.xs),
        Text(
          'Request from',
          style: AzText.body.copyWith(
            color: colors.textPrimary,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 6),
        _ContactSelectorRow(
          key: const ValueKey('receive-request-contact-row'),
          name: _selectedRecipient == null
              ? ''
              : _recipientName(_selectedRecipient!),
          username: _selectedRecipient == null
              ? null
              : _recipientUser(_selectedRecipient!)['username']?.toString(),
          enabled: !_requestOperationUnresolved && !_creatingRequest,
          onChoose: _chooseRecipient,
          onClear: _requestOperationUnresolved || _creatingRequest
              ? null
              : () => setState(() {
                  _selectedRecipient = null;
                  _lastCreatedRequest = null;
                  _lastCreatedFingerprint = null;
                }),
          colors: colors,
        ),
        if (_requestError != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              _requestError!,
              style: AzText.bodyS.copyWith(color: colors.danger),
            ),
          ),
        const Spacer(),
        Padding(
          padding: EdgeInsets.fromLTRB(
            0,
            AzSpace.sm,
            0,
            12 + MediaQuery.of(context).padding.bottom,
          ),
          child: Row(
            children: [
              Expanded(
                child: _RequestActionButton(
                  key: const ValueKey('receive-request-submit'),
                  label: _creatingRequest ? 'Creating…' : 'Request',
                  primary: true,
                  enabled:
                      !_creatingRequest &&
                      _amountValue != null &&
                      _selectedRecipient != null &&
                      (!_requestOperationUnresolved ||
                          _pendingLinkOnly == false),
                  onTap: () => _submitRequest(linkOnly: false),
                  colors: colors,
                ),
              ),
              const SizedBox(width: AzSpace.sm),
              Expanded(
                child: _RequestActionButton(
                  key: const ValueKey('receive-request-link'),
                  label: 'Open request link',
                  primary: false,
                  enabled:
                      !_creatingRequest &&
                      _amountValue != null &&
                      (!_requestOperationUnresolved ||
                          _pendingLinkOnly == true),
                  onTap: () => _submitRequest(linkOnly: true),
                  colors: colors,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ReceiveHeader extends StatelessWidget {
  const _ReceiveHeader({
    required this.colors,
    required this.onClose,
    required this.onOpenRequests,
    required this.center,
  });

  final AzamanColors colors;
  final VoidCallback onClose;
  final VoidCallback onOpenRequests;
  final Widget center;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        children: [
          AzStageRoundButton(
            icon: HugeIconsStroke.cancel01,
            onTap: onClose,
            semanticsLabel: 'Close Receive',
          ),
          const SizedBox(width: 10),
          Expanded(child: Center(child: center)),
          const SizedBox(width: 10),
          Tooltip(
            message: 'Payment requests',
            child: AzStageRoundButton(
              icon: HugeIconsStroke.invoice01,
              onTap: onOpenRequests,
              semanticsLabel: 'Payment requests',
            ),
          ),
        ],
      ),
    );
  }
}

class _ReceiveTabButton extends StatelessWidget {
  const _ReceiveTabButton({
    required this.label,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final AzamanColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // A segment of the glass pill: the chosen rail is filled with the
    // sky's ink.
    return Semantics(
      button: true,
      selected: selected,
      label: '$label receive tab',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: MotionTokens.control,
          curve: MotionTokens.enter,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
          decoration: BoxDecoration(
            color: selected ? colors.accent : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: AzText.body.copyWith(
              color: selected ? colors.onAccent : colors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

class _RequestBubble extends StatelessWidget {
  const _RequestBubble({
    required this.colors,
    required this.progress,
    required this.selected,
  });

  final AzamanColors colors;
  final double progress;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final active = progress.clamp(0.0, 1.0).toDouble();
    final idleSurface = colors.softSurface;
    // Active = the sky's ink (the stage's one solid accent), never a
    // fixed green that clashes with the blush Request sky.
    final activeSurface = colors.accent;
    final idleInk = colors.textTertiary;
    final activeInk = colors.onAccent;

    return Semantics(
      button: true,
      selected: selected,
      label: selected
          ? 'Request section, selected. Tap to return to Receive.'
          : 'Open Request section',
      // The visible "Request" face text is redundant with the label —
      // without this they merge and screen readers announce both.
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AzSpace.xl,
          vertical: AzSpace.sm,
        ),
        decoration: BoxDecoration(
          color: Color.lerp(idleSurface, activeSurface, active),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: Color.lerp(colors.border, activeSurface, active)!,
          ),
        ),
        child: Text(
          'Request',
          style: AzText.body.copyWith(
            color: Color.lerp(idleInk, activeInk, active),
            fontWeight: FontWeight.w800,
            letterSpacing: 0.1,
          ),
        ),
      ),
    );
  }
}

class _RequestActionButton extends StatelessWidget {
  const _RequestActionButton({
    super.key,
    required this.label,
    required this.primary,
    required this.enabled,
    required this.onTap,
    required this.colors,
  });

  final String label;
  final bool primary;
  final bool enabled;
  final VoidCallback onTap;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    final bg = primary ? colors.accent : colors.card;
    final fg = primary ? colors.onAccent : colors.textPrimary;
    return Semantics(
      button: true,
      enabled: enabled,
      child: GestureDetector(
        onTap: enabled ? onTap : null,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: MotionTokens.control,
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: enabled ? bg : colors.softSurface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: primary ? Colors.transparent : colors.border,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AzText.body.copyWith(
              color: enabled ? fg : colors.textTertiary,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact resting-state row for the selected (or not-yet-chosen) contact.
/// It replaces the old always-visible inline contact list: the full list
/// only appears inside the searchable picker sheet, keeping the composer
/// clear of permanent scroll content and timer/controller state.
class _ContactSelectorRow extends StatelessWidget {
  const _ContactSelectorRow({
    super.key,
    required this.name,
    required this.username,
    required this.enabled,
    required this.onChoose,
    required this.onClear,
    required this.colors,
  });

  final String name;
  final String? username;
  final bool enabled;
  final VoidCallback onChoose;
  final VoidCallback? onClear;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    final selected = name.isNotEmpty;
    return Semantics(
      button: true,
      label: selected
          ? 'Selected contact $name. Tap to change.'
          : 'Choose a contact to request money from',
      child: Material(
        color: colors.card,
        borderRadius: BorderRadius.circular(28),
        child: InkWell(
          borderRadius: BorderRadius.circular(28),
          onTap: enabled ? onChoose : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AzSpace.md,
              vertical: 10,
            ),
            child: Row(
              children: [
                selected
                    ? AzSquircleAvatar(name: name, size: 36)
                    : Container(
                        width: 36,
                        height: 36,
                        decoration: ShapeDecoration(
                          color: colors.softSurface,
                          shape: ContinuousRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                        child: Icon(
                          HugeIconsStroke.userAdd01,
                          size: 18,
                          color: colors.textTertiary,
                        ),
                      ),
                const SizedBox(width: AzSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        selected ? name : 'Choose contact',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AzText.body.copyWith(
                          color: enabled
                              ? colors.textPrimary
                              : colors.textTertiary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (selected && username != null && username!.isNotEmpty)
                        Text(
                          '@$username',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AzText.bodyS.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: AzSpace.sm),
                if (selected && onClear != null)
                  Semantics(
                    button: true,
                    label: 'Clear selected contact',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onClear,
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(
                          HugeIconsStroke.cancelCircle,
                          size: 20,
                          color: colors.textTertiary,
                        ),
                      ),
                    ),
                  )
                else
                  Icon(
                    HugeIconsStroke.arrowRight01,
                    color: enabled ? colors.textTertiary : colors.border,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Searchable single-choice contact picker (modal bottom sheet).
///
/// State owned here: the search TextField's controller is created and
/// disposed with this sheet — no timers, no perpetual animation
/// controllers. Exactly one selection: tapping a row pops the sheet with
/// the chosen contact.
class _ContactPickerSheet extends ConsumerStatefulWidget {
  const _ContactPickerSheet({required this.colors});

  final AzamanColors colors;

  @override
  ConsumerState<_ContactPickerSheet> createState() =>
      _ContactPickerSheetState();
}

class _ContactPickerSheetState extends ConsumerState<_ContactPickerSheet> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _onQueryChanged(String query) async {
    if (query.trim().length >= 2) {
      await ref.read(friendProvider).searchUsers(query.trim());
    } else {
      ref.read(friendProvider).clearSearch();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final contacts = ref.watch(friendProvider);
    final query = _searchController.text.trim();
    final searching = query.length >= 2;
    final results = searching ? contacts.searchResults : contacts.friends;

    // The keyboard lift: the sheet pads itself above the system keyboard
    // and its content budget shrinks by the same amount, so results stay
    // reachable and nothing overflows under the lifted geometry.
    final viewInsets = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: viewInsets),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: (MediaQuery.of(context).size.height - viewInsets) * 0.85,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AzSpace.lg,
                AzSpace.lg,
                AzSpace.lg,
                AzSpace.sm,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Choose contact',
                    style: AzText.title.copyWith(color: colors.textPrimary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Pick exactly one Azaman contact for this request.',
                    style: AzText.bodyS.copyWith(color: colors.textSecondary),
                  ),
                  const SizedBox(height: AzSpace.sm),
                  TextField(
                    key: const ValueKey('contact-picker-search'),
                    controller: _searchController,
                    autofocus: true,
                    onChanged: _onQueryChanged,
                    style: AzText.body.copyWith(color: colors.textPrimary),
                    decoration: InputDecoration(
                      hintText: 'Search name or username',
                      hintStyle: AzText.body.copyWith(
                        color: colors.textTertiary,
                      ),
                      prefixIcon: Icon(
                        Icons.search,
                        color: colors.textTertiary,
                      ),
                      filled: true,
                      fillColor: colors.softSurface,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: colors.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: colors.border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(
                          color: colors.accent,
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: _buildResults(
                context,
                colors,
                contacts,
                searching,
                results,
              ),
            ),
            SizedBox(
              height: AzSpace.md + MediaQuery.of(context).padding.bottom,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildResults(
    BuildContext context,
    AzamanColors colors,
    FriendProvider contacts,
    bool searching,
    List<Map<String, dynamic>> results,
  ) {
    if (searching && contacts.isLoading) {
      return _sheetMessage(colors, Icons.search, 'Searching contacts…');
    }
    if (searching && contacts.searchError != null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _sheetMessage(colors, Icons.cloud_off_rounded, contacts.searchError!),
          TextButton(
            onPressed: () => _onQueryChanged(_searchController.text),
            child: const Text('Try again'),
          ),
        ],
      );
    }
    if (results.isEmpty) {
      return _sheetMessage(
        colors,
        Icons.person_off_rounded,
        searching
            ? 'No matching Azaman users found.'
            : contacts.isLoading
            ? 'Loading your contacts…'
            : 'Your Azaman contacts will appear here. '
                  'Search by name or username to find anyone on Azaman.',
      );
    }
    return ListView.separated(
      key: const ValueKey('contact-picker-results'),
      shrinkWrap: true,
      padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
      itemCount: results.length,
      separatorBuilder: (_, _) => Divider(height: 1, color: colors.border),
      itemBuilder: (context, index) {
        final recipient = results[index];
        final person = recipient['friend'] ?? recipient['user'];
        final row = person is Map
            ? Map<String, dynamic>.from(person)
            : recipient;
        final displayName =
            (row['displayName'] ??
                    row['username'] ??
                    row['name'] ??
                    recipient['friendUsername'] ??
                    '')
                .toString();
        final name = displayName.trim().isNotEmpty
            ? displayName
            : 'Azaman contact';
        final username = row['username']?.toString();
        return ListTile(
          dense: true,
          leading: CircleAvatar(
            radius: 17,
            backgroundColor: colors.softSurface,
            child: Text(
              name.isNotEmpty ? name[0].toUpperCase() : '?',
              style: AzText.bodyS.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          title: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AzText.body.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: username == null || username.isEmpty
              ? null
              : Text(
                  '@$username',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AzText.bodyS.copyWith(color: colors.textSecondary),
                ),
          onTap: () {
            AzamanHaptics.toggle();
            Navigator.of(context).pop(recipient);
          },
        );
      },
    );
  }

  Widget _sheetMessage(AzamanColors colors, IconData icon, String message) {
    return Padding(
      padding: const EdgeInsets.all(AzSpace.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: colors.textTertiary, size: 36),
          const SizedBox(height: AzSpace.sm),
          Text(
            message,
            textAlign: TextAlign.center,
            style: AzText.bodyS.copyWith(color: colors.textTertiary),
          ),
        ],
      ),
    );
  }
}

/// A quiet two-part action under the code: an icon in a squircle and a word.
class _ReceiveAction extends StatelessWidget {
  const _ReceiveAction({
    super.key,
    required this.icon,
    required this.label,
    required this.colors,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final AzamanColors colors;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          decoration: ShapeDecoration(
            color: colors.softSurface,
            shape: ContinuousRectangleBorder(
              borderRadius: BorderRadius.circular(28),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 18,
                color: enabled ? colors.textPrimary : colors.textTertiary,
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: AzText.body.copyWith(
                  color: enabled ? colors.textPrimary : colors.textTertiary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
