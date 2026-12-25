// lib/business_orders/orders_page.dart
// The orders of one business by its address, for a notice and for Work: the
// list, or one order when the address names it. The server says what this
// person may do here.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_orders/order_screen.dart';
import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:azaman/marketplace/shop/shop_staff_orders_screen.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';

class BusinessOrdersPage extends ConsumerWidget {
  const BusinessOrdersPage({super.key, required this.businessId, this.orderId});

  final String businessId;
  final String? orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (orderId case final id? when id.isNotEmpty) {
      return OrderScreen(orderId: id, workplaceId: businessId);
    }
    final read = ref.watch(handsProvider(businessId));
    final hands = read.valueOrNull;
    if (hands != null &&
        (hands.can('orders.view') || hands.can('orders.manage'))) {
      return ShopStaffOrdersScreen(
        workplaceId: businessId,
        storeName: hands.businessName,
        canWork: hands.can('orders.manage'),
      );
    }
    return SettingsPage(
      title: 'Store orders',
      lower: (context, tone, look) => Padding(
        padding: const EdgeInsets.only(top: 16),
        child: hands != null
            ? SettingsNote(
                'You do not look after the orders here. Ask the owner.',
                look: look,
              )
            : read.hasError && !read.isLoading
            ? SettingsProblem(
                tone: tone,
                text: plainError(read.error),
                onRetry: () => ref.invalidate(handsProvider(businessId)),
              )
            : const AzLoadingRows(rows: 4),
      ),
    );
  }
}
