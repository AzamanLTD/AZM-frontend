// What a picture downloads, and what stands in for it.
import 'dart:async';

import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hugeicons_pro/hugeicons.dart';

const _photo =
    'https://res.cloudinary.com/shop/image/upload/v1/azaman/products/p.jpg';

/// Records what is asked for. Every request fails, or never answers.
class _Requests implements BaseCacheManager {
  _Requests({this.answers = true});
  final bool answers;
  final List<String> asked = [];
  final List<Map<String, String>?> headers = [];

  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) {
    asked.add(url);
    this.headers.add(headers);
    return answers
        ? Stream.error(Exception('404'))
        : StreamController<FileResponse>().stream;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _pump(WidgetTester tester, Widget child) async {
  tester.view.devicePixelRatio = 2;
  tester.view.physicalSize = const Size(800, 1600);
  addTearDown(tester.view.reset);
  // Pictures are remembered between tests otherwise.
  PaintingBinding.instance.imageCache
    ..clear()
    ..clearLiveImages();
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        home: Scaffold(body: Center(child: child)),
      ),
    ),
  );
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('a small tile asks for a small WebP copy', (tester) async {
    final net = _Requests(answers: false);
    await _pump(
      tester,
      AzamanNetworkImage(
        imageUrl: _photo,
        width: 100,
        height: 100,
        cacheManager: net,
      ),
    );
    await _settle(tester);
    // 100 points at 2x, with the room a square crop needs: 300, so 320.
    expect(net.asked, [
      _photo.replaceFirst('/v1/', '/c_limit,f_auto,q_auto,w_320/v1/'),
    ]);
    expect(net.headers.single!['Accept'], contains('image/webp'));
  });

  testWidgets('when the sized copy fails the original is tried', (
    tester,
  ) async {
    final net = _Requests();
    await _pump(
      tester,
      AzamanNetworkImage(
        imageUrl: _photo,
        width: 100,
        height: 100,
        cacheManager: net,
        errorWidget: (_, __, ___) => const Text('missing'),
      ),
    );
    await _settle(tester);
    expect(net.asked.first, contains('w_320'));
    expect(net.asked.last, _photo);
    expect(find.text('missing'), findsOneWidget);
  });

  testWidgets('zooming asks for the original, over a light copy', (
    tester,
  ) async {
    final net = _Requests(answers: false);
    await _pump(
      tester,
      AzamanNetworkImage(
        imageUrl: _photo,
        fit: BoxFit.contain,
        fullSize: true,
        cacheManager: net,
      ),
    );
    await _settle(tester);
    expect(net.asked, contains(_photo));
    expect(net.asked.where((u) => u.contains('w_')), hasLength(1));
  });

  testWidgets('loading, then missing, keeps the same box', (tester) async {
    final net = _Requests();
    await _pump(
      tester,
      AzamanNetworkImage(
        imageUrl: _photo,
        width: 120,
        height: 80,
        cacheManager: net,
      ),
    );
    final loading = tester.getRect(find.byType(AzamanNetworkImage));
    await _settle(tester);
    expect(find.byIcon(HugeIconsStroke.image01), findsOneWidget);
    expect(tester.getRect(find.byType(AzamanNetworkImage)), loading);
    expect(loading.size, const Size(120, 80));
  });

  testWidgets('"as wide as you can" takes the parent width', (tester) async {
    final net = _Requests(answers: false);
    await _pump(
      tester,
      SizedBox(
        width: 200,
        height: 100,
        child: AzamanNetworkImage(
          imageUrl: _photo,
          width: double.infinity,
          height: double.infinity,
          cacheManager: net,
        ),
      ),
    );
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(net.asked.single, contains('w_640'));
  });

  testWidgets('a round picture shows its initials while it waits', (
    tester,
  ) async {
    await _pump(
      tester,
      const AzamanRoundPicture(
        imageUrl: 'https://example.invalid/a.jpg',
        radius: 20,
        fallback: Text('K'),
      ),
    );
    await tester.pump();
    expect(find.text('K'), findsOneWidget);
    expect(tester.getSize(find.byType(AzamanRoundPicture)), const Size(40, 40));
    expect(find.byType(CachedNetworkImage), findsOneWidget);
  });

  testWidgets('a round picture with no address asks for nothing', (
    tester,
  ) async {
    await _pump(
      tester,
      const AzamanRoundPicture(imageUrl: ' ', radius: 20, fallback: Text('K')),
    );
    expect(find.text('K'), findsOneWidget);
    expect(find.byType(CachedNetworkImage), findsNothing);
  });

  testWidgets('initials behind a loading avatar keep their colour', (
    tester,
  ) async {
    await _pump(
      tester,
      const ChatAvatar(imageUrl: 'https://example.invalid/a.jpg', name: 'Kofi'),
    );
    await tester.pump();
    final ground = tester
        .widgetList<Container>(
          find.descendant(
            of: find.byType(ChatAvatar),
            matching: find.byType(Container),
          ),
        )
        .map((c) => c.decoration)
        .whereType<ShapeDecoration>()
        .first;
    expect(ground.gradient, isNotNull);
  });
}
