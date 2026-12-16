// AZAMAN — DEMO BILLS GATEWAY (demo builds only)
//
// The owner's instruction was explicit: build the whole Bills experience now,
// and wire it to real routes once the backend contract is agreed. So the flow
// has to be walkable today — which means SOMETHING has to answer the gateway.
//
// This is that something, and it is quarantined by two rules:
//   1. billsGatewayProvider only returns it when AppConfig.demoMode is true AND
//      the build is not production, the same rule the unlock demo PIN uses.
//   2. `isDemo` is true, so every screen that can show money from here says
//      "Demo data" on its face. A demo receipt can never look like a real one.
//
// It is deterministic (no clock, no random, no network) so tests and captures
// are stable, and it holds no personal data.
import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/demo/demo_wallet.dart';
import 'package:azaman/services/bills/bills_gateway.dart';

class DemoBillsGateway implements BillsGateway {
  DemoBillsGateway({DateTime? now})
    : _now = now ?? DateTime(2026, 10, 30, 12),
      _live = false,
      _plain = _BillsStore(),
      _clock = null;

  /// The gateway the running demo uses. Unlike the plain one it answers like
  /// the demo server does: it waits, it fails when the DEMO menu says the
  /// network is down, a payment takes the money from the demo wallet and sits
  /// as "processing" until the provider answers, and the people asked to pay a
  /// bill answer on their own clock. Its data lives in the demo session, so
  /// "Reset demo data" clears it.
  DemoBillsGateway.session()
    : _now = DateTime(2026, 10, 30, 12),
      _live = true,
      _plain = null,
      _clock = DateTime.now;

  final DateTime _now;
  final bool _live;
  final _BillsStore? _plain;

  /// The live demo reads its session each time, so a reset empties it.
  _BillsStore get _store => _plain ?? _storeOf(DemoState.instance);
  final DateTime Function()? _clock;

  /// How long the provider takes to confirm a payment, and how long the person
  /// asked to pay takes to answer. Test seams.
  static Duration providerAnswers = const Duration(seconds: 6);
  static Duration personAnswers = const Duration(seconds: 15);

  static _BillsStore _storeOf(DemoState s) =>
      (s.bucket('bills')['store'] ??= _BillsStore(seeded: true)) as _BillsStore;

  List<SavedBillAccount> get _accounts => _store.accounts;
  List<BillPaymentReceipt> get _receipts => _store.receipts;
  List<BillPaymentRequest> get _requests => _store.requests;
  Map<String, BillQuote> get _quotes => _store.quotes;
  Map<String, BillLookup> get _lookups => _store.lookups;
  int get _seq => _store.seq;
  set _seq(int v) => _store.seq = v;

  DateTime get _at => _clock?.call() ?? _now;

  Future<void> _gate(String what, {bool change = true}) async {
    if (_live) await DemoServer.gate('bills:$what', change: change);
  }

  /// Meter/account numbers the demo recognises. Anything else "is not found",
  /// so the not-found path is walkable too.
  static const Map<String, String> _known = {
    'ecg-001': 'AMA MENSAH',
    'gw-002': 'KOFI BOATENG',
    'dstv-003': 'ADWOA OWUSU',
  };

  static const List<BillsCategory> _categories = [
    BillsCategory(id: 'airtime', label: 'Airtime & Data', billerCount: 2),
    BillsCategory(id: 'electricity', label: 'Electricity', billerCount: 1),
    BillsCategory(id: 'water', label: 'Water', billerCount: 1),
    BillsCategory(id: 'tv', label: 'Television', billerCount: 1),
    BillsCategory(id: 'internet', label: 'Internet', billerCount: 0),
  ];

