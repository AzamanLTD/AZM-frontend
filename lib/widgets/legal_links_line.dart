import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/legal_links.dart';

/// "By continuing you agree to our Terms and Privacy policy", with both words
/// as real 48 dp links.
class LegalLinksLine extends ConsumerWidget {
  const LegalLinksLine({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    Widget link(String label, Key key, Uri uri) => Semantics(
      link: true,
      child: TextButton(
        key: key,
        onPressed: () => LegalLinks.open(context, uri),
        style: TextButton.styleFrom(
          visualDensity: VisualDensity.standard,
          foregroundColor: colors.textSecondary,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          shape: const StadiumBorder(),
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 13,
            decoration: TextDecoration.underline,
          ),
        ),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 8),
        Text(
          'By continuing you agree to our terms and privacy policy.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: colors.textSecondary),
        ),
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            link('Terms', const Key('legal-terms'), LegalLinks.terms),
            link(
              'Privacy policy',
              const Key('legal-privacy'),
              LegalLinks.privacy,
            ),
          ],
        ),
      ],
    );
  }
}
