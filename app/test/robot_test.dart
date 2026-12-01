import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wobot/robot/link.dart';
import 'package:wobot/robot/robot.dart';

import 'fake_robot.dart';
import 'fake_faces.dart';

void main() {
  late FakeBle ble;
  late FakeFaces faces;
  late Robot robot;

  setUp(() {
    ble = FakeBle()
      ..inReach.add(const FoundRobot('near', 'Wobot-Robot-AAAA', -40));
    faces = FakeFaces();
    robot = Robot(
      RobotLink(
        ble,
        FakeMemory(),
        choose: const Duration(milliseconds: 10),
        search: const Duration(milliseconds: 50),
      ),
      faces: faces,
    );
  });

  tearDown(() => robot.dispose());

  test('the camera is on only while a robot is connected', () async {
    expect(faces.opened, 0);
    await robot.open();
    await until(() => faces.watched);
    expect(faces.watched, isTrue);

    await robot.pause();
    expect(faces.watched, isFalse);

    await robot.open();
    await until(() => faces.watched);
    expect(faces.opened, 2);
    ble.drop('near');
    await until(() => !faces.watched);
  });

  test('a refused camera is said, and the robot moves on without it', () async {
    await robot.open();
    await until(() => faces.watched);
    faces.controller!.addError(
      PlatformException(code: 'camera_denied', message: 'No camera.'),
    );
    await until(() => robot.camera.value == 'No camera.');
    expect(faces.watched, isFalse);
    expect(robot.status.value.connected, isTrue);
  });

  test('the director holds the gaze while it turns away on purpose', () async {
    await robot.open();
    robot.waiting();
    expect(robot.tracker.hold, isTrue);
    robot.idle();
    expect(robot.tracker.hold, isFalse);
  });

  test('a new camera waits for the previous native cancellation', () async {
    await robot.open();
    await until(() => faces.watched);
    final closing = faces.closing = Completer<void>();
    try {
      await robot.pause();
      await robot.open();
      expect(faces.opened, 1);
      closing.complete();
      await until(() => faces.opened == 2);
      expect(faces.watched, isTrue);
    } finally {
      if (!closing.isCompleted) closing.complete();
    }
  });

  test(
    'a camera failure looks ahead and can retry without disconnecting',
    () async {
      await robot.open();
      await until(() => faces.watched);
      faces.controller!.addError(
        PlatformException(code: 'camera_denied', message: 'Camera denied.'),
      );
      await until(() => robot.camera.value != null);
      await until(() => ble.written.contains('L 0 0'));
      await robot.retry();
      expect(faces.opened, 2);
      expect(faces.watched, isTrue);
      expect(robot.camera.value, isNull);
      expect(robot.status.value.connected, isTrue);
    },
  );
}
