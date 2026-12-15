// A one-line read of the demo switch for code that only needs to know whether
// it must keep its hands off the phone's storage.
import 'package:azaman/config.dart';

/// True while the app is running on demo data. Anything demo-made must stay in
/// memory: it is never saved to, or read back from, the phone.
bool get demoSessionActive => AppConfig.demoMode;
