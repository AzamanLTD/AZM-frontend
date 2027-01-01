import 'dart:convert';
import 'dart:async';

import 'package:azaman/business_chats/customer_chats_data.dart';
import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_people/people_data.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart' show ApiException;
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/visual/az_light.dart' show azClockProvider;
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef CartThread = ({String store, String customer});
typedef _Review = ({Map<String, _Cart> carts, bool mayOffer, int? purchases});
typedef _Cart = ({
  String id,
  String message,
  String status,
  String? total,
  String? offered,
  DateTime? until,
  List<String> items,
  String selection,
});

String? _amount(Object? raw) {
  if (raw is! String ||
      !RegExp(r'^\d{1,12}(?:\.\d{1,2})?$').hasMatch(raw.trim())) {
    return null;
  }
  return readCedis(raw);
}

String _description(Json row) {
  final choices = readMap(row['variants']).values
      .expand<String>(
        (option) => option is List
            ? option.whereType<String>()
            : [if (option is String) option],
      )
      .join(', ');
  final qty = row['quantity'];
  return "${qty is int && qty > 0 ? qty : '—'} × ${readText(row['name']) ?? '—'}${choices.isEmpty ? '' : ' · $choices'}"
      " · ${cedis(_amount(row['unitGhs']))} each";
}

Object? _ordered(Object? value) {
  if (value is List) return value.map(_ordered).toList();
  if (value is Json) {
    return {
      for (final key in value.keys.toList()..sort()) key: _ordered(value[key]),
    };
  }
  return value;
}

_Cart? _readCart(Json row) {
  final id = readText(row['id']);
  final message = readText(row['messageId']);
  final items = readList(row['items'], _description);
  if (id == null || message == null || items.isEmpty) return null;
  return (
    id: id,
    message: message,
    items: items,
    // Keep product IDs and all options, even if their labels are identical.
    selection: jsonEncode([
      row['createdAt'],
      row['subtotalGhs'],
      (row['items'] as List).map((item) => jsonEncode(_ordered(item))).toList()
        ..sort(),
    ]),
    status: readText(row['status']) ?? '',
    total: _amount(row['totalGhs']),
    offered: _amount(row['offeredTotalGhs']),
    until: readTime(row['expiresAt']),
  );
}

final _reviews = FutureProvider.autoDispose.family<_Review?, CartThread>((
  ref,
  thread,
) async {
  final api = ref.watch(customerChatsApiProvider(thread.store));
  final rights = await ref.watch(handsProvider(thread.store).future);
  if (!rights.can('customers.messages') ||
      !const {'RETAIL', 'FOOD_BEVERAGE', 'RESTAURANT'}.contains(rights.kind)) {
    return null;
  }
  final body = await api.read(
    '/direct-messages/cart-questions?businessId=${inPath(thread.store)}&userId=${inPath(thread.customer)}',
  );
  if (body['success'] != true) return null;
  final may =
      rights.can('marketing.promotions.manage') && body['canOffer'] == true;
  final count = body['completedPurchases'];
  return (
    mayOffer: may,
    purchases: may && count is int && count >= 0 ? count : null,
    carts: {
      for (final cart in readList(body['carts'], _readCart).whereType<_Cart>())
        cart.message: cart,
    },
  );
});

void reloadCartQuestions(WidgetRef ref, CartThread thread) {
  ref.invalidate(_reviews(thread));
}

/// Only a server link to this exact customer message can open an offer.
class CartQuestionLink extends ConsumerWidget {
  const CartQuestionLink({
    super.key,
    required this.thread,
    required this.message,
    required this.tone,
  });
  final CartThread thread;
  final String message;
  final AzTwoTone tone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(_reviews(thread)).asData?.value?.carts[message];
    if (cart == null) return const SizedBox.shrink();
    final look = SettingsLook.of(tone);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: SettingsButton(
        key: ValueKey('review-cart-$message'),
        look: look,
        label: 'View cart · ${cedis(cart.offered ?? cart.total)}',
        onTap: () {
          final member = ref.read(authProvider).user?.id;
          if (member == null) return;
          reloadCartQuestions(ref, thread);
          showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            backgroundColor: tone.lowerCard,
            builder: (_) => _CartReview(
              thread: thread,
              reviewed: cart,
              look: look,
              member: member,
            ),
          );
        },
      ),
    );
  }
}

