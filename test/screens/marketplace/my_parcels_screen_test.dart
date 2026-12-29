import 'dart:async';

import 'package:azaman/business_ride/parcel_data.dart';
import 'package:azaman/business_ride/parcel_request.dart';
import 'package:azaman/screens/marketplace/my_parcels_screen.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/business_page_harness.dart';
import '../../support/ride_business_server.dart';

Future<void> _refresh(WidgetTester tester) =>
    tester.widget<SettingsPage>(find.byType(SettingsPage)).onRefresh!();

void main() {
  testWidgets('refresh waits for requests after the waybill read fails', (
    tester,
  ) async {
    final requests = Completer<ParcelRequestPage>();
    var requestReads = 0;
    var waybillReads = 0;
    await showPage(
      tester,
      RideServer(),
      const MyParcelsScreen(),
      more: [
        myParcelRequestsProvider.overrideWith((_) {
          if (++requestReads == 2) return requests.future;
          return const ParcelRequestPage([], null);
        }),
        myParcelsProvider.overrideWith((_) async {
          if (++waybillReads == 2) throw const FormatException();
          return const <MyParcel>[];
        }),
      ],
    );
    var finished = false;
    final refresh = _refresh(tester).whenComplete(() => finished = true);
    await settle(tester);
    expect(finished, isFalse);
    expect(requestReads, 2);
    expect(waybillReads, 2);
    requests.complete(const ParcelRequestPage([], null));
    await refresh;
    await settle(tester);
    expect(finished, isTrue);
    await _refresh(tester);
    await settle(tester);
    expect(find.textContaining('No waybills yet'), findsOneWidget);
    expect(waybillReads, 3);
    expect(requestReads, 3);
  });

  testWidgets('refresh hides the collection code until the waybill returns', (
    tester,
  ) async {
    final pending = Completer<MyParcel?>();
    var reads = 0;
    await showPage(
      tester,
      RideServer(),
      const MyParcelScreen(parcelId: 'm1'),
      more: [
        myParcelProvider('m1').overrideWith((_) {
          if (++reads == 2) return pending.future;
          return MyParcel.fromJson(const {
            'id': 'm1',
            'status': 'IN_TRANSIT',
            'handoverCode': '756311',
          });
        }),
      ],
    );
    expect(byKey('my-parcel-code'), findsOneWidget);
    var finished = false;
    final refresh = _refresh(tester).whenComplete(() => finished = true);
    await settle(tester);
    expect(finished, isFalse);
    expect(byKey('my-parcel-code'), findsNothing);
    pending.complete(null);
    await refresh;
    await settle(tester);
    expect(finished, isTrue);
    expect(find.text('This parcel is not here any more.'), findsOneWidget);
    expect(byKey('my-parcel-code'), findsNothing);
  });
}
