// lib/work/shop/till_branch.dart
// The branch this phone sells at, kept on the phone for each shop.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/shop/shop_fulfilment.dart'
    show shopBranchesProvider;
import 'package:azaman/work/shop/shop_data.dart'
    show TillScope, tillDoorProvider;

// Only older servers omit the till's own permissions. Watch the legacy
// picker then, so removing a branch still invalidates an open sale.
final tillAccessProvider = FutureProvider.autoDispose.family<TillScope, String>(
  (ref, store) async {
    var closed = false;
    ref.onDispose(() => closed = true);
    final terms = await ref.watch(tillDoorProvider(store).future);
    if (terms.scope case final scope?) return scope;
    if (closed) throw const FormatException('Till closed.');
    final branches = await ref.watch(shopBranchesProvider(store).future);
    return (branches: branches, mustChoose: false);
  },
);

// A shared shop tablet may change operators without changing stores.
// A previous shop-only preference cannot identify its operator.
String _name(String shop, String? operatorId) =>
    'till_branch_v2_${operatorId?.length ?? -1}_${operatorId ?? ''}_$shop';

/// Null when none was chosen yet.
final tillBranchProvider = FutureProvider.autoDispose.family<String?, String?>((
  ref,
  shop,
) async {
  if (shop == null) return null;
  final operatorId = ref.watch(authProvider.select((a) => a.user?.id));
  try {
    return (await SharedPreferences.getInstance()).getString(
      _name(shop, operatorId),
    );
  } catch (_) {
    // A phone that cannot remember is asked again.
    return null;
  }
});

Future<void> rememberTillBranch(
  String? shop,
  String? branchId, {
  required String? operatorId,
}) async {
  if (shop == null) return;
  final kept = await SharedPreferences.getInstance();
  branchId == null
      ? await kept.remove(_name(shop, operatorId))
      : await kept.setString(_name(shop, operatorId), branchId);
}
