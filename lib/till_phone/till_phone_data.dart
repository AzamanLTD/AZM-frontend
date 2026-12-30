// lib/till_phone/till_phone_data.dart
// =============================================================================
// THIS PERSON'S SIDE OF A TILL: the code they show, the basket while it is rung
// up, and the receipts they keep (AZM-backend docs/till-on-the-phone.md).
//
// Every price here is the server's. An amount it did not send stays null and is
// shown as a dash. "Paid" is only ever said of what the server says was paid.
// =============================================================================

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_kit/business_api.dart'
    show readCedis, readInt, readList, readMap, readText, readTime, pesewasOf;
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/socket_service.dart';

typedef _Json = Map<String, dynamic>;

@immutable
class TillShop {
  const TillShop({
    required this.id,
    required this.name,
    this.logo,
    this.testing = false,
  });

  final String? id;
  final String? name;
  final String? logo;

  /// One of Azaman's own testing businesses: nothing sold there is real.
  final bool testing;

  static TillShop read(Object? said) {
    final j = readMap(said);
    return TillShop(
      id: readText(j['id']),
      name: readText(j['name']),
      logo: readText(j['logoUrl']),
      testing: j['isTesting'] == true,
    );
  }
}

@immutable
class TillLine {
  const TillLine({
    required this.name,
    required this.count,
    this.note,
    this.total,
  });

  /// With what was chosen for it: "Tee — Size: Large".
  final String name;
  final int count;

  /// What the cashier wrote beside it.
  final String? note;
  final String? total;

  static TillLine _read(_Json j) => TillLine(
    name: readText(j['name']) ?? 'Item',
    count: readInt(j['quantity']) ?? 1,
    note: readText(j['note']),
    total: readCedis(j['lineTotal']),
  );

  /// Two lines are the same thing when their words are.
  String get key => '$name|${note ?? ''}';
}

typedef TillTax = ({String name, String? amount});

List<TillTax> _taxes(Object? said) => readList(
  said,
  (j) => (name: readText(j['name']) ?? 'Tax', amount: readCedis(j['amount'])),
);

enum BasketStage { asking, live, done, closed }

@immutable
class TillBasket {
  const TillBasket({
    required this.id,
    required this.stage,
    required this.revision,
    required this.shop,
    this.connectedBy,
    this.locationId,
    this.branch,
    this.closedBy,
    this.lines = const [],
    this.takenOff = const [],
    this.taxes = const [],
    this.total,
    this.orderId,
    this.expiresAt,
  });

  final String id;
  final BasketStage stage;
  final int revision;
  final TillShop shop;
  final String? connectedBy;
  final String? locationId;
  final String? branch;

  /// CUSTOMER, SHOP or TIME.
  final String? closedBy;
  final List<TillLine> lines;
  final List<TillLine> takenOff;
  final List<TillTax> taxes;
  final String? total;
  final String? orderId;
  final DateTime? expiresAt;

  bool get open => stage == BasketStage.asking || stage == BasketStage.live;
  int get count => lines.fold(0, (all, line) => all + line.count);

  static const _stages = {
    'ASKING': BasketStage.asking,
    'LIVE': BasketStage.live,
    'DONE': BasketStage.done,
    'CLOSED': BasketStage.closed,
  };

  /// Null for an answer that is no basket.
  static TillBasket? read(Object? said) {
    final j = readMap(said);
    final id = readText(j['id']);
    final stage = _stages[readText(j['status'])];
    if (id == null || stage == null) return null;
    return TillBasket(
      id: id,
      stage: stage,
      revision: readInt(j['revision']) ?? 0,
      shop: TillShop.read(j['shop']),
      connectedBy: readText(j['connectedBy']),
      locationId: readText(j['locationId']),
      branch: readText(j['branch']),
      closedBy: readText(j['closedBy']),
      lines: readList(j['lines'], TillLine._read),
      takenOff: readList(j['takenOff'], TillLine._read),
      taxes: _taxes(j['taxLines']),
      total: readCedis(j['totalGhs']),
      orderId: readText(j['orderId']),
      expiresAt: readTime(j['expiresAt']),
    );
  }

