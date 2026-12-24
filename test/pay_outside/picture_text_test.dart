import 'package:azaman/pay_outside/picture_text.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('azaman/read_text');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const reader = PictureTextReader(
    downloadWait: Duration(milliseconds: 20),
    pollEvery: Duration(milliseconds: 5),
  );

  void phone(Future<Object?> Function(MethodCall call) answer) =>
      messenger.setMockMethodCallHandler(channel, answer);
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Matcher says(String words) => throwsA(
    isA<PictureTextUnavailable>().having(
      (e) => e.message,
      'message',
      contains(words),
    ),
  );

  test('puts a label and its value on one line', () async {
    phone(
      (call) async => call.method == 'status'
          ? {'available': true, 'ready': true}
          : [
              {'text': 'Amount', 'left': 0.1, 'top': 0.20, 'height': 0.03},
              {'text': 'To', 'left': 0.1, 'top': 0.30, 'height': 0.03},
              {
                'text': 'KOFI MENSAH',
                'left': 0.5,
                'top': 0.302,
                'height': 0.03,
              },
              {'text': 'GHS 50.00', 'left': 0.6, 'top': 0.199, 'height': 0.03},
            ],
    );
    expect(await reader.read('/x.png'), 'Amount GHS 50.00\nTo KOFI MENSAH');
  });

  test('waits for the reading model to arrive', () async {
    var asked = 0;
    phone((call) async {
      switch (call.method) {
        case 'status':
          return {'available': true, 'ready': ++asked > 2};
        case 'prepare':
          return {'ready': false};
      }
      return [
        {'text': 'Hello', 'left': 0, 'top': 0, 'height': 1},
      ];
    });
    expect(await reader.read('/x.png'), 'Hello');
  });

  test('says so when the model does not arrive', () async {
    phone(
      (call) async => call.method == 'status'
          ? {'available': true, 'ready': false}
          : {'ready': false},
    );
    await expectLater(reader.read('/x.png'), says('Try again in a minute'));
  });

  test('says so when the picture cannot be read', () async {
    phone((call) async {
      if (call.method == 'status') return {'available': true, 'ready': true};
      throw PlatformException(code: 'read_text_failed');
    });
    await expectLater(reader.read('/x.png'), says('Try another one'));
  });

  test('a phone that cannot read pictures offers another way', () async {
    expect(await reader.isAvailable(), isFalse);
    await expectLater(reader.read('/x.png'), says('Paste the message'));
    phone((_) async => {'available': false, 'ready': false});
    expect(await reader.isAvailable(), isFalse);
    await expectLater(reader.read('/x.png'), says('Paste the message'));
  });
}
