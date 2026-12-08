// =============================================================================
// SHARED BILLS — phone-size screenshots of the table bill, the split sheet,
// the "pay for me" chat card and the receipt.
//
// Not a golden comparison: these render the real widgets with a realistic
// table (three friends at Auntie Muni's Kitchen, one part paid by a friend in
// the host's name, one sent to a friend in chat) so a pull request can show
// what they look like. They only run when AZ_CAPTURE is set:
//
//   $env:AZ_CAPTURE=1; flutter test test/captures/shared_bill_capture_test.dart --update-goldens
//
// and write PNGs to docs/screenshots/shared_bills/.
// =============================================================================

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/shared_bill_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/dinein_tab_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/widgets/shared_bill/bill_pay_request_card.dart';
import 'package:azaman/widgets/shared_bill/shared_bill_sheets.dart';

import '../fixtures/shared_bill_fixtures.dart';
import '../goldens/golden_harness.dart';

final bool _capture = Platform.environment.containsKey('AZ_CAPTURE');

http.Response _json(int status, Object body) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, dynamic> _tab(String status) => {
  'id': 't-1',
  'status': status,
  'openedAt': '2026-12-07T12:10:00Z',
  'currency': 'GHS',
  'subtotalGhs': '250.00',
  'taxTotalGhs': '20.25',
  'tipGhs': '0.00',
  'grandTotalGhs': '270.25',
  'subtotalUsdc': '0',
  'taxTotalUsdc': '0',
  'tipUsdc': '0',
  'grandTotalUsdc': '0',
  'table': {'id': 'tb-4', 'label': 'Table 4'},
  'businessProfile': {
    'id': 'bp-1',
    'bizId': 'BIZ-EAT01',
    'businessName': "Auntie Muni's Kitchen",
  },
  'items': const [],
};

class _Client extends ApiClient {
  _Client(this.shot);
  final String shot;

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    final status = shot == 'table_open' ? 'OPEN' : 'FINALIZED';
    if (endpoint == '/dine-in/tabs/t-1') {
      return _json(200, {'success': true, 'tab': _tab(status)});
    }
    if (endpoint == '/shared-bills/dine-in/t-1') {
      return _json(
        200,
        tableBillJson(
          stage: switch (shot) {
            'table_open' => 'open',
            'table_ready' => 'ready',
            _ => 'paying',
          },
        ),
      );
    }
    return _json(404, {'success': false});
  }
}

Future<void> _fonts() async {
  await loadGoldenFonts();
  for (final (family, path) in const [
    ('MaterialIcons', 'test/goldens/fonts/MaterialIcons-Regular.otf'),
    (
      'packages/hugeicons_pro/HugeIconsSolid',
      'test/goldens/fonts/hugeicons-solid.ttf',
    ),
    (
      'packages/hugeicons_pro/HugeIconsStroke',
      'test/goldens/fonts/hugeicons-stroke.ttf',
    ),
  ]) {
    final bytes = await File(path).readAsBytes();
    await (FontLoader(family)..addFont(
          Future<ByteData>.value(
            ByteData.view(Uint8List.fromList(bytes).buffer),
          ),
        ))
        .load();
  }
}

Future<void> _capture_(
  WidgetTester tester, {
  required bool dark,
  required String shot,
}) async {
  SharedPreferences.setMockInitialValues({'azaman_theme': dark ? 1 : 0});
  tester.view
    ..physicalSize = const Size(390, 844) * 3
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.runAsync(_fonts);
  final theme = ThemeProvider();
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));

  Widget body;
  switch (shot) {
    case 'split_sheet':
      body = Builder(
        builder: (context) {
          final colors = homePanelColors(theme);
          return ColoredBox(
            color: homeLowerFill(colors.isDark, theme.cardVariant),
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Container(
                decoration: BoxDecoration(
                  color: homePanelFill(colors.isDark),
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(26),
                  ),
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: SplitSheet(
                    bill: TableBill.fromJson(tableBillJson(stage: 'ready')),
                    colors: colors,
                  ),
                ),
              ),
            ),
          );
        },
      );
    case 'receipt':
      final colors = homePanelColors(theme);
      body = ColoredBox(
        color: homeLowerFill(colors.isDark, theme.cardVariant),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Container(
            decoration: BoxDecoration(
              color: homePanelFill(colors.isDark),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(26),
              ),
            ),
            child: BillReceiptView(
              receipt: BillReceipt.fromJson(receiptJson()),
              colors: colors,
              viewerId: '7',
            ),
          ),
        ),
      );
    case 'chat_card':
      final tone = ChatTone.of(theme);
      final pending = BillPayRequest.fromMessageMetadata(payRequestMetadata())!;
      final paid = BillPayRequest.fromMessageMetadata({
        ...payRequestMetadata(),
        'status': 'PAID',
        'amountGhs': '37.83',
        'wholeBill': false,
        'requesterName': 'Esi',
      })!;
      body = ColoredBox(
        color: tone.groundFill,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: BillPayRequestCardBody(
                    request: pending,
                    isMe: false,
                    tone: tone,
                    canPay: true,
                    onPay: () {},
                    onDecline: () {},
                  ),
                ),
                const SizedBox(height: 14),
                Align(
                  alignment: Alignment.centerRight,
                  child: BillPayRequestCardBody(
                    request: pending,
                    isMe: true,
                    tone: tone,
                    onCancel: () {},
                  ),
                ),
                const SizedBox(height: 14),
                Align(
                  alignment: Alignment.centerLeft,
                  child: BillPayRequestCardBody(
                    request: paid,
                    isMe: false,
                    tone: tone,
                    onReceipt: () {},
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    default:
      body = const DineInTabScreen(tabId: 't-1');
  }

  final client = _Client(shot);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(client),
        themeProvider.overrideWith((ref) => theme),
      ],
      child: RepaintBoundary(
        key: const Key('capture-root'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(fontFamily: kGoldenFontFamily, useMaterial3: true),
          home: Scaffold(body: body),
        ),
      ),
    ),
  );
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  await expectLater(
    find.byKey(const Key('capture-root')),
    matchesGoldenFile(
      '../../docs/screenshots/shared_bills/${shot}_${dark ? 'dark' : 'light'}.png',
    ),
  );
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 11));
}

void main() {
  for (final shot in [
    'table_split',
    'table_ready',
    'table_open',
    'split_sheet',
    'chat_card',
    'receipt',
  ]) {
    for (final dark in [false, true]) {
      testWidgets(
        'Shared bills, $shot, ${dark ? 'dark' : 'light'}',
        (tester) => _capture_(tester, dark: dark, shot: shot),
        skip: !_capture,
      );
    }
  }
}
