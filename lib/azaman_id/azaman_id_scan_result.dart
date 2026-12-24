// What a scan of someone's Azaman ID shows: the public details the server's
// lookup returns (name, photo, Azaman number and team badge) and nothing more. The lookup
// does not send the person's identity-check answer or handle, so the card says
// so with a dash instead of guessing.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/azaman_id/azaman_id_config.dart';
import 'package:azaman/azaman_id/azaman_id_repository.dart';
import 'package:azaman/azaman_id/azaman_id_screen.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/team_badge.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// The plain words for a failed lookup.
String azamanIdScanFailureText(AzamanIdScanFailure f) => switch (f) {
  AzamanIdScanFailure.notFound => 'No one on Azaman has that number.',
  AzamanIdScanFailure.self => 'That is your own Azaman ID.',
  AzamanIdScanFailure.malformed => 'That is not an Azaman ID.',
  AzamanIdScanFailure.offline =>
    'Could not reach Azaman. Check your connection and scan again.',
};

class AzamanIdScanResult extends ConsumerWidget {
  const AzamanIdScanResult({super.key, required this.person});
  final AzamanIdScanned person;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AzTwoTone.of(ref.watch(themeProvider)).upper;
    return Padding(
      key: const ValueKey('azaman-id-scan-result'),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              AzamanIdAvatar(
                url: person.avatarUrl,
                name: person.name,
                size: 64,
                ink: c.textPrimary,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    NameWithTeamBadge(
                      badge: person.badge,
                      ink: c.textPrimary,
                      paper: c.background,
                      name: Text(
                        person.name ?? '—',
                        key: const ValueKey('azaman-id-scan-name'),
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      formatAzamanNumber(person.number),
                      key: const ValueKey('azaman-id-scan-number'),
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Identity check: —',
            key: const ValueKey('azaman-id-scan-seal'),
            style: TextStyle(color: c.textSecondary, fontSize: 13),
          ),
        ],
      ),
    );
  }
}
