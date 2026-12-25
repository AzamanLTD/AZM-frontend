// lib/business_kit/picture_row.dart
// =============================================================================
// THE PICTURES OF ONE THING A BUSINESS SELLS: a room, a product, a dish. The
// first is the one people see. A tap on a picture asks what to do with it; the
// last square adds one.
// =============================================================================

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:image_picker/image_picker.dart';

import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/azaman_sheet.dart';

typedef PicturePicker = Future<File?> Function();

/// One picture from the phone, small enough to send. Null when none was chosen.
Future<File?> pickPicture([ImagePicker? picker]) async {
  final picked = await (picker ?? ImagePicker()).pickImage(
    source: ImageSource.gallery,
    maxWidth: 1600,
    imageQuality: 85,
  );
  return picked == null ? null : File(picked.path);
}

enum _Do { first, remove }

class PictureRow extends StatelessWidget {
  const PictureRow({
    super.key,
    required this.look,
    required this.pictures,
    required this.onAdd,
    required this.onChanged,
    this.most = 10,
    this.busy = false,
    this.keyName = 'picture',
  });

  final SettingsLook look;
  final List<String> pictures;

  /// Null when this person may only look.
  final VoidCallback? onAdd;

  /// The whole list as it should be, in order.
  final ValueChanged<List<String>>? onChanged;
  final int most;
  final bool busy;
  final String keyName;

  static const _side = 86.0;

  Future<void> _ask(BuildContext context, int at) async {
    AzamanHaptics.selection();
    final answer = await AzamanSheet.showWhisper<_Do>(
      context,
      builder: (sheet) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (at > 0)
              SettingsRow(
                key: ValueKey('$keyName-first'),
                look: look,
                icon: HugeIconsStroke.star,
                title: 'Show this one first',
                onTap: () => Navigator.of(sheet).pop(_Do.first),
              ),
            SettingsRow(
              key: ValueKey('$keyName-remove'),
              look: look,
              icon: HugeIconsStroke.delete02,
              title: 'Remove this picture',
              danger: true,
              onTap: () => Navigator.of(sheet).pop(_Do.remove),
            ),
          ],
        ),
      ),
    );
    if (answer == null) return;
    final rest = [...pictures]..removeAt(at);
    onChanged!(answer == _Do.first ? [pictures[at], ...rest] : rest);
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: _side + 24,
    child: ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      children: [
        for (final (i, url) in pictures.indexed)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 10),
            child: Semantics(
              button: onChanged != null,
              label: i == 0
                  ? 'Picture 1, shown first'
                  : 'Picture ${i + 1} of ${pictures.length}',
              child: GestureDetector(
                key: ValueKey('$keyName-$i'),
                onTap: onChanged == null || busy
                    ? null
                    : () => _ask(context, i),
                child: ClipRSuperellipse(
                  borderRadius: BorderRadius.circular(22),
                  child: AzamanNetworkImage(
                    imageUrl: url,
                    width: _side,
                    height: _side,
                  ),
                ),
              ),
            ),
          ),
        if (onAdd != null && pictures.length < most)
          Semantics(
            button: true,
            label: 'Add a picture',
            child: Material(
              color: look.iconTint,
              shape: settingsShape(22),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: ValueKey('$keyName-add'),
                onTap: busy ? null : onAdd,
                child: SizedBox.square(
                  dimension: _side,
                  child: Center(
                    child: busy
                        ? const AzTurning(size: 22)
                        : Icon(
                            HugeIconsStroke.imageAdd01,
                            size: 26,
                            color: look.ink,
                          ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// One picture of a business or of something it sells, or a quiet place for one.
class OnePicture extends StatelessWidget {
  const OnePicture({
    super.key,
    required this.url,
    required this.look,
    required this.side,
    this.icon = HugeIconsStroke.image01,
  });

  final String? url;
  final SettingsLook look;
  final double side;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final none = ColoredBox(
      color: look.iconTint,
      child: SizedBox.square(
        dimension: side,
        child: Icon(icon, size: side * 0.4, color: look.ink),
      ),
    );
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(side * 0.3),
      child: url == null
          ? none
          : AzamanNetworkImage(
              imageUrl: url,
              width: side,
              height: side,
              errorWidget: (_, _, _) => none,
            ),
    );
  }
}
