import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:wobot/voice/listener.dart';

/// Opt-in real microphone test: no backend calls, saved audio or exported words.
/// Grant permission and download the selected model manually in the normal app.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const enabled = bool.fromEnvironment('RUN_LIVE_SPEECH_TESTS');
  const locale = String.fromEnvironment(
    'LIVE_SPEECH_LOCALE',
    defaultValue: 'zh-TW',
  );
  testWidgets(
    'native offline speech cancels and restarts across three questions',
    (tester) async {
      const device = MethodChannel('wobot/device');
      expect(
        await device.invokeMethod<bool>('hasMicrophonePermission'),
        isTrue,
        reason: 'Manually grant microphone access in the normal app first.',
      );
      expect(
        await device.invokeMethod<bool>('isOnDeviceRecognitionAvailable'),
        isTrue,
      );
      final listener = QuestionListener(DeviceSpeechEngine());
      try {
        for (var round = 0; round < 3; round++) {
          final heard = listener.listen(localeId: locale);
          final deadline = DateTime.now().add(const Duration(seconds: 15));
          while (!listener.listening &&
              listener.error == null &&
              DateTime.now().isBefore(deadline)) {
            await Future<void>.delayed(const Duration(milliseconds: 25));
          }
          expect(
            listener.error,
            isNull,
            reason: 'Recognition must start in round $round.',
          );
          expect(listener.listening, isTrue);
          await Future<void>.delayed(const Duration(milliseconds: 500));
          expect(
            listener.error,
            isNull,
            reason: 'Late native errors must not reach a new question.',
          );
          expect(listener.listening, isTrue);
          await listener.cancel();
          expect(await heard, isNull);
          expect(listener.listening, isFalse);
        }
        binding.reportData = {'cancel_restart_rounds': 3};
        debugPrint(
          'Native offline speech cancel/restart: all three rounds passed.',
        );
      } finally {
        await listener.cancel();
        listener.dispose();
      }
    },
    skip: !enabled || kIsWeb || defaultTargetPlatform != TargetPlatform.android,
  );
}
