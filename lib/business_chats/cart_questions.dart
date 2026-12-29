import 'dart:async';

import 'package:azaman/business_chats/customer_chats_data.dart';
import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_people/people_data.dart';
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

_Cart? _readCart(Json row) {
  final id = readText(row['id']);
  final message = readText(row['messageId']);
  final items = readList(row['items'], _description);
  if (id == null || message == null || items.isEmpty) return null;
  return (
    id: id,
    message: message,
    items: items,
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
          reloadCartQuestions(ref, thread);
          showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            backgroundColor: tone.lowerCard,
            builder: (_) =>
                _CartReview(thread: thread, reviewed: cart, look: look),
          );
        },
      ),
    );
  }
}

class _CartReview extends ConsumerStatefulWidget {
  const _CartReview({
    required this.thread,
    required this.reviewed,
    required this.look,
  });
  final CartThread thread;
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

  @override
  void initState() {
    super.initState();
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
    if (state == AppLifecycleState.resumed) {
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

  bool _open(_Cart cart) =>
      cart.status == 'OPEN' &&
      cart.id == widget.reviewed.id &&
      cart.total == widget.reviewed.total &&
      cart.until?.isAfter(ref.read(azClockProvider)()) == true;

  Future<void> _send() async {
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
      if (body['success'] != true ||
          saved['id'] != cart.id ||
          readText(saved['messageId']) != cart.message ||
          saved['status'] != 'OFFERED' ||
          saved['offeredTotalGhs'] != offer) {
        throw const FormatException('Offer not confirmed.');
      }
      if (mounted) setState(() => _confirmed = offer);
    } catch (_) {
      if (mounted) setState(() => _uncertain = true);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        reloadCartQuestions(ref, thread);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final look = widget.look;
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
                if (cart.status == 'USED')
                  const Text('Offer used')
                else if (cart.status == 'EXPIRED' ||
                    cart.until?.isAfter(ref.watch(azClockProvider)()) != true)
                  const Text('Cart expired')
                else if (cart.status == 'OFFERED' || _confirmed != null)
                  Text('Offer sent · ${cedis(_confirmed ?? cart.offered)}')
                else if (_uncertain)
                  const Text(
                    'The offer could not be confirmed. Check the chat before trying again.',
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