  static const List<Biller> _billers = [
    Biller(
      id: 'mtn-airtime',
      categoryId: 'airtime',
      name: 'MTN airtime',
      identifierLabel: 'Phone number',
      canLookup: false,
      identifierHint: '024 000 0000',
    ),
    Biller(
      id: 'mtn-data',
      categoryId: 'airtime',
      name: 'MTN data',
      identifierLabel: 'Phone number',
      canLookup: false,
      identifierHint: '024 000 0000',
    ),
    Biller(
      id: 'ecg',
      categoryId: 'electricity',
      name: 'Electricity Company of Ghana',
      identifierLabel: 'Meter number',
      canLookup: true,
      identifierHint: 'Try ecg-001',
    ),
    Biller(
      id: 'gwater',
      categoryId: 'water',
      name: 'Ghana Water Company',
      identifierLabel: 'Account number',
      canLookup: true,
      identifierHint: 'Try gw-002',
    ),
    Biller(
      id: 'dstv',
      categoryId: 'tv',
      name: 'DStv',
      identifierLabel: 'Smartcard number',
      canLookup: true,
      identifierHint: 'Try dstv-003',
    ),
  ];

  @override
  bool get isDemo => true;

  @override
  Future<BillsAvailability> availability() async =>
      const BillsAvailability(isAvailable: true, categories: _categories);

  @override
  Future<List<Biller>> billers({String? categoryId}) async => categoryId == null
      ? _billers
      : _billers.where((b) => b.categoryId == categoryId).toList();

  @override
  Future<BillLookup> lookup({
    required String billerId,
    required String identifier,
  }) async {
    await _gate('lookup', change: false);
    final biller = _billers.firstWhere((b) => b.id == billerId);
    final normalized = identifier.trim().toLowerCase();
    final holder = _known[normalized];
    if (holder == null) {
      throw const BillsLookupNotFoundException();
    }
    final lookup = BillLookup(
      billerId: biller.id,
      billerName: biller.name,
      identifierMasked: _mask(identifier),
      holderName: holder,
    );
    _lookups['$billerId:$normalized'] = lookup;
    return lookup;
  }

  @override
  Future<List<SavedBillAccount>> savedAccounts() async {
    await _gate('accounts', change: false);
    return List.unmodifiable(_accounts);
  }

  @override
  Future<SavedBillAccount> saveAccount({
    required String billerId,
    required String identifier,
    String? alias,
    int? reminderDayOfMonth,
  }) async {
    await _gate('save');
    final biller = _billers.firstWhere((b) => b.id == billerId);
    final lookup = await this.lookup(
      billerId: billerId,
      identifier: identifier,
    );
    final account = SavedBillAccount(
      id: 'acct-${++_seq}',
      billerId: biller.id,
      billerName: biller.name,
      categoryId: biller.categoryId,
      identifierMasked: lookup.identifierMasked,
      holderName: lookup.holderName,
      alias: (alias != null && alias.trim().isNotEmpty) ? alias.trim() : null,
      // DEMO capabilities, stated here rather than inherited. The production
      // defaults now fail closed, and this gateway is the only thing allowed to
      // claim a demo can quote and pay.
      canQuote: true,
      canPay: true,
      // Only ever what the member typed; the demo invents no due day.
      reminderDayOfMonth: reminderDayOfMonth,
    );
    _accounts
      ..removeWhere((a) => a.identifierMasked == account.identifierMasked)
      ..add(account);
    return account;
  }

  @override
  Future<SavedBillAccount> setDueReminder({
    required String accountId,
    required int? dayOfMonth,
  }) async {
    await _gate('reminder');
    final existing = _accounts.firstWhere((a) => a.id == accountId);
    final updated = _copy(existing, reminderDayOfMonth: dayOfMonth);
    _accounts[_accounts.indexWhere((a) => a.id == accountId)] = updated;
    return updated;
  }

