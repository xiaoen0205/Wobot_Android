import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:wobot_faces/wobot_faces.dart';

import 'director.dart';
import 'link.dart';
import 'pose_model.dart';
import 'protocol.dart';
import 'tracker.dart';

/// The robot in Avatar mode (spec 26): found and connected by itself when the mode
/// opens, sent back to neutral and let go when it closes or leaves sight, moving as
/// Avatar mode goes, and keeping the phone turned toward the user. Avatar mode works
/// the same without one (AC-AVA-05): nothing here waits on the robot, and while none
/// is connected its commands go nowhere and the camera is off.
class Robot {
  Robot(this.link, {Director? director, this.faces})
    : director = director ?? Director(link.send) {
    tracker = GazeTracker(
      send: link.send,
      centre: this.director.model,
      look: LookModel(DateTime.now),
    );
    link.onConnected = _connected;
    link.status.addListener(_followStatus);
    this.director.holding.addListener(_hold);
  }

  /// The phone's own Bluetooth, the robot it remembers, and its front camera.
  factory Robot.onPhone() => Robot(
    RobotLink(UniversalBleTransport(), PhoneRobotMemory()),
    faces: phoneFaceSource(),
  );

  final RobotLink link;
  final Director director;

  /// Where faces come from; none, and the robot does not follow the user.
  final FaceSource? faces;
  late final GazeTracker tracker;

  /// Why the user is not followed, when the camera cannot be used.
  final camera = ValueNotifier<String?>(null);

  StreamSubscription<FaceFrame>? _watching;
  Future<void> _cameraClosed = Future.value();
  int _cameraGeneration = 0;
  bool _startingCamera = false;

  ValueListenable<RobotStatus> get status => link.status;

  Future<void> open() => link.open();

  /// Looks again, after a tap on the robot's status.
  Future<void> retry() async {
    if (link.connected) {
      await _watch();
    } else {
      await link.retry();
    }
  }

  /// The user speaks.
  void listening() => director.listening();

  /// The reply is awaited.
  void waiting() => director.waiting();

  /// A sentence starts to be heard.
  void speaking(Spoken line) => director.speaking(line);

  /// The reply was heard to its end.
  void rested() => director.rested();

  /// Nothing goes on, after a failure when [error].
  void idle({bool error = false}) => director.idle(error: error);

  /// Out of sight, or leaving Avatar mode.
  Future<void> pause() {
    _unwatch();
    director.stop();
    return link.close();
  }

  Future<void> dispose() async {
    _unwatch();
    link.status.removeListener(_followStatus);
    director.holding.removeListener(_hold);
    director.dispose();
    camera.dispose();
    await link.close();
    link.dispose();
  }

  /// Just attached at neutral: greet, and start watching for the user.
  void _connected() {
    director.connected();
    tracker.reset();
    unawaited(_watch());
  }

  /// The camera is on only while a robot is there to turn.
  void _followStatus() {
    if (!link.status.value.connected) _unwatch();
  }

  void _hold() => tracker.hold = director.holding.value;

  Future<void> _watch() async {
    final source = faces;
    if (source == null || _watching != null || _startingCamera) return;
    final generation = ++_cameraGeneration;
    _startingCamera = true;
    await _cameraClosed;
    if (generation != _cameraGeneration || !link.connected) return;
    _startingCamera = false;
    camera.value = null;
    _watching = source.frames().listen(
      (frame) {
        if (generation == _cameraGeneration && link.connected) {
          tracker.see(frame);
        }
      },
      onError: (Object error) {
        if (generation != _cameraGeneration) return;
        camera.value = error is PlatformException ? error.message : '$error';
        _unwatch();
        link.send(const LookAt(0, 0));
      },
    );
  }

  void _unwatch() {
    _cameraGeneration++;
    _startingCamera = false;
    _cameraClosed = _watching?.cancel() ?? _cameraClosed;
    _watching = null;
  }
}
