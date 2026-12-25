// lib/work/shop/live_basket.dart
// =============================================================================
// THE CUSTOMER'S PHONE ON THE TILL'S BASKET. What the till rings up appears on
// it, item by item, and the receipt stays there (AZM-backend
// docs/till-on-the-phone.md).
//
// The till sends items, never prices. One change is on its way at a time, and
// what was overtaken meanwhile is never sent. Nothing here can stop a sale: a
// phone that is lost, slow or gone only changes what this says about the phone.
// =============================================================================

import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_kit/business_api.dart'
    show readInt, readMap, readText, readTime;
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/services/workplace_headers.dart';
import 'package:azaman/work/shop/shop_data.dart';

/// Whether a scan is a customer's phone and never a product: the shopping
/// code's picture, a person's own, or an Azaman number.
bool isCustomerCode(String text) => RegExp(
  r'^(azaman://(shop|id)/|AZM-\d{9}$)',
  caseSensitive: false,
).hasMatch(text.trim());

/// The basket as the server has it. A first name and a picture is all a shop
/// ever sees of the customer.
class LiveBasket {
  const LiveBasket({
    required this.id,
    required this.status,
    required this.revision,
    this.closedBy,
    this.name,
    this.picture,
    this.expiresAt,
  });

  final String id;

  /// ASKING, LIVE, DONE or CLOSED.
  final String status;
  final int revision;

  /// CUSTOMER, SHOP or TIME.
  final String? closedBy;
  final String? name;
  final String? picture;
  final DateTime? expiresAt;

  bool get asking => status == 'ASKING';

  /// Null for an answer that is no basket.
  static LiveBasket? read(Object? said) {
    final j = readMap(said);
    final id = readText(j['id']);
    final status = readText(j['status']);
    if (id == null || !_rank.containsKey(status)) return null;
    final who = readMap(j['customer']);
    return LiveBasket(
      id: id,
      status: status!,
      revision: readInt(j['revision']) ?? 0,
      closedBy: readText(j['closedBy']),
      name: readText(who['name']),
      picture: readText(who['pictureUrl']),
      expiresAt: readTime(j['expiresAt']),
    );
  }

  static const _rank = {'ASKING': 0, 'LIVE': 1, 'DONE': 2, 'CLOSED': 2};
  int get rank => _rank[status]!;
}

class LiveBasketApi {
  LiveBasketApi(this._api, this._workplaceId);
  final ApiClient _api;
  final String? _workplaceId;

  Map<String, String>? get _headers => workplaceHeaders(_workplaceId);
  String _at(String id) => '/business-os/pos/live/${Uri.encodeComponent(id)}';

  ({LiveBasket basket, bool stale}) _read(String body) {
    final j = readMap(jsonDecode(body));
    final basket = LiveBasket.read(j['basket']);
    if (basket == null) {
      throw const FormatException('The basket could not be read.');
    }
    return (basket: basket, stale: j['stale'] == true);
  }

  /// [code]: six digits, the scanned picture, or an Azaman number.
  Future<LiveBasket> connect(String code, {String? branchId}) async => _read(
    (await _api.post('/business-os/pos/live', {
      'code': code,
      'locationId': ?branchId,
    }, headers: _headers)).body,
  ).basket;

  Future<LiveBasket> read(String id) async =>
      _read((await _api.get(_at(id), headers: _headers)).body).basket;

  /// The whole basket as it is now; [change] goes up each time.
  Future<({LiveBasket basket, bool stale})> change(
    String id,
    List<Map<String, Object>> items,
    int change,
  ) async => _read(
    (await _api.put(_at(id), {
      'items': items,
      'change': change,
    }, headers: _headers)).body,
  );

  Future<void> letGo(String id) => _api.post(
    '${_at(id)}/let-go',
    const <String, dynamic>{},
    headers: _headers,
  );
}

/// Somebody who is off the basket: by whom, and whether they had said yes.
typedef GoneCustomer = ({String? by, String? name, bool asked});

class CustomerPhoneState {
  const CustomerPhoneState({this.basket, this.behind = false, this.gone});

  /// ASKING or LIVE; null when nobody is on the basket.
  final LiveBasket? basket;

  /// The last change has not reached the phone.
  final bool behind;
  final GoneCustomer? gone;
}

class _Open {
  _Open(this.basket) : count = basket.revision;
  LiveBasket basket;
  int count;
  String? sent;
  bool sending = false;
  Timer? again;
}

class CustomerPhone extends StateNotifier<CustomerPhoneState> {
  CustomerPhone(this._api, this._socket, {required TillCartState cart})
    : _cart = cart,
      super(const CustomerPhoneState()) {
    _socket.onTillCustomerChanged(_said);
    _online = _socket.connections.listen((_) {
      _read();
      _push();
    });
  }

  static const _retry = Duration(milliseconds: 2500);

  /// The least wait before asking whether a basket's time is up: this phone's
  /// clock may be fast.
  static const _leastWait = Duration(seconds: 5);

  final LiveBasketApi _api;
  final SocketService _socket;
  late final StreamSubscription<void> _online;
  TillCartState _cart;
  _Open? _open;
  Timer? _expiry;
  bool _connecting = false;

  /// What the sale is sent with.
  String? get idForSale => _open?.basket.id;

  /// Their first name, once they said yes.
  String? get customerName => _open?.basket.name;

