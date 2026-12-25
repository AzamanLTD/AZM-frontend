// lib/work/shop/till_branch.dart
// The branch this phone sells at, kept on the phone for each shop.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _name(String shop) => 'till_branch_$shop';

/// Null when none was chosen yet.
final tillBranchProvider = FutureProvider.autoDispose.family<String?, String?>((
  ref,
  shop,
) async {
  if (shop == null) return null;
  try {
    return (await SharedPreferences.getInstance()).getString(_name(shop));
  } catch (_) {
    // A phone that cannot remember is asked again.
    return null;
  }
});

Future<void> rememberTillBranch(String? shop, String? branchId) async {
  if (shop == null) return;
  final kept = await SharedPreferences.getInstance();
  branchId == null
      ? await kept.remove(_name(shop))
      : await kept.setString(_name(shop), branchId);
}
