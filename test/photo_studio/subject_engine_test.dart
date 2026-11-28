// The on-device engine's Dart side, against a stand-in for the Android
// bridge: what it sends, what it accepts, and every way it steps aside.

import 'package:azaman/photo_studio/cutout_engine.dart';
import 'package:azaman/photo_studio/cutout_engine_subject.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'studio_test_scenes.dart';

const _channel = MethodChannel('azaman/photo_studio');

/// A scripted bridge. [readyAfterStatusCalls]: how many `status` calls
/// answer "not ready" before the model is there (0 = ready at once).
class FakeBridge {
  FakeBridge({
    this.playServices = true,
    this.readyAfterStatusCalls = 0,
    this.prepareThrows = false,
    this.segmentError,
    this.fill = 0.2,
    this.wrongSize = false,
  });

  final bool playServices;
  final int readyAfterStatusCalls;
  final bool prepareThrows;
  final String? segmentError;

  /// The share of the photo answered as product (a band across the middle).
  final double fill;
  final bool wrongSize;

  int statusCalls = 0;
  int prepareCalls = 0;
  Map<Object?, Object?>? lastSegment;

  Future<Object?> handle(MethodCall call) async {
    switch (call.method) {
      case 'status':
        statusCalls++;
        return {'playServices': playServices, 'ready': playServices && statusCalls > readyAfterStatusCalls};
      case 'prepare':
        prepareCalls++;
        if (prepareThrows) throw PlatformException(code: 'photo_studio_model_unavailable');
        return {'ready': false};
      case 'segment':
        lastSegment = call.arguments as Map<Object?, Object?>;
        if (segmentError != null) throw PlatformException(code: segmentError!);
        final w = lastSegment!['width']! as int, h = lastSegment!['height']! as int;
        final alpha = Uint8List(w * h);
        final rows = (h * fill).round();
        final from = (h - rows) ~/ 2;
        for (var y = from; y < from + rows; y++) {
          alpha.fillRange(y * w, (y + 1) * w, 255);
        }
        return {'alpha': wrongSize ? Uint8List(7) : alpha, 'width': w, 'height': h};
    }
    return null;
  }
}

