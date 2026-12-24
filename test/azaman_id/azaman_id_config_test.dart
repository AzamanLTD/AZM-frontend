// The Azaman ID's identifiers: the number, the QR payload and the share link.
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/azaman_id/azaman_id_config.dart';
import 'package:azaman/azaman_id/azaman_id_repository.dart';
import 'package:azaman/router/pending_deep_link.dart';

void main() {
  group('the Azaman number', () {
    test('is read in grouped and plain form, nothing else', () {
      expect(normalizeAzamanNumber('AZM-123456789'), 'AZM-123456789');
      expect(normalizeAzamanNumber(' azm-123-456-789 '), 'AZM-123456789');
      expect(normalizeAzamanNumber('AZM-12345'), isNull);
      expect(normalizeAzamanNumber('AZ-4821-7730'), isNull);
      expect(normalizeAzamanNumber(null), isNull);
    });

    test('is grouped for reading; unknown is a dash, not 0', () {
      expect(formatAzamanNumber('AZM-123456789'), 'AZM-123-456-789');
      expect(formatAzamanNumber(null), '—');
      expect(formatAzamanNumber('  '), '—');
      // A number in a shape we do not know is shown as sent, never rewritten.
      expect(formatAzamanNumber('AZM-8273941'), 'AZM-8273941');
    });
  });

  group('the QR payload', () {
    test('holds the Azaman number, never the handle', () {
      expect(azamanIdQrPayload('AZM-123456789'), 'azaman://id/AZM-123456789');
    });

    test('a scan gives the number back, from a code or a share link', () {
      expect(
        azamanNumberFromPayload('azaman://id/AZM-123456789'),
        'AZM-123456789',
      );
      expect(
        azamanNumberFromPayload(azamanIdShareLink('AZM-123456789')),
        'AZM-123456789',
      );
    });

    test('other codes are not an Azaman ID', () {
      expect(azamanNumberFromPayload('azaman://user/kofi'), isNull);
      expect(azamanNumberFromPayload('@kofi'), isNull);
      expect(azamanNumberFromPayload('https://azaman.app/t/abc'), isNull);
      expect(
        azamanNumberFromPayload('https://evil.example/id/AZM-123456789'),
        isNull,
      );
      expect(azamanNumberFromPayload('azaman://id/not-a-number'), isNull);
    });
  });

  group('the share link', () {
    test('is built from one domain constant', () {
      expect(kAzamanLinkHost, 'azaman.tech');
      expect(
        azamanIdShareLink('AZM-123456789'),
        'https://$kAzamanLinkHost/id/AZM-123456789',
      );
    });
  });

  group('what the server sends', () {
    test('the profile is read for the card fields only', () {
      final data = parseAzamanIdProfile({
        'success': true,
        'data': {
          'username': 'kofi',
          'displayName': 'Kofi Mensah',
          'azamanId': 'AZM-123456789',
          'memberSince': '2025-10-03T10:00:00.000Z',
          'discoverable': true,
          'totalVolumeUsdc': '98000.5',
          'availableBalance': '1200',
        },
      }, seal: AzamanIdSeal.verified);
      expect(data.name, 'Kofi Mensah');
      expect(data.username, 'kofi');
      expect(data.azamanNumber, 'AZM-123456789');
      expect(data.memberSince?.year, 2025);
      expect(data.discoverable, true);
      expect(data.seal, AzamanIdSeal.verified);
    });

    test('a missing field is null, not a made-up value', () {
      final data = parseAzamanIdProfile({'data': <String, dynamic>{}});
      expect(data.name, isNull);
      expect(data.memberSince, isNull);
      expect(data.discoverable, isNull);
      expect(data.seal, isNull);
    });

    test('the name falls back to the handle', () {
      final data = parseAzamanIdProfile({
        'data': {'username': 'kofi'},
      });
      expect(data.name, 'kofi');
    });

    test('a lookup reads the wrapped body and the old flat one', () {
      final wrapped = parseAzamanIdLookup({
        'success': true,
        'data': {
          'user': {
            'azamanId': 'AZM-123456789',
            'displayName': 'Ama',
            'avatar': null,
          },
        },
      });
      expect(wrapped.number, 'AZM-123456789');
      expect(wrapped.name, 'Ama');
      expect(wrapped.avatarUrl, isNull);

      final flat = parseAzamanIdLookup({
        'user': {'azamanId': 'AZM-123456789'},
      });
      expect(flat.name, isNull);

      expect(
        () => parseAzamanIdLookup({'data': {}}),
        throwsA(isA<AzamanIdScanError>()),
      );
    });
  });
}
