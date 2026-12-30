// lib/till_phone/till_phone_page.dart
// =============================================================================
// AT A TILL, ON THE CUSTOMER'S OWN PHONE. One page and one sheet of paper from
// the first moment to the last (owner, 25 Dec 2026):
//
//   the code    they show it; showing it is their yes to this one basket
//   asked       a shop used their number or nearby invitation to ask
//   the basket  what the cashier rings up, as it is rung up
//   the receipt the same paper, stamped, and kept
//
// Benchmarks: WeChat Pay and Alipay (a short-lived code the shop scans), Amazon
// Go and Square (the receipt is there without asking). None of them shows the
// basket while it is being rung up.
//
// Nothing is paid here, and nothing is called paid before the server says so.
// With no line to the server the page says that this is what it last saw.
// =============================================================================

import 'package:azaman/widgets/two_tone/tone_tide.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_kit/step_kit.dart' show say;
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/az_sound.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/theme/nav_band_clearance.dart';
import 'package:azaman/till_phone/till_paper.dart';
import 'package:azaman/till_phone/till_phone_data.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/az_logo_mark.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/marketplace/testing_tag.dart';
import 'package:azaman/widgets/paper/az_paper.dart';
import 'package:azaman/widgets/paper/az_paper_page.dart';
import 'package:azaman/widgets/receipt/az_receipt_card.dart';
import 'package:azaman/widgets/receipt/az_receipt_share.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class TillPhonePage extends ConsumerStatefulWidget {
  /// Opens on their code.
  const TillPhonePage({super.key})
    : basketId = null,
      orderId = null,
      token = null;

  /// Opens on one basket: a notice, or "Happening now".
  const TillPhonePage.basket(String this.basketId, {super.key})
    : orderId = null,
      token = null;

  /// Opens on a receipt they keep.
  const TillPhonePage.receipt(String this.orderId, {super.key})
    : basketId = null,
      token = null;

  /// Opens on the receipt behind a scanned or shared link.
  const TillPhonePage.link(String this.token, {super.key})
    : basketId = null,
      orderId = null;

  final String? basketId;
  final String? orderId;
  final String? token;

  @override
  ConsumerState<TillPhonePage> createState() => _TillPhonePageState();
}

class _TillPhonePageState extends ConsumerState<TillPhonePage> {
  bool _withdrawn = false;

  @override
  void initState() {
    super.initState();
    // This page may stay mounted under another route. Remove the entire
    // listener and timer owner when the signed-in shopper changes.
    ref.listenManual(tillMemberProvider, (_, _) {
      if (mounted && !_withdrawn) setState(() => _withdrawn = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_withdrawn) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('Open your bills again.')),
      );
    }
    return _TillSession(
      key: ValueKey((widget.basketId, widget.orderId, widget.token)),
      page: widget,
    );
  }
}

class _TillSession extends ConsumerStatefulWidget {
  const _TillSession({super.key, required this.page});
  final TillPhonePage page;
  String? get basketId => page.basketId;
  String? get orderId => page.orderId;
  String? get token => page.token;

  @override
  ConsumerState<_TillSession> createState() => _TillSessionState();
}

