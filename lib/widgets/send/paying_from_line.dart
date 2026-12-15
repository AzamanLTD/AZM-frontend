// =============================================================================
// AZAMAN — "PAYING FROM" LINE
//
// A quiet text row under the amount: "From Azaman balance · change". It exists
// only when the member really has a choice of source. With one source (today:
// the Azaman balance) nothing is drawn, so there is never a control that
// offers no alternative. USDC is never a source here unless the member opted
// in to it.
// =============================================================================

import 'package:flutter/material.dart';

import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/scale_tap.dart';

class PaySource {
  const PaySource(this.id, this.label);
  final String id;
  final String label;
}

class PayingFromLine extends StatelessWidget {
  const PayingFromLine({
    super.key,
    required this.sources,
    required this.selectedId,
    required this.onChanged,
    required this.muted,
  });

  final List<PaySource> sources;
  final String selectedId;
  final ValueChanged<String> onChanged;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    if (sources.length < 2) return const SizedBox.shrink();
    final current = sources.firstWhere(
      (s) => s.id == selectedId,
      orElse: () => sources.first,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: ScaleTap(
        key: const ValueKey('paying-from-line'),
        onTap: () {
          final next =
              sources[(sources.indexOf(current) + 1) % sources.length];
          onChanged(next.id);
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Center(
            child: Text(
              'From ${current.label} · change',
              style: AzText.bodyS.copyWith(color: muted),
            ),
          ),
        ),
      ),
    );
  }
}
