import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/chat_profile_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/screens/group_chat/group_profile_screen.dart';
import 'package:azaman/services/chat_profile_service.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/chat_server_fake.dart';

class _Member extends SignedInMember {
  bool unconfirmed = false;

  @override
  bool get isAuthenticated => true;
  @override
  bool get sessionUnconfirmed => unconfirmed;
}

class _Files extends Fake implements ChatProfileService {
  final requests = <String>[];
  bool denied = false;

  @override
  Future<VaultListResponse<VaultItem>> getGroupMedia(
    String groupId, {
    String? type,
    String? cursor,
    int limit = 50,
  }) async {
    requests.add('media/$groupId');
    if (denied) {
      throw const ChatProfileServiceException(
        statusCode: 403,
        message: 'No access',
      );
    }
    return const VaultListResponse<VaultItem>(items: [], count: 0);
  }

  @override
  Future<VaultListResponse<VaultItem>> getGroupDocsAndLinks(
    String groupId, {
    String? cursor,
    int limit = 50,
  }) async {
    requests.add('docs/$groupId');
    return const VaultListResponse<VaultItem>(items: [], count: 0);
  }
}

void main() {
  final entry = find.byKey(const ValueKey('group-shared-files'));
  late _Member auth;
  late _Files service;
  late bool removed;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    useSecureStorage({});
    SocketService.instance.rawSocketForTesting = FakeChatSocket();
    auth = _Member();
    service = _Files();
    removed = false;
  });
  tearDown(() => SocketService.instance.rawSocketForTesting = null);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<ProviderContainer> profile(
    WidgetTester tester, {
    String status = 'ACTIVE',
    String groupId = 'g1',
    String role = 'MEMBER',
  }) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => auth),
          currentUserProvider.overrideWith((ref) => Stream.value(auth.user)),
          launchEditionServerProvider.overrideWith((ref) => true),
          chatProfileServiceProvider.overrideWithValue(service),
          susuInitiationStatusProvider.overrideWith((ref, id) async => null),
          groupDetailProvider.overrideWith(
            (ref, id) async => GroupSummary.fromJson({
              'id': groupId,
              'name': 'Hikers',
              'status': status,
              'members': [
                {
                  'id': 'm1',
                  'userId': me,
                  'role': role,
                  if (removed) 'removedAt': '2026-01-01T00:00:00Z',
                  'user': {'id': me, 'username': 'me'},
                },
                {
                  'id': 'm2',
                  'userId': 15,
                  'role': 'ADMIN',
                  'user': {'id': 15, 'username': 'ama'},
                },
              ],
            }),
          ),
        ],
        child: const MaterialApp(home: GroupProfileScreen(groupId: 'g1')),
      ),
    );
    await settle(tester);
    return ProviderScope.containerOf(
      tester.element(find.byType(GroupProfileScreen)),
      listen: false,
    );
  }

  testWidgets(
    'members load only this group’s files on demand and can go back',
    (tester) async {
      final container = await profile(tester);
      expect(entry, findsOneWidget);
      expect(tester.getSize(entry).height, greaterThanOrEqualTo(48));
      expect(container.exists(groupFilesProvider('g1')), isFalse);
      expect(service.requests, isEmpty);
      await tester.tap(entry);
      await settle(tester);
      expect(service.requests, unorderedEquals(['media/g1', 'docs/g1']));
      expect(find.text('Media'), findsOneWidget);
      expect(find.text('Docs & Links'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('group-files-back')));
      await settle(tester);
      expect(entry, findsOneWidget);
      expect(find.text('Docs & Links'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'removal while the phone sleeps cannot reopen cached group files',
    (tester) async {
      final container = await profile(tester);
      await tester.tap(entry);
      await settle(tester);
      final files = groupFilesProvider('g1');
      expect(container.read(files).groupAccess, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      expect(container.read(files).groupAccess, isFalse);
      service.denied = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);
      expect(service.requests.where((r) => r == 'media/g1'), hasLength(2));
      expect(container.read(files).groupAccess, isFalse);
      expect(
        find.text('These group files are no longer available.'),
        findsOneWidget,
      );
      expect(find.text('Docs & Links'), findsNothing);
    },
  );

  testWidgets('an administrator who left cannot use the old entry', (
    tester,
  ) async {
    final container = await profile(tester, role: 'ADMIN');
    final staleTap = tester.widget<ListTile>(entry).onTap!;
    removed = true;
    container.invalidate(groupDetailProvider('g1'));
    await settle(tester);
    expect(entry, findsNothing);
    staleTap();
    await settle(tester);
    expect(container.exists(groupFilesProvider('g1')), isFalse);
    expect(service.requests, isEmpty);
  });

  for (final reason in ['unconfirmed', 'archived', 'other group', 'removed']) {
    testWidgets('no file entry for $reason', (tester) async {
      auth.unconfirmed = reason == 'unconfirmed';
      removed = reason == 'removed';
      final container = await profile(
        tester,
        status: reason == 'archived' ? 'ARCHIVED' : 'ACTIVE',
        groupId: reason == 'other group' ? 'g2' : 'g1',
      );
      expect(find.byType(GroupProfileScreen), findsOneWidget);
      expect(entry, findsNothing);
      expect(container.exists(groupFilesProvider('g1')), isFalse);
      expect(service.requests, isEmpty);
    });
  }
}