  /// Whether [said] is newer news of this same basket. Messages can cross.
  bool gives(TillBasket said) =>
      said.id == id &&
      (said.stage.index > stage.index ||
          (said.stage == stage && said.revision >= revision));
}

/// One receipt as a list shows it.
@immutable
class ReceiptRow {
  const ReceiptRow({
    required this.orderId,
    required this.shop,
    required this.takenBack,
    this.number,
    this.at,
    this.total,
    this.count,
  });

  final String orderId;
  final TillShop shop;

  /// The shop took the sale back.
  final bool takenBack;
  final String? number;
  final DateTime? at;
  final String? total;
  final int? count;

  static ReceiptRow _read(_Json j) => ReceiptRow(
    orderId: '${j['orderId']}',
    shop: TillShop.read(j['shop']),
    takenBack: j['status'] == 'TAKEN_BACK',
    number: readText(j['number']),
    at: readTime(j['at']),
    total: j['currency'] == 'GHS' ? readCedis(j['total']) : null,
    count: readInt(j['lineCount']),
  );
}

@immutable
class TillReceipt {
  const TillReceipt({
    required this.orderId,
    required this.shop,
    required this.lines,
    required this.taxes,
    required this.takenBack,
    this.number,
    this.at,
    this.branch,
    this.address,
    this.phone,
    this.total,
    this.given,
    this.change,
    this.takenBackAt,
    this.url,
    this.kept = true,
  });

  final String orderId;
  final TillShop shop;
  final List<TillLine> lines;
  final List<TillTax> taxes;
  final bool takenBack;
  final String? number;
  final DateTime? at;
  final String? branch;
  final String? address;
  final String? phone;
  final String? total;
  final String? given;
  final String? change;
  final DateTime? takenBackAt;
  final String? url;

  /// Somebody keeps it. False: whoever opened its link may.
  final bool kept;

  bool get gaveChange => (pesewasOf(change) ?? 0) > 0;

  static TillReceipt read(Object? said) {
    final j = readMap(said);
    final id = readText(j['orderId']);
    if (id == null) throw const FormatException('This is not a receipt.');
    final place = readMap(j['branch']);
    final back = readMap(j['takenBack']);
    final cedi = j['currency'] == 'GHS';
    return TillReceipt(
      orderId: id,
      shop: TillShop.read(j['shop']),
      lines: readList(j['lines'], TillLine._read),
      taxes: _taxes(j['taxLines']),
      takenBack: j['status'] == 'TAKEN_BACK',
      number: readText(j['number']),
      at: readTime(j['at']),
      branch: readText(place['label']),
      address: readText(place['address']),
      phone: readText(place['phone']),
      total: cedi ? readCedis(j['total']) : null,
      given: readCedis(j['cashGiven']),
      change: readCedis(j['change']),
      takenBackAt: readTime(back['at']),
      url: readText(j['url']),
      kept: j['kept'] != false,
    );
  }
}

/// The code to show, and how long it is good for. The time is counted on this
/// phone from when it came: a phone's clock may be wrong.
typedef ShoppingCode = ({String digits, String picture, DateTime until});

/// This is a short-lived invitation for the cashier to ask. It is never
/// an acceptance of a basket or a payment credential.
typedef NearbyReceipt = ({String lastFour, DateTime expiresAt});

class TillPhoneApi {
  TillPhoneApi(this._api);
  final ApiClient _api;

  static const _codeLasts = Duration(minutes: 5);

  Future<_Json> _get(String path) async =>
      readMap(jsonDecode((await _api.get(path)).body));
  Future<_Json> _post(String path, [_Json body = const {}]) async =>
      readMap(jsonDecode((await _api.post(path, body)).body));
  String _basket(String id) => '/me/till-baskets/${Uri.encodeComponent(id)}';
  String _receipt(String id) => '/me/till-receipts/${Uri.encodeComponent(id)}';

