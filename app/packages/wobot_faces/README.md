# wobot_faces

Faces seen by the phone's front camera, for the robot to turn toward. A plugin of
the app's workspace (`app/pubspec.yaml`), not published.

- **iOS**: Apple's Vision finds the faces (`VNDetectFaceRectanglesRequest`), at most
  12 frames a second from the front camera at 640×480. Frames stay in memory in
  `WobotFacesPlugin.swift`; only the boxes reach Dart. The camera adds no audio input
  and leaves the audio session alone, so speech recognition and playback go on.
- **Android**: CameraX 1.6.2 and MediaPipe Face Landmarker 1.0.0, adapting the
  previous GRChat project's front-camera pipeline. The unmodified Float16 v1 model
  is bundled, with its checksum and provenance in `android/src/main/assets/NOTICE.md`.
  CPU video inference runs on one worker, at most 12 frames/s, while CameraX keeps
  only the latest frame. Rotation and selfie mirroring are applied before inference;
  field of view accounts for sensor, aspect ratio, crop and rotation. Only bounds
  and timing reach Dart, with no recording, image upload or audio input.

The Android plugin requests Camera only when subscribed, releases its own CameraX
use case on cancellation or backgrounding, and invalidates old callbacks before
restarting. It does not unbind cameras owned by another component. The normal app
subscribes only while the robot is connected; Robot lab also requires a connection.
Camera refusal leaves Bluetooth and conversation available, with an explicit retry.

Each event is a map: `faces`, a list of `[x, y, width, height]` from 0 to 1 with the
origin top left, mirrored as a selfie, upright in portrait; `age_ms`, how old the
frame is; `detect_ms`, how long the detection took; `hfov` and `vfov`, the picture's
field of view in degrees. Errors are `camera_denied`, `no_camera` and `camera_failed`.

Tracking, gesture composition and BLE writes stay in the app's Dart controller:
`GazeTracker` sends `L` offsets alongside `M`/`O` gestures, bounded by the existing
firmware limits. The Android detector does not send motor commands itself.
