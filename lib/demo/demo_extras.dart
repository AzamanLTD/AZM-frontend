// Arguments a few routes need that an address cannot carry.
import 'dart:convert';
import 'dart:io';

/// A tiny real PNG on disk, for the story editor to open as the "photo".
Future<Object?> storyEditorExtra() async {
  final file = File('${Directory.systemTemp.path}/azaman_demo_photo.png');
  if (!await file.exists()) {
    await file.writeAsBytes(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
      ),
    );
  }
  return {'mediaFile': file, 'isVideo': false};
}