SubjectCutoutEngine engineFor(FakeBridge bridge, {bool supported = true}) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
    _channel,
    bridge.handle,
  );
  return SubjectCutoutEngine(
    supported: supported,
    downloadWait: const Duration(milliseconds: 120),
    pollEvery: const Duration(milliseconds: 20),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      _channel,
      null,
    );
  });

  test('sends the decoded pixels and turns the answer into a mask', () async {
    final bridge = FakeBridge();
    final engine = engineFor(bridge);
    final photo = await bottleOnPaper().toImage();
    expect(await engine.isAvailable(), isTrue);

    final result = await engine.cutOut(CutoutRequest(photo: photo));
    final sent = bridge.lastSegment!;
    expect(sent['width'], photo.width);
    expect(sent['height'], photo.height);
    expect((sent['rgba']! as Uint8List).length, photo.width * photo.height * 4);
    // The pixels are the photo's own: the paper's top-left corner is near white.
    expect((sent['rgba']! as Uint8List)[0], greaterThan(220));

    expect(result.engineId, 'on-device-subject');
    expect(result.confident, isTrue);
    expect(result.mask.width, photo.width);
    expect((await pixelAt(result.mask, 10, photo.height ~/ 2))[3], 255);
    expect((await pixelAt(result.mask, 10, 4))[3], 0);
    expect(bridge.prepareCalls, 0, reason: 'the model was already there');
    result.mask.dispose();
    photo.dispose();
  });

  test('a large photo is sent no bigger than the engine needs', () async {
    final bridge = FakeBridge();
    final engine = SubjectCutoutEngine(supported: true, maxSide: 100);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      _channel,
      bridge.handle,
    );
    final photo = await bottleOnPaper(w: 300, h: 400).toImage();
    final result = await engine.cutOut(CutoutRequest(photo: photo));
    expect(bridge.lastSegment!['height'], 100);
    expect(bridge.lastSegment!['width'], 75);
    result.mask.dispose();
    photo.dispose();
  });

  test('waits through the one-time model download, saying so', () async {
    final bridge = FakeBridge(readyAfterStatusCalls: 3);
    final engine = engineFor(bridge);
    final photo = await bottleOnPaper().toImage();
    final said = <String>[];
    final result = await engine.cutOut(CutoutRequest(photo: photo, onProgress: said.add));
    expect(bridge.prepareCalls, 1);
    expect(said.single, contains('once'));
    expect(result.confident, isTrue);
    result.mask.dispose();
    photo.dispose();
  });

  test('a download that does not finish in time steps aside with a sentence', () async {
    final bridge = FakeBridge(readyAfterStatusCalls: 1000);
    final engine = engineFor(bridge);
    final photo = await bottleOnPaper().toImage();
    await expectLater(
      engine.cutOut(CutoutRequest(photo: photo)),
      throwsA(isA<CutoutUnavailable>().having((e) => e.message, 'message', contains('still downloading'))),
    );
    expect(bridge.lastSegment, isNull, reason: 'nothing was sent');
    photo.dispose();
  });

  test('a download that cannot start steps aside with a sentence', () async {
    final engine = engineFor(FakeBridge(readyAfterStatusCalls: 1000, prepareThrows: true));
    final photo = await bottleOnPaper().toImage();
    await expectLater(
      engine.cutOut(CutoutRequest(photo: photo)),
      throwsA(isA<CutoutUnavailable>().having((e) => e.message, 'message', contains('connection'))),
    );
    photo.dispose();
  });

  test('a phone without Play services is simply not offered the engine', () async {
    final engine = engineFor(FakeBridge(playServices: false));
    expect(await engine.isAvailable(), isFalse);
    final photo = await bottleOnPaper().toImage();
    await expectLater(engine.cutOut(CutoutRequest(photo: photo)), throwsA(isA<CutoutUnavailable>()));
    photo.dispose();
  });

  test('a platform without the bridge (iPhone today, desktop) is not offered it', () async {
    final unsupported = engineFor(FakeBridge(), supported: false);
    expect(await unsupported.isAvailable(), isFalse);

    // And a build where the bridge is missing answers the same way.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      _channel,
      null,
    );
    final missing = SubjectCutoutEngine(supported: true);
    expect(await missing.isAvailable(), isFalse);
    final photo = await bottleOnPaper().toImage();
    await expectLater(missing.cutOut(CutoutRequest(photo: photo)), throwsA(isA<CutoutUnavailable>()));
    photo.dispose();
  });

  test('a failed or malformed answer becomes a sentence, never a crash', () async {
    final photo = await bottleOnPaper().toImage();
    await expectLater(
      engineFor(FakeBridge(segmentError: 'photo_studio_no_mask')).cutOut(CutoutRequest(photo: photo)),
      throwsA(isA<CutoutUnavailable>().having((e) => e.message, 'message', contains('No product'))),
    );
    await expectLater(
      engineFor(FakeBridge(segmentError: 'photo_studio_segment_failed')).cutOut(CutoutRequest(photo: photo)),
      throwsA(isA<CutoutUnavailable>()),
    );
    await expectLater(
      engineFor(FakeBridge(wrongSize: true)).cutOut(CutoutRequest(photo: photo)),
      throwsA(isA<CutoutUnavailable>()),
    );
    photo.dispose();
  });

  test('an answer that keeps nothing, or everything, is flagged as unsure', () async {
    final photo = await bottleOnPaper().toImage();
    final nothing = await engineFor(FakeBridge(fill: 0)).cutOut(CutoutRequest(photo: photo));
    expect(nothing.confident, isFalse);
    expect(nothing.note, contains('No product'));
    final everything = await engineFor(FakeBridge(fill: 1)).cutOut(CutoutRequest(photo: photo));
    expect(everything.confident, isFalse);
    expect(everything.note, contains('whole photo'));
    nothing.mask.dispose();
    everything.mask.dispose();
    photo.dispose();
  });

  test('coverage counts pixels that are at least half product', () {
    expect(subjectCoverage(Uint8List.fromList([0, 127, 128, 255])), 0.5);
    expect(subjectCoverage(Uint8List(0)), 0);
  });
}
