// =============================================================================
// FUEL: the entrance while the vertical is not open
//
// The server has no Fuel business category yet, so there are no stations to
// list. This page says so plainly instead of showing an empty list that looks
// broken. It shows no prices and no figures. When the stations arrive, this
// screen is replaced by the forecourt entrance.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/portholes/porthole_row.dart';
import 'package:azaman/marketplace/portholes/porthole_vertical.dart';

class FuelEntranceScreen extends StatelessWidget {
  const FuelEntranceScreen({super.key, required this.isDark});

  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final upper = isDark ? const Color(0xFF0B0D12) : Colors.white;
    final ink = isDark ? Colors.white : const Color(0xFF14171F);
    final lower = Color.lerp(PortholeVertical.fuel.color, Colors.black, .35)!;
    return Scaffold(
      key: const ValueKey('fuel-entrance'),
      backgroundColor: lower,
      body: Column(
        children: [
          Expanded(
            flex: 5,
            child: ColoredBox(
              color: upper,
              child: SafeArea(
                bottom: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                      child: Semantics(
                        button: true,
                        label: 'Back to the marketplace',
                        child: IconButton(
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          onPressed: () => Navigator.of(context).maybePop(),
                          icon: Icon(HugeIconsStroke.arrowLeft01, color: ink),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Center(
                        child: PortholeDisc(
                          vertical: PortholeVertical.fuel,
                          isDark: isDark,
                          size: 168,
                          animated: false,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            flex: 4,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Fuel',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 27,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Fuel stations are not open yet. Prices and pumps will '
                    'show here when they are, and not before.',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: .85),
                      fontSize: 15,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Price per litre: —',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: .7),
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