  /// A read never opts the member in. Only an explicit choice writes.
  /// Null denotes a confirmed disabled state. Unknown responses must be retried.
  Future<NearbyReceipt?> nearby(String sessionId, {bool? enabled}) async {
    const path = '/me/till-baskets/nearby';
    final result = enabled == null
        ? await _get('$path?sessionId=${Uri.encodeQueryComponent(sessionId)}')
        : await _post(path, {'sessionId': sessionId, 'enabled': enabled});
    final offer = readMap(result['nearby']);
    const invalid = FormatException('Could not confirm receipt sharing.');
    if (result['success'] != true ||
        (offer.containsKey('sessionId') && offer['sessionId'] != sessionId) ||
        (enabled != null && offer['enabled'] != enabled)) {
      throw invalid;
    }
    if (offer['enabled'] == false) return null;
    final digits = offer['lastFour'];
    final until = DateTime.tryParse('${offer['expiresAt'] ?? ''}');
    if (offer['enabled'] != true ||
        digits is! String ||
        !RegExp(r'^[0-9]{4}$').hasMatch(digits) ||
        until == null ||
        !until.isUtc ||
        !until.isAfter(DateTime.now())) {
      throw invalid;
    }
    return (lastFour: digits, expiresAt: until);
  }

  Future<ShoppingCode> newCode() async {
    final asked = DateTime.now();
    final j = await _post('/me/shopping-code');
    final digits = readText(j['code']), picture = readText(j['qr']);
    if (digits == null || picture == null) {
      throw const FormatException('No code came.');
    }
    return (digits: digits, picture: picture, until: asked.add(_codeLasts));
  }

  /// What is open now, and whether there is a till to show a code at.
  Future<TillNow> now() async {
    final j = await _get('/me/till-baskets');
    return TillNow(
      baskets: readList(j['baskets'], TillBasket.read).nonNulls.toList(),
      codes: j['codes'] == true,
    );
  }

  TillBasket _took(_Json j) =>
      TillBasket.read(j['basket']) ??
      (throw const FormatException('The basket could not be read.'));

  Future<TillBasket> basket(String id) async => _took(await _get(_basket(id)));

  /// [word]: "yes" or "not-mine". The answer may be that it was already paid,
  /// or closed: the basket then comes with the refusal.
  Future<TillBasket> _say(String id, String word) async {
    try {
      return _took(await _post('${_basket(id)}/$word'));
    } on ApiException catch (e) {
      return TillBasket.read(e.body?['basket']) ?? (throw e);
    }
  }

  Future<TillBasket> yes(String id) => _say(id, 'yes');
  Future<TillBasket> notMine(String id) => _say(id, 'not-mine');

  Future<TillReceipt> receipt(String orderId) async =>
      TillReceipt.read((await _get(_receipt(orderId)))['receipt']);

  /// The receipt behind a printed or shared link, whoever keeps it.
  Future<TillReceipt> behind(String token) async => TillReceipt.read(
    (await _get('/public/receipts/${Uri.encodeComponent(token)}'))['receipt'],
  );

  Future<TillReceipt> keep(String token) async => TillReceipt.read(
    (await _post('/me/till-receipts/keep', {'link': token}))['receipt'],
  );

  /// Off this person's account. The shop's sale is not touched.
  Future<void> putAway(String orderId) => _api.delete(_receipt(orderId));

  Future<({List<ReceiptRow> rows, String? next})> receipts({
    String find = '',
    String? before,
  }) async {
    final q = Uri(
      queryParameters: {if (find.isNotEmpty) 'q': find, 'before': ?before},
    ).query;
    final j = await _get('/me/till-receipts${q.isEmpty ? '' : '?$q'}');
    return (
      rows: readList(j['receipts'], ReceiptRow._read),
      next: readText(j['next']),
    );
  }
}

final tillPhoneApiProvider = Provider<TillPhoneApi>(
  (ref) => TillPhoneApi(ref.watch(apiClientProvider)),
);

final tillMemberProvider = Provider<String?>(
  (ref) => ref.watch(
    authProvider.select(
      (auth) => auth.isAuthenticated && !auth.sessionUnconfirmed
          ? auth.user?.id
          : null,
    ),
  ),
);

@immutable
class TillNow {
  const TillNow({this.baskets = const [], this.codes = false});

  final List<TillBasket> baskets;

  /// Offer "Show my code". False while no till would take one.
  final bool codes;
}

