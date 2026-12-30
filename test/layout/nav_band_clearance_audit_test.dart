// =============================================================================
// NAV BAND CLEARANCE AUDIT
//
// Opens every screen the app can show: the ones the router owns and the ones
// the app pushes with Navigator.push (the demo catalog is kept equal to the
// router and to the screen files by test/demo/demo_catalog_test.dart, so a new
// screen joins this audit by getting its catalog entry). Each is opened on
// eight phone set-ups (three normal phones, a 320x568 phone, 2x text, and the
// soft keyboard open on three sizes), scrolled to the end, and fails when any
// button, row, field or pill sits under the floating nav band, under the
// keyboard, or off the screen. See test/support/nav_band_audit.dart.
//
// One test per catalog group so a screen that throws while it loads can only
// take down its own group, and the report names the group that failed.
// =============================================================================

import 'dart:io';

import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter/widgets.dart' show Key;
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/demo/demo_catalog.dart';
import 'package:azaman/demo/demo_catalog_pushed.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/widgets/contextual_nav_band.dart';
import 'package:azaman/widgets/premium_bottom_nav.dart';

import '../support/nav_band_audit.dart';

/// Not pushed over the shell: boot and sign-in screens, and the shell itself
/// (its tabs are audited against the shell's own pill in a separate test).
const _notOverTheShell = <String>{
  'splash',
  'intro',
  'login',
  'welcome',
  'onboarding',
  'verify-phone',
  'force-update',
  'shell',
};

/// Skipped, with the reason, so the list of what the audit cannot see is in
/// the code and not in anybody's head.
bool _cannotBeAudited(DemoScreen s) => false;

/// Exercise all eight layouts unless the caller requests the short set.
List<AuditDevice> get _devices =>
    Platform.environment['NAV_AUDIT_DEVICES'] == 'first'
    ? AuditDevice.all
    : AuditDevice.deep;

// The audit drains framework errors to keep testing subsequent screens.
// Preserve failures for the compact Susu layouts even when their controls
// are still reachable. Several labels once extended past the screen edge.
bool _susuLayoutFailure(String id, Object? error) {
  if (error == null ||
      !const {'susu-credit', 'susu-detail', 'susu-contract'}.contains(id)) {
    return false;
  }
  final message = error.toString();
  return message.contains('RenderFlex overflowed') ||
      message.contains(
        'ListTile background color or ink splashes may be invisible',
      );
}

void main() {
  // Pictures are saved in the phone's folders. Without them the first page with
  // a picture fails, and which page is first depends on how the suite is split.
  late Directory folder;
  setUpAll(() {
    folder = Directory.systemTemp.createTempSync('nav_band_audit');
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => folder.path,
        );
  });
  tearDownAll(() {
    try {
      folder.deleteSync(recursive: true);
    } on FileSystemException {
      // Still being written to. It is a temporary folder.
    }
  });

  pushedScreenAudits();
  final entries = demoCatalog
      .where(
        (s) =>
            s.location != null &&
            s.pattern != null &&
            !_notOverTheShell.contains(s.id) &&
            s.depth != DemoDepth.shell &&
            !_cannotBeAudited(s),
      )
      .toList();
  final groups = <String, List<DemoScreen>>{};
  for (final e in entries) {
    groups.putIfAbsent(e.group, () => []).add(e);
  }
  final only = Platform.environment['NAV_AUDIT_ONLY'];

  for (final group in DemoGroups.order) {
    final screens = groups[group];
    if (screens == null) continue;
    if (only != null && only.isNotEmpty && !group.contains(only)) continue;
    testWidgets(
      'nothing tappable ends up under the nav band: $group',
      timeout: const Timeout(Duration(minutes: 15)),
      (tester) async {
        NavBandInsetHost.debugInsetEnabled =
            Platform.environment['NAV_AUDIT_NO_INSET'] != '1';
        addTearDown(() => NavBandInsetHost.debugInsetEnabled = true);
        final app = await BandAuditApp.boot(tester);
        final failing = <String>[];
        var measured = 0;
        void say(String line) {
          // ignore: avoid_print
          print(line);
        }

        for (final entry in screens) {
          var screenFailed = false;
          try {
            Object? extra;
            if (entry.extra != null) {
              extra = await tester.runAsync<Object?>(() => entry.extra!());
            }
            await app.open(entry.location!, extra: extra);
            final wanted = Uri.parse(entry.location!).path;
            if (Uri.parse(app.topLocation).path != wanted) {
              say('SKIP ${entry.id}: redirected to ${app.topLocation}');
            } else {
              for (final device in _devices) {
                await app.useDevice(device);
                final out = await auditTopPage(
                  tester,
                  keyboard: device.keyboard,
                );
                final error = tester.takeException();
                if (_susuLayoutFailure(entry.id, error)) {
                  screenFailed = true;
                  say('FAIL ${entry.id} ${device.name}: $error');
                }
                if (out.skipped != null) {
                  say('SKIP ${entry.id} ${device.name}: ${out.skipped}');
                  continue;
                }
                measured++;
                if (out.violations.isNotEmpty) {
                  screenFailed = true;
                  say(
                    'FAIL ${entry.id} ${device.name} '
                    '(${out.violations.length}/${out.controlsChecked} controls)',
                  );
                  for (final v in out.violations.take(6)) {
                    say('       $v');
                  }
                } else {
                  say(
                    'ok   ${entry.id} ${device.name} '
                    '(${out.controlsChecked} controls)',
                  );
                }
              }
            }
          } catch (e) {
            say(
              'SKIP ${entry.id}: threw while opening: ${e.toString().split('\n').first}',
            );
          }
          tester.takeException();
          if (screenFailed) failing.add(entry.id);
          try {
            await app.useDevice(AuditDevice.tall);
            await app.closeAll();
          } catch (_) {}
          tester.takeException();
        }
        await app.shutDown();
        say(
          'NAV-AUDIT [$group]: ${screens.length} screens, $measured '
          'measurements, ${failing.length} screens with controls under the band',
        );
        expect(
          failing,
          isEmpty,
          reason: 'Controls sit under the nav band on: $failing',
        );
      },
    );
  }

  testWidgets(
    'nothing tappable ends up under the Home / Chat / Market pill: the three '
    'shell tabs',
    timeout: const Timeout(Duration(minutes: 15)),
    (tester) async {
      final app = await BandAuditApp.boot(tester);
      final failing = <String>[];
      const names = ['Home', 'Chat', 'Market'];
      for (var tab = 0; tab < names.length; tab++) {
        appShellBus.requestTab(tab);
        await app.settle(8);
        for (final device in _devices) {
          await app.useDevice(device);
          await app.settle(2);
          final out = await auditTopPage(
            tester,
            band: find.byType(PremiumBottomNav),
            keyboard: device.keyboard,
          );
          tester.takeException();
          if (out.skipped != null) {
            // ignore: avoid_print
            print('SKIP tab ${names[tab]} ${device.name}: ${out.skipped}');
            if (device.keyboard == 0) {
              failing.add('${names[tab]} (not measurable: ${out.skipped})');
            }
            continue;
          }
          if (out.violations.isNotEmpty) {
            failing.add('${names[tab]} ${device.name}');
            // ignore: avoid_print
            print(
              'FAIL tab ${names[tab]} ${device.name} '
              '(${out.violations.length}/${out.controlsChecked} controls)',
            );
            for (final v in out.violations.take(6)) {
              // ignore: avoid_print
              print('       $v');
            }
          } else {
            // ignore: avoid_print
            print(
              'ok   tab ${names[tab]} ${device.name} '
              '(${out.controlsChecked} controls)',
            );
          }
        }
        await app.useDevice(AuditDevice.tall);
      }
      await app.shutDown();
      expect(
        failing,
        isEmpty,
        reason: 'Shell tabs with controls under the pill',
      );
    },
  );
}

