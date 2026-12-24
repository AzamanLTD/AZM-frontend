// =============================================================================
// WHERE CUSTOMERS PAY A SHOP
//
// One page whose paper slides on: what is saved, the number and whose it is,
// then proof that it is the owner. The owner types a number and the name on it
// appears; they never type a name. A name that is neither the shop's nor their
// own is put to them as a question, because it is what customers will read
// before they pay.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_payments/receiving_account.dart';
import 'package:azaman/pay_outside/how_to_pay_page.dart' show PaperNote;
import 'package:azaman/pay_outside/payment_message.dart' show MomoNetwork;
import 'package:azaman/services/account_deletion_service.dart'
    show accountDeletionServiceProvider;
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/az_sound.dart';
import 'package:azaman/services/sso_gateway.dart';
import 'package:azaman/services/sso_service.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_code_boxes.dart';
import 'package:azaman/widgets/paper/az_paper.dart';
import 'package:azaman/widgets/paper/az_paper_page.dart';
import 'package:azaman/widgets/security/owner_proof.dart';
import 'package:azaman/widgets/skeleton_loader.dart';

class ReceivingAccountPage extends ConsumerStatefulWidget {
  const ReceivingAccountPage({
    super.key,
    required this.businessId,
    required this.name,
    this.logoUrl,
    this.accent,
    this.ssoGateway,
  });

  final String businessId;
  final String name;
  final String? logoUrl;

  /// The shop's colour as `#RRGGBB`.
  final String? accent;

  /// Confirms an account that signs in with Google or Apple; tests replace it.
  final SsoGateway? ssoGateway;

  @override
  ConsumerState<ReceivingAccountPage> createState() =>
      _ReceivingAccountPageState();
}

enum _Step { number, proof }

class _ReceivingAccountPageState extends ConsumerState<ReceivingAccountPage> {
  late final _api = ref.read(receivingAccountApiProvider);
  ReceivingState? _saved;
  String? _fault;

  /// The steps on top of what is saved.
  final _steps = <_Step>[];

  /// What the proof is for: this account, or taking the saved one away.
  CheckedAccount? _checked;

