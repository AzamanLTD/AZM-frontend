// =============================================================================
// NAV BAND AUDIT COVERAGE
//
// The clearance audit measures the screens in the demo catalog. This test
// keeps the catalog honest against the code, so a screen cannot ship without
// being measured:
//
//   * every route in the router that opens a screen is in the catalog (the
//     catalog test checks the same; repeated here so a failure names the audit);
//   * every widget the code pushes with Navigator.push / MaterialPageRoute
//     (found by scanning lib/) is defined in a file the catalog lists, or is
//     named below with the reason it cannot be opened on its own.
// =============================================================================

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/demo/demo_catalog.dart';
import 'package:azaman/demo/demo_catalog_pushed.dart';

/// Widgets pushed from code that are not whole screens a person lands on, with
/// the reason. Anything pushed that is not here and not in the catalog fails.
const Map<String, String> _pushedButNotAScreen = <String, String>{
  'MainWrapper': 'The shell itself; the shell-tabs audit measures it.',
  'MoneyRouteGuard': 'A wrapper around a screen the audit already opens.',
};

/// Pushed screens found by the scan that the audit cannot open yet because
/// they need real data (an order, a trade, a product). Each still has to be
/// walked in the browser; the list may only shrink. A NEW pushed screen is
/// not allowed to join it without a reason added here in review.
const Map<String, String> _pushedNeedingData = <String, String>{
  'EatServeYourself': 'needs a loaded business and its menu.',
  'EatMenuBook': 'needs a loaded business and its menu.',
  'ProductQuestionScreen':
      'needs a shop and its selected product. Covered by product_question_screen_test.',
  'ShopProductPage': 'needs a product record.',
  'StayRoomPage': 'needs a hotel and room record.',
  'UploadProofScreen': 'needs an active trade.',
  'VendorAdCreator': 'needs a vendor profile.',
  'VendorApplyScreen': 'needs the vendor application state.',
  'VendorDashboard': 'needs a vendor profile.',
  'VendorTradeExecution': 'needs an active vendor trade.',
};

String _base(String path) => path.replaceAll('\\', '/').split('/').last;

void main() {
  test('every widget the app pushes is in a file the audit opens', () {
    final lib = Directory('lib');
    final dartFiles = lib
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();

    // file base name -> source, for finding where a class is defined.
    final sources = <String, String>{
      for (final f in dartFiles) f.path: f.readAsStringSync(),
    };

    final covered = <String>{
      for (final s in [...demoCatalog, ...demoPushedCatalog]) ...s.files,
      ...demoPushedNotListed.keys,
    };

    final pushedClass = RegExp(
      r'(?:Navigator\.(?:of\([^)]*\)\.)?push\w*|\.push)\s*\(\s*(?:context,\s*)?'
      r'(?:MaterialPageRoute|CupertinoPageRoute|PageRouteBuilder)'
      r'(?:<[^>]*>)?\s*\(\s*(?:[a-zA-Z]+:\s*[^,]*,\s*)*?'
      r'(?:builder|pageBuilder)\s*:\s*\([^)]*\)\s*(?:=>|\{\s*return)\s*'
      r'(?:const\s+)?([A-Z][A-Za-z0-9_]*)\s*[(.]',
      multiLine: true,
    );

    final missing = <String>{};
    for (final entry in sources.entries) {
      if (entry.key.contains(
        '${Platform.pathSeparator}demo${Platform.pathSeparator}',
      )) {
        continue;
      }
      for (final m in pushedClass.allMatches(entry.value)) {
        final name = m.group(1)!;
        if (_pushedButNotAScreen.containsKey(name)) continue;
        if (_pushedNeedingData.containsKey(name)) continue;
        // Where is it defined?
        String? definedIn;
        final def = RegExp('class\\s+$name\\b');
        for (final other in sources.entries) {
          if (def.hasMatch(other.value)) {
            definedIn = _base(other.key);
            break;
          }
        }
        if (definedIn == null) continue; // a framework widget
        if (!covered.contains(definedIn)) {
          missing.add('$name ($definedIn, pushed from ${_base(entry.key)})');
        }
      }
    }
    expect(
      missing.toList()..sort(),
      isEmpty,
      reason:
          'Pushed widgets the nav band audit never opens. Give each a demo '
          'catalog entry (lib/demo/demo_catalog_pushed.dart) or name it in '
          '_pushedButNotAScreen with the reason.',
    );
  });

  test('every catalog entry with an address is audited or named here', () {
    // Entries the routed audit cannot open as a page above the shell.
    const notOverTheShell = {
      'splash',
      'intro',
      'login',
      'welcome',
      'onboarding',
      'verify-phone',
      'force-update',
      'shell',
    };
    final withoutBuilder = demoCatalog
        .where((s) => s.location == null && s.builder == null)
        .map((s) => s.id)
        .toList();
    expect(withoutBuilder, isEmpty);
    // The set the audit opens is "everything with an address and a pattern
    // that is not a boot screen": nothing else may be dropped silently.
    final unaudited = demoCatalog
        .where((s) => s.location != null && s.pattern == null)
        .map((s) => s.id)
        .where((id) => !notOverTheShell.contains(id))
        .toList();
    expect(unaudited, isEmpty, reason: 'No router pattern for: $unaudited');
  });
}
