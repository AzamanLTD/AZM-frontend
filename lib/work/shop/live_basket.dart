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
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/worker_provider.dart'
    show activeWorkplaceProvider;
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/services/workplace_headers.dart';
import 'package:azaman/work/shop/shop_data.dart';
import 'package:azaman/work/shop/till_branch.dart';

// Short numbers belong only in the customer's code field. A barcode at
// the product scanner must never ask somebody's phone.
bool _nearby(String code) => RegExp(r'^[0-9]{4}$').hasMatch(code);

const _fallback =
    'Ask for their six-digit shopping code or full Azaman number.';
ApiException _tillChanged() => ApiException(
  statusCode: 409,
  message: 'The till changed. Reopen the basket and check the branch.',
);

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
    this.connectedBy,
    this.locationId,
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
  final String? connectedBy;
  final String? locationId;

  bool get asking => status == 'ASKING';

  /// Null for an answer that is no basket.
  static LiveBasket? read(Object? said) {
    final j = readMap(said);
    final id = readText(j['id']);
    final status = readText(j['status']);
    if (id == null || !_rank.containsKey(status)) return null;
    final who = readMap(status == 'LIVE' ? j['customer'] : null);
    return LiveBasket(
      id: id,
      status: status!,
      revision: readInt(j['revision']) ?? 0,
      closedBy: readText(j['closedBy']),
      name: readText(who['name']),
      picture: readText(who['pictureUrl']),
      expiresAt: readTime(j['expiresAt']),
      connectedBy: readText(j['connectedBy']),
      locationId: j['locationId'] is String ? j['locationId'] as String : null,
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

  /// Keep leading zeroes. Four digits only ask at one identified branch.
  Future<LiveBasket> connect(String code, {String? branchId}) async {
    final nearby = _nearby(code);
    if (nearby && (branchId == null || branchId.trim().isEmpty)) {
      throw ApiException(
        statusCode: 400,
        code: 'BRANCH_REQUIRED',
        message: 'Four digits need a confirmed branch. $_fallback',
      );
    }
    try {
      final result = await _api.post('/business-os/pos/live', {
        'code': code,
        'locationId': ?branchId,
      }, headers: _headers);
      return _read(result.body).basket;
    } on ApiException catch (e) {
      if (!nearby ||
          !const {
            'NEARBY_UNAVAILABLE',
            'BRANCH_REQUIRED',
            'BRANCH_NOT_FOUND',
            'CODE_NOT_READ',
          }.contains(e.code)) {
        rethrow;
      }
      throw ApiException(
        statusCode: e.statusCode,
        code: e.code,
        message: 'Four digits did not work here. $_fallback',
      );
    }
  }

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
  bool checking = false;
  bool needsCheck = false;
  Timer? again;
}

class CustomerPhone extends StateNotifier<CustomerPhoneState> {
  CustomerPhone(
    this._api,
    this._socket, {
    required TillCartState cart,
    String? nearbyBranch,
  }) : _cart = cart,
       _nearbyBranch = nearbyBranch,
       super(const CustomerPhoneState()) {
    _socket.onTillCustomerChanged(_said);
    _online = _socket.connections.listen((_) => _resume());
  }

  static const _retry = Duration(milliseconds: 2500);

  /// The least wait before asking whether a basket's time is up: this phone's
  /// clock may be fast.
  static const _leastWait = Duration(seconds: 5);

  final LiveBasketApi _api;
  final SocketService _socket;
  final String? _nearbyBranch;
  late final StreamSubscription<void> _online;
  TillCartState _cart;
  _Open? _open;
  Timer? _expiry;
  bool _connecting = false;
  int _generation = 0;

  /// What the sale is sent with.
  String? get idForSale => _open?.basket.id;
  String? _completedId;
  bool completed(String id) => _open == null && _completedId == id;

  String? get presenceBranch =>
      _open?.basket.connectedBy == 'PRESENCE' ? _nearbyBranch : null;

  /// Their first name, once they said yes.
  String? get customerName => _open?.basket.name;

  void _forget({GoneCustomer? gone}) {
    _completedId = null;
    _generation++;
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
    if (said.status == 'DONE') {
      _forget();
      _completedId = said.id;
      return;
    }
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
    // A sync response cannot move a connected phone to a different till.
    if (mine.basket.locationId != said.locationId ||
        mine.basket.connectedBy != said.connectedBy) {
      return letGo();
    }
    if (mine.basket.connectedBy == 'PRESENCE' &&
        (said.connectedBy != 'PRESENCE' || said.locationId != _nearbyBranch)) {
      return letGo();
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

  // After an interruption the customer may have disconnected or the cashier
  // may have lost access. Do not race the outstanding edits against that read.
  Future<void> _resume() async {
    final mine = _open;
    if (mine == null || mine.checking) return;
    mine.again?.cancel();
    mine.checking = true;
    mine.needsCheck = true;
    try {
      final fresh = await _api.read(mine.basket.id);
      if (_open != mine) return;
      if (fresh.id != mine.basket.id) return _forget();
      if (fresh.rank < mine.basket.rank) {
        _show(behind: true);
        mine.again = Timer(_retry, _resume);
        return;
      }
      _take(mine, fresh);
      if (_open != mine) return;
      if (fresh.revision > mine.count) mine.count = fresh.revision;
      mine.needsCheck = false;
      unawaited(_push());
    } catch (error) {
      if (_open != mine) return;
      if (error is ApiException && error.statusCode == 404) {
        return _closed(mine);
      }
      if (error is ApiException &&
          ApiClient.sessionRefusedBy(error.statusCode)) {
        return _forget();
      }
      _show(behind: true);
      if (_worthRetrying(error)) mine.again = Timer(_retry, _resume);
    } finally {
      mine.checking = false;
    }
  }

  Future<void> _read() async {
    final mine = _open;
    if (mine == null) return;
    try {
      _take(mine, await _api.read(mine.basket.id));
    } catch (e) {
      if (_open != mine) return;
      if (e is ApiException && ApiClient.sessionRefusedBy(e.statusCode)) {
        return _forget();
      }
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
    if (mine == null || mine.sending || mine.needsCheck) return;
    mine.again?.cancel();
    mine.sending = true;
    try {
      while (_open == mine && !mine.needsCheck) {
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
          if (e is ApiException && ApiClient.sessionRefusedBy(e.statusCode)) {
            return _forget();
          }
          if (e is ApiException &&
              (e.code == 'BASKET_CLOSED' || e.statusCode == 404)) {
            await _read();
            // It is closed whether or not that answer came.
            return _closed(mine);
          }
          _show(behind: true);
          if (_worthRetrying(e)) {
            // A lost response can mean the edit was already applied. Even
            // restoring the prior lines must then send a new revision.
            mine.sent = null;
            mine.needsCheck = true;
            mine.again = Timer(_retry, _resume);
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
  Future<void> connect(
    String code, {
    String? branchId,
    bool Function()? current,
  }) async {
    if (_connecting || !mounted || current?.call() == false) {
      throw _tillChanged();
    }
    final generation = _generation;
    _connecting = true;
    try {
      final shown = code.trim();
      final nearby = _nearby(shown);
      final said = await _api.connect(
        shown,
        branchId: nearby ? _nearbyBranch : branchId,
      );
      if (!mounted || generation != _generation || current?.call() == false) {
        _drop(said.id);
        throw _tillChanged();
      }
      if (nearby &&
          (!said.asking ||
              said.connectedBy != 'PRESENCE' ||
              said.locationId != _nearbyBranch)) {
        _drop(said.id);
        throw ApiException(statusCode: 409, message: _fallback);
      }
      if (!nearby && branchId != null && said.locationId != branchId) {
        _drop(said.id);
        throw _tillChanged();
      }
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
    _forget();
    if (id != null) _drop(id);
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
      // A branch change ends the previous phone session, including a
      // connection that has not answered yet. A single active location
      // is also where the server places a sale with no saved branch.
      ref.watch(authProvider.select((auth) => auth.user?.id));
      ref.watch(activeWorkplaceProvider);
      final saved = ref.watch(tillBranchProvider(workplaceId));
      final options = workplaceId == null
          ? null
          : ref.watch(tillAccessProvider(workplaceId));
      final scope = options?.asData?.value;
      final branches = scope?.branches;
      final selected = saved.asData?.value;
      String? nearbyBranch;
      if (saved.asData != null && branches != null) {
        final id =
            selected ??
            (scope?.mustChoose != true && branches.length == 1
                ? branches.single.id
                : null);
        if (id != null &&
            id.trim().isNotEmpty &&
            id != 'null' &&
            branches.where((b) => b.id == id).length == 1) {
          nearbyBranch = id;
        }
      }
      final phone = CustomerPhone(
        LiveBasketApi(ref.watch(apiClientProvider), workplaceId),
        ref.watch(socketServiceProvider),
        cart: ref.read(tillCartProvider(workplaceId)),
        nearbyBranch: nearbyBranch,
      );
      ref.listen(
        tillCartProvider(workplaceId),
        (_, cart) => phone.follow(cart),
      );
      return phone;
    });
