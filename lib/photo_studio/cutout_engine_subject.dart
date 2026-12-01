// lib/photo_studio/cutout_engine_subject.dart
// =============================================================================
// Product Photo Studio: the on-device "find the product" engine.
//
// On Android this is ML Kit Subject Segmentation, reached through the app's
// own small bridge (android/.../PhotoStudioChannel.kt). The photo stays on the
// phone. The model is delivered by Google Play services, so a phone may need
// a short one-time download before the first cut-out; a phone without Play
// services reports itself unavailable and the studio falls back to the
// plain-background engine and the brush.
//
// The photo is sent as pixels that Dart has already decoded, never as a file,
// so the mask always lines up with what is on screen.
// =============================================================================

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'cutout_engine.dart';

class SubjectCutoutEngine implements CutoutEngine {
  SubjectCutoutEngine({
    MethodChannel? channel,
    bool? supported,
    this.maxSide = 1280,
    this.downloadWait = const Duration(seconds: 45),
    this.pollEvery = const Duration(milliseconds: 1500),
  }) : _channel = channel ?? const MethodChannel('azaman/photo_studio'),
       _supported =
           supported ?? (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  final MethodChannel _channel;
  final bool _supported;

  /// The size the photo is sent at. The model works smaller than this inside,
  /// and the studio's edge finish smooths the mask up to export size.
  final int maxSide;

  /// How long to wait for the one-time model download before giving up and
  /// letting the studio fall back.
  final Duration downloadWait;
  final Duration pollEvery;

  @override
  String get id => 'on-device-subject';
  @override
  String get label => 'Auto';
  @override
  String get hint => 'Finds the product by itself, even on a busy background.';

  Future<({bool playServices, bool ready})> _status() async {
    final raw = await _channel.invokeMapMethod<String, dynamic>('status');
    return (
      playServices: raw?['playServices'] == true,
      ready: raw?['ready'] == true,
    );
  }

  @override
  Future<bool> isAvailable() async {
    if (!_supported) return false;
    try {
      return (await _status()).playServices;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> _ensureModel(CutoutRequest request) async {
    var status = await _status();
    if (!status.playServices) {
      throw const CutoutUnavailable(
        'This phone cannot run the automatic cut-out. Use Plain background or the brush.',
      );
    }
    if (status.ready) return;
    request.onProgress?.call('Getting the cut-out tool ready. This happens once.');
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('prepare');
      if (raw?['ready'] == true) return;
    } on PlatformException {
      throw const CutoutUnavailable(
        'The cut-out tool could not be downloaded. Check your connection and try Auto again.',
      );
    }
    final deadline = DateTime.now().add(downloadWait);
    while (DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(pollEvery);
      status = await _status();
      if (status.ready) return;
    }
    throw const CutoutUnavailable(
      'The cut-out tool is still downloading. Carry on with Plain background or the brush, and try Auto again in a minute.',
    );
  }

  @override
  Future<CutoutResult> cutOut(CutoutRequest request) async {
    if (!_supported) {
      throw const CutoutUnavailable('The automatic cut-out is not on this phone yet.');
    }
    try {
      await _ensureModel(request);
      final px = await readPhotoPixels(request.photo, maxSide: maxSide);
      final raw = await _channel.invokeMapMethod<String, dynamic>('segment', {
        'rgba': px.rgba,
        'width': px.width,
        'height': px.height,
      });
      final alpha = raw?['alpha'];
      final w = raw?['width'], h = raw?['height'];
      if (alpha is! Uint8List || w is! int || h is! int || alpha.length != w * h) {
        throw const CutoutUnavailable('The cut-out came back empty. Try again, or use the brush.');
      }
      final coverage = subjectCoverage(alpha);
      final mask = await maskImageFromAlpha(alpha, w, h);
      final confident = coverage >= 0.01 && coverage <= 0.97;
      return CutoutResult(
        mask: mask,
        engineId: id,
        confident: confident,
        note: confident
            ? null
            : coverage < 0.01
            ? 'No product was found in this photo. Move closer and retake it, or use Restore to paint the product in.'
            : 'Almost the whole photo was kept. Use Erase to remove what should go.',
      );
    } on MissingPluginException {
      throw const CutoutUnavailable('The automatic cut-out is not on this phone yet.');
    } on PlatformException catch (e) {
      throw CutoutUnavailable(
        e.code == 'photo_studio_no_mask'
            ? 'No product was found in this photo. Try Plain background, or paint it in with Restore.'
            : 'The automatic cut-out did not finish. Try again, or use Plain background.',
      );
    }
  }
}

/// The share of [alpha] that is at least half product.
double subjectCoverage(Uint8List alpha) {
  if (alpha.isEmpty) return 0;
  var n = 0;
  for (final a in alpha) {
    if (a >= 128) n++;
  }
  return n / alpha.length;
}