  SavedBillAccount _copy(
    SavedBillAccount a, {
    String? alias,
    bool? isPrimary,
    required int? reminderDayOfMonth,
  }) => SavedBillAccount(
    id: a.id,
    billerId: a.billerId,
    billerName: a.billerName,
    categoryId: a.categoryId,
    identifierMasked: a.identifierMasked,
    holderName: a.holderName,
    verificationStatus: a.verificationStatus,
    alias: alias ?? a.alias,
    canQuote: a.canQuote,
    canPay: a.canPay,
    isPrimary: isPrimary ?? a.isPrimary,
    reminderDayOfMonth: reminderDayOfMonth,
  );

  @override
  Future<SavedBillAccount> updateAccount({
    required String accountId,
    String? alias,
    bool? isPrimary,
  }) async {
    await _gate('update');
    final existing = _accounts.firstWhere((a) => a.id == accountId);
    final updated = _copy(
      existing,
      alias: alias,
      isPrimary: isPrimary,
      reminderDayOfMonth: existing.reminderDayOfMonth,
    );
    _accounts[_accounts.indexWhere((a) => a.id == accountId)] = updated;
    return updated;
  }

  @override
  Future<void> removeAccount(String accountId) async {
    await _gate('remove');
    _accounts.removeWhere((a) => a.id == accountId);
  }

  @override
  Future<BillQuote> quote({required String accountId, double? amount}) async {
    await _gate('quote', change: false);
    final account = _accounts.firstWhere((a) => a.id == accountId);
    // An electricity meter has an authoritative amount due; the others let the
    // member choose. Both paths need to be walkable in the demo.
    final authoritative = account.categoryId == 'electricity';
    final due = amount ?? (authoritative ? 214.35 : 100);
    const fee = 2.5;
    final quote = BillQuote(
      quoteId: 'quote-${++_seq}',
      accountId: account.id,
      billerName: account.billerName,
      identifierMasked: account.identifierMasked,
      // Demo accounts carry a provider name; a real saved account from the
      // server may not, and the quote then says so instead of borrowing one.
      holderName: account.holderName ?? account.displayName,
      amount: due,
      feeAmount: fee,
      totalAmount: due + fee,
      currency: 'GHS',
      expiresAt: _at.add(const Duration(minutes: 10)),
      amountDueIsAuthoritative: authoritative && amount == null,
    );
    _quotes[quote.quoteId] = quote;
    return quote;
  }

  @override
  Future<BillPaymentReceipt> pay({required String quoteId}) async {
    await _gate('pay');
    final quote = _quotes[quoteId];
    if (quote == null) {
      throw const BillsUnavailableException('Quote expired');
    }
    if (_live && _at.isAfter(quote.expiresAt)) {
      _quotes.remove(quoteId);
      throw const BillsUnavailableException('Quote expired');
    }
    if (_live && !_chargeWallet(quote.totalAmount, quote.billerName)) {
      throw const BillsUnavailableException(
        'Not enough in your wallet for this bill.',
      );
    }
    // A live payment is held while the provider answers; the plain demo
    // simulates the completed callback straight away.
    final receipt = BillPaymentReceipt(
      paymentId: 'pay-${++_seq}',
      state: _live ? BillPaymentState.processing : BillPaymentState.paid,
      billerName: quote.billerName,
      identifierMasked: quote.identifierMasked,
      totalAmount: quote.totalAmount,
      currency: quote.currency,
      reference: _live ? null : 'AZM-DEMO-${1000 + _seq}',
      token: !_live && quote.billerName == 'DStv'
          ? 'DEMO-TOKEN-${1000 + _seq}'
          : null,
      settledAt: _live ? null : _now,
    );
    _quotes.remove(quoteId);
    _receipts.insert(0, receipt);
    if (_live) _store.settleAt[receipt.paymentId] = _at.add(providerAnswers);
    return receipt;
  }

