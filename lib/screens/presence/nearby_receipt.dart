part of 'presence_sheet.dart';

/// Only a shopper tapping Check this till starts a new manual check here.
/// Neither opening a nearby listing nor receiving the result shares digits.
Future<void> checkNearbyTill(
  BuildContext context,
  WidgetRef ref,
  NearbyTill till,
) {
  if (!ref.read(presenceVisibleProvider) ||
      ref.read(tillMemberProvider) == null) {
    return Future.value();
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: (_) => PresenceSheet(nearbyTill: till),
  );
}

/// A separate, one-sale choice. Discovery consent and venue sharing never
/// enable this. Reopening the sheet reads the existing choice from the server.
class _NearbyReceipt extends ConsumerStatefulWidget {
  const _NearbyReceipt({
    super.key,
    required this.member,
    required this.session,
    required this.tone,
    required this.onReview,
  });

  final String member;
  final PresenceSession session;
  final _SheetTone tone;
  final ValueChanged<String> onReview;

  @override
  ConsumerState<_NearbyReceipt> createState() => _NearbyReceiptState();
}

class _NearbyReceiptState extends ConsumerState<_NearbyReceipt>
    with WidgetsBindingObserver {
  NearbyReceipt? _offer;
  bool _known = false;
  bool _busy = false;
  bool _failed = false;
  bool _unavailable = false;
  bool _away = false;
  bool _readAfterResume = false;
  Timer? _sessionEnd;
  Timer? _offerEnd;
  Timer? _poll;

  bool get _current =>
      mounted &&
      !_unavailable &&
      widget.session.expiresAt!.isAfter(DateTime.now()) &&
      ref.read(presenceVisibleProvider) &&
      ref.read(tillMemberProvider) == widget.member &&
      identical(
        ref.read(presenceSessionControllerProvider.notifier).session,
        widget.session,
      );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!_current) {
      _unavailable = true;
      return;
    }
    _sessionEnd = Timer(
      widget.session.expiresAt!.difference(DateTime.now()),
      _hide,
    );
    unawaited(_sync());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      if (!_away) setState(() => _away = true);
      return;
    }
    setState(() => _away = false);
    if (!_current) {
      _hide();
      return;
    }
    _readAfterResume = false;
    if (_busy) {
      // A stop may still be reaching the server. Read once after it settles.
      _readAfterResume = true;
    } else {
      unawaited(_sync());
    }
    unawaited(ref.read(tillNowProvider.notifier).refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sessionEnd?.cancel();
    _offerEnd?.cancel();
    _poll?.cancel();
    super.dispose();
  }

  void _hide() {
    _offerEnd?.cancel();
    _poll?.cancel();
    if (mounted) {
      setState(() {
        _unavailable = true;
        _offer = null;
      });
    }
  }

  Future<void> _sync({bool? enabled}) async {
    if (!_current || _busy || _away) return;
    setState(() => _busy = true);
    try {
      final offer = await ref
          .read(tillPhoneApiProvider)
          .nearby(widget.session.id, enabled: enabled);
      if (!_current) return;
      _offerEnd?.cancel();
      _poll?.cancel();
      setState(() {
        _offer = offer;
        _failed = false;
        _known = true;
      });
      if (offer != null) {
        _offerEnd = Timer(offer.expiresAt.difference(DateTime.now()), () {
          if (mounted) setState(() => _offer = null);
        });
        // The same socket delivers incoming requests to Bills. If it drops,
        // recover via the existing shopper read only while this offer is shown.
        _poll = Timer.periodic(const Duration(seconds: 5), (timer) {
          if (!_current || _offer == null) {
            timer.cancel();
            return;
          }
          if (WidgetsBinding.instance.lifecycleState ==
                  AppLifecycleState.resumed &&
              ModalRoute.isCurrentOf(context) == true &&
              !ref.read(socketServiceProvider).isConnected) {
            unawaited(ref.read(tillNowProvider.notifier).refresh());
          }
        });
      }
      if (enabled != null) {
        unawaited(ref.read(tillNowProvider.notifier).refresh());
      }
    } catch (error) {
      if (!_current) return;
      if (error is ApiException && error.code == 'NEARBY_UNAVAILABLE') {
        _hide();
        return;
      }
      // The request may have arrived even if its answer did not. Never
      // announce a result or repeat the write without the member asking.
      setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
      if (_readAfterResume && !_away && _current) {
        _readAfterResume = false;
        unawaited(_sync());
      }
    }
  }

  TillBasket? _request(TillNow now) => now.baskets
      .where(
        (b) =>
            b.connectedBy == 'PRESENCE' &&
            b.shop.id == widget.session.businessId &&
            b.locationId == widget.session.locationId &&
            b.open &&
            (b.expiresAt?.isAfter(DateTime.now()) ?? true),
      )
      .firstOrNull;

  @override
  Widget build(BuildContext context) {
    if (_away || !_current) return const SizedBox.shrink();
    final basket = _request(ref.watch(tillNowProvider));
    final offer = _offer;
    final live = basket?.stage == BasketStage.live;
    final rows = <Widget>[
      if (basket != null)
        _Row(
          key: const ValueKey('nearby-review'),
          tone: widget.tone,
          icon: HugeIconsStroke.shoppingBasket01,
          label: live ? 'View your basket' : 'Review the till’s request',
          detail: live
              ? 'Choose Not mine to disconnect.'
              : 'Confirm only if this is your checkout.',
          onTap: () {
            if (_current &&
                _request(ref.read(tillNowProvider))?.id == basket.id) {
              widget.onReview(basket.id);
            }
          },
        ),
      if (!live && _failed)
        _Row(
          key: const ValueKey('nearby-retry'),
          tone: widget.tone,
          icon: HugeIconsStroke.refresh,
          label: 'Check receipt sharing again',
          detail: 'We couldn’t confirm whether sharing is on.',
          onTap: _busy ? null : () => _sync(),
        ),
      if (!live && offer != null)
        _Row(
          key: const ValueKey('nearby-stop'),
          tone: widget.tone,
          icon: HugeIconsStroke.cancel01,
          label: 'Stop sharing for this receipt',
          detail: _failed || _busy
              ? 'Check sharing before giving the cashier your digits.'
              : 'Tell the cashier these four digits · ${offer.lastFour}. Confirm the request here.',
          onTap: _busy ? null : () => _sync(enabled: false),
        )
      else if (!live && _known && !_failed && basket == null)
        _Row(
          key: const ValueKey('nearby-enable'),
          tone: widget.tone,
          icon: HugeIconsStroke.invoice01,
          label: 'Receive my receipt here',
          detail:
              'Let this till find you by the last four digits of your Azaman ID for up to five minutes. You still approve the request.',
          onTap: _busy ? null : () => _sync(enabled: true),
        ),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: _Group(tone: widget.tone, children: rows),
    );
  }
}
