// The plain-background cut-out, on scenes whose product shape is known.

import 'package:azaman/photo_studio/cutout_engine.dart';
import 'package:flutter_test/flutter_test.dart';

import 'studio_test_scenes.dart';

void main() {
  test('a bottle on white paper: the paper goes, shadow and all; the bottle stays', () {
    final scene = bottleOnPaper();
    final out = analysePlainBackground(scene.rgba, scene.width, scene.height);
    final score = scene.score(out.alpha);
    expect(score.kept, greaterThan(0.985), reason: 'product kept');
    expect(score.removed, greaterThan(0.985), reason: 'background removed');
    expect(out.confident, isTrue);
  });

  test('a table in front of a wall is two plain surfaces, and both go', () {
    final scene = bottleOnTable();
    final out = analysePlainBackground(scene.rgba, scene.width, scene.height);
    final score = scene.score(out.alpha);
    expect(score.kept, greaterThan(0.985), reason: 'product kept');
    expect(score.removed, greaterThan(0.97), reason: 'background removed');
    expect(out.confident, isTrue);
  });

  test('a product standing on the edge of the frame is not taken for background', () {
    final scene = bottleAtEdge();
    final out = analysePlainBackground(scene.rgba, scene.width, scene.height);
    final score = scene.score(out.alpha);
    expect(score.kept, greaterThan(0.985), reason: 'product kept');
    expect(score.removed, greaterThan(0.985), reason: 'background removed');
  });

  test('the surface seen through a ring is kept: only what touches the border goes', () {
    final scene = ringOnCloth();
    final out = analysePlainBackground(scene.rgba, scene.width, scene.height);
    // The ring itself is kept.
    expect(scene.score(out.alpha).kept, greaterThan(0.985));
    // The cloth outside the ring is gone; the cloth inside is still there,
    // for the brush to remove (documented: the engine only grows from the
    // border, so it can never eat a hole into a product).
    expect(out.alpha[5 * scene.width + 5], 0);
    expect(out.alpha[(scene.height ~/ 2) * scene.width + scene.width ~/ 2], 255);
  });

  test('slightly out-of-focus photos, as phones take them, cut out just as well', () {
    for (final (name, scene) in [
      ('paper', softFocus(bottleOnPaper())),
      ('paper, softer', softFocus(bottleOnPaper(), radius: 3)),
      ('table', softFocus(bottleOnTable())),
      ('edge', softFocus(bottleAtEdge())),
      ('paper, larger', softFocus(bottleOnPaper(w: 480, h: 600), radius: 3)),
      ('table, larger', softFocus(bottleOnTable(w: 480, h: 600), radius: 3)),
    ]) {
      final out = analysePlainBackground(scene.rgba, scene.width, scene.height);
      final score = scene.score(out.alpha, edge: 4);
      expect(score.kept, greaterThan(0.985), reason: '$name: product kept');
      expect(score.removed, greaterThan(0.97), reason: '$name: background removed');
      expect(out.confident, isTrue, reason: name);
    }
  });

  test('a pale label on white paper is part of the product, not the paper', () {
    final scene = bottleOnPaper();
    final out = analysePlainBackground(scene.rgba, scene.width, scene.height);
    // The middle of the label.
    final x = scene.width ~/ 2, y = (scene.height * 0.63).round();
    expect(scene.isProduct(x, y), isTrue);
    expect(out.alpha[y * scene.width + x], 255);
  });

  test('white on white: the surface still goes and the printed part still stays', () {
    // The honest limit of cutting out by colour: where product and surface
    // are the same white, colour cannot tell them apart. Auto (which looks at
    // shape) or the Restore brush finishes these. What must hold even here:
    // no surface is left behind, and what does differ is kept.
    final scene = whiteTubOnWhite();
    final out = analysePlainBackground(scene.rgba, scene.width, scene.height);
    expect(scene.score(out.alpha).removed, greaterThan(0.99));
    final x = scene.width ~/ 2, y = (scene.height * 0.58).round();
    expect(out.alpha[y * scene.width + x], 255, reason: 'the printed band');
  });

  test('a busy background is reported, not guessed at', () {
    final scene = bottleInMarket();
    final out = analysePlainBackground(scene.rgba, scene.width, scene.height);
    expect(out.confident, isFalse);
    // And the product is never thrown away with it.
    expect(scene.score(out.alpha).kept, greaterThan(0.95));
  });

  test('the engine returns a mask the size it analysed, and says when it is unsure', () async {
    final paper = await bottleOnPaper().toImage();
    final good = await const PlainBackgroundEngine().cutOut(CutoutRequest(photo: paper));
    expect(good.engineId, 'plain-background');
    expect(good.confident, isTrue);
    expect(good.note, isNull);
    expect(good.mask.width, paper.width);
    expect(good.mask.height, paper.height);
    // Top-left corner is background, the middle of the body is product.
    expect((await pixelAt(good.mask, 3, 3))[3], 0);
    expect((await pixelAt(good.mask, paper.width ~/ 2, (paper.height * 0.7).round()))[3], 255);

    final market = await bottleInMarket().toImage();
    final poor = await const PlainBackgroundEngine().cutOut(CutoutRequest(photo: market));
    expect(poor.confident, isFalse);
    expect(poor.note, isNotNull);
    good.mask.dispose();
    poor.mask.dispose();
    paper.dispose();
    market.dispose();
  });

  test('keep everything keeps everything', () async {
    final photo = await bottleOnPaper().toImage();
    final whole = await const ManualCutoutEngine().cutOut(CutoutRequest(photo: photo));
    expect((await pixelAt(whole.mask, 0, 0))[3], 255);
    expect(whole.engineId, 'manual');
    whole.mask.dispose();
    photo.dispose();
  });
}