class _CartReview extends ConsumerStatefulWidget {
  const _CartReview({
    required this.member,
    required this.thread,
    required this.reviewed,
    required this.look,
  });
  final CartThread thread;
  final String member;
  final _Cart reviewed;
  final SettingsLook look;

  @override
  ConsumerState<_CartReview> createState() => _CartReviewState();
}

class _CartReviewState extends ConsumerState<_CartReview>
    with WidgetsBindingObserver {
  bool _busy = false;
  bool _uncertain = false;
  String _price = '';
  String? _confirmed;
  Timer? _expiry;
  bool _ended = false;
  bool get _active => mounted && !_ended;
  bool _refused(Object? error) =>
      error is ApiException && const {401, 403, 404}.contains(error.statusCode);

  void _endReview() {
    if (!_active) return;
    _expiry?.cancel();
    setState(() {
      _ended = true;
      _confirmed = null;
      _price = '';
      _busy = _uncertain = false;
    });
  }

  @override
  void initState() {
    super.initState();
    _ended = ref.read(authProvider).user?.id != widget.member;
    ref.listenManual(authProvider.select((auth) => auth.user?.id), (_, _) {
      _endReview();
    });
    WidgetsBinding.instance.addObserver(this);
    final until = widget.reviewed.until;
    final now = ref.read(azClockProvider)();
    if (until != null && until.isAfter(now)) {
      _expiry = Timer(until.difference(now), () {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_active && state == AppLifecycleState.resumed) {
      ref.invalidate(handsProvider(widget.thread.store));
      reloadCartQuestions(ref, widget.thread);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _expiry?.cancel();
    super.dispose();
  }

  bool _sameTerms(_Cart cart) =>
      cart.id == widget.reviewed.id &&
      cart.message == widget.reviewed.message &&
      cart.selection == widget.reviewed.selection &&
      cart.until == widget.reviewed.until &&
      cart.total == widget.reviewed.total;

  bool _open(_Cart cart) =>
      cart.status == 'OPEN' &&
      cart.offered == null &&
      _sameTerms(cart) &&
      cart.until?.isAfter(ref.read(azClockProvider)()) == true;

  Future<void> _check() async {
    if (!_active || _busy || !_uncertain) return;
    final thread = widget.thread;
    final provider = _reviews(thread);
    setState(() => _busy = true);
    try {
      ref.invalidate(handsProvider(thread.store));
      final fresh = await ref.refresh(provider.future);
      if (!_active || !identical(ref.read(provider).asData?.value, fresh)) {
        return;
      }
      final cart = fresh?.carts[widget.reviewed.message];
      if (fresh?.mayOffer == true && cart != null && _open(cart)) {
        // A new price requires another deliberate decision, never a replay.
        setState(() {
          _uncertain = false;
          _price = '';
        });
      }
    } catch (_) {
      // Keep the write locked. The user can retry the check after reconnecting.
    } finally {
      if (_active) setState(() => _busy = false);
    }
  }

  Future<void> _send() async {
    if (!_active) return;
    final thread = widget.thread;
    final review = ref.read(_reviews(thread)).asData?.value;
    final cart = review?.carts[widget.reviewed.message];
    final offer = _amount(_price);
    final value = pesewasOf(offer);
    if (_busy ||
        _uncertain ||
        _confirmed != null ||
        review?.mayOffer != true ||
        cart == null ||
        !_open(cart) ||
        value == null ||
        value <= 0 ||
        value >= (pesewasOf(cart.total) ?? 0)) {
      return;
    }
    setState(() => _busy = true);
    try {
      final body = await ref
          .read(customerChatsApiProvider(thread.store))
          .post('/direct-messages/cart-offer', {
            'businessId': thread.store,
            'userId': thread.customer,
            'cartId': cart.id,
            'offeredTotalGhs': offer,
          });
      final saved = readMap(body['cart']);
      final receipt = _readCart(saved);
      if (body['success'] != true ||
          receipt == null ||
          !_sameTerms(receipt) ||
          saved['id'] != cart.id ||
          readText(saved['messageId']) != cart.message ||
          saved['status'] != 'OFFERED' ||
          saved['offeredTotalGhs'] != offer) {
        throw const FormatException('Offer not confirmed.');
      }
      if (_active) setState(() => _confirmed = offer);
    } catch (e) {
      if (_refused(e)) {
        _endReview();
      } else if (_active) {
        setState(() => _uncertain = true);
      }
    } finally {
      if (_active) {
        setState(() => _busy = false);
        reloadCartQuestions(ref, thread);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final look = widget.look;
    if (_ended) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: SettingsButton(
            look: look,
            label: 'Close',
            onTap: () => Navigator.pop(context),
          ),
        ),
      );
    }
    ref.listen(customerChatsProvider(widget.thread.store), (_, value) {
      if (_refused(value.error)) _endReview();
    });
    ref.listen(handsProvider(widget.thread.store), (_, value) {
      if (_refused(value.error) ||
          value.asData?.value.can('customers.messages') == false) {
        _endReview();
      }
    });
    final query = ref.watch(_reviews(widget.thread));
    final review = query.asData?.value;
    final cart = review?.carts[widget.reviewed.message];
    final price = _amount(_price);
    final value = pesewasOf(price);
    final total = pesewasOf(cart?.total);
    final valid = value != null && value > 0 && total != null && value < total;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 16,
        ),
        child: DefaultTextStyle(
          style: TextStyle(color: look.ink, fontSize: 16, height: 1.4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Customer cart',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 20),
              ),
              const SizedBox(height: 12),
              if (cart == null || cart.id != widget.reviewed.id)
                Text(
                  query.isLoading
                      ? 'Checking this cart…'
                      : _uncertain && query.hasError
                      ? 'Could not check the offer. Try again when connected.'
                      : 'Reopen the chat to check this cart.',
                )
              else ...[
                if (review?.mayOffer == true)
                  SettingsNote(
                    "Completed purchases here · ${review?.purchases ?? '—'}",
                    look: look,
                  ),
                for (final item in cart.items)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(item),
                  ),
                Text(
                  'Cart total · ${cedis(cart.total)}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                SettingsNote(
                  'Items only. Delivery is separate. Offers expire 24 hours after the customer shares the cart.',
                  look: look,
                ),
                const SizedBox(height: 12),
                if (!_sameTerms(cart) &&
                    cart.until?.isAfter(ref.watch(azClockProvider)()) == true)
                  const Text('The cart changed. Close and review it again.')
                else if (cart.status == 'USED')
                  const Text('Offer used')
                else if (cart.status == 'EXPIRED' ||
                    cart.until?.isAfter(ref.watch(azClockProvider)()) != true)
                  const Text('Cart expired')
                else if (cart.status == 'OFFERED' || _confirmed != null)
                  Text('Offer sent · ${cedis(_confirmed ?? cart.offered)}')
                else if (cart.status == 'OPEN' && !_open(cart))
                  const Text('The cart changed. Close and review it again.')
                else if (_uncertain)
                  const Text(
                    'The offer could not be confirmed. Check its status before trying again.',
                  )
                else if (review?.mayOffer == true &&
                    _open(cart) &&
                    total != null &&
                    total > 0) ...[
                  TextFormField(
                    key: const ValueKey('cart-offer-total'),
                    initialValue: _price,
                    enabled: !_busy,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (value) => setState(() => _price = value),
                    style: TextStyle(color: look.ink),
                    decoration: const InputDecoration(
                      labelText: 'New cart price in cedis',
                    ),
                  ),
                  const SizedBox(height: 10),
                  SettingsNote(
                    valid
                        ? 'Customer saves ${cedis(fromPesewas(total - value))}'
                        : 'Enter a price above zero and below the current total.',
                    look: look,
                  ),
                  const SizedBox(height: 12),
                  SettingsButton(
                    key: const ValueKey('send-cart-offer'),
                    look: look,
                    solid: true,
                    busy: _busy,
                    label: valid ? 'Offer ${cedis(price)}' : 'Offer price',
                    onTap: valid ? _send : null,
                  ),
                ],
              ],
              if (_uncertain &&
                  !query.isLoading &&
                  (query.hasError ||
                      (cart != null &&
                          review?.mayOffer == true &&
                          _open(cart))))
                SettingsButton(
                  key: const ValueKey('check-cart-offer'),
                  look: look,
                  label: 'Check offer',
                  busy: _busy,
                  onTap: _check,
                ),
              const SizedBox(height: 10),
              SettingsButton(
                look: look,
                label: 'Close',
                onTap: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