class _TillSessionState extends ConsumerState<_TillSession>
    with WidgetsBindingObserver {
  static const _look = Duration(seconds: 4);

  /// The least wait before asking whether a basket's time is up.
  static const _leastWait = Duration(seconds: 5);

  late final TillPhoneApi _api = ref.read(tillPhoneApiProvider);
  late final SocketService _live = ref.read(socketServiceProvider);
  final _lines = <StreamSubscription<void>>[];

  ShoppingCode? _code;
  TillBasket? _basket;
  TillReceipt? _receipt;

  /// They were watching when it was paid.
  bool _justPaid = false;

  /// What is shown may be old: the server could not be asked.
  bool _behind = false;

  /// Why the page went back to the code.
  String? _why;
  Object? _fault;
  bool _busy = false;
  bool _asking = false;
  bool _reading = false;

  /// Every second while the code is on the paper; else now and then.
  Timer? _tick;
  Timer? _ends;
  DateTime _lastLook = DateTime.now();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _live
      ..onTillBasketChanged(_saidBasket)
      ..onTillReceiptChanged(_saidReceipt);
    _lines
      ..add(_live.connections.listen((_) => _readAgain()))
      ..add(_live.losses.listen((_) => _readAgain()));
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _second());
    unawaited(_open());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _live
      ..removeTillBasketListener(_saidBasket)
      ..removeTillReceiptListener(_saidReceipt);
    for (final line in _lines) {
      line.cancel();
    }
    _tick?.cancel();
    _ends?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _readAgain();
  }

  bool get _onCode =>
      _receipt == null &&
      _basket == null &&
      (_why != null ||
          (widget.basketId == null &&
              widget.orderId == null &&
              widget.token == null));

  Future<void> _open() async {
    if (_onCode) return _newCode();
    await _try(() async {
      if (widget.basketId case final id?) {
        final basket = await _api.basket(id);
        if (!mounted) return;
        if (basket.id != id) throw const FormatException('Unexpected basket.');
        _take(basket);
      } else if (widget.orderId case final id?) {
        _show(await _api.receipt(id));
      } else {
        _show(await _api.behind(widget.token!));
      }
    });
  }

  /// One question at a time; what goes wrong is said on the page.
  Future<void> _try(Future<void> Function() what) async {
    if (_reading) return;
    _reading = true;
    if (_fault != null) setState(() => _fault = null);
    try {
      await what();
    } catch (e) {
      if (mounted) setState(() => _fault = e);
    } finally {
      _reading = false;
    }
  }

  Future<void> _newCode() async {
    if (_asking) return;
    _asking = true;
    try {
      final code = await _api.newCode();
      if (mounted) {
        setState(() {
          _code = code;
          _fault = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _code = null;
          _fault = e;
        });
      }
    } finally {
      _asking = false;
    }
  }

  void _second() {
    if (!mounted) return;
    final code = _code;
    if (_onCode && code != null) {
      // Numbers that ran out are never shown.
      if (DateTime.now().isAfter(code.until)) unawaited(_newCode());
      setState(() {});
    }
    // The live line is down: ask.
    if (!_live.isConnected &&
        _receipt == null &&
        DateTime.now().difference(_lastLook) >= _look) {
      _readAgain();
    }
  }

  void _readAgain() {
    _lastLook = DateTime.now();
    unawaited(_readNow());
  }

  Future<void> _readNow() async {
    try {
      if (_receipt case final shown?) {
        if (shown.kept && widget.token == null) {
          final said = await _api.receipt(shown.orderId);
          if (mounted) setState(() => _receipt = said);
        }
      } else if (_basket case final open?) {
        final said = await _api.basket(open.id);
        if (mounted) _take(said);
      } else if (_onCode) {
        // Somebody scanned it while the line was down.
        final now = await _api.now();
        if (!mounted || !_onCode) return;
        final mine = now.baskets.firstOrNull;
        if (mine != null) _take(mine);
      } else {
        await _open();
      }
      if (mounted && _behind) setState(() => _behind = false);
    } on ApiException catch (e) {
      if (!mounted) return;
      // It is gone, not out of reach.
      if (e.statusCode == 404 && _basket != null) return _back(_closedByTime);
      setState(() => _behind = true);
    } catch (_) {
      if (mounted) setState(() => _behind = true);
    }
  }

  void _saidBasket(Map<String, dynamic> payload) {
    final said = TillBasket.read(payload['basket']);
    if (said == null || !mounted || _receipt != null) return;
    final held = _basket;
    if (held == null ? !(_onCode && said.open) : held.id != said.id) return;
    _take(said);
  }

  void _saidReceipt(Map<String, dynamic> payload) {
    if (_receipt != null && '${payload['orderId']}' == _receipt!.orderId) {
      _readAgain();
    }
  }

  static const _closedByTime =
      'That basket was open for too long, so it closed.';

  void _take(TillBasket said) {
    final held = _basket;
    if (held != null && !held.gives(said)) return;
    switch (said.stage) {
      case BasketStage.closed:
        return _back(switch (said.closedBy) {
          'CUSTOMER' => 'The shop no longer sees you. They sell as to anybody.',
          'SHOP' => 'The till closed that basket.',
          _ => _closedByTime,
        });
      case BasketStage.done:
        _ends?.cancel();
        setState(() {
          _basket = said;
          _behind = false;
        });
        unawaited(_paid(said, watched: held != null));
      case BasketStage.asking || BasketStage.live:
        final more = held != null && said.count > held.count;
        setState(() {
          _basket = said;
          _why = null;
          _fault = null;
          _behind = false;
        });
        if (held == null || more) AzamanHaptics.selection();
        _watchTheEnd(said);
    }
  }

  void _watchTheEnd(TillBasket open) {
    _ends?.cancel();
    final at = open.expiresAt;
    if (at == null) return;
    final wait = at.difference(DateTime.now()) + const Duration(seconds: 1);
    _ends = Timer(wait < _leastWait ? _leastWait : wait, _readAgain);
  }

  Future<void> _paid(TillBasket done, {required bool watched}) async {
    final id = done.orderId;
    if (id == null) return;
    await _try(() async {
      final receipt = await _api.receipt(id);
      if (!mounted) return;
      if (watched) {
        AzamanHaptics.commit();
        unawaited(AzSound.success());
      }
      _justPaid = watched;
      _show(receipt);
    });
    // It is paid whether or not the receipt could be read just now.
    if (mounted && _receipt == null) _ends = Timer(_look, _readAgain);
  }

  void _show(TillReceipt receipt) {
    if (mounted) setState(() => _receipt = receipt);
  }

  /// The basket is over without a sale to them. Back to the code, and why.
  void _back(String why) {
    _ends?.cancel();
    setState(() {
      _basket = null;
      _code = null;
      _why = why;
      _behind = false;
    });
    unawaited(_newCode());
  }

  Future<void> _answer(Future<TillBasket> Function(String id) what) async {
    final id = _basket?.id;
    if (id == null || _busy) return;
    setState(() => _busy = true);
    try {
      final said = await what(id);
      if (!mounted) return;
      AzamanHaptics.confirm();
      _take(said);
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      say(context, plainError(e), problem: true);
      _readAgain();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _keep() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final mine = await _api.keep(widget.token!);
      if (!mounted) return;
      AzamanHaptics.confirm();
      setState(() => _receipt = mine);
      say(context, 'It is with your receipts now.');
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      say(context, plainError(e), problem: true);
      unawaited(_try(() async => _show(await _api.behind(widget.token!))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _share() async {
    final receipt = _receipt;
    if (receipt == null || _busy) return;
    setState(() => _busy = true);
    final sent = await AzReceiptShare.sharePicture(
      context,
      SharedTillReceipt(receipt: receipt),
      reference: receipt.number,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (!sent) {
      say(context, 'The receipt could not be shared.', problem: true);
    }
  }

  Future<void> _putAway() async {
    final receipt = _receipt;
    if (receipt == null || _busy) return;
    final sure = await AzamanConfirmSheet.show(
      context,
      title: 'Take it off your receipts?',
      message:
          'You will not find it here again. The shop keeps its own record.',
      confirmLabel: 'Take it off',
      cancelLabel: 'Keep it',
      confirmKey: const ValueKey('till-receipt-away-yes'),
    );
    if (sure != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await _api.putAway(receipt.orderId);
      if (!mounted) return;
      _done();
    } catch (e) {
      if (mounted) say(context, plainError(e), problem: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _done() => context.canPop() ? context.pop() : context.go(AzRoutes.shell);

  // ── What it looks like ─────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeProvider);
    final tone = AzTwoTone.of(theme);
    final tier = azTierOf(context, ref);
    final dark = tone.upper.isDark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          .copyWith(statusBarColor: Colors.transparent),
      child: AzTwoToneScope(
        tone: tone,
        child: Scaffold(
          backgroundColor: tone.lowerFill,
          body: Stack(
            children: [
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 300 + MediaQuery.paddingOf(context).top,
                child: _Upper(tone: tone),
              ),
              // The gradient starts blending at 58% of its own height.
              // Keep its midpoint registered to the status bar inset.
              Positioned.fill(
                child: ToneTide(
                  upper: tone.upperFill,
                  lower: tone.lowerFill,
                  anchor: true,
                  fromTop: (300 + MediaQuery.paddingOf(context).top) * .79,
                ),
              ),
              SafeArea(
                bottom: false,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: Column(
                      children: [
                        TideArrival(child: _head(tone, tier)),
                        Expanded(
                          child: LayoutBuilder(
                            builder: (context, box) => SingleChildScrollView(
                              key: const ValueKey('till-phone-scroll'),
                              padding: const EdgeInsets.fromLTRB(18, 8, 18, 8),
                              child: Column(
                                children: [
                                  TillSlot(
                                    dark: dark,
                                    tier: tier,
                                    child: _paper(tone, tier, box.maxHeight),
                                  ),
                                  _under(tone),
                                ],
                              ),
                            ),
                          ),
                        ),
                        _foot(tone),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _head(AzTwoTone tone, AzTier tier) {
    final c = tone.upper;
    final shop = _receipt?.shop ?? _basket?.shop;
    final branch = _receipt?.branch ?? _basket?.branch;
    final word = _receipt != null
        ? (_receipt!.shop.testing
              ? null
              : _receipt!.takenBack
              ? 'Taken back'
              : 'Paid')
        : _basket == null || _basket!.stage == BasketStage.asking
        ? null
        : _basket!.stage == BasketStage.done
        ? (_basket!.shop.testing ? null : 'Paid')
        : _behind
        ? 'Waiting'
        : 'Live';
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 18, 6),
      child: Row(
        children: [
          AzFrameIconButton(
            key: const ValueKey('till-phone-back'),
            icon: HugeIconsStroke.arrowLeft01,
            label: 'Back',
            onTap: () =>
                context.canPop() ? context.pop() : context.go(AzRoutes.shell),
          ),
          const SizedBox(width: 8),
          if (shop == null)
            _AzamanMark(ink: c.textPrimary)
          else
            AzShopMark(
              name: shop.name,
              url: shop.logo,
              colour: AzReceiptCard.azamanBlue,
              ink: Colors.white,
              size: 42,
            ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    shop == null
                        ? _onCode
                              ? 'My shopping code'
                              : widget.basketId != null
                              ? 'Your basket'
                              : 'Receipt'
                        : shop.name ?? '—',
                    key: const ValueKey('till-phone-title'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: c.textPrimary,
                      fontSize: 19,
                      height: 1.2,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (shop?.testing ?? false) ...[
                  const SizedBox(height: 3),
                  TestingTag(ink: c.textPrimary),
                ] else if (shop == null ? _onCode : branch != null)
                  Text(
                    shop == null ? 'Show it at the till' : branch!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AzText.bodyS.copyWith(color: c.textSecondary),
                  ),
              ],
            ),
          ),
          if (word != null) ...[
            const SizedBox(width: 8),
            _LiveWord(
              word: word,
              ink: c.textPrimary,
              beats: word == 'Live' && tier == AzTier.full,
              colour: switch (word) {
                'Waiting' => c.warning,
                'Taken back' => c.danger,
                _ => c.success,
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _paper(AzTwoTone tone, AzTier tier, double height) {
    final paper = AzPaperTone.of(dark: tone.upper.isDark);
    if (_receipt case final receipt?) {
      return ReceiptOnPaper(receipt: receipt, tone: paper, lands: _justPaid);
    }
    if (_basket case final basket?) {
      if (basket.stage == BasketStage.asking) {
        return _Question(basket: basket, tone: paper);
      }
      return BasketOnPaper(
        basket: basket,
        tone: paper,
        tier: tier,
        room: math.max(180, height - 260),
      );
    }
    if (_code case final code? when _onCode) {
      final left = code.until.difference(DateTime.now());
      return CodeOnPaper(
        code: code,
        left: left.isNegative ? Duration.zero : left,
        tone: paper,
      );
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 220),
      child: Center(
        child: _fault == null
            ? AzTurning(size: 26, color: paper.soft)
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    plainError(_fault),
                    key: const ValueKey('till-phone-fault'),
                    textAlign: TextAlign.center,
                    style: AzText.body.copyWith(color: paper.ink),
                  ),
                  const SizedBox(height: 14),
                  AzPaperButton(
                    key: const ValueKey('till-phone-again'),
                    label: 'Try again',
                    icon: HugeIconsStroke.refresh,
                    colour: paper.print(AzReceiptCard.azamanBlue),
                    onTap: () {
                      setState(() => _fault = null);
                      unawaited(_open());
                    },
                  ),
                ],
              ),
      ),
    );
  }

  /// The one sentence that belongs under the paper, if any.
  Widget _under(AzTwoTone tone) {
    if (_receipt != null && !_justPaid && widget.token == null) {
      return TextButton(
        key: const ValueKey('till-receipt-away'),
        style: TextButton.styleFrom(
          foregroundColor: tone.lowerInk,
          minimumSize: const Size(48, 48),
        ),
        onPressed: _putAway,
        child: const Text('Take it off my receipts'),
      );
    }
    final words = _receipt != null
        ? null
        : _basket != null
        ? _behind
              ? 'There is no line to the shop right now. This is what we last '
                    'saw.'
              : _basket!.stage == BasketStage.done && _fault != null
              ? 'It is paid. The receipt is on its way.'
              : null
        : _onCode
        ? _why ??
              'Nothing is paid with this code. It only lets the shop show you '
                  'what they ring up.'
        : null;
    if (words == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 8),
      child: Semantics(
        liveRegion: true,
        child: Text(
          words,
          key: const ValueKey('till-phone-words'),
          textAlign: TextAlign.center,
          style: AzText.body.copyWith(color: tone.lowerInk, height: 1.42),
        ),
      ),
    );
  }

  Widget _foot(AzTwoTone tone) {
    final ink = tone.lowerInk;
    AzPaperButton button(
      String key,
      String label,
      IconData icon,
      VoidCallback onTap, {
      bool solid = false,
      bool works = false,
    }) => AzPaperButton(
      key: ValueKey(key),
      label: label,
      icon: icon,
      colour: ink,
      solid: solid,
      busy: works && _busy,
      onTap: onTap,
    );
    final buttons = <Widget>[
      if (_receipt case final receipt?) ...[
        if (!receipt.kept)
          button(
            'till-receipt-keep',
            'Keep this receipt',
            HugeIconsStroke.bookmark02,
            _keep,
            solid: true,
            works: true,
          )
        else ...[
          button(
            'till-receipt-share',
            'Share',
            HugeIconsStroke.share01,
            _share,
            works: true,
          ),
          button(
            'till-phone-done',
            'Done',
            HugeIconsStroke.tick02,
            _done,
            solid: true,
          ),
        ],
      ] else if (_basket case final basket? when basket.open) ...[
        button(
          'till-not-mine',
          'Not mine',
          HugeIconsStroke.cancel01,
          () => _answer(_api.notMine),
          works: basket.stage == BasketStage.live,
        ),
        if (basket.stage == BasketStage.asking)
          button(
            'till-yes',
            'Yes, show me',
            HugeIconsStroke.tick02,
            () => _answer(_api.yes),
            solid: true,
            works: true,
          ),
      ] else if (_onCode)
        button(
          'till-my-receipts',
          'My receipts',
          HugeIconsStroke.invoice01,
          () => context.push(AzRoutes.ordersBookingsTab('bills')),
        ),
    ];
    return Padding(
      padding: EdgeInsets.fromLTRB(
        18,
        8,
        18,
        navBandClearance(context) + kNavBandGap,
      ),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 10,
        runSpacing: 10,
        children: buttons,
      ),
    );
  }
}

/// "Are you there now?", before anything of the basket is said: it may be
/// somebody else's.
class _Question extends StatelessWidget {
  const _Question({required this.basket, required this.tone});
  final TillBasket basket;
  final AzPaperTone tone;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AzPaperTitle(
        'Are you at the till of ${basket.shop.name ?? 'this shop'} now?',
        key: const ValueKey('till-question'),
        colour: tone.ink,
      ),
      const SizedBox(height: 10),
      Text(
        basket.connectedBy == 'PRESENCE'
            ? 'The till${basket.branch == null ? '' : ' at ${basket.branch}'} found your nearby receipt request. '
                  'Say yes to see your basket and keep the receipt. The cashier will see your first name and picture.'
            : 'Say yes and you see here what they ring up. They see your first name '
                  'and your picture.',
        style: AzText.body.copyWith(color: tone.soft, height: 1.45),
      ),
      const SizedBox(height: 8),
    ],
  );
}

class _AzamanMark extends StatelessWidget {
  const _AzamanMark({required this.ink});
  final Color ink;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: 42,
      height: 42,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: AzReceiptCard.azamanBlue,
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(25),
        ),
      ),
      child: const AzLogoMark(
        outlineColor: Colors.white,
        fillColor: Colors.white,
        fill1: 1,
        fill2: 1,
        fill3: 1,
        size: Size(23, 22),
      ),
    ),
  );
}

/// The upper tone with its doodles, thinned out before the lower one.
class _Upper extends StatelessWidget {
  const _Upper({required this.tone});
  final AzTwoTone tone;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [tone.upperFill, tone.upperFill, tone.lowerFill],
            stops: const [0, 0.58, 1],
          ),
        ),
      ),
      AzDoodleWallpaper(
        page: DoodlePage.bills,
        ink: tone.upper.textPrimary,
        originY: 70 + MediaQuery.paddingOf(context).top,
        fadeBottom: 130,
      ),
    ],
  );
}

