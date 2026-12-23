import 'dart:async';

import 'package:flutter/material.dart';

import 'package:azaman/utils/order_expiry.dart';

/// A calm line, "Pay within 12:00", that counts down to a server deadline.
///
/// Shows nothing when [expiresAt] is null (the server did not say). Once the
/// time has passed it reads "Expired" and waits for the server to confirm the
/// cancellation; it never marks anything cancelled on its own. The text is
/// plain (no flashing, no motion), so it needs no reduced-motion variant.
class ExpiryCountdown extends StatefulWidget {
  const ExpiryCountdown({
    super.key,
    required this.expiresAt,
    this.label = 'Pay within',
    this.expiredLabel = 'Expired',
    this.style,
    this.now,
  });

  final DateTime? expiresAt;
  final String label;
  final String expiredLabel;
  final TextStyle? style;

  /// Injectable clock; defaults to [orderExpiryNow].
  final DateTime Function()? now;

  @override
  State<ExpiryCountdown> createState() => _ExpiryCountdownState();
}

class _ExpiryCountdownState extends State<ExpiryCountdown> {
  Timer? _timer;

  DateTime get _now => (widget.now ?? orderExpiryNow)();

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final end = widget.expiresAt;
    if (end == null) return const SizedBox.shrink();
    final left = end.difference(_now);
    final text = left.isNegative || left == Duration.zero
        ? widget.expiredLabel
        : '${widget.label} ${formatRemaining(left)}';
    return Text(
      text,
      key: const ValueKey('expiry-countdown-text'),
      style: (widget.style ?? Theme.of(context).textTheme.bodySmall)?.copyWith(
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}
