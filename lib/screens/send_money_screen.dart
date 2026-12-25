// =============================================================================
// AZAMAN — SEND (UNIFIED PEER SEND COMPOSER, 2026-10-20)
//
// ONE shared money composer, opened from Home (plus launcher, "Send Again"
// activity) or from a personal chat (seeded with that conversation's
// authoritative participant identity).
//
// Interaction grammar is the Add Cash surface's (deposit_screen.dart):
//   • odometer-style amount display, amount-first at the top
//   • the custom AmountKeypad (no system keyboard for the amount)
//   • recipient and QR controls in the top entry row
//   • a deliberate review stage, then a strong bottom action
//
// Financial truth (this is the release-critical part):
//   • The ONLY wire rail is the canonical friendship-based peer transfer,
//     POST /api/friends/transfer/send via FriendService.sendFunds →
//     ApiClient.postFinancial — durable idempotency (the FinancialOperation
//     claim + the persistent registry), never a raw ApiClient.post, never
//     a second idempotency mechanism. The old screen's
//     '/finance/internal-transfer' call targeted a route that does not
//     exist on the backend; it is gone.
//   • A recipient is send-capable ONLY with a live friendshipId from the
//     user's own accepted-friend list. AZM-ID/username/QR lookups resolve
//     identity for display and explicit selection; a resolved non-friend
//     is shown honestly as "not connected" and can never be sent to here.
//   • GHANA-FIRST CURRENCY (2026-10-20): the amount-entry wheel starts
//     in GHS; the typed digits are denominated in the wheel's unit. A GHS
//     composition is CONVERTED, at the validated canonical USDC/GHS
//     retail rate, into an EXACT reviewed USDC amount — that number is
//     the wire payload. A GHS value can never reach the USDC `amount`
//     field, and an unconvertible amount fails closed (never a fake or
//     zero conversion). Review FREEZES the rate snapshot + the wire
//     amount; if the rate changes before the commit, the composition
//     returns to compose for recalculation and a fresh review — the
//     confirmed amount is never silently altered. The wheel is LOCAL to
//     this transaction: it never writes the global display preference.
//   • The wire rail's currency is USDC everywhere (the settlement truth);
//     balance is the authoritative account state, never locally mutated
//     — after a confirmed send the account re-hydrates from the backend.
//   • Fee truth: the backend rail charges no fee and records feeUsdc: 0
//     on both parties' history rows (peerTransferController.sendFunds).
//     The review stage states "No fee" on that authority, nothing
//     invented.
//   • An ambiguous (timeout/offline) outcome is NEVER reported as failed:
//     the transfer may already have committed. Retry re-runs the SAME
//     durable operation identity (FriendService's per-friendship flow
//     ref), never a fresh one.
// =============================================================================

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/services/launcher_drafts.dart';
import 'package:azaman/widgets/launcher_exit_prompt.dart';

import 'package:azaman/models/currency_catalog.dart';
import 'package:azaman/models/currency_model.dart'
    show currencyProvider, DisplayCurrency;
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/currency_provider.dart' show fxRateProvider;
import 'package:azaman/providers/favourite_recipients_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/hologram_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/friend_service.dart';
import 'package:azaman/services/payment_request_service.dart';
import 'package:azaman/services/second_factor_gate.dart';
import 'package:azaman/services/recipient_discovery_service.dart';
import 'package:azaman/utils/amount_input.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/utils/currency_math.dart';
import 'package:azaman/utils/biometric_gate.dart';
import 'package:azaman/utils/durable_operation_registry.dart'
    show PendingFinancialOperationException;
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/money_stage/money_stage.dart';
import 'package:azaman/widgets/slide_to_confirm.dart';
import 'package:azaman/widgets/amount_keypad.dart';
import 'package:azaman/widgets/currency_wheel_toggle.dart';
import 'package:azaman/widgets/home/activity_actions.dart'
    show ActivityRecipient;
import 'package:azaman/widgets/odometer_number.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/pull_down_dismissible_surface.dart';
import 'package:azaman/widgets/send/recipient_selector_sheet.dart';
import 'package:azaman/widgets/send/pay_mode.dart';
import 'package:azaman/widgets/send/pay_note_sheet.dart';
import 'package:azaman/widgets/send/request_widgets.dart';
import 'package:azaman/widgets/send/paying_from_line.dart';
import 'package:azaman/widgets/send/send_party.dart';
import 'package:azaman/widgets/seal/az_seal.dart' show azSealAppAccent;
import 'package:azaman/widgets/send/send_result_panel.dart';
import 'package:azaman/services/az_sound.dart';

/// Composer stages — a deliberate review gate sits between amount entry
/// and the money action.
enum _SendStage { compose, review, sending, done, failed, unknown }

/// The seed for a chat-opened Send: the conversation's authoritative
/// participant identity (friendshipId is the financial key; username is
/// the canonical handle from the friend row, not a display-name guess).
/// Test seam type for the composer's money action. Production code never
/// sets it: the screen then commits through FriendService.sendFunds.
@visibleForTesting
typedef PeerSendOverride =
    Future<Map<String, dynamic>> Function(
      String friendshipId,
      double amount,
      String? reference,
      String token,
    );

class SendMoneyScreen extends ConsumerStatefulWidget {
  const SendMoneyScreen({
    super.key,
    this.initialRecipient,
    this.discovery,
    this.sendOverride,
    this.fxRateOverride,
    this.restoredDraft,
    this.skyPhaseForCaptures = 0,
    this.initialMode = PayMode.send,
  }) : seededFriend = null;

  /// Chat entry: the shared composer pre-seeded with the conversation's
  /// own recipient.
  const SendMoneyScreen.toFriend({
    super.key,
    required SendRecipient recipient,
    this.discovery,
    this.sendOverride,
    this.fxRateOverride,
    this.skyPhaseForCaptures = 0,
  }) : seededFriend = recipient,
       initialRecipient = null,
       restoredDraft = null,
       initialMode = PayMode.send;

  /// "Send Again" seed from an activity record — carries an explicit AZM
  /// ID, which the composer resolves through the live identity contract.
  /// It is NEVER assumed transfer-capable: the backend rail is
  /// friendship-based, and an AZM-ID hit cannot be matched to a
  /// friendship (the identity service projects no User.id), so the
  /// resolved identity is shown honestly with its connection state.
  final ActivityRecipient? initialRecipient;

  /// §C continuation: editable inputs restored from a five-minute
  /// launcher draft (see launcher_drafts.dart). LOCAL convenience only —
  /// it restores the composition, revalidates the recipient through the
  /// live identity contract, and never implies a pending transaction.
  final Map<String, dynamic>? restoredDraft;

  /// Test seams. Production callers leave both null: the screen then uses
  /// the live discovery service and the canonical FriendService.sendFunds
  /// durable rail (never a mock).
  final RecipientDiscoveryService? discovery;
  final PeerSendOverride? sendOverride;

  final SendRecipient? seededFriend;

  /// The mode the screen opens in (Receive's Request pill opens Request).
  /// The `toFriend` entry is always Send.
  PayMode get startMode => seededFriend != null ? PayMode.send : initialMode;
  final PayMode initialMode;

  /// Pins the sky's drift phase so visual captures are deterministic.
  /// Production leaves it at 0 (the sky drifts from there).
  final double skyPhaseForCaptures;

  /// Test/golden seam ONLY: a validated GHS-per-USDC rate for driving the
  /// GHS conversion deterministically. Production callers leave it null —
  /// the screen then reads the canonical FX snapshot (fxRateProvider,
  /// the same single-flight oracle request every other surface shares).
  @visibleForTesting
  final double? fxRateOverride;

  @override
  ConsumerState<SendMoneyScreen> createState() => _SendMoneyScreenState();
}

class _SendMoneyScreenState extends ConsumerState<SendMoneyScreen> {
  final TextEditingController _referenceController = TextEditingController();

  _SendStage _stage = _SendStage.compose;

  // PR #165 review finding 1: the money action is confirmed through the
  // same audited safeguards as the legacy TransferModal — an intentional
  // SlideToConfirm gesture (a reflex tap can't fire it), then the opt-in
  // AzamanBiometricGate before the wire. The key re-arms the slider when
  // authentication is cancelled: a cancelled gate NEVER executes the
  // transfer.
  final GlobalKey<SlideToConfirmState> _slideKey =
      GlobalKey<SlideToConfirmState>();

  // The amount state machine: AmountInput.applyKey owns every invariant
  // (one decimal point, two fraction digits, no leading-zero buildup, no
  // negative — no sign key exists). An invalid amount can never exist.
  String _amountRaw = '';

  // GHANA-FIRST: the entry wheel always starts in GHS (the Send surface's
  // initial input denomination). The wheel is LOCAL to this composition —
  // it never writes the user's global display preference.
  int _entryIndex = 0;

  // The review FREEZE: the exact USDC wire amount the user reviewed, the
  // rate snapshot it was derived at, and the entered amount. Frozen at
  // review entry; the commit path uses ONLY the frozen wire amount, and
  // revalidates the rate snapshot before the wire.
  double? _frozenRate;
  double? _frozenUsdc;
  double? _frozenEntry;

