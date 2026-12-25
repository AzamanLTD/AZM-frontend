// The three hats of the Azaman ID: a customer, a staff member and a business
// owner. The personal card never changes (handle, Azaman number, QR); the hat
// only adds a tag, and for an owner a block about the business.
//
// Only roles the server confirms are shown. "On shift" needs the server to say
// the person is clocked in; a staff member who is not clocked in reads "Works
// at", never "On shift".
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/models/employee_models.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/providers/worker_provider.dart';

enum AzamanIdHatKind { customer, staff, owner }

class AzamanIdHat {
  const AzamanIdHat._(
    this.kind, {
    this.workplaceName,
    this.onShift = false,
    this.businessName,
    this.bizId,
    this.businessVerified,
  });

  const AzamanIdHat.customer() : this._(AzamanIdHatKind.customer);

  const AzamanIdHat.staff({required String workplaceName, bool onShift = false})
    : this._(
        AzamanIdHatKind.staff,
        workplaceName: workplaceName,
        onShift: onShift,
      );

  const AzamanIdHat.owner({
    required String businessName,
    String? bizId,
    bool? businessVerified,
  }) : this._(
         AzamanIdHatKind.owner,
         businessName: businessName,
         bizId: bizId,
         businessVerified: businessVerified,
       );

  final AzamanIdHatKind kind;
  final String? workplaceName;

  /// True only when the server says the person is clocked in.
  final bool onShift;
  final String? businessName;
  final String? bizId;

  /// The business's own Seal, yes or no (never the review state); null when
  /// unknown.
  final bool? businessVerified;

  /// The tag under the name; null for a customer.
  String? get tag => switch (kind) {
    AzamanIdHatKind.customer => null,
    AzamanIdHatKind.staff =>
      '${onShift ? 'On shift' : 'Works at'} · $workplaceName',
    AzamanIdHatKind.owner => 'My Business · $businessName',
  };
}

/// Picks the hat from what the server confirmed. An owner wins over a staff
/// role; nothing known is a customer.
AzamanIdHat resolveAzamanIdHat({
  String? ownedBusinessName,
  String? ownedBizId,
  bool? ownedVerified,
  String? staffBusinessName,
  bool clockedIn = false,
}) {
  final owned = ownedBusinessName?.trim();
  if (owned != null && owned.isNotEmpty) {
    return AzamanIdHat.owner(
      businessName: owned,
      bizId: ownedBizId,
      businessVerified: ownedVerified,
    );
  }
  final work = staffBusinessName?.trim();
  if (work != null && work.isNotEmpty) {
    return AzamanIdHat.staff(workplaceName: work, onShift: clockedIn);
  }
  return const AzamanIdHat.customer();
}

final azamanIdHatProvider = FutureProvider.autoDispose<AzamanIdHat>((
  ref,
) async {
  try {
    var mine = ref.read(myBusinessProvider);
    if (!mine.hasLoaded) {
      // A read may not change another one while it is being set up: a step
      // later it may.
      await Future<void>.value();
      await ref.read(myBusinessProvider.notifier).loadOnce();
      mine = ref.read(myBusinessProvider);
    }
    final owned = mine.profile;
    if (owned != null) {
      return resolveAzamanIdHat(
        ownedBusinessName: owned.businessName,
        ownedBizId: owned.bizId,
        ownedVerified: owned.isVerified,
      );
    }
    final staff = await ref.watch(staffAccessProvider.future);
    if (staff == null) return const AzamanIdHat.customer();
    final shifts = await ref.watch(myShiftsProvider.future);
    return resolveAzamanIdHat(
      staffBusinessName: staff.business.businessName,
      // The list holds every job's shifts; only this workplace's counts. A
      // late clock-in is still on shift.
      clockedIn: shifts.any(
        (s) =>
            s.businessProfileId == staff.business.id &&
            (s.status == ShiftStatus.clockedIn || s.status == ShiftStatus.late),
      ),
    );
  } catch (_) {
    // A role that cannot be confirmed is not shown.
    return const AzamanIdHat.customer();
  }
});