  /// Why a check has to be done again.
  String? _again;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final saved = await _api.saved(widget.businessId);
      if (!mounted) return;
      setState(() {
        _saved = saved;
        _fault = null;
      });
      ref.invalidate(receivingStateProvider(widget.businessId));
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _fault = e is ApiException && e.statusCode == 404
            ? 'This is not ready yet. Try again later.'
            : plainError(e),
      );
    }
  }

  void _go(_Step step) => setState(() => _steps.add(step));

  void _use(CheckedAccount checked) {
    _checked = checked;
    _again = null;
    _go(_Step.proof);
  }

  void _remove() {
    _checked = null;
    _go(_Step.proof);
  }

  /// Sends what was decided. Throws what the proof itself has to answer.
  Future<void> _send(Map<String, String> proof) async {
    final checked = _checked;
    try {
      if (checked == null) {
        await _api.remove(widget.businessId, proof);
      } else {
        await _api.save(widget.businessId, checked, proof);
      }
    } on ApiException catch (e) {
      // The check ran out, or the shop was renamed since.
      if (e.code != 'CHECK_AGAIN' && e.code != 'DIFFERENT_NAME') rethrow;
      if (!mounted) return;
      setState(() {
        _steps.remove(_Step.proof);
        _checked = null;
        _again = e.message;
      });
      return;
    }
    if (!mounted) return;
    AzamanHaptics.commit();
    unawaited(AzSound.success());
    // The server has stored it. What it stored is read, not assumed.
    await _load();
    if (!mounted) return;
    setState(() {
      _steps.clear();
      _checked = null;
      if (_fault != null) _saved = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final saved = _saved;
    // With nothing saved the first page is the number itself.
    final empty = saved != null && saved.isEmpty;
    return AzPaperStage(
      accent: widget.accent,
      onRefresh: _load,
      onBack: () => setState(_steps.removeLast),
      faces: [
        if (!empty)
          KeyedSubtree(
            key: const ValueKey('account-saved'),
            child: _now(saved),
          ),
        if (empty || _steps.contains(_Step.number))
          KeyedSubtree(
            key: const ValueKey('account-number'),
            child: _NumberFace(
              api: _api,
              businessId: widget.businessId,
              shop: widget.name,
              accent: widget.accent,
              inUse: saved?.inUse,
              again: _again,
              onUse: _use,
            ),
          ),
        if (_steps.contains(_Step.proof))
          KeyedSubtree(
            key: const ValueKey('account-proof'),
            child: _ProofFace(
              accent: widget.accent,
              checked: _checked,
              ssoGateway: widget.ssoGateway,
              onSend: _send,
            ),
          ),
      ],
    );
  }

  Widget _now(ReceivingState? saved) => AzPaperPage(
    title: 'How you are paid',
    accent: widget.accent,
    builder: (context, look) {
      if (saved == null) return _unread(look);
      final shown = saved.inUse ?? saved.waiting!;
      final waiting = saved.inUse == null ? null : saved.waiting;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AzPaper(
            tone: look.tone,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Shop(
                  look: look,
                  name: widget.name,
                  logoUrl: widget.logoUrl,
                  line: saved.inUse == null
                      ? 'Azaman is checking this account'
                      : 'Customers see this when they pay',
                ),
                const SizedBox(height: 6),
                AzPaperCopyLine(
                  label: shown.isBank
                      ? '${shown.provider} account number'
                      : '${shown.provider} number',
                  value: shown.printed,
                  copies: shown.number,
                  large: true,
                  look: look,
                ),
                _Line(
                  look: look,
                  label: 'Name on the account',
                  value: shown.name ?? 'Not checked yet',
                ),
                if (waiting != null) ...[
                  const SizedBox(height: 14),
                  PaperNote(
                    look: look,
                    title: 'A new account is being checked',
                    text:
                        '${waiting.provider} ${waiting.printed}'
                        '${waiting.name == null ? '' : ', ${waiting.name}'}. '
                        'Customers pay the one above until Azaman has looked '
                        'at it.',
                  ),
                ] else if (saved.inUse == null) ...[
                  const SizedBox(height: 14),
                  PaperNote(
                    look: look,
                    title: 'Not shown to customers yet',
                    text:
                        'Until it is, customers of ${widget.name} are told to '
                        'pay at the shop.',
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 18),
          AzPaperButton(
            key: const ValueKey('account-change'),
            label: 'Change the account',
            icon: HugeIconsStroke.pencilEdit02,
            colour: look.onGround,
            solid: true,
            height: 54,
            onTap: () => _go(_Step.number),
          ),
          const SizedBox(height: 10),
          AzPaperButton(
            key: const ValueKey('account-remove'),
            label: 'Remove it',
            icon: HugeIconsStroke.delete02,
            colour: look.onGround,
            onTap: _remove,
          ),
        ],
      );
    },
  );

  Widget _unread(AzPaperLook look) => AzPaper(
    tone: look.tone,
    child: _fault == null
        ? const Column(
            children: [
              SkeletonBlock(height: 44),
              SizedBox(height: 16),
              SkeletonBlock(height: 28),
              SizedBox(height: 16),
              SkeletonBlock(height: 28),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _fault!,
                textAlign: TextAlign.center,
                style: AzText.body.copyWith(color: look.tone.ink, height: 1.4),
              ),
              const SizedBox(height: 14),
              AzPaperButton(
                label: 'Try again',
                icon: HugeIconsStroke.refresh,
                colour: look.print,
                onTap: () {
                  setState(() => _fault = null);
                  unawaited(_load());
                },
              ),
            ],
          ),
  );
}

class _Line extends StatelessWidget {
  const _Line({required this.look, required this.label, required this.value});

  final AzPaperLook look;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AzText.bodyS.copyWith(color: look.tone.soft)),
          const SizedBox(height: 1),
          Text(
            value,
            style: AzText.bodyL.copyWith(
              color: look.tone.ink,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    ),
  );
}

class _Shop extends StatelessWidget {
  const _Shop({
    required this.look,
    required this.name,
    required this.logoUrl,
    required this.line,
  });

  final AzPaperLook look;
  final String name;
  final String? logoUrl;
  final String line;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      AzShopMark(
        name: name,
        url: logoUrl,
        colour: look.print,
        ink: look.tone.sheet,
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              name,
              style: AzText.bodyL.copyWith(
                color: look.tone.ink,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(line, style: AzText.bodyS.copyWith(color: look.tone.soft)),
          ],
        ),
      ),
    ],
  );
}

