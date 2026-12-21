import 'dart:convert';
import 'package:image_picker/image_picker.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/work/ride/repair_journal.dart';
import 'package:azaman/work/ride/ride_live_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

class _Picker extends ImagePicker {
  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async => XFile.fromData(base64Decode(picture), name: 'test.png');
}

const picture =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACklEQVR4nGNgAAAAAgABSK+kcQAAAABJRU5ErkJggg==';

class _Api extends ApiClient {
  int uploads = 0;
  @override
  Future<http.Response> multipart(
    String endpoint,
    http.MultipartRequest request,
  ) async {
    expect(endpoint, endsWith('/r/journal/1/receipt'));
    headersSeen.add(request.headers['x-azaman-business']);
    uploads++;
    return http.Response(
      jsonEncode({
        'success': true,
        'revision': confirm ? 1 : 2,
        'hasReceipt': true,
      }),
      200,
    );
  }

  bool owner = false, confirm = true;
  final calls = <Map>[];
  final headersSeen = <String?>[];
  http.Response result(String status) => http.Response(
    jsonEncode({
      'success': true,
      'journal': {
        'recordId': 'r',
        'status': status,
        'owner': owner,
        'version': status == 'QUOTED' ? 1 : 2,
        'events': [
          {
            'action': 'QUOTE',
            'actor': 'Ama',
            'revision': 1,
            'hasReceipt': uploads > 0,
            'at': '2026-12-21T09:00:00Z',
            'amountGhs': '130.00',
            'workshop': 'Garage',
          },
          if (status != 'QUOTED')
            {'action': 'APPROVE', 'actor': 'Jo', 'at': '2026-12-21T10:00:00Z'},
        ],
      },
    }),
    200,
  );
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    headersSeen.add(headers?['x-azaman-business']);
    if (endpoint.endsWith('/r/journal/1/receipt')) {
      return http.Response(
        jsonEncode({
          'success': true,
          'revision': 1,
          'image': picture,
          'mime': 'image/png',
        }),
        200,
      );
    }
    if (endpoint.endsWith('/r/journal')) return result('QUOTED');
    expect(endpoint, endsWith('maintenance?vehicleId=v'));
    return http.Response(
      jsonEncode({
        'success': true,
        'records': [
          {
            'id': 'r',
            'vehicleId': 'v',
            'businessProfileId': 'b',
            'description': 'Brakes',
            'status': 'SCHEDULED',
          },
          {
            'id': 'z',
            'vehicleId': 'v',
            'businessProfileId': 'other',
            'description': 'Wrong fleet',
          },
        ],
      }),
      200,
    );
  }

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    headersSeen.add(headers?['x-azaman-business']);
    calls.add(body);
    return result(confirm ? 'APPROVED' : 'QUOTED');
  }
}

void main() {
  test('refuses wrong receipt revision and missing workplace', () async {
    final api = _Api()..confirm = false;
    await expectLater(
      RideLiveService(api).receipt('r', 1),
      throwsFormatException,
    );
    await expectLater(
      RideLiveService(
        api,
        workplaceId: 'b',
      ).attachReceipt('r', 1, base64Decode(picture)),
      throwsFormatException,
    );
    expect(api.headersSeen, ['b']);
  });
  for (final owner in [false, true]) {
    testWidgets('only owners can decide a workshop quote (owner $owner)', (
      t,
    ) async {
      final api = _Api()..owner = owner;
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RepairJournal(
              RideLiveService(api, workplaceId: 'b'),
              const FleetVehicle(
                id: 'v',
                name: 'Coach',
                active: true,
                needsMaintenance: true,
              ),
              scroll,
              picker: _Picker(),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Wrong fleet'), findsNothing);
      await t.tap(find.text('Review'));
      await t.pumpAndSettle();
      expect(find.text('Finish repair'), findsNothing);
      expect(find.text('Approve quote'), owner ? findsOneWidget : findsNothing);
      if (!owner) {
        await t.ensureVisible(find.text('Add receipt'));
        await t.tap(find.text('Add receipt'));
        await t.pumpAndSettle();
        await t.tap(find.text('Choose a photo'));
        await t.pumpAndSettle();
        expect(api.uploads, 0);
        await t.tap(find.text('Attach receipt'));
        await t.pumpAndSettle();
        expect(api.uploads, 1);
        await t.ensureVisible(find.text('View receipt'));
        await t.tap(find.text('View receipt'));
        await t.pumpAndSettle();
        expect(find.text('Close'), findsOneWidget);
        expect(find.text('Attach receipt'), findsNothing);
        await t.tap(find.text('Close'));
        await t.pumpAndSettle();
      }
      if (owner) {
        await t.tap(find.text('Approve quote'));
        await t.pumpAndSettle();
        expect(api.calls, isEmpty);
        await t.tap(find.text('Approve quote').last);
        await t.pumpAndSettle();
        expect(api.calls.single, {'version': 1, 'action': 'APPROVE'});
        expect(find.text('Finish repair'), findsOneWidget);
      }
      expect(api.headersSeen, everyElement('b'));
    });
  }
  test('an old response does not confirm an approval', () async {
    final api = _Api()..confirm = false;
    await expectLater(
      RideLiveService(
        api,
        workplaceId: 'b',
      ).journal('r', {'version': 1, 'action': 'APPROVE'}),
      throwsFormatException,
    );
  });
}
