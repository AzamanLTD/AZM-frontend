// lib/business_orders/branch_page.dart
// Which branch packs this order: one tap answers it.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/marketplace/shop/shop_fulfilment.dart';
import 'package:azaman/marketplace/shop/shop_order_parts.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';

class ChooseBranchPage extends ConsumerStatefulWidget {
  const ChooseBranchPage({
    super.key,
    required this.shop,
    required this.orderId,
  });

  final String shop;
  final String orderId;

  @override
  ConsumerState<ChooseBranchPage> createState() => _ChooseBranchPageState();
}

class _ChooseBranchPageState extends ConsumerState<ChooseBranchPage>
    with SavesOnce {
  void _choose(ShopBranch b) => save(
    () => ref
        .read(staffShopApiProvider(widget.shop))
        .chooseBranch(widget.orderId, b.id),
    done: '${b.label} packs this.',
    after: () => readOrdersAgain(ref, widget.shop),
  );

  @override
  Widget build(BuildContext context) {
    final read = ref.watch(shopBranchesProvider(widget.shop));
    return PopScope(
      canPop: !busy,
      child: SettingsPage(
        title: 'Branch',
        lower: (context, tone, look) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StepQuestion(
              'Which branch packs this?',
              look: look,
              error: error,
              errorKey: const ValueKey('order-branch-error'),
            ),
            switch (read) {
              AsyncData(:final value) when value.isNotEmpty => SettingsCard(
                tone: tone,
                children: [
                  for (final b in value)
                    SettingsRow(
                      key: ValueKey('order-branch-${b.id}'),
                      look: look,
                      icon: HugeIconsStroke.store01,
                      title: b.label,
                      subtitle: b.address,
                      onTap: busy ? null : () => _choose(b),
                    ),
                ],
              ),
              AsyncError(:final error) => SettingsProblem(
                tone: tone,
                text: plainError(error),
                onRetry: () =>
                    ref.invalidate(shopBranchesProvider(widget.shop)),
              ),
              AsyncData() => SettingsNote(
                'No branch is open to customers now. Open one in Your place.',
                look: look,
              ),
              _ => const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(child: AzTurning(size: 26)),
              ),
            },
          ],
        ),
      ),
    );
  }
}