// ── The number, and whose it is ─────────────────────────────────────────────

class _NumberFace extends StatefulWidget {
  const _NumberFace({
    required this.api,
    required this.businessId,
    required this.shop,
    required this.accent,
    required this.inUse,
    required this.again,
    required this.onUse,
  });

  final ReceivingAccountApi api;
  final String businessId;
  final String shop;
  final String? accent;
  final ReceivingAccount? inUse;
  final String? again;
  final ValueChanged<CheckedAccount> onUse;

  @override
  State<_NumberFace> createState() => _NumberFaceState();
}

class _NumberFaceState extends State<_NumberFace> {
  /// Long enough that a last digit put right is not asked about twice.
  static const _pause = Duration(milliseconds: 500);

  final _momo = TextEditingController();
  final _account = TextEditingController();
  final _search = TextEditingController();
  bool _bank = false;

  MomoNetwork? _network;

  /// The owner chose the network, so the number does not change it again.
  bool _networkChosen = false;

  List<Bank>? _banks;
  bool _banksRead = false;
  String? _banksFault;
  Bank? _chosenBank;

  Timer? _soon;
  int _asked = 0;
  bool _checking = false;
  CheckedAccount? _found;
  String? _problem;

  @override
  void didUpdateWidget(_NumberFace old) {
    super.didUpdateWidget(old);
    if (widget.again != null && widget.again != old.again) _found = null;
  }

  @override
  void dispose() {
    _soon?.cancel();
    _momo.dispose();
    _account.dispose();
    _search.dispose();
    super.dispose();
  }

  /// Something the answer depended on changed: an answer on its way no longer
  /// counts.
  void _forget() {
    _soon?.cancel();
    _asked++;
    _checking = false;
    _found = null;
    _problem = null;
  }

  void _typedMomo(String text) => setState(() {
    _forget();
    final number = momoNumber(text);
    if (!_networkChosen) {
      _network = likelyNetwork(number ?? text.replaceAll(RegExp(r'\D'), ''));
    }
    if (number != null && _network != null) _soon = Timer(_pause, _check);
  });

  void _chooseNetwork(MomoNetwork network) => setState(() {
    if (network == _network && _found != null) return;
    _forget();
    _network = network;
    _networkChosen = true;
    if (momoNumber(_momo.text) != null) _soon = Timer(_pause, _check);
  });

