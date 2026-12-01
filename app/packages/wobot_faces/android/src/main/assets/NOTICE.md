# Face Landmarker model

`wobot_face_landmarker.task` is the unmodified MediaPipe Face Landmarker Float16
v1 bundle, reused from the earlier GRChat face tracker. It is a generic model,
not a photo, recording or user-specific biometric template.

- Official download: https://storage.googleapis.com/mediapipe-models/face_landmarker/face_landmarker/float16/1/face_landmarker.task
- SHA-256: `64184e229b263107bc2b804c6625db1341ff2bb731874b0bcc2fe6544e0bc9ff`
- Size: 3,758,596 bytes.
- Model card linked by Google's documentation: https://huggingface.co/litert-community/MediaPipe-FaceLandmarker
- License: Apache-2.0. The license is retained at `android/LICENSE.mediapipe`.

The CameraX/MediaPipe pipeline adapts the earlier project's front-camera rotation,
selfie mirroring and landmark bounds to Wobot's `wobot/faces` contract. Tracking
commands, smoothing and robot motion composition remain in Wobot's Dart controller.
