import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wobot/pages/voice_lab_page.dart';

import 'fake_speech.dart';

void main() {
  testWidgets('lab retains separate script readings and exports hint mode', (
    tester,
  ) async {
    String? exported;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        exported = call.arguments['text'] as String;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final engine = FakeEngine();
    await tester.pumpWidget(MaterialApp(home: VoiceLabPage(engine: engine)));
    final script = find.widgetWithText(SwitchListTile, 'Read the script');
    final hints = find.widgetWithText(SwitchListTile, 'Vocabulary hints');
    await tester.tap(script);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byIcon(Icons.mic));
    await tester.tap(find.byIcon(Icons.mic));
    await tester.pump();
    expect(tester.widget<SwitchListTile>(hints).onChanged, isNull);
    engine.say('GRC 是哪一年成立的？', isFinal: true);
    await tester.pumpAndSettle();
    expect(find.text('1/24 read'), findsOneWidget);

    await tester.ensureVisible(hints);
    await tester.tap(hints);
    await tester.pumpAndSettle();
    expect(find.text('0/24 read'), findsOneWidget);
    await tester.ensureVisible(find.byIcon(Icons.mic));
    await tester.tap(find.byIcon(Icons.mic));
    await tester.pump();
    engine.say('GRC 哪年成立？', isFinal: true);
    await tester.pumpAndSettle();
    expect(find.text('1/24 read'), findsOneWidget);

    await tester.tap(find.byTooltip('Copy results'));
    await tester.pumpAndSettle();
    final rows = exported!.split('\n').map((row) => row.split('\t')).toList();
    expect(rows, hasLength(3));
    expect(rows.first[2], 'vocabulary_hints');
    expect(rows[1][2], 'false');
    expect(rows[1].last, 'GRC 哪年成立？');
    expect(rows[2][2], 'true');
    expect(rows[2].last, 'GRC 是哪一年成立的？');
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
