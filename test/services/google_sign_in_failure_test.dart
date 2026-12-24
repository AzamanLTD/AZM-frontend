// Android calls a refused app "cancelled". Closing the sheet stays silent; a
// refusal says why the button did not sign the person in.
import 'package:azaman/services/sso_gateway.dart';
import 'package:azaman/services/sso_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';

void main() {
  Exception failure(GoogleSignInExceptionCode code, [String? description]) =>
      googleSignInFailure(
        GoogleSignInException(code: code, description: description),
      );

  test('closing the sheet is not an error', () {
    for (final words in [null, '', 'activity is cancelled by the user.']) {
      expect(
        failure(GoogleSignInExceptionCode.canceled, words),
        isA<SsoCancelledException>(),
        reason: '$words',
      );
    }
  });

  test('a refusal that Android calls cancelled is told apart', () {
    for (final words in [
      '[16] Account reauth failed.',
      '[28444] Developer console is not set up correctly.',
    ]) {
      expect(
        failure(GoogleSignInExceptionCode.canceled, words),
        isA<SsoNotConfiguredException>().having(
          (e) => e.toString(),
          'words',
          contains('does not know this version of the app'),
        ),
        reason: words,
      );
    }
  });

  test('a wrong client id and a phone without Play services say so', () {
    expect(
      failure(GoogleSignInExceptionCode.clientConfigurationError),
      isA<SsoNotConfiguredException>(),
    );
    expect(
      failure(GoogleSignInExceptionCode.providerConfigurationError).toString(),
      contains('Google Play services'),
    );
  });

  test('anything else asks the person to try again', () {
    expect(
      failure(GoogleSignInExceptionCode.unknownError),
      isA<SsoException>(),
    );
  });
}