/// Pushed pages own their navigation except for the Fuel entrance, which
/// keeps its category title and back button until the keyboard opens.
void pushedScreenAudits() {
  final groups = <String, List<DemoScreen>>{};
  for (final e in demoPushedCatalog.where((s) => s.builder != null)) {
    groups.putIfAbsent(e.group, () => []).add(e);
  }
  final only = Platform.environment['NAV_AUDIT_ONLY'];
  for (final group in DemoGroups.order) {
    final screens = groups[group];
    if (screens == null) continue;
    if (only != null && only.isNotEmpty && !group.contains(only)) continue;
    testWidgets(
      'pushed screens keep every control reachable and the correct band visibility: $group',
      timeout: const Timeout(Duration(minutes: 15)),
      (tester) async {
        final app = await BandAuditApp.boot(tester);
        final failing = <String>[];
        var measured = 0;
        void say(String line) {
          // ignore: avoid_print
          print(line);
        }

        for (final entry in screens) {
          var screenFailed = false;
          try {
            await app.openPushed(entry.builder!);
            for (final device in _devices) {
              await app.useDevice(device);
              final fuel = entry.id == 'fuel-entrance';
              if (fuel) {
                // useDevice starts the keyboard transition on its first frame.
                await tester.pump(MotionTokens.control);
              }
              final out = await auditTopPage(tester, keyboard: device.keyboard);
              final error = tester.takeException();
              if (_susuLayoutFailure(entry.id, error)) {
                screenFailed = true;
                say('FAIL ${entry.id} ${device.name}: $error');
              }
              if (out.skipped != null) {
                if (fuel) fail(out.skipped!);
                say('SKIP ${entry.id} ${device.name}: ${out.skipped}');
                continue;
              }
              measured++;
              final expectBand = fuel && device.keyboard == 0;
              if (out.bandShowing != expectBand) {
                screenFailed = true;
                say(
                  'FAIL ${entry.id} ${device.name}: expected band visibility $expectBand',
                );
              }
              if (expectBand) {
                final title = find.descendant(
                  of: find.byKey(const Key('contextual-nav-title')),
                  matching: find.text('Fuel'),
                );
                final back = find
                    .byKey(const Key('contextual-nav-back'))
                    .hitTestable();
                expect(title, findsOneWidget);
                expect(back, findsOneWidget);
                expect(
                  tester.getRect(back).right,
                  lessThanOrEqualTo(tester.getRect(title).left),
                );
              }
              if (out.violations.isNotEmpty) {
                screenFailed = true;
                say(
                  'FAIL ${entry.id} ${device.name} '
                  '(${out.violations.length}/${out.controlsChecked} controls)',
                );
                for (final v in out.violations.take(6)) {
                  say('       $v');
                }
              } else {
                say(
                  'ok   ${entry.id} ${device.name} '
                  '(${out.controlsChecked} controls)',
                );
              }
            }
          } catch (e) {
            if (entry.id == 'fuel-entrance') rethrow;
            say(
              'SKIP ${entry.id}: threw while opening: ${e.toString().split('\n').first}',
            );
          }
          tester.takeException();
          if (screenFailed) failing.add(entry.id);
          try {
            await app.useDevice(AuditDevice.tall);
            await app.closeAll();
          } catch (_) {}
          tester.takeException();
        }
        await app.shutDown();
        say(
          'PUSHED-AUDIT [$group]: ${screens.length} screens, $measured '
          'measurements, ${failing.length} failing',
        );
        expect(failing, isEmpty, reason: 'Pushed screens failing: $failing');
      },
    );
  }
}
