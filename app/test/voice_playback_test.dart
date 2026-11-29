import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:wobot/voice/speech_queue.dart';

import 'fake_speech.dart';

class _Output implements SentenceAudioOutput {
  Completer<void>? firstLoad;
  Completer<void>? firstPlay;
  int loads = 0;
  int plays = 0;
  int pauses = 0;

  @override
  Future<void> load(String path) async {
    loads++;
    if (loads == 1) await firstLoad?.future;
  }

  @override
  Future<void> play() async {
    plays++;
    if (plays == 1) await firstPlay?.future;
  }

  @override
  Future<void> pause() async => pauses++;
  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() async {}
}

Sentence _sentence(int index) => Sentence(
  index: index,
  text: 'A test sentence',
  emotion: 'neutral',
  audio: Uint8List.fromList([index]),
);

Future<void> _until(bool Function() ready) async {
  final deadline = DateTime.now().add(const Duration(seconds: 3));
  while (!ready()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Audio operation did not reach its test checkpoint.');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  test(
    'stopping before the temporary directory is ready never loads audio',
    () async {
      final dir = await Directory.systemTemp.createTemp('speech-player');
      final temporary = Completer<Directory>();
      final output = _Output();
      final player = DeviceSentencePlayer(
        output: output,
        temporary: () => temporary.future,
      );
      final playing = player.play(Uint8List.fromList([1]));
      try {
        await player.stop();
        temporary.complete(dir);
        await playing;
        expect(output.loads, 0);
        expect(output.plays, 0);
      } finally {
        if (!temporary.isCompleted) temporary.complete(dir);
        await playing;
        await player.dispose();
        await dir.delete(recursive: true);
      }
    },
  );

  test(
    'a late file load cannot restart stopped speech or pause a newer reply',
    () async {
      final dir = await Directory.systemTemp.createTemp('speech-player');
      final loading = Completer<void>();
      final output = _Output()..firstLoad = loading;
      final player = DeviceSentencePlayer(
        output: output,
        temporary: () async => dir,
      );
      final old = player.play(Uint8List.fromList([1]));
      try {
        await _until(() => output.loads == 1);
        await player.stop();
        await player.play(Uint8List.fromList([2]));
        loading.complete();
        await old;
        expect(output.loads, 2);
        expect(output.plays, 1);
        expect(output.pauses, 1);
      } finally {
        if (!loading.isCompleted) loading.complete();
        await old;
        await player.dispose();
        await dir.delete(recursive: true);
      }
    },
  );

  test('a late playback completion cannot pause a newer reply', () async {
    final dir = await Directory.systemTemp.createTemp('speech-player');
    final completing = Completer<void>();
    final output = _Output()..firstPlay = completing;
    final player = DeviceSentencePlayer(
      output: output,
      temporary: () async => dir,
    );
    final old = player.play(Uint8List.fromList([1]));
    try {
      await _until(() => output.plays == 1);
      await player.stop();
      await player.play(Uint8List.fromList([2]));
      completing.complete();
      await old;
      expect(output.plays, 2);
      expect(output.pauses, 1);
    } finally {
      if (!completing.isCompleted) completing.complete();
      await old;
      await player.dispose();
      await dir.delete(recursive: true);
    }
  });

  test(
    'failed audio keeps only the heard prefix and blocks late sentences until reset',
    () async {
      final player = FakePlayer();
      final queue = SpeechQueue(player);
      addTearDown(queue.dispose);
      final errors = <String>[];
      queue.onError = errors.add;
      queue.add(_sentence(0));
      await queue.idle;
      expect(queue.heard, 1);
      player.playError = Exception('Decoder failed');
      queue.add(_sentence(1));
      queue.add(_sentence(2));
      await queue.idle;
      expect(queue.heard, 1);
      expect(queue.error, SpeechQueue.playbackError);
      expect(queue.playing.value, isFalse);
      expect(errors, [SpeechQueue.playbackError]);
      queue.add(_sentence(3));
      expect(player.played.length, 2);
      player.playError = null;
      await queue.stop();
      queue.add(_sentence(4));
      await queue.idle;
      expect(queue.error, isNull);
      expect(queue.heard, 1);
    },
  );

  test(
    'stop failures are visible and a successful stop allows retry',
    () async {
      final player = FakePlayer()..stopError = Exception('Output unavailable');
      final queue = SpeechQueue(player);
      addTearDown(queue.dispose);
      await queue.stop();
      expect(queue.error, SpeechQueue.playbackError);
      queue.add(_sentence(0));
      expect(player.played, isEmpty);
      player.stopError = null;
      await queue.stop();
      queue.add(_sentence(1));
      await queue.idle;
      expect(queue.heard, 1);
      expect(queue.error, isNull);
    },
  );
}
