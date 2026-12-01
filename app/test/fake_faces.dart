import 'dart:async';

import 'package:wobot_faces/wobot_faces.dart';

class FakeFaces implements FaceSource {
  StreamController<FaceFrame>? controller;
  Completer<void>? closing;
  int opened = 0;

  bool get watched => controller?.hasListener == true;

  @override
  Stream<FaceFrame> frames() {
    opened++;
    return (controller = StreamController<FaceFrame>(
      onCancel: () async => await closing?.future,
    )).stream;
  }
}