  SendRecipient? _recipient;

  // ── Pay modes (Send / Request / Split / Pay for me) ────────────────────
  late PayMode _mode = widget.startMode;

  /// The friends in a split (everyone except the member).
  List<SendRecipient> _splitPeople = const [];

  /// Request modes: a request is being created / was created. A request is
  /// "done" only after every one of them was confirmed by the server.
  bool _requesting = false;
  bool _requestDone = false;
  int _requestCount = 0;
  double _requestEach = 0;
  bool _requestVaries = false;

  /// One durable operation per (person, amount): a retry after a network
  /// failure reuses it, so a request can never be created twice.
  final Map<String, FinancialOperationRef> _requestRefs = {};

  /// Split: amounts the member set by hand, by lower-cased username.
  final Map<String, double> _splitOverrides = {};

  /// A link request is being created.
  bool _linkBusy = false;
  FinancialOperationRef _linkRef = FinancialOperationRef();
  String? _linkFingerprint;
  final Set<String> _requestsCreated = {};

  /// True only after the user picked a recipient in this session (see
  /// _chooseRecipient). Constructor prefills never set it, so a pristine
  /// toFriend surface closes silently.
  bool _recipientChosenByUser = false;

  bool _seedLookupDone = false;
  bool _seedLookingUp = false;
  String? _error;

  /// The AZM ID carried by a restored draft (§C) — resolved through the
  /// same live identity lookup as an "Send Again" seed in the first
  /// post-frame callback, so a resumed draft re-validates the recipient
  /// instead of trusting stored data.
  String? _draftSeedAzamanId;

