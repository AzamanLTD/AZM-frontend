import 'package:azaman/widgets/captured_media.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('azaman/chat_clip');
  final file = XFile('original.mov');
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('only an untouched clip can use the original path', () async {
    expect(await editChatClip(file, 0, 4000, 4000, false), same(file));
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'edit');
      expect(call.arguments, {
        'path': 'original.mov',
        'start': 350,
        'end': 2000,
        'mute': true,
      });
      return 'cut.mp4';
    });
    final result = await editChatClip(file, 350, 2000, 4000, true);
    expect(result.path, 'cut.mp4');
    expect(captureType(result)?.mimeType, 'video/mp4');
  });

  test(
    'invalid bounds and failed edits never silently send original footage',
    () async {
      for (final pair in [(-1, 500), (500, 500), (501, 500), (0, 4001)]) {
        await expectLater(
          editChatClip(file, pair.$1, pair.$2, 4000, false),
          throwsFormatException,
        );
      }
      messenger.setMockMethodCallHandler(channel, (_) async => file.path);
      await expectLater(
        editChatClip(file, 0, 4000, 4000, true),
        throwsFormatException,
      );
    },
  );
}
