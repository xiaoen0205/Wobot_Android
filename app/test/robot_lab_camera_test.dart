import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wobot/pages/robot_lab_page.dart';
import 'package:wobot/robot/link.dart';

import 'fake_faces.dart';
import 'fake_robot.dart';

void main() {
  late FakeBle ble;
  late FakeFaces faces;
  late RobotLink link;

  Future<void> show(WidgetTester tester) async {
    ble = FakeBle()
      ..inReach.add(const FoundRobot('near', 'Wobot-Robot-AAAA', -40));
    faces = FakeFaces();
    link = RobotLink(
      ble,
      FakeMemory(),
      choose: const Duration(milliseconds: 10),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: RobotLabPage(link: link, faces: faces),
      ),
    );
    final opening = link.open();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    await opening;
    await tester.pump();
    final camera = find.widgetWithText(
      SwitchListTile,
      'Watch the front camera',
    );
    await tester.scrollUntilVisible(
      camera,
      400,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(camera);
    await tester.pump();
    expect(faces.watched, isTrue);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('losing the robot stops the lab camera and disables following', (
    tester,
  ) async {
    await show(tester);
    ble.drop('near');
    await tester.pump();
    await tester.pump();
    expect(faces.watched, isFalse);
    final turn = find.widgetWithText(
      SwitchListTile,
      'Turn the robot toward the face',
    );
    expect(tester.widget<SwitchListTile>(turn).onChanged, isNull);
    await close(tester);
  });

  testWidgets('leaving sight closes the camera and sends the firmware stop', (
    tester,
  ) async {
    await show(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump();
    await tester.pump();
    expect(faces.watched, isFalse);
    expect(link.connected, isFalse);
    expect(ble.written, contains('X'));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(faces.watched, isFalse);
    await close(tester);
  });

  testWidgets(
    'camera denial keeps Bluetooth connected and allows a camera retry',
    (tester) async {
      await show(tester);
      faces.controller!.addError(
        PlatformException(code: 'camera_denied', message: 'Camera denied.'),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('Camera denied.'), findsOneWidget);
      expect(link.connected, isTrue);
      expect(faces.watched, isFalse);
      expect(ble.written, contains('L 0 0'));
      await tester.tap(
        find.widgetWithText(SwitchListTile, 'Watch the front camera'),
      );
      await tester.pump();
      expect(faces.opened, 2);
      expect(faces.watched, isTrue);
      await close(tester);
    },
  );
}
