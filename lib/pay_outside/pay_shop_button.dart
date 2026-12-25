// lib/pay_outside/pay_shop_button.dart
// =============================================================================
// The way from a bill, a seat or a stay to paying the shop itself and showing
// that you did (outside_payment_flow.dart). One button, so every kind of bill
// opens the same page the same way.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/pay_outside/outside_payment_api.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/theme/az_text.dart';

class PayShopButton extends StatelessWidget {
  const PayShopButton({
    super.key,
    required this.kind,
    required this.id,
    required this.label,
    required this.colors,
    this.onBack,
  });

  final BillKind kind;
  final String id;
  final String label;
  final AzamanColors colors;

  /// Runs when the customer comes back, to read again what was paid.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: ElevatedButton.icon(
      style: ElevatedButton.styleFrom(
        backgroundColor: colors.textPrimary,
        foregroundColor: colors.card,
        elevation: 0,
        minimumSize: const Size(48, 50),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(32),
        ),
        textStyle: AzText.button,
      ),
      onPressed: () async {
        await context.push(AzRoutes.payOutside(kind.wire, id));
        onBack?.call();
      },
      icon: const Icon(HugeIconsStroke.invoice01, size: 18),
      label: Text(label, textAlign: TextAlign.center),
    ),
  );
}