/// What is happening at a till now. Follows the live line. Before the server
/// has answered, or when it cannot, there is nothing to show.
class TillNowNotifier extends StateNotifier<TillNow> {
  TillNowNotifier(this._api, this._socket) : super(const TillNow()) {
    _socket.onTillBasketChanged(_said);
    _line = _socket.connections.listen((_) => refresh());
    unawaited(refresh());
  }

  final TillPhoneApi _api;
  final SocketService _socket;
  late final StreamSubscription<void> _line;
  int _version = 0;

  Future<void> refresh() async {
    final version = ++_version;
    try {
      final now = await _api.now();
      if (mounted && version == _version) state = now;
    } catch (e) {
      debugPrint('[till] what is open could not be read: $e');
    }
  }

  void _said(_Json payload) {
    final said = TillBasket.read(payload['basket']);
    if (said == null || !mounted) return;
    final held = state.baskets.where((one) => one.id == said.id).firstOrNull;
    if (held != null && !held.gives(said)) return;
    // A delayed snapshot must not resurrect a withdrawn receipt request.
    _version++;
    state = TillNow(
      codes: state.codes,
      baskets: [
        if (said.open) said,
        for (final one in state.baskets)
          if (one.id != said.id) one,
      ],
    );
  }

  @override
  void dispose() {
    _socket.removeTillBasketListener(_said);
    _line.cancel();
    super.dispose();
  }
}

final tillNowProvider =
    StateNotifierProvider.autoDispose<TillNowNotifier, TillNow>((ref) {
      ref.watch(tillMemberProvider);
      return TillNowNotifier(
        ref.watch(tillPhoneApiProvider),
        ref.watch(socketServiceProvider),
      );
    });

@immutable
class ReceiptsState {
  const ReceiptsState({
    this.rows = const [],
    this.next,
    this.find = '',
    this.loading = false,
    this.fault,
    this.read = false,
  });

  final List<ReceiptRow> rows;

  /// There are older ones.
  final String? next;
  final String find;
  final bool loading;
  final Object? fault;

  /// The server has answered at least once.
  final bool read;

  ReceiptsState _with({bool? loading, Object? fault}) => ReceiptsState(
    rows: rows,
    next: next,
    find: find,
    read: read,
    loading: loading ?? this.loading,
    fault: fault,
  );
}

class ReceiptsNotifier extends StateNotifier<ReceiptsState> {
  ReceiptsNotifier(this._api, this._socket) : super(const ReceiptsState()) {
    _socket.onTillReceiptChanged(_changed);
    _socket.onTillBasketChanged(_paid);
    unawaited(load());
  }

  final TillPhoneApi _api;
  final SocketService _socket;
  int _asked = 0;

  /// From the newest. [find]: a shop's name or a receipt's number.
  Future<void> load({String? find}) => _ask(find: find ?? state.find);

  Future<void> more() async {
    if (state.next != null && !state.loading) {
      await _ask(find: state.find, before: state.next);
    }
  }

  Future<void> _ask({required String find, String? before}) async {
    final mine = ++_asked;
    state = ReceiptsState(
      rows: find == state.find ? state.rows : const [],
      next: find == state.find ? state.next : null,
      read: state.read && find == state.find,
      find: find,
      loading: true,
    );
    try {
      final got = await _api.receipts(find: find, before: before);
      if (!mounted || mine != _asked) return;
      state = ReceiptsState(
        rows: [if (before != null) ...state.rows, ...got.rows],
        next: got.next,
        find: find,
        read: true,
      );
    } catch (e) {
      if (mounted && mine == _asked) {
        state = state._with(loading: false, fault: e);
      }
    }
  }

  void _changed(_Json _) => unawaited(load());

  void _paid(_Json payload) {
    if (readMap(payload['basket'])['status'] == 'DONE') unawaited(load());
  }

  @override
  void dispose() {
    _socket.removeTillReceiptListener(_changed);
    _socket.removeTillBasketListener(_paid);
    super.dispose();
  }
}

final tillReceiptsProvider =
    StateNotifierProvider.autoDispose<ReceiptsNotifier, ReceiptsState>((ref) {
      ref.watch(tillMemberProvider);
      return ReceiptsNotifier(
        ref.watch(tillPhoneApiProvider),
        ref.watch(socketServiceProvider),
      );
    });