  /// Takes the bill's total from the demo wallet. False when it is not enough.
  bool _chargeWallet(double cedi, String biller) {
    final w = DemoWallet.current;
    final cost = double.parse((cedi / DemoWallet.rate).toStringAsFixed(2));
    if (cost > w.balance) return false;
    w.balance = double.parse((w.balance - cost).toStringAsFixed(2));
    w.add({
      'id': w.nextId('bill'),
      'type': 'BILL_PAYMENT',
      'amount': cedi,
      'currency': 'GHS',
      'status': 'COMPLETED',
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'description': 'Paid $biller',
    });
    return true;
  }

  /// Lets the provider confirm held payments and the people asked to pay
  /// answer, when their time has come. Only the live demo has any waiting.
  void _settle() {
    if (!_live) return;
    final now = _at;
    for (var i = 0; i < _receipts.length; i++) {
      final r = _receipts[i];
      final due = _store.settleAt[r.paymentId];
      if (r.state != BillPaymentState.processing ||
          due == null ||
          now.isBefore(due)) {
        continue;
      }
      _store.settleAt.remove(r.paymentId);
      final n = r.paymentId.split('-').last;
      _receipts[i] = BillPaymentReceipt(
        paymentId: r.paymentId,
        state: BillPaymentState.paid,
        billerName: r.billerName,
        identifierMasked: r.identifierMasked,
        totalAmount: r.totalAmount,
        currency: r.currency,
        reference: 'AZM-DEMO-${1000 + (int.tryParse(n) ?? 0)}',
        token: r.billerName == 'DStv'
            ? 'DEMO-TOKEN-${1000 + (int.tryParse(n) ?? 0)}'
            : null,
        settledAt: due,
      );
    }
    for (var i = 0; i < _requests.length; i++) {
      final r = _requests[i];
      final due = _store.settleAt[r.id];
      if (due == null || now.isBefore(due)) continue;
      if (r.direction == 'outgoing' && r.state == BillRequestState.pending) {
        // Ibrah says no; everyone else says yes and pays a moment later.
        final declines = r.counterpartyName.toLowerCase().startsWith('ibrah');
        _requests[i] = _copyRequest(
          r,
          declines
              ? BillRequestState.declined
              : BillRequestState.acceptedAwaitingPayment,
        );
        if (declines) {
          _store.settleAt.remove(r.id);
        } else {
          _store.settleAt[r.id] = due.add(providerAnswers);
        }
      } else if (r.state == BillRequestState.acceptedAwaitingPayment) {
        _store.settleAt.remove(r.id);
        if (r.direction == 'incoming') {
          final ok = _chargeWallet(r.amount ?? 0, r.billerName);
          _requests[i] = _copyRequest(
            r,
            ok ? BillRequestState.paid : BillRequestState.failed,
          );
        } else {
          _requests[i] = _copyRequest(r, BillRequestState.paid);
        }
      }
    }
  }

  BillPaymentRequest _copyRequest(
    BillPaymentRequest old,
    BillRequestState to,
  ) => BillPaymentRequest(
    id: old.id,
    direction: old.direction,
    billerName: old.billerName,
    alias: old.alias,
    identifierMasked: old.identifierMasked,
    state: to,
    counterpartyName: old.counterpartyName,
    amount: old.amount,
    note: old.note,
    createdAt: old.createdAt,
    expiresAt: old.expiresAt,
  );

  @override
  Future<List<BillPaymentRequest>> requests() async {
    await _gate('requests', change: false);
    _settle();
    return List.unmodifiable(_requests);
  }

  @override
  Future<BillPaymentRequest> sendRequest({
    required String accountId,
    required String recipientName,
    double? amount,
    String? note,
    DateTime? expiresAt,
  }) async {
    await _gate('request');
    final account = _accounts.firstWhere((a) => a.id == accountId);
    final request = BillPaymentRequest(
      id: 'req-${++_seq}',
      direction: 'outgoing',
      billerName: account.billerName,
      alias: account.alias,
      identifierMasked: account.identifierMasked,
      state: BillRequestState.pending,
      counterpartyName: recipientName,
      amount: amount,
      note: note,
      createdAt: _at,
      expiresAt: expiresAt,
    );
    _requests.insert(0, request);
    if (_live) _store.settleAt[request.id] = _at.add(personAnswers);
    return request;
  }

