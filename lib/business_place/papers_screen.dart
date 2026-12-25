// lib/business_place/papers_screen.dart
// =============================================================================
// THE PAPERS that prove a business is real: how far Azaman's look has come,
// and each paper with its own state. One is sent at a time; a refused one says
// why.
// =============================================================================

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:image_picker/image_picker.dart';

import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_place/place_data.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// A picture of a paper from the camera or the gallery, sharp enough to read.
Future<File?> _photograph(BuildContext context, ImageSource source) async {
  final picked = await ImagePicker().pickImage(
    source: source,
    maxWidth: 2400,
    imageQuality: 90,
  );
  return picked == null ? null : File(picked.path);
}

class PapersScreen extends ConsumerStatefulWidget {
  const PapersScreen({
    super.key,
    required this.businessId,
    this.photograph = _photograph,
  });

  final String businessId;
  final Future<File?> Function(BuildContext context, ImageSource source)
  photograph;

  /// The state in a few words, for the row that leads here.
  static String words(Checked state) => switch (state) {
    Checked.notSent => 'Not sent',
    Checked.looking => 'Being checked',
    Checked.refused => 'Something is wrong',
    Checked.done => 'Verified',
  };

  @override
  ConsumerState<PapersScreen> createState() => _PapersScreenState();
}

class _PapersScreenState extends ConsumerState<PapersScreen> {
  /// The one being sent.
  String? _sending;

  String get _id => widget.businessId;

  Future<void> _send(Paper p) async {
    if (_sending != null) return;
    final source = await AzamanSheet.showWhisper<ImageSource>(
      context,
      builder: (sheet) => Consumer(
        builder: (sheet, ref, _) {
          final look = SettingsLook.of(AzTwoTone.of(ref.watch(themeProvider)));
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  p.name,
                  style: TextStyle(
                    color: look.ink,
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                SettingsRow(
                  key: const ValueKey('paper-camera'),
                  look: look,
                  icon: HugeIconsStroke.camera01,
                  title: 'Take a picture',
                  subtitle: 'The whole paper, in good light',
                  onTap: () => Navigator.of(sheet).pop(ImageSource.camera),
                ),
                SettingsRow(
                  key: const ValueKey('paper-gallery'),
                  look: look,
                  icon: HugeIconsStroke.image01,
                  title: 'Choose one from the phone',
                  onTap: () => Navigator.of(sheet).pop(ImageSource.gallery),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (source == null || !mounted) return;
    try {
      final file = await widget.photograph(context, source);
      if (file == null || !mounted) return;
      setState(() => _sending = p.type);
      final api = ref.read(placeApiProvider(_id));
      final address = await api.picture(file, folder: 'kyb');
      await api.sendPaper(p.type, address);
      if (mounted) {
        AzamanHaptics.confirm();
        say(context, 'Sent. We tell you when we have looked at it.');
      }
    } catch (e) {
      if (mounted) {
        AzamanHaptics.warn();
        say(context, 'Not sent. ${plainError(e)}', problem: true);
      }
    }
    if (!mounted) return;
    ref.invalidate(papersProvider(_id));
    readPlaceAgain(ref, _id);
    setState(() => _sending = null);
  }

  @override
  Widget build(BuildContext context) {
    final read = ref.watch(papersProvider(_id));
    return SettingsPage(
      title: 'Verification',
      onRefresh: () async {
        ref.invalidate(papersProvider(_id));
        try {
          await ref.read(papersProvider(_id).future);
        } catch (_) {
          // The page says it.
        }
      },
      lower: (context, tone, look) => read.when(
        skipLoadingOnRefresh: true,
        skipError: true,
        loading: () => const Padding(
          padding: EdgeInsets.symmetric(vertical: 60),
          child: Center(child: AzTurning(size: 26)),
        ),
        error: (e, _) => Padding(
          padding: const EdgeInsets.only(top: 16),
          child: SettingsProblem(
            tone: tone,
            text: plainError(e),
            onRetry: () => ref.invalidate(papersProvider(_id)),
          ),
        ),
        data: (papers) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StepQuestion(
              switch (papers.state) {
                Checked.notSent => 'Show that your business is real',
                Checked.looking => 'We are looking at your papers',
                Checked.refused => 'Something needs another look',
                Checked.done => 'Your business is verified',
              },
              look: look,
              under: switch (papers.state) {
                Checked.notSent =>
                  'Customers see a mark beside your name once we have checked '
                      'them. Only Azaman sees the papers.',
                Checked.looking =>
                  'You are told here and by notice as soon as we are done.',
                Checked.refused =>
                  'Send the marked ones again. The others are fine as they '
                      'are.',
                Checked.done => null,
              },
            ),
            if (papers.state != Checked.done)
              SettingsCard(
                tone: tone,
                children: [
                  for (final p in papers.all)
                    SettingsRow(
                      key: ValueKey('paper-${p.type}'),
                      look: look,
                      icon: switch (p.state) {
                        Checked.notSent => HugeIconsStroke.add01,
                        Checked.looking => HugeIconsStroke.clock01,
                        Checked.refused => HugeIconsStroke.alert02,
                        Checked.done => HugeIconsStroke.checkmarkCircle02,
                      },
                      title: p.name,
                      subtitle: p.state == Checked.refused
                          ? p.why ?? 'Send a clearer picture'
                          : null,
                      danger: p.state == Checked.refused,
                      value: switch (p.state) {
                        Checked.notSent => null,
                        Checked.looking => 'Sent',
                        Checked.refused => 'Again',
                        Checked.done => 'Fine',
                      },
                      trailing: _sending == p.type
                          ? const AzTurning(size: 18)
                          : null,
                      onTap: _sending != null || p.state == Checked.done
                          ? null
                          : () => _send(p),
                    ),
                ],
              ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}
