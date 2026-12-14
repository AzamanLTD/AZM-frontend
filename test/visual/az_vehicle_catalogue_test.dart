import 'dart:io';

import 'package:azaman/visual/az_vehicle_catalogue.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('catalogue', () {
    test('keys are unique and every entry has its three assets on disk', () {
      final keys = azVehicleCatalogue.map((m) => m.key).toSet();
      expect(keys.length, azVehicleCatalogue.length);
      for (final m in azVehicleCatalogue) {
        for (final path in [m.albedoAsset, m.normalAsset, m.aoAsset]) {
          expect(File(path).existsSync(), isTrue, reason: path);
        }
      }
    });

    test('every asset is declared in pubspec', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('assets/visual/vehicles/'));
    });

    test('every kind has a generic picture that is in the catalogue', () {
      for (final k in AzVehicleKind.values) {
        final key = azGenericVehicleKeys[k];
        expect(key, isNotNull, reason: '$k');
        expect(azVehicleByKey(key!), isNotNull, reason: key);
        expect(azVehicleByKey(key)!.kind, k);
      }
    });
  });

  group('real model (opened vehicle)', () {
    test('finds the Ghana models however the operator wrote them', () {
      expect(
        azRealVehicleFor(make: 'Toyota', model: 'Hiace')!.key,
        'toyota-hiace',
      );
      expect(
        azRealVehicleFor(make: 'toyota', model: 'HiAce High Roof')!.key,
        'toyota-hiace',
      );
      expect(
        azRealVehicleFor(make: 'Toyota', model: 'Voxy')!.key,
        'toyota-voxy',
      );
      expect(
        azRealVehicleFor(make: 'Mercedes-Benz', model: 'Sprinter 450')!.key,
        'mercedes-benz-sprinter',
      );
      expect(
        azRealVehicleFor(make: 'Hyundai', model: 'H-1')!.key,
        'hyundai-h-1',
      );
      expect(
        azRealVehicleFor(make: 'Hyundai', model: 'Grand Starex')!.key,
        'hyundai-h-1',
      );
      expect(
        azRealVehicleFor(make: 'Yutong', model: 'ZK6122')!.key,
        'yutong-coach',
      );
      expect(
        azRealVehicleFor(make: 'Toyota', model: 'Corolla')!.key,
        'toyota-corolla',
      );
    });

    test('no picture yet gives null, never a near miss', () {
      expect(azRealVehicleFor(make: 'Nissan', model: 'Urvan'), isNull);
      expect(azRealVehicleFor(make: 'Scania', model: 'Touring'), isNull);
      expect(azRealVehicleFor(make: 'Toyota', model: 'Coaster'), isNull);
      expect(azRealVehicleFor(make: 'Toyota', model: 'Yaris'), isNull);
      expect(azRealVehicleFor(make: 'Ford', model: 'Transit'), isNull);
      expect(azRealVehicleFor(make: 'Kia', model: 'H1000'), isNull);
      expect(azRealVehicleFor(make: 'Foo', model: 'H-1'), isNull);
      expect(azRealVehicleFor(), isNull);
      expect(azRealVehicleFor(make: '', model: ' '), isNull);
    });
  });

  group('generic type (lists)', () {
    test('maps the server types to a picture', () {
      expect(azVehicleKindFromType('COACH'), AzVehicleKind.coach);
      expect(azVehicleKindFromType('bus'), AzVehicleKind.coach);
      expect(azVehicleKindFromType('MINIBUS'), AzVehicleKind.minibus);
      expect(azVehicleKindFromType('VAN'), AzVehicleKind.minibus);
      expect(azVehicleKindFromType('CAR'), AzVehicleKind.saloon);
      expect(azVehicleKindFromType('Saloon'), AzVehicleKind.saloon);
      expect(azVehicleKindFromType('MPV'), AzVehicleKind.peopleCarrier);
    });

    test('types we do not draw give no picture', () {
      expect(azVehicleKindFromType('TRUCK'), isNull);
      expect(azVehicleKindFromType('MOTORCYCLE'), isNull);
      expect(azVehicleKindFromType(null), isNull);
      expect(azVehicleKindFromType(''), isNull);
      expect(azGenericVehicleFor(type: 'TRUCK'), isNull);
      expect(azGenericVehicleFor(), isNull);
    });

    test('the type wins; a recognised model fills in a missing type', () {
      expect(
        azGenericVehicleFor(type: 'COACH', make: 'Toyota', model: 'Voxy')!.key,
        'yutong-coach',
      );
      expect(
        azGenericVehicleFor(make: 'Toyota', model: 'Voxy')!.key,
        'toyota-voxy',
      );
      expect(azGenericVehicleFor(make: 'Nissan', model: 'Urvan'), isNull);
    });
  });
}
