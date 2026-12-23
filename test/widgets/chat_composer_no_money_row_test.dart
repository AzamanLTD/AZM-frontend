import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/widgets/premium_chat_input.dart';
import 'package:azaman/widgets/top_edge_fade.dart';

Widget _host({VoidCallback? onSend, VoidCallback? onRequest}) => ProviderScope(
  child: MaterialApp(
    home: Scaffold(
      body: Align(
        alignment: Alignment.bottomCenter,
        child: PremiumChatInput(
          onSendText: (_) {},
          onSendMedia:
              ({
                required mediaUrl,
                required mediaType,
                required messageType,
                mimeType,
                size,
                duration,
                waveformPeaks,
                linkPreview,
                caption,
                width,
                height,
              }) {},
          onTypingChanged: (_) {},
          onSendMoney: onSend,
          onRequestMoney: onRequest,
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('no Send / Request row sits above the message field', (
    tester,
  ) async {
    await tester.pumpWidget(_host(onSend: () {}, onRequest: () {}));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('chat_money_pills')), findsNothing);
    expect(find.text('Send'), findsNothing);
    expect(find.text('Request'), findsNothing);
    expect(find.byKey(const ValueKey('chat_composer_row')), findsOneWidget);
  });

  testWidgets('the plus menu still offers Send Money and Request Money', (
    tester,
  ) async {
    var sends = 0;
    var requests = 0;
    await tester.pumpWidget(
      _host(onSend: () => sends++, onRequest: () => requests++),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey('chat_composer_plus')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Send Money'), findsOneWidget);
    expect(find.text('Request Money'), findsOneWidget);
    await tester.tap(find.text('Request Money'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(requests, 1);
    expect(sends, 0);
  });

  testWidgets('the bottom fade is a plain mask that lets taps through', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          height: 200,
          child: TopEdgeFade.bottom(
            child: GestureDetector(
              onTap: () => taps++,
              child: const ColoredBox(color: Colors.red),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(ShaderMask), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);
    await tester.tapAt(const Offset(100, 195));
    expect(taps, 1);
  });
}