  Future<void> _readBanks() async {
    setState(() => _banksFault = null);
    try {
      final banks = await widget.api.banks();
      if (mounted) {
        setState(() {
          _banks = banks;
          _banksRead = true;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _banksFault = _said(e, 'The banks could not be loaded.'),
        );
      }
    }
  }

  static String _said(Object e, String fallback) =>
      e is ApiException && e.code == 'BANKS_UNAVAILABLE'
      ? e.message
      : plainError(e, fallback: fallback);

  bool get _ready => _bank
      ? _chosenBank != null && _bankNumber.length >= 6
      : _network != null && momoNumber(_momo.text) != null;

  String get _bankNumber => _account.text.replaceAll(RegExp(r'\D'), '');

  Future<void> _check() async {
    _soon?.cancel();
    if (!mounted || !_ready) return;
    final mine = ++_asked;
    setState(() {
      _checking = true;
      _found = null;
      _problem = null;
    });
    CheckedAccount? found;
    String? problem;
    try {
      found = _bank
          ? await widget.api.checkBank(
              widget.businessId,
              _chosenBank!,
              _bankNumber,
            )
          : await widget.api.checkMomo(
              widget.businessId,
              _network!,
              momoNumber(_momo.text)!,
            );
    } catch (e) {
      problem = _said(e, 'The number could not be checked. Try again.');
    }
    if (!mounted || mine != _asked) return;
    setState(() {
      _checking = false;
      _found = found;
      _problem = problem;
    });
    if (found != null) AzamanHaptics.selection();
  }

  @override
  Widget build(BuildContext context) => AzPaperPage(
    title: 'Where to pay you',
    accent: widget.accent,
    builder: (context, look) {
      final found = _found;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AzPaper(
            tone: look.tone,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Customers of ${widget.shop} see this number and the name on '
                  'it when they pay you directly.',
                  style: AzText.body.copyWith(
                    color: look.tone.soft,
                    height: 1.45,
                  ),
                ),
                if (widget.again case final why? when found == null) ...[
                  const SizedBox(height: 12),
                  PaperNote(look: look, title: 'Check it once more', text: why),
                ],
                const SizedBox(height: 14),
                AzPaperTabs(
                  labels: const ['Mobile money', 'Bank'],
                  chosen: _bank ? 1 : 0,
                  look: look,
                  onChoose: _chooseKind,
                ),
                const SizedBox(height: 14),
                if (_bank) ..._bankForm(look) else ..._momoForm(look),
                _answer(look),
              ],
            ),
          ),
          const SizedBox(height: 18),
          if (found != null)
            AzPaperButton(
              key: const ValueKey('account-use'),
              label: found.account.name == null
                  ? 'Send it to Azaman to check'
                  : 'Use this account',
              icon: HugeIconsStroke.tick02,
              colour: look.onGround,
              solid: true,
              height: 54,
              onTap: () => widget.onUse(found),
            )
          else if (_bank && _chosenBank != null ||
              _problem != null ||
              widget.again != null)
            AzPaperButton(
              key: const ValueKey('account-check'),
              label: 'Check the name',
              icon: HugeIconsStroke.userSearch01,
              colour: look.onGround,
              solid: true,
              height: 54,
              busy: _checking,
              onTap: _ready ? _check : null,
            ),
          if (found?.mayAskAgain ?? false) ...[
            const SizedBox(height: 10),
            AzPaperButton(
              label: 'Try the name again',
              icon: HugeIconsStroke.refresh,
              colour: look.onGround,
              onTap: _check,
            ),
          ],
        ],
      );
    },
  );

  void _chooseKind(int i) {
    final bank = i == 1;
    if (_bank == bank) return;
    setState(() {
      _forget();
      _bank = bank;
    });
    if (bank && !_banksRead) unawaited(_readBanks());
  }

  List<Widget> _momoForm(AzPaperLook look) => [
    TextField(
      key: const ValueKey('account-momo'),
      controller: _momo,
      keyboardType: TextInputType.phone,
      autofillHints: const [AutofillHints.telephoneNumber],
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[\d +]')),
        LengthLimitingTextInputFormatter(16),
      ],
      style: _digits(look),
      cursorColor: look.print,
      onChanged: _typedMomo,
      onSubmitted: (_) => _check(),
      decoration: azPaperField(look, 'Mobile money number'),
    ),
    const SizedBox(height: 12),
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final network in MomoNetwork.values)
          Semantics(
            selected: _network == network,
            inMutuallyExclusiveGroup: true,
            child: AzPaperButton(
              label: network.label,
              icon: _network == network
                  ? HugeIconsStroke.tick02
                  : HugeIconsStroke.smartPhone01,
              colour: look.print,
              solid: _network == network,
              onTap: () => _chooseNetwork(network),
            ),
          ),
      ],
    ),
  ];

  static TextStyle _digits(AzPaperLook look) => AzText.bodyL.copyWith(
    color: look.tone.ink,
    fontSize: 20,
    fontWeight: FontWeight.w700,
    fontFeatures: AzText.tabular,
  );

  List<Widget> _bankForm(AzPaperLook look) {
    final tone = look.tone;
    final small = AzText.body.copyWith(color: tone.soft, height: 1.45);
    if (_banksFault case final fault?) {
      return [
        Text(fault, style: small),
        const SizedBox(height: 10),
        AzPaperButton(
          label: 'Try again',
          icon: HugeIconsStroke.refresh,
          colour: look.print,
          onTap: _readBanks,
        ),
      ];
    }
    if (!_banksRead) return const [SkeletonBlock(height: 56)];
    final banks = _banks;
    if (banks == null) {
      return [
        Text(
          'Bank accounts cannot be added just now. Use a mobile money number.',
          style: small,
        ),
      ];
    }
    final chosen = _chosenBank;
    if (chosen == null) return _bankList(look, banks, small);
    return [
      Row(
        children: [
          Expanded(
            child: Text(
              chosen.name,
              style: AzText.bodyL.copyWith(
                color: tone.ink,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 10),
          AzPaperButton(
            label: 'Change',
            icon: HugeIconsStroke.pencilEdit02,
            colour: look.print,
            onTap: () => setState(() {
              _forget();
              _chosenBank = null;
            }),
          ),
        ],
      ),
      const SizedBox(height: 12),
      TextField(
        key: const ValueKey('account-bank-number'),
        controller: _account,
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'[\d ]')),
          LengthLimitingTextInputFormatter(24),
        ],
        style: _digits(look),
        cursorColor: look.print,
        onChanged: (_) => setState(_forget),
        onSubmitted: (_) => _check(),
        decoration: azPaperField(look, 'Account number'),
      ),
    ];
  }

  List<Widget> _bankList(AzPaperLook look, List<Bank> banks, TextStyle small) {
    const most = 6;
    final want = _search.text.trim().toLowerCase();
    final some = [
      for (final bank in banks)
        if (bank.name.toLowerCase().contains(want)) bank,
    ];
    return [
      TextField(
        key: const ValueKey('account-bank-search'),
        controller: _search,
        textCapitalization: TextCapitalization.words,
        autocorrect: false,
        style: AzText.bodyL.copyWith(color: look.tone.ink),
        cursorColor: look.print,
        onChanged: (_) => setState(() {}),
        decoration: azPaperField(look, 'Your bank'),
      ),
      const SizedBox(height: 6),
      if (some.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text('No bank with that name.', style: small),
        ),
      for (final bank in some.take(most))
        Semantics(
          button: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              AzamanHaptics.selection();
              setState(() => _chosenBank = bank);
            },
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(vertical: 8),
              alignment: AlignmentDirectional.centerStart,
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: look.tone.rule)),
              ),
              child: Text(
                bank.name,
                style: AzText.bodyL.copyWith(color: look.tone.ink),
              ),
            ),
          ),
        ),
      if (some.length > most)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text('Type its name to find it.', style: small),
        ),
    ];
  }

  /// Under the number: looking, the name, or why there is none.
  Widget _answer(AzPaperLook look) {
    final tone = look.tone;
    final found = _found;
    final said = AzText.body.copyWith(color: tone.soft, height: 1.45);
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_checking) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: look.print,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text('Looking for the name', style: said)),
              ],
            ),
          ] else if (_problem case final problem?) ...[
            const SizedBox(height: 14),
            Text(
              problem,
              key: const ValueKey('account-problem'),
              style: AzText.body.copyWith(color: tone.cancelled, height: 1.4),
            ),
          ] else if (found != null) ...[
            const SizedBox(height: 16),
            Divider(height: 1, color: tone.rule),
            const SizedBox(height: 14),
            if (found.account.name case final name?) ...[
              Text(
                'Name on the account',
                style: AzText.bodyS.copyWith(color: tone.soft),
              ),
              const SizedBox(height: 2),
              AzPaperTitle(name, colour: look.print, size: 24),
              const SizedBox(height: 10),
            ],
            switch (found.account.match) {
              NameMatch.business => Text(
                'The same name as your shop.',
                style: said,
              ),
              NameMatch.owner => Text(
                'Your own name, as on your ID.',
                style: said,
              ),
              NameMatch.different => PaperNote(
                key: const ValueKey('account-different'),
                look: look,
                title: 'This is not the name of your shop',
                text:
                    'Customers of ${widget.shop} will see '
                    '${found.account.name} when they pay. Go on only if this '
                    'is the right account.',
              ),
              _ => PaperNote(
                look: look,
                title: 'The name was not checked',
                text: found.message ?? 'Azaman can check this number for you.',
              ),
            },
            const SizedBox(height: 10),
            Text(
              found.liveAtOnce
                  ? 'Customers see it as soon as you save it.'
                  : widget.inUse == null
                  ? 'Azaman checks it before customers see it.'
                  : 'Azaman checks it first. Customers keep paying '
                        '${widget.inUse!.printed} until then.',
              style: said,
            ),
          ],
        ],
      ),
    );
  }
}

