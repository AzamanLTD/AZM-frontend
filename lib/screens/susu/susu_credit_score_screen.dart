// Membership and completed cycles do not establish a credit rating. Keep
// the score unavailable until there is a confirmed Susu-specific record.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/susu_model.dart';
import 'package:azaman/providers/susu_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class SusuCreditScoreScreen extends ConsumerWidget {
  const SusuCreditScoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AzTwoTone.of(ref.watch(themeProvider)).page;
    final data = ref.watch(susuListProvider);
    final groups = data.isLoading ? null : data.asData?.value;

    return AzTwoTonePage(
      title: 'Susu Credit Score',
      doodles: DoodlePage.susu,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: colors.divider),
              ),
              child: Column(
                children: [
                  Text(
                    '—',
                    style: TextStyle(color: colors.textPrimary, fontSize: 34),
                  ),
                  Text(
                    'A Susu credit score isn’t available.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: colors.textSecondary, fontSize: 14),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'Your groups',
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            if (data.hasError)
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: () => ref.invalidate(susuListProvider),
                child: const Text('Couldn’t load groups. Try again'),
              )
            else if (groups == null)
              const Center(child: AzTurning(size: 26))
            else if (groups.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: colors.divider),
                ),
                child: Column(
                  children: [
                    Icon(
                      HugeIconsStroke.piggyBank,
                      color: colors.textTertiary,
                      size: 40,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'No Susu groups yet',
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              )
            else
              ...groups.map(
                (g) => Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: colors.divider),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color:
                              (g.status == SusuStatus.active
                                      ? colors.accent
                                      : colors.textTertiary)
                                  .withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          HugeIconsStroke.piggyBank,
                          color: g.status == SusuStatus.active
                              ? colors.accent
                              : colors.textTertiary,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              g.name,
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              '${g.status.name.toUpperCase()} · ${g.myRole}',
                              style: TextStyle(
                                color: colors.textTertiary,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}
