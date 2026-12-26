// lib/business_news/day_pictures.dart
// =============================================================================
// The pictures that are up now, on the News page: what each says, how long it
// still stands, and the way to take it down.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_kit/picture_row.dart' show OnePicture;
import 'package:azaman/business_kit/step_kit.dart' show say;
import 'package:azaman/business_news/day_data.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class DayPictures extends ConsumerWidget {
  const DayPictures({
    super.key,
    required this.businessId,
    required this.tone,
    required this.look,
  });

  final String businessId;
  final AzTwoTone tone;
  final SettingsLook look;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final read = ref.watch(dayPicturesProvider(businessId));
    final up = read.valueOrNull;
    if (up == null) {
      return read.hasError && !read.isLoading
          ? Padding(
              padding: const EdgeInsets.only(top: 10),
              child: SettingsProblem(
                tone: tone,
                text: plainError(read.error!),
                onRetry: () => ref.invalidate(dayPicturesProvider(businessId)),
              ),
            )
          : const SizedBox(width: double.infinity);
    }
    if (up.isEmpty) return const SizedBox(width: double.infinity);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroupTitle('Up now', look: look),
        for (final one in up)
          _Up(
            key: ValueKey('day-${one.id}'),
            businessId: businessId,
            tone: tone,
            look: look,
            one: one,
          ),
      ],
    );
  }
}

class _Up extends ConsumerStatefulWidget {
  const _Up({
    super.key,
    required this.businessId,
    required this.tone,
    required this.look,
    required this.one,
  });

  final String businessId;
  final AzTwoTone tone;
  final SettingsLook look;
  final DayPicture one;

  @override
  ConsumerState<_Up> createState() => _UpState();
}

class _UpState extends ConsumerState<_Up> {
  bool _busy = false;

  Future<void> _takeDown() async {
    final yes = await AzamanConfirmSheet.show(
      context,
      title: 'Take it down?',
      message: 'Nobody sees “${widget.one.title}” any more.',
      confirmLabel: 'Take it down',
      cancelLabel: 'Leave it up',
      destructive: true,
      confirmKey: const ValueKey('day-down-yes'),
    );
    if (yes != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(dayApiProvider(widget.businessId)).takeDown(widget.one.id);
      if (!mounted) return;
      AzamanHaptics.confirm();
      say(context, 'It is down.');
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      say(context, plainError(e), problem: true);
      setState(() => _busy = false);
    }
    // Also after a refusal: it may have gone by itself.
    ref.invalidate(dayPicturesProvider(widget.businessId));
  }

  @override
  Widget build(BuildContext context) {
    final look = widget.look;
    final one = widget.one;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: widget.tone.lowerCard,
          shape: settingsShape(24),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 6, 12),
          child: Row(
            children: [
              ExcludeSemantics(
                child: OnePicture(url: one.picture, look: look, side: 60),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: MergeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        one.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: look.ink,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        one.left(DateTime.now()),
                        style: TextStyle(color: look.quietInk, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ),
              if (_busy)
                const SizedBox.square(
                  dimension: 48,
                  child: Center(child: AzTurning(size: 20)),
                )
              else
                IconButton(
                  key: ValueKey('day-down-${one.id}'),
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  tooltip: 'Take “${one.title}” down',
                  onPressed: _takeDown,
                  icon: Icon(
                    HugeIconsStroke.delete02,
                    size: 22,
                    color: look.ink,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