// ── Proof ───────────────────────────────────────────────────────────────────

class _ProofFace extends ConsumerStatefulWidget {
  const _ProofFace({
    required this.accent,
    required this.checked,
    required this.ssoGateway,
    required this.onSend,
  });

  final String? accent;

  /// Null when the saved account is taken away.
  final CheckedAccount? checked;
  final SsoGateway? ssoGateway;
  final Future<void> Function(Map<String, String> proof) onSend;

  @override
  ConsumerState<_ProofFace> createState() => _ProofFaceState();
}

class _ProofFaceState extends ConsumerState<_ProofFace> {
  final _pin = TextEditingController();
  bool _busy = false;
  bool _wrongPin = false;
  String? _problem;

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _wrongPin = false;
      _problem = null;
    });
    String? problem;
    var wrongPin = false;
    var noPin = false;
    try {
      await work();
    } on SsoCancelledException {
      // Closed by the person: nothing was sent.
    } on SsoNotConfiguredException catch (e) {
      problem = e.reason;
    } on SsoException catch (e) {
      problem = e.message;
    } on ApiException catch (e) {
      noPin = e.code == 'PIN_NOT_CONFIGURED';
      wrongPin = e.code == 'PIN_INVALID';
      final left = e.body?['attemptsLeft'];
      problem = wrongPin && left is int
          ? '${e.message} $left ${left == 1 ? 'try' : 'tries'} left.'
          : plainError(e);
    } catch (e) {
      problem = plainError(e);
    }
    if (!mounted) return;
    _pin.clear();
    setState(() {
      _busy = false;
      _wrongPin = wrongPin;
      _problem = problem;
    });
    if (noPin) await _anotherWay();
  }

  Future<void> _byPin(String pin) => _run(() => widget.onSend({'pin': pin}));

  Future<void> _anotherWay() => _run(() async {
    final methods = await ref
        .read(accountDeletionServiceProvider)
        .signInMethods();
    if (!mounted) return;
    await proveOwner(
      context,
      methods: methods,
      title: 'Confirm it is you',
      actionLabel: widget.checked == null ? 'Remove the account' : 'Save',
      notProved: 'That could not be confirmed, so nothing was changed.',
      ssoGateway: widget.ssoGateway,
      send: (proof) => widget.onSend(proof.toWire()),
    );
  });

  @override
  Widget build(BuildContext context) => AzPaperPage(
    title: 'Confirm it is you',
    accent: widget.accent,
    builder: (context, look) {
      final tone = look.tone;
      final account = widget.checked?.account;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AzPaper(
            tone: tone,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AzPaperTitle(
                  account == null
                      ? 'Remove the account'
                      : '${account.provider} ${account.printed}',
                  colour: look.print,
                  size: 22,
                  centred: true,
                ),
                const SizedBox(height: 6),
                Text(
                  account == null
                      ? 'Customers will no longer see where to pay you, and '
                            'are told to pay at your shop.'
                      : account.name ??
                            'Azaman checks the name before customers see it.',
                  textAlign: TextAlign.center,
                  style: AzText.body.copyWith(color: tone.soft, height: 1.45),
                ),
                const SizedBox(height: 20),
                Theme(
                  data: Theme.of(context).copyWith(
                    colorScheme: Theme.of(context).colorScheme.copyWith(
                      primary: look.print,
                      surfaceContainerHigh: look.print.withValues(alpha: 0.07),
                      outline: tone.soft,
                      onSurface: tone.ink,
                      error: tone.cancelled,
                    ),
                  ),
                  child: AzCodeBoxes(
                    fieldKey: const ValueKey('account-pin'),
                    controller: _pin,
                    length: 4,
                    autofocus: true,
                    enabled: !_busy,
                    label: 'Azaman PIN',
                    hasError: _wrongPin,
                    onCompleted: _byPin,
                  ),
                ),
                const SizedBox(height: 10),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _busy
                        ? account == null
                              ? 'Removing'
                              : 'Saving'
                        : _problem ?? 'Your Azaman PIN',
                    key: const ValueKey('account-proof-said'),
                    textAlign: TextAlign.center,
                    style: AzText.body.copyWith(
                      color: !_busy && _problem != null
                          ? tone.cancelled
                          : tone.soft,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          AzPaperButton(
            key: const ValueKey('account-another-way'),
            label: 'No PIN? Confirm another way',
            icon: HugeIconsStroke.squareLock02,
            colour: look.onGround,
            busy: _busy,
            onTap: _anotherWay,
          ),
        ],
      );
    },
  );
}
