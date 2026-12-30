/// Pickup or delivery, chosen in the cart, with the customer's saved
/// addresses for a delivery.
///
/// Only what the store offers is shown (its own switches, read from
/// GET /storefront/:id/fulfilment-options). A delivery needs an address:
/// one of the saved ones (up to ten, kept on the account) or a new one added
/// here. The order keeps a copy of the address, so editing it later never
/// changes where an order already went.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/shop/shop_fulfilment.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/utils/azaman_haptics.dart';

class ShopFulfilmentPicker extends ConsumerWidget {
  const ShopFulfilmentPicker({
    super.key,
    required this.businessProfileId,
    required this.colors,
    required this.fulfilment,
    required this.addressId,
    required this.onFulfilment,
    required this.onAddress,
  });

  final String businessProfileId;
  final AzamanColors colors;

  /// PICKUP or DELIVERY.
  final String fulfilment;
  final String? addressId;
  final ValueChanged<String> onFulfilment;
  final ValueChanged<String?> onAddress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final options =
        ref
            .watch(storeFulfilmentOptionsProvider(businessProfileId))
            .asData
            ?.value ??
        const ShopFulfilmentOptions();
    if (!options.pickup && !options.delivery) {
      return Text(
        'Pickup and delivery are unavailable. Your items are still in the basket.',
        style: TextStyle(color: colors.textPrimary),
      );
    }
    // A choice the store turned off is moved to the one it offers.
    if (fulfilment == 'DELIVERY' && !options.delivery ||
        fulfilment == 'PICKUP' && !options.pickup) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        final latest = ref
            .read(storeFulfilmentOptionsProvider(businessProfileId))
            .asData
            ?.value;
        if (latest == null || latest.pickup == latest.delivery) return;
        onFulfilment(latest.pickup ? 'PICKUP' : 'DELIVERY');
      });
    }
    final delivery = fulfilment == 'DELIVERY';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (options.pickup)
              Expanded(
                child: _Choice(
                  key: const ValueKey('cart-fulfilment-pickup'),
                  colors: colors,
                  icon: HugeIconsStroke.store01,
                  title: 'Pickup',
                  body: 'Collect it with a code',
                  selected: !delivery,
                  onTap: () => onFulfilment('PICKUP'),
                ),
              ),
            if (options.pickup && options.delivery) const SizedBox(width: 10),
            if (options.delivery)
              Expanded(
                child: _Choice(
                  key: const ValueKey('cart-fulfilment-delivery'),
                  colors: colors,
                  icon: HugeIconsStroke.deliveryTruck01,
                  title: 'Delivery',
                  body: 'To a saved address',
                  selected: delivery,
                  onTap: () => onFulfilment('DELIVERY'),
                ),
              ),
          ],
        ),
        if (delivery) ...[
          const SizedBox(height: 12),
          Text(
            'The store may propose a separate rider fee. You can review it before dispatch.',
            style: TextStyle(color: colors.textSecondary, fontSize: 13),
          ),
          const SizedBox(height: 12),
          _AddressList(
            colors: colors,
            addressId: addressId,
            onAddress: onAddress,
          ),
        ],
      ],
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
    required this.colors,
    required this.icon,
    required this.title,
    required this.body,
    required this.selected,
    required this.onTap,
  });

  final AzamanColors colors;
  final IconData icon;
  final String title;
  final String body;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = colors.textPrimary;
    return Semantics(
      button: true,
      selected: selected,
      label: '$title. $body',
      excludeSemantics: true,
      child: InkWell(
        customBorder: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(30),
        ),
        onTap: () {
          AzamanHaptics.toggle();
          onTap();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.all(14),
          decoration: ShapeDecoration(
            color: colors.surface,
            shape: ContinuousRectangleBorder(
              borderRadius: BorderRadius.circular(30),
              side: BorderSide(
                color: selected ? ink : colors.divider.withValues(alpha: 0.55),
                width: selected ? 2 : 1,
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 20, color: ink),
                  const Spacer(),
                  Icon(
                    selected
                        ? HugeIconsSolid.checkmarkCircle02
                        : HugeIconsStroke.circle,
                    size: 18,
                    color: selected ? ink : colors.textTertiary,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                title,
                style: TextStyle(
                  color: ink,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                body,
                style: TextStyle(color: colors.textSecondary, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddressList extends ConsumerWidget {
  const _AddressList({
    required this.colors,
    required this.addressId,
    required this.onAddress,
  });

  final AzamanColors colors;
  final String? addressId;
  final ValueChanged<String?> onAddress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(savedAddressesProvider);
    final list = saved.asData?.value ?? const <SavedAddress>[];
    // The default (or the only) address is chosen for them.
    if (addressId == null && list.isNotEmpty) {
      final pick = list.firstWhere(
        (a) => a.isDefault,
        orElse: () => list.first,
      );
      WidgetsBinding.instance.addPostFrameCallback((_) => onAddress(pick.id));
    }
    final card = BoxDecoration(
      color: colors.surface,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: colors.divider.withValues(alpha: 0.55)),
    );
    return Container(
      key: const ValueKey('cart-addresses'),
      decoration: card,
      child: Column(
        children: [
          if (saved.isLoading)
            const Padding(
              padding: EdgeInsets.all(16),
              child: LinearProgressIndicator(minHeight: 2),
            ),
          if (saved.hasError)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
              child: Text(
                'Your saved addresses did not load.',
                style: TextStyle(color: colors.textSecondary, fontSize: 13),
              ),
            ),
          for (final a in list)
            InkWell(
              key: ValueKey('cart-address-${a.id}'),
              onTap: () {
                AzamanHaptics.toggle();
                onAddress(a.id);
              },
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Row(
                  children: [
                    Icon(
                      a.id == addressId
                          ? HugeIconsSolid.checkmarkCircle02
                          : HugeIconsStroke.circle,
                      size: 20,
                      color: a.id == addressId
                          ? colors.textPrimary
                          : colors.textTertiary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            a.title,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),
                          if (a.label != null || a.oneLine != a.title)
                            Text(
                              a.oneLine,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: 12.5,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (list.length < 10)
            InkWell(
              key: const ValueKey('cart-address-add'),
              onTap: () async {
                final added = await showAddAddressSheet(context, ref, colors);
                if (added != null) onAddress(added.id);
              },
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Icon(
                      HugeIconsStroke.add01,
                      size: 20,
                      color: colors.textPrimary,
                    ),
                    const SizedBox(width: 12),
                    Text(
                      list.isEmpty
                          ? 'Add a delivery address'
                          : 'Add another address',
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A sheet that saves a new address to the account and returns it.
Future<SavedAddress?> showAddAddressSheet(
  BuildContext context,
  WidgetRef ref,
  AzamanColors colors,
) {
  return showModalBottomSheet<SavedAddress>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _AddAddressSheet(colors: colors, parentRef: ref),
  );
}

class _AddAddressSheet extends StatefulWidget {
  const _AddAddressSheet({required this.colors, required this.parentRef});
  final AzamanColors colors;
  final WidgetRef parentRef;

  @override
  State<_AddAddressSheet> createState() => _AddAddressSheetState();
}

class _AddAddressSheetState extends State<_AddAddressSheet> {
  final _label = TextEditingController();
  final _line1 = TextEditingController();
  final _area = TextEditingController();
  final _city = TextEditingController();
  final _landmark = TextEditingController();
  final _phone = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_label, _line1, _area, _city, _landmark, _phone]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_line1.text.trim().isEmpty) {
      setState(() => _error = 'Enter the street or house address.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      String? v(TextEditingController c) =>
          c.text.trim().isEmpty ? null : c.text.trim();
      final added = await widget.parentRef
          .read(shopFulfilmentApiProvider)
          .addAddress({
            'label': v(_label),
            'line1': _line1.text.trim(),
            'area': v(_area),
            'city': v(_city),
            'landmark': v(_landmark),
            'phone': v(_phone),
          });
      widget.parentRef.invalidate(savedAddressesProvider);
      if (mounted) Navigator.of(context).pop(added);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e is ApiException ? e.message : 'The address was not saved.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    InputDecoration deco(String label) => InputDecoration(
      labelText: label,
      labelStyle: TextStyle(color: colors.textSecondary),
      filled: false,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    );
    final style = TextStyle(color: colors.textPrimary, fontSize: 14);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        16,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'New delivery address',
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const ValueKey('address-line1'),
              controller: _line1,
              style: style,
              decoration: deco('Street or house'),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _area,
                    style: style,
                    decoration: deco('Area'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _city,
                    style: style,
                    decoration: deco('City'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _landmark,
              style: style,
              decoration: deco('Landmark (optional)'),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    style: style,
                    decoration: deco('Phone (optional)'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _label,
                    style: style,
                    decoration: deco('Name it, e.g. Home'),
                  ),
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: TextStyle(color: colors.danger, fontSize: 13),
              ),
            ],
            const SizedBox(height: 16),
            SizedBox(
              height: 52,
              child: FilledButton(
                key: const ValueKey('address-save'),
                onPressed: _saving ? null : _save,
                style: FilledButton.styleFrom(
                  backgroundColor: colors.textPrimary,
                  foregroundColor: colors.surface,
                  shape: const StadiumBorder(),
                ),
                child: Text(_saving ? 'Saving…' : 'Save address'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
