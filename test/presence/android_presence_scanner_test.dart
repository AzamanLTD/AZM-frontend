import 'dart:typed_data';

import 'package:azaman/config.dart';
import 'package:azaman/services/presence/presence_config.dart';
import 'package:azaman/services/presence/presence_models.dart';
import 'package:azaman/services/presence/presence_scanner.dart';
import 'package:flutter/services.dart' show MethodCall, MethodChannel;
import 'package:flutter_test/flutter_test.dart';

Uint8List _apple([int minor = 7]) => Uint8List.fromList([
  2,
  21,
  for (var i = 0; i < 16; i++) i,
  0xff,
  0xfe,
  0,
  minor,
  0xc5,
]);

Uint8List _uid() =>
    Uint8List.fromList([0, 0xf0, for (var i = 0; i < 16; i++) i, 0, 0]);

Map<String, Object> _sample(Uint8List frame, int strength, int at) => {
  'frame': frame,
  'rssi': strength,
  'at': at,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/azaman/presence');
  const scanner = PlatformPresenceScanner.withChannel(channel);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  var status = 'complete';
  final samples = <Object>[];

  Future<PresenceScanOutcome> scan({bool ask = false}) => scanner.scan(
    purpose: PresenceScanPurpose.customerDiscovery,
    tuning: const PresenceTuning(smoothingWindow: 2),
    mayAsk: ask,
  );

  setUp(() {
    AppConfig.setPresenceOverrideForTest(true);
    calls.clear();
    samples.clear();
    status = 'complete';
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'stop') return null;
      return {'status': status, 'samples': samples};
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    AppConfig.setPresenceOverrideForTest(null);
  });

  test(
    'the closed build gate never opens the radio or asks for access',
    () async {
      AppConfig.setPresenceOverrideForTest(false);
      expect(await scan(ask: true), isA<ScanUnsupported>());
      expect(calls, isEmpty);
    },
  );

  test('automatic checks are silent and disposal releases the radio', () async {
    expect(await scan(), isA<ScanNone>());
    expect(calls.single.method, 'scan');
    expect(calls.single.arguments, {'windowMs': 4000, 'mayAsk': false});
    await scan(ask: true);
    expect(calls.last.arguments, {'windowMs': 4000, 'mayAsk': true});
    await scanner.dispose();
    expect(calls.last.method, 'stop');
  });

  test(
    'canonical identities use the latest samples and never send raw signal data',
    () async {
      samples.addAll([
        _sample(_apple(), -58, 3000),
        _sample(_apple(), -100, 1000),
        _sample(_apple(), -64, 2000),
        _sample(_uid(), -72, 2000),
        _sample(Uint8List.sublistView(_uid(), 0, 18), -76, 3000),
      ]);
      final found = (await scan() as ScanFound).observations;
      expect(found, hasLength(2));
      expect(found.first.rssi, -61);
      expect(found.first.frameType, BeaconFrameType.ibeacon);
      expect(found.first.toWire(), {
        'beaconKey': 'IBEACON:000102030405060708090a0b0c0d0e0f:65534:7',
        'sampleCount': 3,
        'rssiBucket': 'STRONG',
        'observedAt': '1970-01-01T00:00:03.000Z',
      });
      expect(found.last.frameType, BeaconFrameType.eddystoneUid);
      expect(
        found.last.beaconKey,
        'EDDYSTONE_UID:00010203040506070809:0a0b0c0d0e0f',
      );
      expect(found.last.rssi, -74);
      expect(found.last.proximity, ProximityBucket.near);
      expect(found.last.sampleCount, 2);
    },
  );

  test(
    'truncation, non-UID frames, bad signal data and invalid times are ignored',
    () async {
      samples.addAll([
        _sample(_apple()..[1] = 0, -62, 1),
        _sample(Uint8List(2), -62, 1),
        _sample(_uid()..[0] = 0x10, -62, 1),
        _sample(_uid()..[19] = 1, -62, 1),
        _sample(_uid(), 127, 1),
        _sample(_apple(), -70, 0),
        {'frame': 'not bytes', 'rssi': -70, 'at': 1},
      ]);
      expect(await scan(), isA<ScanNone>());
    },
  );

  test(
    'the server limit prioritises repeated evidence over stray packets',
    () async {
      for (var i = 0; i < 24; i++) {
        samples.add(_sample(_apple(i), -40, i + 1));
      }
      samples.addAll([_sample(_uid(), -95, 1), _sample(_uid(), -90, 2)]);
      final found = (await scan() as ScanFound).observations;
      expect(found, hasLength(20));
      expect(found.first.frameType, BeaconFrameType.eddystoneUid);
    },
  );

  test(
    'interruption and permission outcomes return no partial evidence',
    () async {
      samples.add(_sample(_apple(), -50, 1));
      status = 'interrupted';
      expect(await scan(), scanInterrupted);
      status = 'off';
      expect(await scan(), isA<ScanBluetoothOff>());
      status = 'denied';
      expect(await scan(), isA<ScanPermissionDenied>());
      status = 'blocked';
      expect(await scan(), isA<ScanPermissionPermanentlyDenied>());
      status = 'failed';
      expect(await scan(), isA<ScanFailed>());
      status = 'unsupported';
      expect(await scan(), isA<ScanUnsupported>());
    },
  );
}