  @override
  void initState() {
    super.initState();
    final seed = widget.seededFriend;
    if (seed != null) {
      _recipient = seed;
    }
    final draft = widget.restoredDraft;
    if (draft != null) {
      // §C.1 resume — restore ONLY the editable inputs, then revalidate:
      // the recipient is re-resolved live, never trusted from the draft.
      _amountRaw = draft['amountRaw']?.toString() ?? '';
      _entryIndex = draft['entryIndex'] is int ? draft['entryIndex'] as int : 0;
      _referenceController.text = draft['reference']?.toString() ?? '';
      _draftSeedAzamanId = draft['recipientAzamanId']?.toString();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // The friend list is the authoritative friendship source for the
      // recipient selector.
      ref.read(friendProvider).refreshAll();
      unawaited(refreshCanonicalBalance(ref));
      _resolveSeedIfAny();
      _resolveDraftSeedIfAny();
    });
  }

  @override
  void dispose() {
    _referenceController.dispose();
    super.dispose();
  }

  /// §C resume — a draft's stored AZM ID is re-resolved through the
  /// live identity contract. A stale recipient (deleted account, removed
  /// friendship) surfaces honestly as a lookup outcome — the draft never
  /// bypasses eligibility revalidation.
  Future<void> _resolveDraftSeedIfAny() async {
    final azamanId = _draftSeedAzamanId;
    if (azamanId == null || _seedLookupDone) return;
    _draftSeedAzamanId = null;
    final myAzamanId = ref.read(authProvider).user?.azamanId;
    final discovery = widget.discovery ?? RecipientDiscoveryService();
    final outcome = await discovery.lookupByAzamanId(
      azamanId,
      myAzamanId: myAzamanId,
    );
    if (!mounted) return;
    if (outcome.status == AzmLookupStatus.found) {
      setState(() => _recipient = outcome.recipient);
    }
    // notFound/self/failed: the honest existing states speak for
    // themselves — the draft restores the amounts, not a stale identity.
  }

  /// "Send Again" seed → live AZM-ID lookup. The resolved identity is
  /// displayed with its honest connection state; the AZM-ID contract
  /// cannot recover a friendshipId, so a non-friend seed is never
  /// send-capable.
  Future<void> _resolveSeedIfAny() async {
    final seed = widget.initialRecipient;
    if (seed == null || _seedLookupDone) return;
    _seedLookupDone = true;
    final myAzamanId = ref.read(authProvider).user?.azamanId;
    final discovery = widget.discovery ?? RecipientDiscoveryService();
    setState(() => _seedLookingUp = true);
    final outcome = await discovery.lookupByAzamanId(
      seed.azamanId,
      myAzamanId: myAzamanId,
    );
    if (!mounted) return;
    setState(() => _seedLookingUp = false);
    switch (outcome.status) {
      case AzmLookupStatus.found:
        setState(() => _recipient = outcome.recipient);
        break;
      case AzmLookupStatus.self:
        // The activity record was for a transfer to... this account.
        // Honest state, no recipient.
        setState(
          () => _error = "That AZM ID is yours — you can't send to yourself.",
        );
        break;
      case AzmLookupStatus.notFound:
        setState(
          () => _error = 'That AZM ID no longer resolves to an active account.',
        );
        break;
      case AzmLookupStatus.malformed:
        setState(() => _error = 'That AZM ID is not valid.');
        break;
      case AzmLookupStatus.network:
        setState(
          () =>
              _error = 'Could not confirm that AZM ID. Check your connection.',
        );
        break;
    }
  }

  double? get _amountValue => AmountInput.value(_amountRaw);
  String get _amountDisplay => AmountInput.display(_amountRaw);

  AzCurrency get _entryUnit => CurrencyCatalog.sendEntryUnits[_entryIndex];

  /// The validated canonical GHS-per-USDC rate for THIS screen. The test
  /// seam wins when present (deterministic suites/goldens); production
  /// reads the typed FX snapshot and never a legacy or fabricated rate.
  double? _liveRate() {
    final override = widget.fxRateOverride;
    if (override != null) {
      return CurrencyMath.isUsableRate(override) ? override : null;
    }
    final fx = ref.read(fxRateProvider).value;
    return (fx != null && fx.isUsable) ? fx.ghsPerUsdc : null;
  }

  /// The COMMIT-GATE rate reader. Unlike the sync [_liveRate], this
  /// awaits the oracle's CURRENT snapshot: after an invalidation a sync
  /// `AsyncValue.value` still returns the PREVIOUS retained figure, so a
  /// stale retained rate could silently satisfy revalidation. The money
  /// action must never be authorized by a retained value — it waits for
  /// the authoritative snapshot and fails closed on any error.
  Future<double?> _commitRate() async {
    final override = widget.fxRateOverride;
    if (override != null) {
      return CurrencyMath.isUsableRate(override) ? override : null;
    }
    try {
      // §2: the commit gate must not accept the provider's RETAINED
      // value — after a stale window the cached snapshot could still
      // hold an old, no-longer-fresh observation. Invalidate first so
      // the oracle is genuinely re-fetched and freshness is re-derived
      // from lastExternalSync at commit time, then await the NEW
      // snapshot. On any failure: null — never a silent pass.
      ref.invalidate(fxRateProvider);
      final fx = await ref.read(fxRateProvider.future);
      return (fx != null && fx.isUsable) ? fx.ghsPerUsdc : null;
    } catch (_) {
      return null; // the oracle itself failed: never a silent pass
    }
  }

  /// The EXACT USDC wire amount for [amount] in the current entry unit at
  /// [rate] — or null when the conversion cannot be established safely
  /// (unusable rate, non-finite input, or a result that would round to a
  /// zero transfer). This is the ONLY amount derivation path.
  double? _wireAmount({required double amount, required double? rate}) {
    // §1: a DIRECT USDC entry is already the wire amount and needs no
    // FX rate — CurrencyMath's same-unit path deliberately converts with
    // an unusable/absent rate. Only a GHS composition requires the rate
    // to derive the exact USDC amount (and fails closed without it).
    return CurrencyMath.convert(
      amount: amount,
      from: _entryUnit,
      to: CurrencyCatalog.usdc,
      ghsPerUsdc: rate ?? 0,
    );
  }

  /// Converts an existing entry to [next] (wheel switch). Returns null
  /// when the conversion cannot be established — the caller then refuses
  /// the switch instead of silently relabelling the digits.
  double? _convertEntry(AzCurrency next, double? rate) {
    final amount = _amountValue;
    if (amount == null) return null;
    if (rate == null) return null;
    return CurrencyMath.convert(
      amount: amount,
      from: _entryUnit,
      to: next,
      ghsPerUsdc: rate,
    );
  }

  void _onEntryUnitChanged(int newIndex) {
    if (newIndex == _entryIndex) return;
    final next = CurrencyCatalog.sendEntryUnits[newIndex];
    final rate = _liveRate();

    // No amount typed yet — a pure denomination change, nothing to convert.
    if (_amountRaw.isEmpty) {
      setState(() => _entryIndex = newIndex);
      return;
    }

    final converted = _convertEntry(next, rate);
    if (converted == null) {
      // Fail closed: the switch is REFUSED — digits are never relabelled,
      // never silently zeroed, never converted at a fabricated rate.
      setState(
        () => _error = rate == null
            ? 'Exchange rate unavailable — the amount stays in '
                  '${_entryUnit.symbol}. Enter it in ${next.symbol} if needed.'
            : 'That amount converts to less than the smallest ${next.symbol} '
                  'unit — enter a larger amount.',
      );
      return;
    }
    AzamanHaptics.toggle();
    setState(() {
      _entryIndex = newIndex;
      _amountRaw = _formatAmount(converted);
      _error = null;
    });
  }

  static String _formatAmount(double value) => value == value.truncateToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(2);

  bool get _canProgress {
    if (_amountValue == null) return false;
    return switch (_mode) {
      PayMode.send => _recipient != null && _recipient!.canReceive,
      PayMode.split => _splitPeople.isNotEmpty && _shares != null,
      _ =>
        _recipient != null &&
            _recipient!.canReceive &&
            _recipient!.userId != null,
    };
  }

  static String _keyOf(SendRecipient r) => (r.username ?? '').toLowerCase();

  /// What each person is asked, by lower-cased username. Single-person
  /// modes ask the whole amount; a split asks the equal shares or the
  /// amounts the member set. Null when it cannot be worked out.
  Map<String, double>? get _shares {
    final amount = _amountValue;
    if (amount == null) return null;
    if (_mode != PayMode.split) {
      final r = _recipient;
      return r == null ? null : {_keyOf(r): amount};
    }
    if (_splitPeople.isEmpty) return null;
    return PaymentRequestService.splitShares(
      total: amount,
      keys: [for (final p in _splitPeople) _keyOf(p)],
      overrides: {
        for (final e in _splitOverrides.entries)
          if (_splitPeople.any((p) => _keyOf(p) == e.key)) e.key: e.value,
      },
    );
  }

  /// The one figure for a whole-screen summary: the equal share when every
  /// share is equal, the whole amount for one person, else null.
  double? get _requestShare {
    final m = _shares;
    if (m == null || m.isEmpty) return null;
    final first = m.values.first;
    return m.values.every((v) => v == first) ? first : null;
  }

  Future<void> _editShare(SendRecipient person) async {
    final key = _keyOf(person);
    final result = await showShareAmountSheet(
      context,
      name: person.name,
      current: _shares?[key],
    );
    if (result == null || !mounted) return;
    setState(() {
      if (result <= 0) {
        _splitOverrides.remove(key);
      } else {
        _splitOverrides[key] = result;
      }
      _error = null;
    });
  }

  /// "Request link": a LINK request, then the sheet with the QR and the
  /// link the server issued. Nothing is shown unless the server returned a
  /// link.
  Future<void> _requestLink() async {
    if (_linkBusy || _requesting) return;
    final amount = _amountValue;
    if (amount == null) return;
    AzamanHaptics.confirm();
    final fingerprint = amount.toStringAsFixed(2);
    if (_linkFingerprint != fingerprint) {
      _linkRef = FinancialOperationRef();
      _linkFingerprint = fingerprint;
    }
    setState(() {
      _linkBusy = true;
      _error = null;
    });
    try {
      final request = await PaymentRequestService(
        ref.read(apiClientProvider),
      ).createLink(amountGhs: amount, ref: _linkRef);
      if (!mounted) return;
      setState(() => _linkBusy = false);
      await showRequestLinkSheet(
        context,
        url: PaymentRequestService.shareUrlOf(request)!,
        amountText: AzMoney.ghs(amount),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _linkBusy = false;
        _error = e is StateError
            ? e.message
            : e is ApiException
            ? e.message
            : 'Could not reach Azaman. Check your connection and try again.';
      });
    }
  }

  void _setMode(PayMode next) {
    if (_stage != _SendStage.compose || next == _mode) return;
    AzamanHaptics.toggle();
    setState(() {
      _mode = next;
      _error = null;
      // Payment requests are in cedis: the cedi is the money. A USDC entry
      // converts back to the cedi (or stays put if the rate is unusable).
      if (next.isRequest && _entryIndex != 0) {
        final converted = _convertEntry(CurrencyCatalog.sendEntryUnits[0], _liveRate());
        if (converted != null || _amountRaw.isEmpty) {
          _entryIndex = 0;
          if (converted != null) _amountRaw = _formatAmount(converted);
        }
      }
      // Moving between one-person modes keeps the person; split starts from
      // its own list, seeded with the chosen person when there is one.
      if (next == PayMode.split &&
          _splitPeople.isEmpty &&
          _recipient != null &&
          _recipient!.canReceive) {
        _splitPeople = [_recipient!];
      }
    });
  }

  Future<void> _chooseSplitPeople() async {
    if (_requesting) return;
    AzamanHaptics.nav();
    final picked = await showMultiRecipientSheet(
      context,
      initial: _splitPeople,
      discovery: widget.discovery,
    );
    if (picked != null && mounted) {
      setState(() {
        _splitPeople = picked;
        _recipientChosenByUser = picked.isNotEmpty;
        _error = null;
      });
    }
  }

  Future<void> _editNote() async {
    final note = await showPayNoteSheet(
      context,
      initial: _referenceController.text,
    );
    if (note != null && mounted) {
      setState(() => _referenceController.text = note);
    }
  }

  /// Request, Split and Pay for me. Moves no money: it asks. Done is shown
  /// only after the server confirmed every request; a partial failure keeps
  /// the composition, says who is still missing, and a retry skips the ones
  /// already created.
  Future<void> _submitRequests() async {
    if (_requesting || !_canProgress) return;
    final shares = _shares;
    final people = _mode.isMulti ? _splitPeople : [_recipient!];
    if (shares == null || shares.values.any((v) => v <= 0)) {
      setState(
        () => _error = _mode.isMulti
            ? 'Those amounts do not fit the bill. Adjust them and try again.'
            : 'That amount is too small to ask for.',
      );
      return;
    }
    AzamanHaptics.confirm();
    setState(() {
      _requesting = true;
      _error = null;
    });
    final service = PaymentRequestService(ref.read(apiClientProvider));
    final missing = <String>[];
    String? lastError;
    for (final person in people) {
      final userId = person.userId;
      final share = shares[_keyOf(person)]!;
      final key = '${person.username}|${share.toStringAsFixed(2)}';
      if (_requestsCreated.contains(key)) continue;
      if (userId == null) {
        missing.add(person.name);
        lastError = 'That person cannot be asked yet.';
        continue;
      }
      try {
        await service.createDirect(
          amountGhs: share,
          recipientUserId: userId,
          ref: _requestRefs.putIfAbsent(key, FinancialOperationRef.new),
        );
        _requestsCreated.add(key);
      } on ApiException catch (e) {
        missing.add(person.name);
        lastError = e.message;
      } catch (_) {
        missing.add(person.name);
        lastError = 'Could not reach Azaman. Check your connection.';
      }
    }
    if (!mounted) return;
    setState(() {
      _requesting = false;
      if (missing.isEmpty) {
        _requestDone = true;
        _requestCount = people.length;
        _requestEach = _requestShare ?? _amountValue ?? 0;
        _requestVaries = _requestShare == null;
        _stage = _SendStage.done;
      } else {
        final done = people.length - missing.length;
        _error = done > 0
            ? 'Asked $done of ${people.length}. ${missing.join(', ')} did not '
                  'go through: $lastError Tap again to retry them.'
            : (lastError ?? 'The request did not go through.');
      }
    });
  }

  void _onKeypadKey(String key) {
    setState(() => _amountRaw = AmountInput.applyKey(_amountRaw, key));
  }

  Future<void> _chooseRecipient() async {
    if (_stage == _SendStage.sending) return;
    AzamanHaptics.nav();
    final picked = await showRecipientSelectorSheet(
      context,
      currentRecipient: _recipient,
      discovery: widget.discovery,
    );
    if (picked != null && mounted) {
      setState(() {
        _recipient = picked;
        // Only a recipient the USER picked in this session counts as
        // meaningful input — a toFriend/send-again prefill alone must
        // never trigger the exit prompt.
        _recipientChosenByUser = true;
        _error = null;
      });
    }
  }

  /// One tap on a face in the Recent rail: the same explicit selection as
  /// the sheet (the friend row carries the live friendshipId).
  void _pickRecent(SendRecipient picked) {
    if (_stage == _SendStage.sending) return;
    AzamanHaptics.toggle();
    if (_mode.isMulti) {
      // In a split a tap on a face adds (or removes) that friend.
      final key = (picked.username ?? '').toLowerCase();
      setState(() {
        final has = _splitPeople.any(
          (p) => (p.username ?? '').toLowerCase() == key,
        );
        _splitPeople = has
            ? [
                for (final p in _splitPeople)
                  if ((p.username ?? '').toLowerCase() != key) p,
              ]
            : [..._splitPeople, picked];
        _recipientChosenByUser = _splitPeople.isNotEmpty;
        _error = null;
      });
      return;
    }
    setState(() {
      _recipient = picked;
      _recipientChosenByUser = true;
      _error = null;
    });
  }

  Future<void> _scanRecipient() async {
    if (_stage == _SendStage.sending) return;
    final picked = await showRecipientSelectorSheet(
      context,
      currentRecipient: _recipient,
      discovery: widget.discovery,
      openScannerOnShow: true,
    );
    if (picked != null && mounted) {
      setState(() {
        _recipient = picked;
        _recipientChosenByUser = true;
        _error = null;
      });
    }
  }

  void _clearRecipient() {
    if (_stage == _SendStage.sending) return;
    AzamanHaptics.nav();
    setState(() {
      _recipient = null;
      _recipientChosenByUser = false;
      _error = null;
    });
  }

  void _openReview() {
    if (!_canProgress) return;
    final amount = _amountValue!;
    final rate = _liveRate();

    // Fail closed: a GHS composition whose USDC wire amount cannot be
    // derived at a VALID rate never reaches review — no fake amount, no
    // zero conversion, no silent use of a display-only rate.
    final wire = _wireAmount(amount: amount, rate: rate);
    if (wire == null) {
      setState(
        () => _error = _entryUnit == CurrencyCatalog.ghs
            ? 'Exchange rate unavailable — enter the amount in USDC instead, '
                  'or try again in a moment.'
            : 'Enter an amount greater than zero to continue.',
      );
      return;
    }

    AzamanHaptics.confirm();
    setState(() {
      // THE FREEZE: the exact wire amount + the rate snapshot it was
      // derived at. Review and commit use only these frozen numbers.
      _frozenRate = rate;
      _frozenUsdc = wire;
      _frozenEntry = amount;
      _stage = _SendStage.review;
      _error = null;
    });
  }

  void _backToCompose() {
    // PR #165 review finding 2: while the outcome of a committed attempt
    // is UNKNOWN, the amount/recipient/reference are FROZEN — editing the
    // composition before the durable operation is resolved could silently
    // start a materially different financial operation while the prior
    // one is unresolved (and fails closed at the service layer if forced).
    if (_stage == _SendStage.sending || _stage == _SendStage.unknown) return;
    // Edit path: the entered amount AND the recipient are preserved —
    // going back never discards the user's composition.
    setState(() => _stage = _SendStage.compose);
  }

  // ── The money action ────────────────────────────────────────────────────

  /// The ONLY path into the money action. Reached exclusively from the
  /// SlideToConfirm gesture on the review stage, never from a bare tap.
  /// The biometric gate runs FIRST when the user has enabled biometric
  /// lock; cancellation re-arms the slider and NEVER executes the
  /// transfer (the send money screen's financial action inherits the
  /// audited TransferModal contract, PR #165 review finding 1).
  void _confirmSlide() {
    AzamanBiometricGate.runSync(
      context,
      _commit,
      reason: 'Authenticate to send funds',
      onCancelled: () => _slideKey.currentState?.reset(),
    );
  }

  /// Commits the transfer through the canonical durable rail. Duplicate
  /// submission is blocked here AND by the disabled slide AND by the
  /// backend's idempotency claim — widget-level protection is never the
  /// only layer.
  Future<void> _commit() async {
    final recipient = _recipient;
    final amount =
        _frozenUsdc; // the EXACT reviewed wire amount — never recomputed
    if (_stage == _SendStage.sending) return;
    if (recipient == null || !recipient.canReceive || amount == null) return;

    // Quote revalidation (fail closed): a GHS-derived wire amount is only
    // valid at the rate the user reviewed. If the live rate has moved or
    // become unusable, the composition returns to compose for
    // recalculation and a FRESH review — the confirmed amount is never
    // silently altered after confirmation.
    if (_entryUnit == CurrencyCatalog.ghs) {
      final live = await _commitRate();
      if (!mounted) return;
      if (live == null || _frozenRate == null || live != _frozenRate) {
        if (!mounted) return;
        setState(() {
          _stage = _SendStage.compose;
          _frozenRate = null;
          _frozenUsdc = null;
          _frozenEntry = null;
          _error =
              'The exchange rate changed since you reviewed the '
              'amount. Review the new amount before sending.';
        });
        _rearmRetrySlider();
        AzamanHaptics.warn();
        return;
      }
    }

    final myUsername = ref.read(authProvider).user?.username;
    if (myUsername != null && myUsername == recipient.username) {
      setState(() => _error = "That's you — you can't send to yourself.");
      _rearmRetrySlider();
      return;
    }

    final token = ref.read(authProvider).user?.token;
    if (token == null || token.isEmpty) {
      setState(
        () => _error =
            'Your session needs to be refreshed. Re-open Send to continue.',
      );
      _rearmRetrySlider();
      return;
    }

    final reference = _referenceController.text.trim();

    setState(() {
      _stage = _SendStage.sending;
      _error = null;
    });
    AzamanHaptics.confirm();

    try {
      final commit = widget.sendOverride;
      if (commit != null) {
        await commit(
          recipient.friendshipId!,
          amount,
          reference.isEmpty ? null : reference,
          token,
        );
      } else {
        // The canonical durable rail — protected by require2FA and the
        // idempotency middleware, with the FinancialOperation lifecycle
        // owned by postFinancial. Never bypassed in production.
        await FriendService().sendFunds(
          recipient.friendshipId!,
          amount,
          reference.isEmpty ? null : reference,
          token,
        );
      }
      // 2xx from the canonical service is the only success signal.
      AzamanHaptics.commit();
      AzSound.success();
      if (!mounted) return;
      setState(() => _stage = _SendStage.done);
      // Authoritative account state: re-hydrate from the backend. The
      // balance shown is never locally mutated.
      unawaited(ref.read(authProvider).fetchUserDetails());
      unawaited(ref.read(friendProvider).fetchFriends());
    } on PendingFinancialOperationException {
      // Fail-closed fingerprint change: the flow still holds an UNRESOLVED
      // send and the request changed. Zero wire traffic occurred. The
      // honest path: retry the SAME transfer (the slider is armed for
      // exactly that) so the durable registry resolves the pending
      // instance; a materially different send stays refused until then.
      if (!mounted) return;
      setState(() {
        _stage = _SendStage.unknown;
        _error =
            'A previous transfer of this kind is still resolving. Retry '
            'the same transfer to resolve it first — no new transfer was '
            'started.';
      });
    } on SecondFactorStop catch (e) {
      // The second factor was not given or not accepted. The server refused
      // before anything ran, and the request was not sent again.
      if (!mounted) return;
      setState(() {
        _stage = _SendStage.failed;
        _error = e.message;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      _classifyApiException(e);
    } on SocketException {
      _onAmbiguousOutcome();
    } on TimeoutException {
      _onAmbiguousOutcome();
    } on HttpException {
      _onAmbiguousOutcome();
    } catch (e) {
      if (!mounted) return;
      // FriendService throws Exception('Failed to send funds: <body>') on
      // non-2xx — the body's own `message` is the honest user-facing text
      // when present; anything else stays generic (no internals leaked).
      final raw = e.toString();
      if (raw.contains('ClientException') || raw.contains('Connection')) {
        _onAmbiguousOutcome();
        return;
      }
      final msgMatch = RegExp(
        r'"message"\s*:\s*"([^"]+)"',
      ).firstMatch(raw)?.group(1);
      if (msgMatch != null) {
        setState(() {
          _stage = _SendStage.failed;
          _error = msgMatch;
        });
      } else {
        setState(() {
          _stage = _SendStage.failed;
          _error = 'The transfer could not be completed. Please try again.';
        });
      }
    }
    // Recoverability: every terminal outcome except success leaves the
    // slide armed for the identical retry. The success path builds the
    // done stage (no slider), so it is excluded by design.
    if (_stage == _SendStage.failed || _stage == _SendStage.unknown) {
      _rearmRetrySlider();
    }
  }

  void _classifyApiException(ApiException e) {
    // A refusal at the second factor (verification down, a grant that did
    // not match, a spent code) says exactly what happened: nothing ran.
    final stop = secondFactorStopText(e);
    if (stop != null) {
      setState(() {
        _stage = _SendStage.failed;
        _error = stop;
      });
      return;
    }
    final statusCode = e.statusCode;
    final body = e.message;
    // PR #165 review finding 2: 409 (idempotent replay collision), 429
    // (rate limited — the request may have been processed before the
    // limiter answered) and every 5xx are UNKNOWN outcomes unless the
    // financial contract proves otherwise. The durable layer RETAINS the
    // operation identity for exactly these statuses
    // (postFinancial: retire on 2xx and definitive pre-economic 4xx,
    // retain on 401/409/429, 5xx and network loss) — the screen must not
    // contradict it by calling the transfer "failed" and offering edits.
    if (statusCode == 409 || statusCode == 429 || statusCode >= 500) {
      if (!mounted) return;
      setState(() => _stage = _SendStage.unknown);
      return;
    }
    // 401 that is not a second-factor refusal (those are answered by the
    // API client's prompt): the session or the confirmation was refused.
    if (statusCode == 401 ||
        body.contains('2FA') ||
        body.toLowerCase().contains('two-factor')) {
      setState(() {
        _stage = _SendStage.failed;
        _error =
            'The server did not accept this confirmation. Sign in again if '
            'this keeps happening, then retry.';
      });
      return;
    }
    if (body.contains('INSUFFICIENT_FUNDS') ||
        body.toLowerCase().contains('insufficient')) {
      setState(() {
        _stage = _SendStage.failed;
        _error = 'Insufficient balance for this transfer.';
      });
      return;
    }
    if (statusCode == 403) {
      setState(() {
        _stage = _SendStage.failed;
        _error =
            'The transfer was blocked. Check that you are connected, or contact support.';
      });
      return;
    }
    if (statusCode == 404) {
      setState(() {
        _stage = _SendStage.failed;
        _error =
            'That connection no longer exists. Refresh your friends and try again.';
      });
      return;
    }
    setState(() {
      _stage = _SendStage.failed;
      _error = 'The transfer could not be completed. Please try again.';
    });
  }

  /// The outcome is UNKNOWN — the request may have committed before the
  /// connection dropped. NEVER claim failure. Retry re-runs the SAME
  /// durable operation identity (FriendService's per-friendship flow
  /// ref), so a committed transfer replays its original result instead
  /// of executing twice.
  void _onAmbiguousOutcome() {
    if (!mounted) return;
    setState(() => _stage = _SendStage.unknown);
  }

  // PR #165 review finding 2 (recoverability): every retryable outcome
  // must leave the slide re-armed. didUpdateWidget re-arms on the
  // isLoading true->false edge, but when the failure lands before a
  // sending frame renders (an immediate throw, or a synchronous
  // client-side refusal), the edge never fires and the slider would stay
  // locked at _confirmed=true with no way to retry. Reset explicitly.
  void _rearmRetrySlider() {
    final st = _slideKey.currentState;
    if (st != null && st.mounted) st.reset();
  }

  // ── Build ───────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final baseColors = ref.watch(themeProvider).colors;
    // Every sub-widget of the Send stage reads this palette: glass cards,
    // the sky's ink for text and accent, hairline dividers.
    final colors = AzStageSkin.adapt(baseColors, AzMoneyMood.send);
    final balance = ref.watch(authProvider).user?.availableBalance ?? 0.0;
    final myAzamanId = ref.watch(authProvider).user?.azamanId ?? '';

    // PR #165 review finding 2: while the outcome of the committed
    // attempt is UNKNOWN, ordinary navigation (system back, edge swipe)
    // must never silently abandon the unresolved operation. The pop is
    // intercepted with an explicit decision: retry the exact operation
    // (same durable identity) or acknowledge leaving it pending.
    return PopScope(
      // §C.1 — system back is guarded in TWO states: a submitted attempt
      // with UNKNOWN outcome (existing explicit decision), and a
      // MEANINGFUL unsubmitted compose (the shared draft prompt).
      canPop: _stage != _SendStage.unknown && !_hasMeaningfulDraftInput,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || !mounted) return;
        if (_stage == _SendStage.unknown) {
          _showUnknownPendingDialog();
          return;
        }
        if (_hasMeaningfulDraftInput) {
          _attemptClose();
        }
      },
      child: Scaffold(
        // The Send stage: a dusk sky behind every stage of the flow.
        backgroundColor: baseColors.surface,
        // Workstream B — Send joins the shared transient-surface grammar
        // (rise-from-bottom route + X close + deliberate pull-to-dismiss):
        // the SAME gesture shell Add Cash, Receive and Convert use. The
        // composition, stages, money action and every financial guard are
        // untouched — only the presentation surface changed.
        body: AzMoneyStage(
          mood: AzMoneyMood.send,
          skyPhase: widget.skyPhaseForCaptures,
          child: SafeArea(
          bottom: false,
          child: PullDownDismissibleSurface(
            onDismiss: _attemptClose,
            // PR #165 review finding 2, extended to the pull gesture: an
            // UNKNOWN outcome must never be silently dragged away — the
            // surface asks before committing, and a rejected pull shows
            // the same explicit decision dialog as the system-back guard.
            // §C.1: a committed pull on a MEANINGFUL compose no longer
            // pops — onDismiss routes through the shared draft prompt.
            canDismiss: () => _stage != _SendStage.unknown,
            onDismissRejected: _showUnknownPendingDialog,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SendHeader(
                  key: const ValueKey('send-app-bar'),
                  colors: colors,
                  stage: _stage,
                  mode: _mode,
                  onModeChanged: _setMode,
                  onClose: _attemptClose,
                  onBackToEdit: _backToCompose,
                  recipient: _recipient,
                  lookingUp: _seedLookingUp,
                  onChooseRecipient: _chooseRecipient,
                  onScanRecipient: _scanRecipient,
                  onClearRecipient: _clearRecipient,
                ),
                Expanded(
                  child: switch (_stage) {
                    _SendStage.done => _buildDone(colors),
                    _SendStage.compose => LayoutBuilder(
                      builder: (context, constraints) {
                        final compact = constraints.maxHeight < 620;
                        return _buildCompose(
                          colors,
                          compact,
                          balance,
                          myAzamanId,
                        );
                      },
                    ),
                    _ => _buildReview(colors),
                  },
                ),
              ],
            ),
          ),
        ),
        ),
      ),
    );
  }

  /// §C.1 — is there meaningful unsubmitted work worth a draft? Only the
  /// COMPOSE stage ever qualifies: review is a confirmable state that the
  /// user reaches deliberately, and sending/done/failed/unknown are
  /// submitted-flow states whose durable identity belongs to the server.
  bool get _hasMeaningfulDraftInput =>
      _stage == _SendStage.compose &&
      (_amountRaw.isNotEmpty ||
          _referenceController.text.trim().isNotEmpty ||
          _splitPeople.isNotEmpty ||
          // §C.1 — only a recipient the user actively chose in this
          // session is meaningful; constructor-seeded prefills (toFriend,
          // Send Again, restored drafts already revalidated) are starting
          // state, not work worth a Keep prompt.
          _recipientChosenByUser);

  Map<String, dynamic> _captureDraft() => {
    'amountRaw': _amountRaw,
    'entryIndex': _entryIndex,
    'reference': _referenceController.text.trim(),
    if (_recipient?.azamanId != null) 'recipientAzamanId': _recipient!.azamanId,
  };

  /// §C.1 — the guarded close. Empty compose closes silently; a meaningful
  /// one offers Keep for 5 minutes / Discard / Stay through the SHARED
  /// launcher prompt. Submitted-flow closes keep their existing semantics
  /// (the unknown stage keeps its own explicit decision dialog).
  Future<void> _attemptClose() async {
    final user = ref.read(authProvider).user;
    if (_stage == _SendStage.compose) {
      await guardLauncherClose(
        context: context,
        ref: ref,
        userId: user?.id,
        surface: LauncherSurface.send,
        hasMeaningfulInput: _hasMeaningfulDraftInput,
        capture: _captureDraft,
        doClose: _closeSurface,
      );
      return;
    }
    _closeSurface();
  }

  /// Workstream B — the surface close, identical to Add Cash/Receive:
  /// pop the surface if the stack has it, otherwise return Home.
  void _closeSurface() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      Navigator.of(context, rootNavigator: true).maybePop();
    }
  }

  /// The unknown-outcome pop decision: retry the exact operation (same
  /// durable identity) or explicitly acknowledge leaving it pending on
  /// the account. Leaving is never silent (PR #165 review finding 2).
  Future<void> _showUnknownPendingDialog() async {
    final colors = ref.read(themeProvider).colors;
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('send-unknown-leave-dialog'),
        backgroundColor: colors.card,
        title: Text(
          'This transfer is still pending',
          key: const ValueKey('send-unknown-dialog-title'),
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        content: Text(
          'We could not confirm the result yet. Retrying re-runs the exact '
          'same transfer and never double-sends it. Leaving now keeps it '
          'pending on your account.',
          key: const ValueKey('send-unknown-dialog-body'),
          style: TextStyle(color: colors.textSecondary, fontSize: 13),
        ),
        actions: [
          TextButton(
            key: const ValueKey('send-unknown-dialog-retry'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'Retry transfer',
              style: TextStyle(
                color: colors.accent,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          TextButton(
            key: const ValueKey('send-unknown-dialog-leave'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              'Leave pending',
              style: TextStyle(
                color: colors.textTertiary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    if (leave != true) {
      // Retry resolves the SAME durable operation — fields are frozen so
      // the body is byte-identical.
      if (mounted && _stage == _SendStage.unknown) _commit();
    } else if (mounted && _stage == _SendStage.unknown) {
      // Acknowledged abandonment: leave the pending operation on the
      // account and pop the composer.
      _stage = _SendStage.compose; // release the PopScope guard
      Navigator.of(context).pop(true);
    }
  }

  // ── Compose stage: the Add Cash grammar ─────────────────────────────────

  Widget _buildCompose(
    AzamanColors colors,
    bool compact,
    double balance,
    String myAzamanId,
  ) {
    final bottomInset = MediaQuery.of(context).padding.bottom;
    // The chip is a DISPLAY surface: it follows the user's global display
    // preference (never the local entry wheel) and shows the ledger truth
    // (USDC) alongside its equivalent when the rate is valid.
    final pref = ref.watch(currencyProvider);
    final chipRate = _liveRate();
    final osKeyboardUp = MediaQuery.viewInsetsOf(context).bottom > 0;
    final favourites = ref.watch(favouriteRecipientsProvider);
    // Favourites first, then the rest in friend-list order.
    final allPeople = RecipientDiscoveryService.fromFriendRows(
      ref.watch(friendProvider).friends,
    ).where((r) => r.canReceive).toList();
    bool isFav(SendRecipient r) =>
        favourites.contains((r.username ?? '').toLowerCase());
    final recentPeople = [
      ...allPeople.where(isFav),
      ...allPeople.where((r) => !isFav(r)),
    ].take(8).toList();
    final isRequestMode = _mode.isRequest;
    final share = _requestShare;

    final skin = AzStageSkin.maybeOf(context);
    final ink = skin?.ink ?? colors.textPrimary;
    final inkMuted = skin?.inkMuted ?? colors.textSecondary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // The Party: who this is going to, drawn once. No one
                  // chosen yet: a dashed squircle ("Who?") and a rail of
                  // faces, one tap to pick.
                  if (_mode.isMulti)
                    SplitParty(
                      people: _splitPeople,
                      onChoose: _chooseSplitPeople,
                      compact: compact,
                      shareText: share != null
                          ? '${AzMoney.ghs(share)} each'
                          : (_shares != null ? 'Custom amounts' : null),
                    )
                  else
                    SendParty(
                      dangerColor: colors.danger,
                      recipient: _recipient,
                      lookingUp: _seedLookingUp,
                      onChoose: _chooseRecipient,
                      onClear: _clearRecipient,
                      compact: compact,
                      starred: favourites.contains(
                        (_recipient?.username ?? '').toLowerCase(),
                      ),
                      onToggleStar:
                          (_recipient?.username != null && _recipient!.canReceive)
                          ? () => ref
                                .read(favouriteRecipientsProvider.notifier)
                                .toggle(_recipient!.username)
                          : null,
                    ),
                  if (_mode.isMulti && _splitPeople.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    SplitSharesList(
                      people: _splitPeople,
                      shares: _shares,
                      overridden: {
                        for (final p in _splitPeople)
                          if (_splitOverrides.containsKey(_keyOf(p))) _keyOf(p),
                      },
                      onEdit: _editShare,
                    ),
                  ],
                  if ((_mode.isMulti || _recipient == null) &&
                      recentPeople.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    RecentPeopleRail(
                      people: recentPeople,
                      onPick: _pickRecent,
                      onSearch: _mode.isMulti
                          ? _chooseSplitPeople
                          : _chooseRecipient,
                      starred: favourites,
                    ),
                  ],
                  SizedBox(height: compact ? 8 : 18),
                  // The amount, centred: the inline wheel chooses what the
                  // digits mean (GHANA-FIRST, LOCAL to this transaction) and
                  // a switch CONVERTS the amount. The wheel keeps its 44dp
                  // target; only the FIGURE ever shrinks to fit.
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      if (isRequestMode)
                        // Requests are always in cedis: a quiet symbol, no
                        // wheel.
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Text(
                            _entryUnit.symbol,
                            key: const ValueKey('send-amount-currency'),
                            style: AzStageType.amount(inkMuted, size: compact ? 28 : 34),
                          ),
                        )
                      else
                        CurrencyWheelToggle(
                          key: const ValueKey('send-amount-currency'),
                          axis: CurrencyWheelAxis.vertical,
                          options: CurrencyCatalog.sendEntryUnits,
                          selectedIndex: _entryIndex,
                          onChanged: _onEntryUnitChanged,
                        ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: OdometerNumber(
                            value: _amountDisplay,
                            // Inter, tabular: digits never jitter while
                            // typing (the odometer's own requirement).
                            style: AzStageType.amount(ink, size: compact ? 54 : 68),
                            semanticsLabel: '$_amountDisplay ${_entryUnit.symbol}',
                          ),
                        ),
                      ),
                      // Optical balance for the wheel on the left.
                      SizedBox(width: compact ? 24 : 40),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // One line of truth under the amount (Wise-style): what
                  // this costs and when it arrives. The backend rail charges
                  // no fee, so "No fee" is stated, not invented.
                  Builder(
                    builder: (_) {
                      final amount = _amountValue;
                      final rate = _liveRate();
                      final other = _entryUnit == CurrencyCatalog.ghs
                          ? CurrencyCatalog.usdc
                          : CurrencyCatalog.ghs;
                      String line = switch (_mode) {
                        PayMode.send => 'No fee  ·  Arrives instantly',
                        PayMode.request => _recipient == null
                            ? 'They get a request to pay you'
                            : '${_recipient!.name.split(' ').first} gets a request to pay you',
                        PayMode.split => _splitPeople.isEmpty
                            ? 'Everyone pays an equal share'
                            : 'You and ${_splitPeople.length} · equal shares',
                        PayMode.payForMe => _recipient == null
                            ? 'Ask a friend to cover this'
                            : 'Asks ${_recipient!.name.split(' ').first} to cover this',
                      };
                      // The cedi is the money; the equivalent is shown only
                      // when the member typed in USDC (their own opt-in).
                      if (!isRequestMode &&
                          amount != null &&
                          other == CurrencyCatalog.ghs) {
                        final converted = CurrencyMath.convert(
                          amount: amount,
                          from: _entryUnit,
                          to: other,
                          ghsPerUsdc: rate ?? 0,
                        );
                        line = converted == null
                            ? 'GH₵ equivalent unavailable — rate not loaded yet'
                            : '≈ ${AzMoney.ghs(converted)}  ·  No fee';
                      }
                      return Text(
                        line,
                        key: const ValueKey('send-amount-equivalent'),
                        textAlign: TextAlign.center,
                        style: AzStageType.line(inkMuted),
                      );
                    },
                  ),
                  const SizedBox(height: 6),
                  if (!isRequestMode)
                    _BalanceChip(
                      colors: colors,
                      balance: balance,
                      myAzamanId: myAzamanId,
                      ghsFirst: pref == DisplayCurrency.ghs,
                      rate: chipRate,
                    ),
                  // The note: one line with an emoji, shown as the subtitle
                  // of the transfer. Requests carry no note on the server,
                  // so the line is offered for transfers only.
                  if (_mode == PayMode.send) ...[
                    const SizedBox(height: 10),
                    PayNoteLine(
                      note: _referenceController.text.trim(),
                      onTap: _editNote,
                      ink: ink,
                      muted: inkMuted,
                      fill: skin?.glass,
                    ),
                  ],
                  // Only when there is a real choice of source. Today the
                  // Azaman balance is the only one, so nothing is drawn.
                  PayingFromLine(
                    sources: const [PaySource('balance', 'Azaman balance')],
                    selectedId: 'balance',
                    onChanged: (_) {},
                    muted: inkMuted,
                  ),

                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    _ErrorText(colors: colors, message: _error!),
                  ],
                ],
              ),
            ),
          ),
        ),

        // Keypad + CTA anchored to the bottom; never scrolls, never hides
        // behind the bottom navigation (safe-area inset included).
        //
        // WORKSTREAM C — short-viewport rebalance: while the OS keyboard
        // (a text field: recipient/reference input) holds the lower screen,
        // the amount keypad is NOT the active input and the two surfaces
        // cannot both own the bottom — on 320×540+300dp inset the anchored
        // pair overflowed by ~125dp. The keypad therefore steps aside for
        // the OS keyboard (input surface handoff, 44dp targets untouched
        // on both) and returns the instant the keyboard closes. The amount
        // stays editable the moment the OS keyboard is dismissed; the CTA
        // and scrollable compose column always remain reachable.
        // The lower tone: the keypad and the one action, on the member's
        // card colour, meeting the upper tone in the shared soft blend.
        AzStageLower(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!osKeyboardUp)
                Padding(
                  padding: const EdgeInsets.fromLTRB(28, 4, 28, 0),
                  child: AmountKeypad(
                    onKey: _onKeypadKey,
                    enabled: _stage != _SendStage.sending,
                    rowHeight: compact ? 46 : 54,
                  ),
                ),
              Padding(
                padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + bottomInset),
                child: isRequestMode
                    ? Row(
                        children: [
                          if (_mode == PayMode.request) ...[
                            Expanded(
                              flex: 2,
                              child: AzStageSecondaryButton(
                                key: const ValueKey('send-cta-link'),
                                label: _linkBusy ? 'Making…' : 'Link',
                                enabled:
                                    _amountValue != null &&
                                    !_linkBusy &&
                                    !_requesting,
                                onTap: _requestLink,
                              ),
                            ),
                            const SizedBox(width: 10),
                          ],
                          Expanded(
                            flex: 3,
                            child: AzStagePrimaryButton(
                              key: const ValueKey('send-cta-Request'),
                              label: _requesting
                                  ? 'Requesting…'
                                  : switch (_mode) {
                                      PayMode.split => share != null
                                          ? 'Request ${AzMoney.ghs(share)} each'
                                          : 'Request',
                                      PayMode.payForMe => 'Ask to pay for me',
                                      _ => _amountValue == null
                                          ? 'Request'
                                          : 'Request ${AzMoney.ghs(_amountValue!)}',
                                    },
                              enabled: _canProgress && !_requesting,
                              onTap: _submitRequests,
                              semanticsLabel: _canProgress
                                  ? 'Create the payment request'
                                  : _mode.isMulti
                                  ? 'Enter an amount and pick friends to continue'
                                  : 'Enter an amount and choose a friend to continue',
                            ),
                          ),
                        ],
                      )
                    : Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: AzStageSecondaryButton(
                              key: const ValueKey('send-cta-switch-request'),
                              label: 'Request',
                              onTap: () => _setMode(PayMode.request),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 3,
                            child: AzStagePrimaryButton(
                              key: const ValueKey('send-cta-Review'),
                              label: 'Review',
                              enabled: _canProgress,
                              onTap: _openReview,
                              // The unit the user typed, not always USDC.
                              semanticsLabel: _canProgress
                                  ? 'Review transfer of $_amountDisplay ${_entryUnit.code}'
                                  : 'Enter an amount and choose a recipient to continue',
                            ),
                          ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ── Review stage ────────────────────────────────────────────────────────

  Widget _buildReview(AzamanColors colors) {
    final recipient = _recipient!;
    // THE FREEZE: review reads only the frozen snapshot — a live rate move
    // can never silently rewrite what the user is looking at. The commit
    // path revalidates the snapshot before the wire.
    final amount = _frozenUsdc ?? _amountValue!;
    final entryAmount = _frozenEntry ?? _amountValue!;
    final entryUnit = _entryUnit;
    final bottomInset = MediaQuery.of(context).padding.bottom;
    final reference = _referenceController.text.trim();
    final sending = _stage == _SendStage.sending;
    final failed = _stage == _SendStage.failed;
    final unknown = _stage == _SendStage.unknown;

    final ctaLabel = sending
        ? 'Sending…'
        : failed
        ? 'Retry transfer'
        : unknown
        ? 'Retry transfer'
        : entryUnit == CurrencyCatalog.ghs
        ? 'Send ${AzMoney.ghs(entryAmount)}'
        : 'Send ${amount.toStringAsFixed(2)} USDC';

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Summary card.
                Container(
                  key: const ValueKey('send-review-card'),
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: colors.card,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: colors.divider),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'TO',
                        style: TextStyle(
                          color: colors.textTertiary,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          AzSquircleAvatar(
                            name: recipient.name,
                            url: recipient.avatarUrl,
                            size: 48,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  recipient.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: colors.textPrimary,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                if (recipient.hasUsername)
                                  Text(
                                    '@${recipient.username!}',
                                    key: const ValueKey('send-review-handle'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: colors.textSecondary,
                                      fontSize: 13,
                                    ),
                                  ),
                                if (recipient.azamanId != null) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    recipient.azamanId!,
                                    style: TextStyle(
                                      color: colors.textTertiary,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          Text(
                            'Friend',
                            key: const ValueKey('send-friend-chip'),
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                      const Divider(height: 28),
                      // GHANA-FIRST REVIEW: the entered amount leads in
                      // the denomination the user chose; the EXACT USDC
                      // amount the backend will transfer is identified
                      // explicitly right under it, plus the frozen rate
                      // it was derived at.
                      // §4 — the pair is always shown under BOTH entry
                      // units: the entry denomination leads; the exact
                      // USDC wire amount (the only thing the backend
                      // transfers) is identified explicitly second.
                      if (entryUnit == CurrencyCatalog.ghs) ...[
                        _ReviewRow(
                          colors: colors,
                          label: 'Amount',
                          value: AzMoney.ghs(entryAmount),
                          valueKey: const ValueKey('send-review-entry-amount'),
                          emphasized: true,
                        ),
                        const SizedBox(height: 12),
                        _ReviewRow(
                          colors: colors,
                          label: 'You send (USDC)',
                          value: '${amount.toStringAsFixed(2)} USDC',
                          valueKey: const ValueKey('send-review-amount'),
                          emphasized: true,
                        ),
                        const SizedBox(height: 12),
                        _ReviewRow(
                          colors: colors,
                          // §2: honest labelling — this is the rate the
                          // USDC amount was DERIVED at, not a guaranteed
                          // provider execution quote.
                          label: 'Rate used to derive the USDC amount',
                          value: '1 USDC = ${AzMoney.ghs(_frozenRate ?? 0)}',
                          valueKey: const ValueKey('send-review-rate'),
                        ),
                        const SizedBox(height: 12),
                      ] else ...[
                        _ReviewRow(
                          colors: colors,
                          label: 'Amount',
                          value: '${amount.toStringAsFixed(2)} USDC',
                          valueKey: const ValueKey('send-review-amount'),
                          emphasized: true,
                        ),
                        const SizedBox(height: 12),
                        _ReviewRow(
                          colors: colors,
                          // Direct USDC entry: the GHS equivalent is a
                          // DISPLAY value — it is never presented as a
                          // separate GHS settlement. Unavailable rate →
                          // the equivalent is named unavailable, never a
                          // false GH₵ 0.00.
                          label: 'GHS equivalent',
                          value:
                              (_frozenRate != null &&
                                  CurrencyMath.isUsableRate(_frozenRate!))
                              ? AzMoney.ghs(
                                  CurrencyMath.convert(
                                        amount: amount,
                                        from: CurrencyCatalog.usdc,
                                        to: CurrencyCatalog.ghs,
                                        ghsPerUsdc: _frozenRate!,
                                      ) ??
                                      0,
                                )
                              : 'Unavailable — rate not loaded',
                          valueKey: const ValueKey(
                            'send-review-ghs-equivalent',
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (_frozenRate != null &&
                            CurrencyMath.isUsableRate(_frozenRate!))
                          _ReviewRow(
                            colors: colors,
                            label: 'Rate used for the equivalent',
                            value: '1 USDC = ${AzMoney.ghs(_frozenRate!)}',
                            valueKey: const ValueKey('send-review-rate'),
                          ),
                      ],
                      const SizedBox(height: 12),
                      // Fee truth: the backend rail records feeUsdc: 0 for
                      // both parties (peerTransferController.sendFunds) —
                      // nothing is invented here.
                      _ReviewRow(colors: colors, label: 'Fee', value: 'No fee'),
                      if (reference.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        _ReviewRow(
                          colors: colors,
                          label: 'Reference',
                          value: reference,
                        ),
                      ],
                    ],
                  ),
                ),

                // Optional reference — travels as the wire's `reference`.
                if (!sending && !failed && !unknown) ...[
                  const SizedBox(height: 14),
                  TextField(
                    key: const ValueKey('send-reference-field'),
                    controller: _referenceController,
                    maxLength: 80,
                    style: TextStyle(color: colors.textPrimary, fontSize: 14),
                    decoration: InputDecoration(
                      hintText: 'Add a reference (optional)',
                      counterText: '',
                      hintStyle: TextStyle(color: colors.textTertiary),
                      filled: true,
                      fillColor: colors.card,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ],

                if (sending) ...[
                  const SizedBox(height: 14),
                  _SendingBanner(colors: colors),
                ],
                if (unknown) ...[
                  const SizedBox(height: 14),
                  _UnknownBanner(colors: colors),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  _ErrorText(colors: colors, message: _error!),
                ],

                const SizedBox(height: 18),

                // Edit preserves everything — review is deliberate, not a
                // trap. Never visible mid-flight AND never while the
                // outcome is UNKNOWN (the composition is frozen until the
                // unresolved operation resolves — PR #165 review finding 2).
                if (!sending && !unknown)
                  ScaleTap(
                    onTap: _backToCompose,
                    child: Text(
                      'Edit amount or recipient',
                      key: const ValueKey('send-review-edit'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: colors.accent,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        AzStageLower(
          child: Builder(
            builder: (context) {
              final skin = AzStageSkin.maybeOf(context)!;
              return Padding(
          padding: EdgeInsets.fromLTRB(20, 16, 20, 12 + bottomInset),
          child: SlideToConfirm(
readersMayConfirm: true,
            key: _slideKey,
            // PR #165 review finding 1: the money action requires the
            // same audited safeguards as the legacy TransferModal —
            // SlideToConfirm (a reflex tap cannot fire it; the thumb
            // snaps back under threshold) with the opt-in
            // AzamanBiometricGate in _confirmSlide. In flight the
            // slider shows progress and rejects drags, so a duplicate
            // gesture can never re-enter _commit. The unknown state
            // re-arms the SAME durable operation identity on retry.
            text: ctaLabel,
            backgroundColor: skin.glass,
            thumbColor: skin.primaryFill,
            onConfirmed: _confirmSlide,
            isLoading: sending,
            enabled: !sending,
          ),
              );
            },
          ),
        ),
      ],
    );
  }

  // ── Result stages ───────────────────────────────────────────────────────

  Widget _buildDone(AzamanColors colors) {
    if (_requestDone) {
      final names = _mode.isMulti
          ? '$_requestCount ${_requestCount == 1 ? 'friend' : 'friends'}'
          : (_recipient?.name ?? 'your friend');
      return SendResultPanel(
        colors: colors,
        sealAccent: azSealAppAccent(ref.watch(themeProvider).cardVariant),
        isRequest: true,
        title: 'Requested',
        amountText: _requestVaries
            ? AzMoney.ghs(_amountValue ?? 0)
            : AzMoney.ghs(_requestEach),
        recipientName: _recipient?.name ?? '',
        recipientUsername: _recipient?.username ?? '',
        detailText: _mode == PayMode.payForMe
            ? 'Asked $names to pay for you'
            : _mode.isMulti
            ? (_requestVaries ? 'split between $names and you' : 'each, from $names')
            : 'from $names',
        footnoteText:
            'Nothing has moved yet. It shows as paid once they accept and pay.',
        onDone: () => Navigator.of(context).pop(true),
      );
    }
    final recipient = _recipient;
    final amount = _frozenUsdc ?? _amountValue;
    final entryAmount = _frozenEntry ?? _amountValue;
    final wasGhs = _entryUnit == CurrencyCatalog.ghs;
    return SendResultPanel(
      colors: colors,
      sealAccent: azSealAppAccent(ref.watch(themeProvider).cardVariant),
      // GHANA-FIRST SUCCESS: the amount the user entered leads; the USDC
      // actually transferred on the wire is identified separately and
      // labelled as the transfer — an equivalent is never presented as
      // proof that funds settled in that currency.
      amountText: wasGhs
          ? AzMoney.ghs(entryAmount ?? 0)
          : '${(amount ?? 0).toStringAsFixed(2)} USDC',
      // §4: under USDC entry the cedi equivalent rides second when the
      // frozen rate is valid; an unavailable rate is named honestly — a
      // false GH₵ 0.00 equivalent is never shown. The label keeps the
      // truth clear: the WIRE amount is the USDC one.
      secondaryAmountText: wasGhs
          ? '${(amount ?? 0).toStringAsFixed(2)} USDC'
          : (_frozenRate != null && CurrencyMath.isUsableRate(_frozenRate!)
                ? AzMoney.ghs(
                    CurrencyMath.convert(
                          amount: amount ?? 0,
                          from: CurrencyCatalog.usdc,
                          to: CurrencyCatalog.ghs,
                          ghsPerUsdc: _frozenRate!,
                        ) ??
                        0,
                  )
                : 'GHS equivalent unavailable — rate not loaded'),
      secondaryAmountLabel: wasGhs
          ? 'Transferred on the wire as'
          : 'Equivalent in cedis (display only — the transfer settled in USDC)',
      recipientName: recipient?.name ?? '',
      // RAW canonical username (unprefixed) — the panel's AtHandle
      // formatter adds the glyph at most once, or nothing when there is
      // no real handle. '@@ama' can never render again.
      recipientUsername: recipient?.username ?? '',
      onDone: () {
        // Correct navigation semantics: pop the composer with a positive
        // result so the originating screen (Home or chat) refreshes.
        Navigator.of(context).pop(true);
      },
    );
  }
}

// ── Shared sub-widgets ────────────────────────────────────────────────────

class _BalanceChip extends StatelessWidget {
  const _BalanceChip({
    required this.colors,
    required this.balance,
    required this.myAzamanId,
    required this.ghsFirst,
    required this.rate,
  });
  final AzamanColors colors;
  final double balance;
  final String myAzamanId;

  /// Global display preference ordering. The USDC ledger value stays the
  /// financial authority either way — only the presentation order moves.
  final bool ghsFirst;

  /// Validated GHS-per-USDC rate, or null when no honest equivalent can
  /// be shown (then the chip shows the ledger value alone).
  final double? rate;

  @override
  Widget build(BuildContext context) {
    // The cedi is authoritative: the available line is in cedis, or an em
    // dash when no valid rate is loaded. The USDC ledger figure never leads
    // here (and never appears at all unless the member typed in USDC).
    final hasRate = rate != null && CurrencyMath.isUsableRate(rate!);
    final primary = hasRate ? AzMoney.ghs(balance * rate!) : '—';
    const secondary = '';
    final skin = AzStageSkin.maybeOf(context);
    final muted = skin?.inkMuted ?? colors.textTertiary;
    final ink = skin?.ink ?? colors.textPrimary;
    return Semantics(
      key: const ValueKey('send-balance-chip'),
      label: 'Available: $primary${secondary.isEmpty ? '' : ', $secondary'}',
      excludeSemantics: true,
      child: Text.rich(
        TextSpan(children: [
          TextSpan(text: primary, style: AzStageType.line(ink).copyWith(fontWeight: FontWeight.w600)),
          TextSpan(text: ' available', style: AzStageType.line(muted)),
          if (secondary.isNotEmpty)
            TextSpan(text: '  ·  $secondary', style: AzStageType.line(muted)),
        ]),
        textAlign: TextAlign.center,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

class _ReviewRow extends StatelessWidget {
  const _ReviewRow({
    required this.colors,
    required this.label,
    required this.value,
    this.valueKey,
    this.emphasized = false,
  });
  final AzamanColors colors;
  final String label;
  final String value;
  final Key? valueKey;

  /// The primary figures (entered amount, wire amount) render heavier so
  /// the hierarchy is unmistakable — per the GHS-first review contract.
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    // The VALUE is the fact being confirmed, so it is never truncated; the
    // label wraps instead (it used to swallow the row and cut the rate to
    // "1 …").
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Expanded(
          child: Text(
            label,
            // Wraps, never clips: a long label lost its last word at 2 lines.
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Text(
          value,
          key: valueKey,
          maxLines: 1,
          style: TextStyle(
            color: colors.textPrimary,
            fontFamily: AzText.numericFamily,
            fontFeatures: AzText.tabular,
            fontSize: emphasized ? 17 : 14.5,
            fontWeight: emphasized ? FontWeight.w700 : FontWeight.w600,
            letterSpacing: -0.2,
          ),
        ),
      ],
    );
  }
}

/// Ambiguous-outcome banner: the transfer may ALREADY have committed.
/// Never claims failure; retrying is safe (same durable identity) but the
/// user is told to check their history first.
class _UnknownBanner extends StatelessWidget {
  const _UnknownBanner({required this.colors});
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('send-unknown-banner'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.danger.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.help_outline, size: 18, color: colors.danger),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'We couldn\'t confirm the transfer — it may have gone through. '
              'Check your balance and history before retrying; a retry never '
              'double-sends the same transfer.',
              style: TextStyle(color: colors.textSecondary, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

class _SendingBanner extends StatelessWidget {
  const _SendingBanner({required this.colors});
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('send-sending-banner'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Sending… keep this screen open.',
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorText extends StatelessWidget {
  const _ErrorText({required this.colors, required this.message});
  final AzamanColors colors;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Text(
      message,
      key: const ValueKey('send-error-text'),
      style: TextStyle(color: colors.danger, fontSize: 12),
    );
  }
}

class _SendHeader extends StatelessWidget {
  const _SendHeader({
    super.key,
    required this.colors,
    required this.stage,
    required this.mode,
    required this.onModeChanged,
    required this.onClose,
    required this.onBackToEdit,
    required this.recipient,
    required this.lookingUp,
    required this.onChooseRecipient,
    required this.onScanRecipient,
    required this.onClearRecipient,
  });

  final AzamanColors colors;
  final _SendStage stage;
  final PayMode mode;
  final ValueChanged<PayMode> onModeChanged;
  final VoidCallback onClose;
  final VoidCallback onBackToEdit;
  final SendRecipient? recipient;
  final bool lookingUp;
  final VoidCallback onChooseRecipient;
  final VoidCallback onScanRecipient;
  final VoidCallback onClearRecipient;

  bool get _showsBackToEdit =>
      stage == _SendStage.review ||
      stage == _SendStage.sending ||
      stage == _SendStage.unknown;

  @override
  Widget build(BuildContext context) {
    final frozen = stage == _SendStage.sending || stage == _SendStage.unknown;
    final ink = AzStageSkin.maybeOf(context)?.ink ?? colors.textPrimary;
    // The bar carries only chrome: close, the page's name, scan. The other
    // person lives in the Party below it; nothing about the wallet is up here.
    final title = _showsBackToEdit
        ? 'Review transfer'
        : stage == _SendStage.done
        ? ''
        : 'Send';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: Row(
        children: [
          // The key stays on the IgnorePointer so the frozen contract
          // stays testable from outside.
          IgnorePointer(
            key: const ValueKey('send-edit-back'),
            ignoring: frozen,
            child: AzStageRoundButton(
              icon: _showsBackToEdit
                  ? HugeIconsStroke.arrowLeft01
                  : HugeIconsStroke.cancel01,
              onTap: _showsBackToEdit ? onBackToEdit : onClose,
              semanticsLabel: _showsBackToEdit ? 'Back to edit' : 'Close Send',
            ),
          ),
          Expanded(
            child: Center(
              child: stage == _SendStage.compose
                  // The mode switch is the title: Send, Request, Split or
                  // Pay for me, one tap each.
                  ? Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: PayModeSwitch(
                        key: const ValueKey('pay-mode-switch'),
                        mode: mode,
                        onChanged: onModeChanged,
                      ),
                    )
                  : Text(
                      title,
                      key: const ValueKey('send-stage-title'),
                      style: AzStageType.pillTitle(ink).copyWith(fontSize: 17),
                    ),
            ),
          ),
          if (_showsBackToEdit || stage == _SendStage.done)
            const SizedBox(width: 44)
          else
            AzStageRoundButton(
              key: const ValueKey('send-top-qr'),
              icon: HugeIconsStroke.qrCodeScan,
              onTap: onScanRecipient,
              semanticsLabel: 'Scan recipient QR code',
            ),
        ],
      ),
    );
  }
}
