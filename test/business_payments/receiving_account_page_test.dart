// Where customers pay a shop: whose number it is comes from the network, a
// strange name is a question, and nothing is saved without proof of the owner.

import 'package:azaman/business_payments/receiving_account.dart';
import 'package:azaman/business_payments/receiving_account_page.dart';
import 'package:azaman/pay_outside/payment_message.dart' show MomoNetwork;
import 'package:azaman/services/account_deletion_service.dart';
import 'package:azaman/services/api_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _momo = {
  'channel': 'MOMO',
  'provider': 'MTN MoMo',
  'accountName': 'SETSO KENTE',
  'accountNumber': '0245550142',
  'match': 'BUSINESS',
};

class _Api extends ReceivingAccountApi {
  _Api([Map<String, dynamic>? account]) : stored = account;

  Map<String, dynamic>? stored;
  final asked = <String>[];
  final proofs = <Map<String, String>>[];
  Object? checkFails;
  Object? saveFails;
  String? name = 'SETSO KENTE';
  String match = 'BUSINESS';
  bool live = true;

  @override
  Future<ReceivingState> saved(String business) async =>
      ReceivingState.fromJson({'account': stored});

  @override
  Future<List<Bank>?> banks() async => [
    for (var i = 1; i <= 8; i++) (code: '$i', name: 'Bank $i'),
    (code: 'GCB', name: 'GCB Bank'),
  ];

  CheckedAccount _answer(bool bank, String provider, String number) {
    if (checkFails case final error?) throw error;
    return CheckedAccount.fromJson({
      'name': name,
      'match': match,
      'provider': provider,
      'accountNumber': number,
      'liveAtOnce': live,
      'checkToken': 'sealed',
      if (name == null) 'reason': 'UNAVAILABLE',
      if (name == null) 'message': 'We could not check the name just now.',
    }, isBank: bank);
  }

  @override
  Future<CheckedAccount> checkMomo(
    String business,
    MomoNetwork network,
    String number,
  ) async {
    asked.add('${network.wire} $number');
    return _answer(false, network.label, number);
  }

  @override
  Future<CheckedAccount> checkBank(
    String business,
    Bank bank,
    String number,
  ) async {
    asked.add('${bank.code} $number');
    return _answer(true, bank.name, number);
  }

  @override
  Future<bool> save(
    String business,
    CheckedAccount checked,
    Map<String, String> proof,
  ) async {
    proofs.add(proof);
    if (saveFails case final error?) {
      saveFails = null;
      throw error;
    }
    stored = {
      'approved': live,
      'details': {
        'channel': checked.account.isBank ? 'BANK' : 'MOMO',
        'provider': checked.account.provider,
        'accountName': checked.account.name ?? 'Name not checked',
        'accountNumber': checked.account.number,
        'match': checked.account.match!.wire,
      },
    };
    return live;
  }

  @override
  Future<void> remove(String business, Map<String, String> proof) async {
    proofs.add(proof);
    stored = null;
  }
}

class _Methods extends AccountDeletionService {
  _Methods() : super(ApiClient());
  @override
  Future<SignInMethods> signInMethods() async =>
      const SignInMethods(hasPassword: true);
}

Future<void> _pump(WidgetTester tester, _Api api, {double text = 1}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        receivingAccountApiProvider.overrideWithValue(api),
        accountDeletionServiceProvider.overrideWithValue(_Methods()),
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(text)),
          child: child!,
        ),
        home: const ReceivingAccountPage(
          businessId: 'bp-1',
          name: 'Setso Kente',
          accent: '#14513F',
        ),
      ),
    ),
  );
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Finder _key(String key) => find.byKey(ValueKey(key));

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(_key(key));
  await tester.pump();
  await tester.tap(_key(key));
  await _settle(tester);
}

Future<void> _type(WidgetTester tester, String key, String text) async {
  await tester.enterText(_key(key), text);
  await _settle(tester);
}

