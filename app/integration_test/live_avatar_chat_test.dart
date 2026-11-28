import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:wobot/api.dart';
import 'package:wobot/avatar/avatar_session.dart';
import 'package:wobot/chat.dart';
import 'package:wobot/main.dart' as app;
import 'package:wobot/pages/chat_page.dart';
import 'package:wobot/voice/listener.dart';
import 'package:wobot/voice/speech_queue.dart';

const _enabled = bool.fromEnvironment('RUN_LIVE_AVATAR_TESTS');
const _expectedEmail = String.fromEnvironment('LIVE_TEST_EMAIL');

// Recognition is covered separately by the native microphone session test and
// manual spoken checks. Supply a transcript here to make real TTS repeatable.
class _Transcript implements SpeechEngine {
  String text = '';

  @override
  Future<bool> initialize({
    String localeId = 'zh-TW',
    required void Function(String) onError,
    required void Function(String) onStatus,
  }) async => true;

  @override
  Future<void> listen({
    required String localeId,
    required void Function(String, bool) onResult,
  }) async => onResult(text, true);

  @override
  Future<void> stop() async {}
  @override
  Future<void> cancel() async {}
}

class _ObservedPlayer implements SentencePlayer {
  final device = DeviceSentencePlayer();
  int completed = 0;

  @override
  Future<void> prepare() => device.prepare();

  @override
  Future<void> play(Uint8List mp3) async {
    await device.play(mp3);
    completed++;
  }

  @override
  Future<void> stop() => device.stop();
  @override
  Future<void> dispose() => device.dispose();
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'signed-in Avatar chat plays two real spoken replies in sequence',
    (tester) async {
      expect(_expectedEmail.isNotEmpty, isTrue);
      expect(Uri.tryParse(apiBaseUrl)?.scheme, 'https');
      await app.main();
      await tester.pump();
      final user = await FirebaseAuth.instance.authStateChanges().first.timeout(
        const Duration(seconds: 20),
      );
      expect(
        user,
        isNotNull,
        reason: 'Sign in manually in the normal app first.',
      );
      expect(
        user!.email?.toLowerCase() == _expectedEmail.toLowerCase(),
        isTrue,
        reason: 'Use the configured test account.',
      );
      final deadline = DateTime.now().add(const Duration(seconds: 90));
      while (find.byType(ChatPage).evaluate().isEmpty) {
        if (DateTime.now().isAfter(deadline)) fail('Chat page was not ready.');
        await tester.pump(const Duration(milliseconds: 100));
      }
      final page = tester.widget<ChatPage>(find.byType(ChatPage));
      expect(
        page.me.avatarMode,
        isTrue,
        reason: 'Activate a voice manually first.',
      );
      final history = HistoryController(page.api);
      final chat = ChatController(page.api, history);
      final engine = _Transcript();
      final player = _ObservedPlayer();
      final queue = SpeechQueue(player);
      final session = AvatarSession(
        api: page.api,
        chat: chat,
        listener: QuestionListener(engine),
        queue: queue,
        locale: () async => 'zh-TW',
        hold: Duration.zero,
        confirmRecognizedQuestion: true,
      );
      final results = <String, dynamic>{'authenticated': true};
      binding.reportData = results;
      try {
        await session.prepare();
        for (var round = 0; round < 2; round++) {
          engine.text = round == 0
              ? 'Voice playback QA ${DateTime.now().millisecondsSinceEpoch}: Please say hello in one short sentence.'
              : 'Please say goodbye in one short sentence.';
          final before = player.completed;
          await session.talk().timeout(const Duration(seconds: 100));
          expect(session.state, AvatarState.reviewing);
          expect(chat.turns, hasLength(round));
          await session.sendDraft().timeout(const Duration(seconds: 100));
          expect(chat.turns, hasLength(round + 1));
          expect(chat.turns.last.state, TurnState.completed);
          expect(chat.turns.last.text.trim(), isNotEmpty);
          expect(player.completed, greaterThan(before));
          expect(queue.heard, player.completed - before);
          expect(queue.playing.value, isFalse);
          expect(session.error, isNull);
          expect(session.state, AvatarState.idle);
          results['reply_${round + 1}_played'] = true;
          debugPrint('LIVE_AVATAR: Reply ${round + 1} played successfully.');
        }
        final records = await page.api.turns(chat.conversation!.id);
        expect(records.items, hasLength(2));
        expect(
          records.items.every((turn) => turn.status == 'completed'),
          isTrue,
        );
        results['saved_text'] = true;
      } finally {
        await session.pause();
        session.dispose();
        await queue.dispose();
        await chat.stop();
        final created = chat.conversation;
        if (created != null) {
          await history.delete(created.id);
          results['test_chat_deleted'] = true;
        }
        chat.dispose();
        history.dispose();
      }
    },
    skip: !_enabled,
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
