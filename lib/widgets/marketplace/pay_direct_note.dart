import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/theme_provider.dart';

/// Stands where a Pay button would be while the app takes no payments: it
/// says who to pay and that Azaman does not take the money. [action] leads to
/// the shop's details and to showing that it was paid.
class PayDirectNote extends StatelessWidget {
  const PayDirectNote({
    super.key,
    required this.title,
    required this.text,
    required this.colors,
    this.action,
  });

  final String title;
  final String text;
  final AzamanColors colors;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: ShapeDecoration(
      color: colors.softSurface,
      shape: ContinuousRectangleBorder(borderRadius: BorderRadius.circular(32)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(HugeIconsStroke.store01, size: 20, color: colors.textPrimary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                text,
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
              if (action != null) ...[const SizedBox(height: 12), action!],
            ],
          ),
        ),
      ],
    ),
  );
}