  void _forget({GoneCustomer? gone}) {
    _open?.again?.cancel();
    _expiry?.cancel();
    _open = null;
    if (mounted) state = CustomerPhoneState(gone: gone);
  }

  /// The sale took the basket.
  void sold() => _forget();

  /// The message about somebody who left was read.
  void seen() => state = CustomerPhoneState(basket: state.basket);

  void _said(Map<String, dynamic> payload) {
    final mine = _open;
    final said = LiveBasket.read(payload['basket']);
    if (mine != null && said != null) _take(mine, said);
  }

  /// What the server says of the basket. An older word than the one held
  /// changes nothing.
  void _take(_Open mine, LiveBasket said) {
    if (_open != mine ||
        said.id != mine.basket.id ||
        said.rank < mine.basket.rank) {
      return;
    }
    if (said.status == 'DONE') return _forget();
    if (said.status == 'CLOSED') {
      return _forget(
        gone: said.closedBy == 'SHOP'
            ? null
            : (
                by: said.closedBy,
                name: mine.basket.name,
                asked: mine.basket.asking,
              ),
      );
    }
    mine.basket = said;
    _show(behind: state.behind);
  }

  void _show({required bool behind}) {
    final mine = _open;
    if (mine == null || !mounted) return;
    state = CustomerPhoneState(basket: mine.basket, behind: behind);
    _expiry?.cancel();
    final ends = mine.basket.expiresAt;
    if (ends == null) return;
    final wait =
        ends.difference(DateTime.now()) + const Duration(milliseconds: 500);
    _expiry = Timer(wait < _leastWait ? _leastWait : wait, _read);
  }

  void _closed(_Open mine) => _take(
    mine,
    LiveBasket(
      id: mine.basket.id,
      status: 'CLOSED',
      revision: mine.basket.revision,
    ),
  );

  Future<void> _read() async {
    final mine = _open;
    if (mine == null) return;
    try {
      _take(mine, await _api.read(mine.basket.id));
    } catch (e) {
      if (e is ApiException && e.statusCode == 404) _closed(mine);
    }
  }

  /// The basket on the till is now [cart].
  void follow(TillCartState cart) {
    _cart = cart;
    _push();
  }

  /// Another try with the same basket can work: no answer, a busy server, or a
  /// change that crossed another.
  static bool _worthRetrying(Object e) =>
      e is! ApiException ||
      e.statusCode >= 500 ||
      const {408, 429}.contains(e.statusCode) ||
      e.code == 'TRY_AGAIN';

  Future<void> _push() async {
    final mine = _open;
    if (mine == null || mine.sending) return;
    mine.again?.cancel();
    mine.sending = true;
    try {
      while (_open == mine) {
        final items = saleItems(_cart.lines);
        final key = jsonEncode(items);
        if (mine.sent == key) return;
        mine.count++;
        try {
          final (:basket, :stale) = await _api.change(
            mine.basket.id,
            items,
            mine.count,
          );
          if (basket.revision > mine.count) mine.count = basket.revision;
          if (_open != mine) return;
          if (!stale) {
            mine.sent = key;
            _show(behind: false);
          }
          _take(mine, basket);
        } catch (e) {
          if (_open != mine) return;
          if (e is ApiException &&
              (e.code == 'BASKET_CLOSED' || e.statusCode == 404)) {
            await _read();
            // It is closed whether or not that answer came.
            return _closed(mine);
          }
          _show(behind: true);
          if (_worthRetrying(e)) {
            mine.again = Timer(_retry, _push);
            return;
          }
          // Refused as it is (an item that cannot be sold): only another
          // change can help, and the sale says why.
          mine.sent = key;
        }
      }
    } finally {
      mine.sending = false;
    }
  }

  /// Throws what the server said when the code does not work.
  Future<void> connect(String code, {String? branchId}) async {
    if (_connecting) return;
    _connecting = true;
    try {
      final said = await _api.connect(code.trim(), branchId: branchId);
      if (!mounted) return _drop(said.id);
      final before = _open?.basket.id;
      if (before != null && before != said.id) _drop(before);
      _forget();
      _open = _Open(said);
      _show(behind: false);
      unawaited(_push());
    } finally {
      _connecting = false;
    }
  }

  void _drop(String id) => unawaited(_api.letGo(id).catchError((Object _) {}));

  void letGo() {
    final id = _open?.basket.id;
    if (id == null) return;
    _forget();
    _drop(id);
  }

  // The basket goes with the till, so the customer is let go with it.
  @override
  void dispose() {
    _socket.removeTillCustomerListener(_said);
    _online.cancel();
    final id = _open?.basket.id;
    _open?.again?.cancel();
    _expiry?.cancel();
    _open = null;
    if (id != null) _drop(id);
    super.dispose();
  }
}

final customerPhoneProvider = StateNotifierProvider.autoDispose
    .family<CustomerPhone, CustomerPhoneState, String?>((ref, workplaceId) {
      final phone = CustomerPhone(
        LiveBasketApi(ref.watch(apiClientProvider), workplaceId),
        ref.watch(socketServiceProvider),
        cart: ref.read(tillCartProvider(workplaceId)),
      );
      ref.listen(
        tillCartProvider(workplaceId),
        (_, cart) => phone.follow(cart),
      );
      return phone;
    });