  @override
  Future<BillPaymentRequest> respondToRequest({
    required String requestId,
    required bool accept,
  }) async {
    await _gate('respond');
    _settle();
    final index = _requests.indexWhere((r) => r.id == requestId);
    if (index < 0) throw const BillsUnavailableException('Request not found');
    final old = _requests[index];
    final updated = BillPaymentRequest(
      id: old.id,
      direction: old.direction,
      billerName: old.billerName,
      alias: old.alias,
      identifierMasked: old.identifierMasked,
      state: accept
          ? BillRequestState.acceptedAwaitingPayment
          : BillRequestState.declined,
      counterpartyName: old.counterpartyName,
      amount: old.amount,
      note: old.note,
      createdAt: old.createdAt,
      expiresAt: old.expiresAt,
    );
    if (_live && old.state != BillRequestState.pending) {
      throw const BillsUnavailableException(
        'This request has already been answered.',
      );
    }
    _requests[index] = updated;
    // Accepting is not paying: the money leaves the wallet when the payment
    // goes through, a moment later.
    if (_live && accept) _store.settleAt[old.id] = _at.add(providerAnswers);
    return updated;
  }

  @override
  Future<BillsHubSnapshot> hub() async {
    await _gate('hub', change: false);
    _settle();
    return _hub();
  }

  BillsHubSnapshot _hub() => BillsHubSnapshot(
    savedAccounts: List.unmodifiable(_accounts),
    recentPayments: List.unmodifiable(_receipts.take(5)),
    // "Outstanding" is the SERVER's claim, so the demo does not invent one from
    // the accounts it happens to hold.
    outstanding: const [],
    requests: List.unmodifiable(_requests),
  );

  /// `1234 5678` style mask for the identifier's tail.
  static String _mask(String identifier) {
    final digits = identifier.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    final tail = digits.length <= 4
        ? digits
        : digits.substring(digits.length - 4);
    return '•••• $tail';
  }
}

/// A genuine "this identifier does not exist" from the provider — distinct from
/// "the facility is not configured", because the two need different words.
class BillsLookupNotFoundException implements Exception {
  const BillsLookupNotFoundException();
}

/// What the live demo's bills remember for the session.
class _BillsStore {
  _BillsStore({bool seeded = false}) {
    if (!seeded) return;
    accounts.add(
      SavedBillAccount(
        id: 'acct-1',
        billerId: 'ecg',
        billerName: 'Electricity Company of Ghana',
        categoryId: 'electricity',
        identifierMasked: DemoBillsGateway._mask('ecg-001'),
        holderName: 'AMA MENSAH',
        alias: 'Home light',
        reminderDayOfMonth: 17,
        canQuote: true,
        canPay: true,
      ),
    );
    seq = 1;
    // One request already waiting for the member: Bella asks them to pay her
    // light bill, so the answer path can be tried without asking anyone first.
    requests.add(
      BillPaymentRequest(
        id: 'req-demo-in',
        direction: 'incoming',
        billerName: 'Electricity Company of Ghana',
        identifierMasked: DemoBillsGateway._mask('ecg-001'),
        state: BillRequestState.pending,
        counterpartyName: 'Bella',
        amount: 120,
        note: 'Light bill for the month',
        createdAt: DateTime.now().subtract(const Duration(hours: 5)),
      ),
    );
  }

  final List<SavedBillAccount> accounts = [];
  final List<BillPaymentReceipt> receipts = [];
  final List<BillPaymentRequest> requests = [];
  final Map<String, BillQuote> quotes = {};
  final Map<String, BillLookup> lookups = {};
  final Map<String, DateTime> settleAt = {};
  int seq = 0;
}