class _LiveWord extends StatefulWidget {
  const _LiveWord({
    required this.word,
    required this.ink,
    required this.colour,
    required this.beats,
  });

  final String word;
  final Color ink;
  final Color colour;
  final bool beats;

  @override
  State<_LiveWord> createState() => _LiveWordState();
}

class _LiveWordState extends State<_LiveWord>
    with SingleTickerProviderStateMixin {
  late final _beat = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );

  void _set() => _beat.loopInMotion(context, reverse: true, when: widget.beats);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _set();
  }

  @override
  void didUpdateWidget(_LiveWord old) {
    super.didUpdateWidget(old);
    if (old.beats != widget.beats) _set();
  }

  @override
  void dispose() {
    _beat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        RepaintBoundary(
          child: ScaleTransition(
            scale: Tween(begin: 1.0, end: 0.55).animate(_beat),
            child: Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                color: widget.colour,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
        const SizedBox(width: 7),
        Text(
          widget.word,
          key: const ValueKey('till-phone-state'),
          style: AzText.bodyS.copyWith(
            color: widget.ink,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );
}

/// The receipt as a picture to send: the shop, the paper and where it is from.
class SharedTillReceipt extends StatelessWidget {
  const SharedTillReceipt({super.key, required this.receipt});
  final TillReceipt receipt;

  @override
  Widget build(BuildContext context) => Container(
    width: kReceiptWidth,
    color: const Color(0xFFE9F4FB),
    padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          receipt.shop.name ?? '—',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontFamily: 'DMSerifDisplay',
            color: Color(0xFF15181C),
            fontSize: 24,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 14),
        AzPaper(
          tone: AzPaperTone.day,
          bottom: AzPaperEdge.torn,
          padding: const EdgeInsets.fromLTRB(18, 20, 18, 16),
          child: ReceiptOnPaper(receipt: receipt, tone: AzPaperTone.day),
        ),
        const SizedBox(height: 18),
        const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AzLogoMark(
              outlineColor: Color(0xFF15181C),
              fillColor: Color(0xFF15181C),
              fill1: 1,
              fill2: 1,
              fill3: 1,
              size: Size(17, 16),
            ),
            SizedBox(width: 7),
            Text(
              'Azaman',
              style: TextStyle(
                color: Color(0xFF15181C),
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ],
    ),
  );
}
