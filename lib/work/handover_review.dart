/// Only stable, understood review codes can add an explanation. Never echo a
/// raw provider reason or assume an offer changed the duty's current owner.
String handoverReviewLabel(String label, Object? reason) => switch (reason) {
  'DECLINED' => '$label (offer declined)',
  'EXPIRED' => '$label (offer expired)',
  'SHIFT_UNAVAILABLE' => '$label (shift or access changed)',
  _ => label,
};