void main() {
  test('a number is read however it is written', () {
    expect(momoNumber('024 555 0142'), '0245550142');
    expect(momoNumber('+233 24 555 0142'), '0245550142');
    expect(momoNumber('024555014'), isNull);
    expect(momoNumber('0305550142'), '0305550142');
    expect(momoNumber('0645550142'), isNull);
    expect(likelyNetwork('0245550142'), MomoNetwork.mtn);
    expect(likelyNetwork('0205550142'), MomoNetwork.telecel);
    expect(likelyNetwork('0265550142'), MomoNetwork.at);
    expect(likelyNetwork('0305550142'), isNull);
  });

  test('a name nobody could check is not shown as one', () {
    final saved = ReceivingState.fromJson({
      'account': {
        'approved': false,
        'details': {
          ..._momo,
          'accountName': 'Name not checked',
          'match': 'UNCHECKED',
        },
      },
    });
    expect(saved.inUse, isNull);
    expect(saved.waiting!.name, isNull);
  });

  testWidgets('the name appears by itself and a PIN saves it', (tester) async {
    final api = _Api();
    await _pump(tester, api);
    expect(_key('account-use'), findsNothing);

    await _type(tester, 'account-momo', '024 555 0142');
    expect(api.asked, ['MTN 0245550142'], reason: 'asked once');
    expect(find.text('SETSO KENTE'), findsOneWidget);
    expect(find.text('The same name as your shop.'), findsOneWidget);

    await _tap(tester, 'account-use');
    await _type(tester, 'account-pin', '4821');
    expect(api.proofs, [
      {'pin': '4821'},
    ]);
    expect(find.text('How you are paid'), findsOneWidget);
    expect(find.text('Customers see this when they pay'), findsOneWidget);
  });

  testWidgets('a half number asks nobody', (tester) async {
    final api = _Api();
    await _pump(tester, api);
    await _type(tester, 'account-momo', '024 555 01');
    expect(api.asked, isEmpty);
  });

  testWidgets('a number that moved network is asked again', (tester) async {
    final api = _Api()
      ..checkFails = ApiException(
        message: 'There is no MTN MoMo account with this number.',
        statusCode: 404,
        code: 'ACCOUNT_NOT_FOUND',
      );
    await _pump(tester, api);
    await _type(tester, 'account-momo', '0245550142');
    expect(find.textContaining('There is no MTN MoMo account'), findsOneWidget);
    expect(_key('account-use'), findsNothing);

    api.checkFails = null;
    await tester.tap(find.text('Telecel Cash'));
    await _settle(tester);
    expect(api.asked, ['MTN 0245550142', 'TELECEL 0245550142']);
    expect(_key('account-use'), findsOneWidget);
  });

  testWidgets('another name is a question before it is used', (tester) async {
    final api = _Api()
      ..name = 'KELVIN MENSAH'
      ..match = 'DIFFERENT'
      ..live = false;
    await _pump(tester, api);
    await _type(tester, 'account-momo', '0245550142');
    expect(_key('account-different'), findsOneWidget);
    expect(
      find.textContaining('Setso Kente will see KELVIN MENSAH'),
      findsOneWidget,
    );
    await _tap(tester, 'account-use');
    await _type(tester, 'account-pin', '4821');
    expect(find.text('Azaman is checking this account'), findsOneWidget);
    expect(find.text('Not shown to customers yet'), findsOneWidget);
  });

  testWidgets('no name: it goes to Azaman, and can be asked again', (
    tester,
  ) async {
    final api = _Api()
      ..name = null
      ..match = 'UNCHECKED'
      ..live = false;
    await _pump(tester, api);
    await _type(tester, 'account-momo', '0245550142');
    expect(find.text('Send it to Azaman to check'), findsOneWidget);
    expect(find.text('Try the name again'), findsOneWidget);
  });

  testWidgets('a bank is found by name, then the account', (tester) async {
    final api = _Api();
    await _pump(tester, api);
    await tester.tap(find.text('Bank'));
    await _settle(tester);
    expect(find.text('GCB Bank'), findsNothing, reason: 'six at a time');
    await _type(tester, 'account-bank-search', 'gcb');
    await tester.tap(find.text('GCB Bank'));
    await _settle(tester);
    await _type(tester, 'account-bank-number', '1021 3344 5566');
    expect(api.asked, isEmpty, reason: 'a bank number has no fixed length');
    await _tap(tester, 'account-check');
    expect(api.asked, ['GCB 102133445566']);
    expect(_key('account-use'), findsOneWidget);
  });

  testWidgets('a wrong PIN says how many tries are left', (tester) async {
    final api = _Api()
      ..saveFails = ApiException(
        message: 'That PIN is not right.',
        statusCode: 401,
        code: 'PIN_INVALID',
        body: const {'attemptsLeft': 3},
      );
    await _pump(tester, api);
    await _type(tester, 'account-momo', '0245550142');
    await _tap(tester, 'account-use');
    await _type(tester, 'account-pin', '1111');
    expect(find.text('That PIN is not right. 3 tries left.'), findsOneWidget);
    expect(api.stored, isNull);
  });

  testWidgets('without a PIN the password is asked for', (tester) async {
    final api = _Api()
      ..saveFails = ApiException(
        message: 'You have not set a PIN. Use your password.',
        statusCode: 400,
        code: 'PIN_NOT_CONFIGURED',
      );
    await _pump(tester, api);
    await _type(tester, 'account-momo', '0245550142');
    await _tap(tester, 'account-use');
    await _type(tester, 'account-pin', '1111');
    await tester.enterText(find.byType(TextField).last, 'a-long-one');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await _settle(tester);
    expect(api.proofs.last, {'password': 'a-long-one', 'totpToken': ''});
    expect(find.text('How you are paid'), findsOneWidget);
  });

  testWidgets('a check that ran out goes back to the number', (tester) async {
    final api = _Api()
      ..saveFails = ApiException(
        message: 'This check is no longer fresh. Check the number again.',
        statusCode: 409,
        code: 'CHECK_AGAIN',
      );
    await _pump(tester, api);
    await _type(tester, 'account-momo', '0245550142');
    await _tap(tester, 'account-use');
    await _type(tester, 'account-pin', '4821');
    expect(find.text('Where to pay you'), findsOneWidget);
    expect(find.textContaining('no longer fresh'), findsOneWidget);
    expect(_key('account-use'), findsNothing);
    await _tap(tester, 'account-check');
    expect(_key('account-use'), findsOneWidget);
  });

  testWidgets('a new account waits beside the one in use', (tester) async {
    await _pump(
      tester,
      _Api({
        'approved': true,
        'details': _momo,
        'waiting': {
          'details': {
            ..._momo,
            'accountNumber': '0205550199',
            'provider': 'Telecel Cash',
            'accountName': 'KELVIN MENSAH',
            'match': 'DIFFERENT',
          },
        },
      }),
    );
    expect(find.text('024 555 0142'), findsOneWidget);
    expect(find.text('A new account is being checked'), findsOneWidget);
    expect(find.textContaining('020 555 0199, KELVIN MENSAH'), findsOneWidget);
  });

  testWidgets('removing asks for proof, then starts again', (tester) async {
    final api = _Api({'approved': true, 'details': _momo});
    await _pump(tester, api);
    await _tap(tester, 'account-remove');
    expect(api.proofs, isEmpty);
    await _type(tester, 'account-pin', '4821');
    expect(api.proofs, hasLength(1));
    expect(_key('account-momo'), findsOneWidget);
  });

  testWidgets('it fits twice the text size', (tester) async {
    final api = _Api()
      ..name = 'KELVIN KOFI AGYEMANG MENSAH'
      ..match = 'DIFFERENT';
    await _pump(tester, api, text: 2);
    await _type(tester, 'account-momo', '0245550142');
    await _tap(tester, 'account-use');
    expect(tester.takeException(), isNull);
  });
}
