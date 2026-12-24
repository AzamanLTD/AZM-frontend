// lib/pay_outside/picture_text.dart
// =============================================================================
// Reads the words in a picture, on the phone.
//
// Android uses ML Kit text recognition, whose model comes from Google Play
// services. iPhone uses Apple's own Vision. Neither sends the picture
// anywhere. A phone that cannot do it says so, and the customer pastes the
// message or types the details instead.
//
// Bridges: android/.../ReadTextChannel.kt and ios/Runner/ReadTextChannel.swift.
// =============================================================================

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Why a picture could not be read, in words for the customer.
class PictureTextUnavailable implements Exception {
  const PictureTextUnavailable(this.message);
  final String message;
  @override
  String toString() => message;
}

/// One line of words and where it sits, as shares of the picture's size.
@immutable
class PictureLine {
  const PictureLine(this.text, {this.left = 0, this.top = 0, this.height = 0});
  final String text;
  final double left;
  final double top;
  final double height;
}

class PictureTextReader {
  const PictureTextReader({
    MethodChannel channel = const MethodChannel('azaman/read_text'),
    this.downloadWait = const Duration(seconds: 30),
    this.pollEvery = const Duration(seconds: 1),
  }) : _channel = channel;

  final MethodChannel _channel;

  /// How long to wait for the one-time download of the reading model.
  final Duration downloadWait;
  final Duration pollEvery;

  static const _cannot =
      'This phone cannot read pictures. Paste the message, or type the '
      'details.';
  static const _didNot =
      'The picture could not be read. Try another one, or paste the message.';
  static const _notYet =
      'Your phone is still getting ready to read pictures. Try again in a '
      'minute, or paste the message.';

  Future<Map<String, dynamic>> _status() async =>
      await _channel.invokeMapMethod<String, dynamic>('status') ?? const {};

  Future<bool> isAvailable() async {
    if (kIsWeb) return false;
    try {
      return (await _status())['available'] == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Every word in the picture at [path], in reading order.
  Future<String> read(String path) async {
    try {
      await _ensureModel();
      final raw = await _channel.invokeListMethod<dynamic>('read', {
        'path': path,
      });
      return inReadingOrder([
        for (final item in raw ?? const <dynamic>[])
          if (item is Map && item['text'] is String)
            PictureLine(
              item['text'] as String,
              left: _share(item['left']),
              top: _share(item['top']),
              height: _share(item['height']),
            ),
      ]);
    } on MissingPluginException {
      throw const PictureTextUnavailable(_cannot);
    } on PlatformException catch (e) {
      throw PictureTextUnavailable(
        e.code == 'read_text_unavailable' ? _cannot : _didNot,
      );
    }
  }

  Future<void> _ensureModel() async {
    final status = await _status();
    if (status['available'] != true) {
      throw const PictureTextUnavailable(_cannot);
    }
    if (status['ready'] == true) return;
    final asked = await _channel.invokeMapMethod<String, dynamic>('prepare');
    if (asked?['ready'] == true) return;
    final tries = downloadWait.inMilliseconds ~/ pollEvery.inMilliseconds;
    for (var i = 0; i < tries; i++) {
      await Future<void>.delayed(pollEvery);
      if ((await _status())['ready'] == true) return;
    }
    throw const PictureTextUnavailable(_notYet);
  }

  static double _share(Object? value) =>
      value is num && value.isFinite ? value.toDouble() : 0;
}

/// Puts lines in the order a person reads them. A receipt often has the label
/// on the left and the value on the right, and the phone may report all the
/// labels first; lines at the same height belong together.
String inReadingOrder(List<PictureLine> lines) {
  final waiting = [...lines]..sort((a, b) => a.top.compareTo(b.top));
  final rows = <List<PictureLine>>[];
  for (final line in waiting) {
    final middle = line.top + line.height / 2;
    final first = rows.isEmpty ? null : rows.last.first;
    if (first != null &&
        middle >= first.top &&
        middle <= first.top + first.height) {
      rows.last.add(line);
    } else {
      rows.add([line]);
    }
  }
  return rows
      .map((row) {
        row.sort((a, b) => a.left.compareTo(b.left));
        return row.map((line) => line.text).join(' ');
      })
      .join('\n');
}
