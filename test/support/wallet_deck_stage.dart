// The wallet deck on its own stage.
//
// The pouch deck (balance card, Visa card, PIN gate, relock) is no longer part
// of Home's composition (Home now leads with the card hero), but the widget
// itself still exists and its contracts still matter. The suites that pinned
// those contracts through Home mount this stage instead, so the coverage
// moves with the widget.

import 'package:flutter/material.dart';

import 'package:azaman/theme/az_space.dart';
import 'package:azaman/widgets/home/wallet_deck_host.dart';

class WalletDeckStage extends StatelessWidget {
  const WalletDeckStage({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: EdgeInsets.fromLTRB(AzSpace.lg, 120, AzSpace.lg, 0),
          child: WalletDeckHost(),
        ),
      ),
    );
  }
}
