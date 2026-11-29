# Android contextual-phrase transport patch

These runtime files come from the `speech_to_text` 7.6.0-beta.4 pub.dev archive:

- `android/build.gradle`
- `android/src/main/AndroidManifest.xml`
- `android/src/main/kotlin/com/csdcorp/speech_to_text/SpeechToTextPlugin.kt`
- `LICENSE`

Upstream: https://pub.dev/packages/speech_to_text/versions/7.6.0-beta.4

Archive SHA-256 recorded by pub:
`40f351250864993d93519960d601eb1b1bf20305c5def4666012e0c9d5849435`.

The sole runtime change uses `putStringArrayListExtra` with an `ArrayList` for
`RecognizerIntent.EXTRA_BIASING_STRINGS`, replacing upstream's `String[]`.
On the tested Android 15 service, the upstream payload produced a Bundle type
warning and `No valid strings passed to EXTRA_BIASING_STRINGS; ignoring it`.
Trailing whitespace and final newlines are normalized; no other runtime logic
differs from the upstream files.

`android/settings.gradle.kts` redirects only the Android plugin project to this
directory and checks that the locked package version still matches. Dart and
other platforms continue to use the pinned published package. Before upgrading,
review/remove this override and repeat the paired on-device recognition check.

The upstream BSD-3-Clause license is retained in `LICENSE` and is also included
by Flutter's normal license collection for the published dependency.
