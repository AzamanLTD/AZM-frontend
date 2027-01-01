import 'dart:convert';

import 'package:azaman/router/auth_guard.dart';
import 'package:azaman/services/account_setup_check.dart';
import 'package:azaman/services/api_client.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    AuthGuard.isAuthenticated = true;
    AuthGuard.bindIdentity('a', null);
  });
  tearDown(() => AuthGuard.isAuthenticated = false);

  Future<AccountSetup?> read(Map<String, bool> data) => pendingAccountSetup(
    ApiClient(
      client: MockClient(
        (_) async => http.Response(jsonEncode({'data': data}), 200),
      ),
    ),
    owner: 'a',
  );

  test(
    'missing flags preserve confirmed progress but explicit values win',
    () async {
      await PendingIdentity.remember('a', {'handleChosen': true});
      final result = await read({'completed': false, 'identityRequired': true});
      expect(result?['handleChosen'], isTrue);
      expect(AuthGuard.requiredSetup, result);
      await read({'identityRequired': true, 'handleChosen': false});
      expect(AuthGuard.requiredSetup?['handleChosen'], isFalse);
      expect(await PendingIdentity.read('a'), AuthGuard.requiredSetup);
    },
  );

  test(
    'an explicit server exemption also clears an old routing hint',
    () async {
      await PendingIdentity.remember('a', {'handleChosen': true});
      final result = await read({
        'completed': false,
        'identityRequired': false,
      });
      expect(result?['identityRequired'], isFalse);
      expect(await PendingIdentity.read('a'), isNull);
      expect(AuthGuard.requiredSetup, isNull);
    },
  );
}
