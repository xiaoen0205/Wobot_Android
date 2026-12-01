# Android development on Windows

This fork starts from the upstream Flutter app and reuses the existing backend.
Android Google sign-in, text chat, offline recognition and Avatar voice replies
have been verified on a physical phone. Development uses the existing backend;
no local database, Cloud Run deployment or provider API key is needed.

## Repository and tools

- `origin` is your fork; `upstream` is the original repository. Start each feature
  from the updated `main` and open pull requests against your own fork's `main`.
- Keep Flutter at **3.44.6**, matching CI and Dart 3.12.2. Run
  `flutter pub get --enforce-lockfile` from `app/`; do not upgrade dependencies as
  part of setup.
- Install Android Studio, Android SDK 36 and its command-line/platform tools, and
  use Android Studio's bundled JDK. CI uses its preinstalled JDK 17.
- Run `flutter doctor -v` and `flutter doctor --android-licenses`. Use a Google
  Play-enabled emulator or an Android phone with Google Play services.
- Kotlin incremental compilation is disabled because a Windows pub cache and
  checkout on different drives otherwise fail while writing incremental caches.
- The backend deploy workflow is restricted to the upstream repository. This
  fork must not be given the upstream deployment credentials.

Git's Credential Manager handles push authentication. GitHub CLI may also use a
browser login with `gh auth login --hostname github.com --git-protocol https --web`;
verify that its active account is your fork's owner before using it.

To bring in upstream fixes later, first commit your work, then run from the root:

```powershell
git fetch upstream
git switch main
git pull --ff-only origin main
git switch -c chore/sync-upstream
git merge upstream/main
```

This is a deliberate merge, not an automatic replacement of Android changes.

## Package an Android test build

`pubspec.yaml` is the source of the version and build number. Increase the build
number for each build handed to a tester, keeping it greater than the installed
build. Flutter maps these to Android's `versionName` and `versionCode`
([Flutter versioning](https://docs.flutter.dev/deployment/android#update-the-apps-version-number)).
Settings shows **App version** from the installed Android package, so it also
reflects explicit Flutter build overrides. Debug packages are labeled
**Development**. This display requires no account or backend request.

After configuring the existing dedicated debug key and real Firebase/API details,
run from `app/` in PowerShell:

```powershell
.\tool\build_android_test.ps1 -ValidateOnly
.\tool\build_android_test.ps1
```

The command checks configuration without printing its values, builds a debug APK,
and writes these files under the ignored `.local/builds/` directory:

- An APK named with its version, build number, source revision and UTC timestamp.
- JSON recording those build details and the APK's SHA-256, without backend URLs,
  account emails or Firebase identifiers.
- A `.sha256` checksum file for checking the APK after copying it.

Uncommitted source changes are labeled `dirty` in the filename and JSON. The
command does not install, publish or change signing keys. To update a connected
test phone while retaining its data, use the same signing key and run:

```powershell
adb -s <ANDROID_DEVICE_ID> install -r <TEST_APK_PATH>
```

Keep the APK in the private testing handoff: it contains the compiled environment
configuration. CI still builds with placeholder Firebase data and no backend URL;
its build is a compilation check, not an authenticated test APK. Release signing
and Play distribution require a separate setup.

## Information needed from the backend owner

Ask the owner for these together:

1. The HTTPS API base URL, with no route appended.
2. The Firebase **Project ID** used by the API. A numeric Google Cloud project
   number is not the Project ID.
3. An Android app registration in that same Firebase project, using exactly
   `com.xiaoen0205.wobot`.
4. The development signing certificate's SHA-1 and SHA-256 registered on that app.
5. Google sign-in enabled, and the downloaded Android `google-services.json`
   containing a web OAuth client (`client_type: 3`).
6. Your verified Google login email added to the backend's `app.allowed_emails`.

The API accepts this project's Firebase ID tokens, not tokens from an unrelated
Firebase project. `/health` is public and proves only that the service is alive;
it does not prove authentication or chat access.

Use a dedicated debug key for this checkout when the machine-wide default key
was already registered with the same package in a different Firebase project.
Google requires each package and SHA-1 pair to be unique across projects; using
another signing key avoids deleting the older project's OAuth client.

From the repository root, create the key once (never overwrite an existing key):

```powershell
New-Item -ItemType Directory -Path .local -Force
& "$env:JAVA_HOME\bin\keytool.exe" -genkeypair `
  -keystore .local/android-debug.keystore -storepass android -keypass android `
  -alias androiddebugkey -keyalg RSA -keysize 2048 -validity 10000 `
  -dname "CN=Android Debug,O=Android,C=TW"
```

Gradle automatically uses this file for debug signing when present; otherwise it
uses the machine-wide default debug key. CI uses that default key with fake Firebase
configuration. The `android` password is the standard debug-only password; this
keystore must never be used for a published release.

From the repository root, get its fingerprints without sharing the key itself:

```powershell
& "$env:JAVA_HOME\bin\keytool.exe" -list -v -alias androiddebugkey `
  -keystore .local/android-debug.keystore `
  -storepass android -keypass android
```

If `JAVA_HOME` is unset, use the full path to Android Studio's `jbr/bin/keytool.exe`.
Back up the dedicated key securely so Firebase registration remains stable across
development sessions. If you change keys, the owner must register the new SHA.
A build signed with a different key cannot update an installed build of the same
package: use a fresh emulator or remove only your disposable smoke-test install.

## Configure Firebase

Install the Firebase CLI and FlutterFire CLI:

```powershell
npm install -g firebase-tools
dart pub global activate flutterfire_cli
firebase login
```

Add the npm global bin directory and Dart's pub-cache `bin` directory to PATH if
the commands are not found. The signed-in Firebase account needs access to the
owner's project. If it does not have access, ask the owner to provide the Android
client configuration; do not request a service-account key.

From `app/`, after the owner has registered the signing fingerprints:

```powershell
flutterfire configure --project=<PROJECT_ID> --platforms=android --android-package-name=com.xiaoen0205.wobot
```

Check that `android/app/google-services.json` and `lib/firebase_options.dart` name
the owner's project and the correct Android app. The Google Services Gradle plugin
reads the web OAuth client from the JSON; do not pass an iOS client ID on Android.
Both configuration files are gitignored. Keep any iOS Firebase configuration when
configuring additional platforms in the future.

## Configure and run the app

Create `.local/android.json` at the repository root, using a real URL locally:

```json
{
  "API_BASE_URL": "<API URL>"
}
```

`.local/` is ignored by Git. The backend URL is compiled into the APK, so rebuild
after changing it. Keep the real URL and Firebase configuration out of public
commits, following this repository's convention.

From `app/`:

```powershell
flutter devices
flutter run -d <ANDROID_DEVICE_ID> --dart-define-from-file=../.local/android.json
```

Use `flutter emulators` to list emulators and `flutter emulators --launch <ID>` to
start one. Do not reuse a different project's Firebase configuration.

## Checks without owner configuration

On a fresh checkout, `dart run tool/prepare_ci.dart` from `app/` creates clearly
marked fake Firebase configuration. It refuses to overwrite either existing file.
These files let checks and an APK build run; they cannot sign in. Do not use the
result as proof of integration with the real backend.

```powershell
flutter pub get --enforce-lockfile
dart run tool/prepare_ci.dart
flutter analyze
flutter test
flutter build apk --debug
```

Before generating real configuration, remove only these two files **after
confirming they still contain `wobot-ci-placeholder`**:
`lib/firebase_options.dart` and `android/app/google-services.json`. Then configure
the real project. Never replace real configuration with the placeholders.

App CI runs formatting, analysis, tests and the Android debug build using the fake
configuration. It cannot verify Google sign-in or the backend. Its APK has no API
URL. Android uses its own CameraX/MediaPipe plugin for the shared face channel;
it does not invoke the iOS Vision implementation.

On Windows, use `flutter test --concurrency=1` if the existing voice setup tests
race while removing temporary files in parallel. CI runs the suite on Linux.
App CI can also be started manually from the fork's Actions page.

## Text-chat acceptance

### Optional signed-in integration test

The opt-in test in `app/integration_test/live_chat_test.dart` exercises the real
Android app and backend. It uses the Firebase SDK's existing signed-in session;
sign in manually in the normal app first, using the same package and debug key.
It never automates Google authentication or exports an ID token.

Add `LIVE_TEST_EMAIL` to the ignored `.local/android.json`, alongside `API_BASE_URL`:

```json
{
  "API_BASE_URL": "<API URL>",
  "LIVE_TEST_EMAIL": "<TEST_EMAIL>"
}
```

From `app/`, run against the owner's configured backend and a signed-in device:

```powershell
.\tool\test_live_chat.ps1 -DeviceId <ANDROID_DEVICE_ID>
```

The Windows helper always preserves the installed app. The equivalent direct
command, also suitable for other development platforms, is:

```powershell
flutter test integration_test/live_chat_test.dart -d <ANDROID_DEVICE_ID> `
  --no-uninstall `
  --dart-define-from-file=../.local/android.json `
  --dart-define=RUN_LIVE_CHAT_TESTS=true --reporter expanded
```

This makes real model requests. It checks English and Chinese replies, a title,
stopping after the first streamed text, the server's saved partial reply, retry
without duplicating the turn, history reopening and deletion. It creates its own
conversation, removes that conversation in cleanup, and leaves existing chats
alone. Without `RUN_LIVE_CHAT_TESTS=true`, the test is skipped. Standard CI uses
fake configuration and does not run this live test.

Keep `--no-uninstall`: Flutter otherwise removes the test app after the run and
clears its local sign-in state. The test replaces the native keyboard channel
with Flutter's test input while entering text; check native keyboard behavior
separately on a device.

After the test, launch the normal app again with the run command above to replace
the test runner build. A process restart and any native sign-in prompts still need
their separate device checks.

### Device checklist

Use your own test account and test conversations against the owner's service:

- Sign in, sign out, and cancel sign-in without getting stuck.
- Verify account access and opening the conversation list.
- Send Chinese and English messages; replies appear incrementally.
- Stop a reply, retain the shown text, and retry stopped or failed replies.
- Create, reopen and delete test conversations; check titles and history after
  restarting the app.
- Lose the network and restore it; confirm the app reports the error and recovers.
- Confirm unauthorized accounts remain refused; never bypass the allowlist.

An HTTP 401 usually means token/project validation failed; a 403 with
`ACCOUNT_NOT_ALLOWED` means the verified email is not allowed. Check the Firebase
project, package name, signing SHA and web OAuth client if Google sign-in fails.

### Speech input and microphone permission

In a debug build, open **Settings > Developer > Voice lab**. Select `zh-TW` or
`en-US`, tap the microphone, and allow microphone access when Android asks. Speech
input also uses the same engine in Avatar mode; the lab needs no avatar or voice
generation and sends no recognized text to the backend.

Android speech input requires Android 12 or newer and an available on-device
recognition service. The app checks this before requesting access and again before
listening. The plugin otherwise permits a default-recognizer fallback; Wobot blocks
that path to preserve local speech recognition. Text chat remains available on
unsupported devices. A service can exist without a model for the selected language:
download its offline model if offered in the phone's speech-service settings, or
try another language or phone. Device/OEM language support varies; an available
recognizer does not imply support for either lab language.

On Android 13+, Wobot queries installed, pending and downloadable on-device
languages before recording. It maps `zh-TW` to the equivalent Traditional Mandarin
tag `cmn-Hant-TW` only when the service reports that tag; recording and model
downloads then use the same resolved tag. This does not substitute a Simplified
Chinese model. Services without a support-query implementation retain the
on-device recognizer's normal error handling.

An unsupported language and a missing model have separate messages. On Android 13
or newer, a missing model offers **Download offline model** in Voice lab and Avatar
mode. It requests the selected language from the on-device service; Android 14+
reports readiness, scheduling or failure when the service supports download events.
A scheduled/requested download is not reported as ready. Keep the device online
and retry after completion. The service may require its own download confirmation;
this flow records no speech and has no cloud-recognition fallback.

Only microphone permission is requested for speech input; Bluetooth microphone
support is disabled for this milestone. A denial shows **Open Settings**, which
opens Wobot's Android app settings. Allow microphone access, return to the app, and
tap again. No microphone request occurs at sign-in or during text chat. Recording
stops when the app is hidden. Recognition errors never submit partial questions in
Avatar mode.

#### Vocabulary hints

The shared recognizer supplies a small public vocabulary from the existing speech
evaluation script (for example, GRC, WhizPad and WhizToys). These hints affect the
recognizer's request; the app keeps the returned words unchanged.

This uses the exactly pinned `speech_to_text` 7.6.0-beta.4 prerelease, whose native
Android implementation forwards `contextualPhrases` on Android 13+. The 7.5.0 native
implementation does not support them. A version-checked Android-only runtime patch
under `android/vendor/speech_to_text` sends bias phrases as `ArrayList<String>`;
the upstream beta sends a `String[]`, which the tested Google service rejected and
ignored. Dart and other platforms still use the published package. Review this
override before any dependency upgrade. Earlier Android versions ignore hints, and
recognition services may choose not to use them. iOS uses its contextual strings;
an iOS build still requires separate macOS validation.

In **Voice lab**, toggle **Vocabulary hints** to compare the same phrase with hints
on and off. **Read the script** retains separate readings and CER totals for each
mode. **Copy results** includes a `vocabulary_hints` column and exports both modes,
so a measured improvement can be distinguished from a device ignoring the hints.
Include ordinary sentences as well as names when evaluating recognition quality.

#### Emulator microphone

Android's microphone permission and the emulator's host microphone access are
separate. Before a spoken test, open the emulator's **Extended Controls >
Microphone** page and enable **Enable Host Microphone Access** (called **Virtual
microphone uses host audio input** in some versions). Without it the recognizer
can listen successfully but receives no voice. The person using the computer
must enable this privacy setting and handle any host OS permission request.
See the [Android Emulator controls reference](https://developer.android.com/studio/run/emulator-extended-controls).

Press `F1` in a standalone emulator to open Extended Controls, then select
**Microphone**. Download an available offline language model before speaking.
If a restored emulator's recognizer fails before starting after a model download,
restart the Wobot app and retry; keep app data and the existing sign-in intact.

Run the read-only native capability smoke test on a connected Android device:

```powershell
flutter test integration_test/android_voice_test.dart -d <ANDROID_DEVICE_ID> `
  --no-uninstall --dart-define-from-file=../.local/android.json
```

This checks native channels and, on unsupported devices, the real lab's guidance
without granting permission or recording audio. Reinstall the normal debug APK
afterward with `adb install -r` to preserve sign-in.

After manually granting microphone permission and downloading the selected model,
the opt-in session test briefly opens the real microphone and checks three
cancel/restart cycles without backend requests, saved audio or exported text:

```powershell
flutter test integration_test/android_speech_session_test.dart -d <ANDROID_DEVICE_ID> `
  --no-uninstall --dart-define-from-file=../.local/android.json `
  --dart-define=RUN_LIVE_SPEECH_TESTS=true
```

Keep the phone unlocked and connected. It defaults to `zh-TW`; override
`LIVE_SPEECH_LOCALE` for a different installed model. Restore the normal APK after
the integration runner finishes, preserving app data with `adb install -r`.

The following still require a person on a suitable physical Android phone:

- Deny microphone permission; verify **Open Settings**, allow access, then retry.
- Speak two consecutive questions in both supported languages and check their text.
- Stop manually, wait for silence, and leave the app while listening.
- With downloaded models, repeat in airplane mode to verify offline recognition.
- Disable system microphone access and check the error/recovery message.

#### Avatar voice replies

With an active voice and avatar, open Avatar mode from the chat toolbar, reveal
its controls, and ask a short spoken question. Confirm recognition, readable text,
audible playback and the avatar image. Ask another question while a reply is
playing to interrupt only its audio; the earlier text should still finish.

On Android, an automatically ended recording shows the recognized question for
review instead of sending it immediately: the system recognizer can finalize
during a short breath, even while the speaker intends to continue. Choose
**Continue speaking** to append another recording, **Send question** to submit,
or **Discard question** to start over. Leaving Avatar mode discards an unsent
question. Tapping **Send** while recording still submits that question directly.
This confirmation does not extend the native recognizer's recording window.

Playback and synthesis failures show a message while retaining the transcript.
Only sentences played to completion count as heard. Later audio for the failed
reply is discarded until the next question. Microphone initialization ignores
duplicate taps, and leaving during audio preparation prevents a late recording.

The opt-in live playback test uses the existing signed-in account and active
voice. It supplies and confirms two scripted transcripts, requests real backend speech, plays
the returned audio through the phone, checks saved text, and deletes only its own
new conversation. It does not record microphone audio or generate voice/avatar
assets; spoken recognition and the visible avatar still require manual checks.

```powershell
flutter test integration_test/live_avatar_chat_test.dart -d <ANDROID_DEVICE_ID> `
  --no-uninstall --dart-define-from-file=../.local/android.json `
  --dart-define=RUN_LIVE_AVATAR_TESTS=true
```

Set `LIVE_TEST_EMAIL` in the ignored local configuration. Keep the phone unlocked,
with media volume audible. Restore the normal debug APK with `adb install -r`
after the integration test so the runner is replaced without clearing sign-in.

Avatar generation, release signing and
Play distribution are later milestones. The release build no longer falls back to
the debug signing key. iOS changes require a separate macOS/Xcode verification.

## Android face tracking and the robot

The Android implementation reuses the earlier GRChat project's CameraX/MediaPipe
Face Landmarker pipeline. Geometry is supplied to Wobot's existing `GazeTracker`,
which composes gaze with conversation gestures and sends bounded `L` commands.
The stage-3 Pico W firmware already supports this wire format; no firmware change
or flash is required. The package includes a generic offline model, not personal
images or recordings. Camera frames are neither saved nor sent to the backend.

On Android 12+, Wobot requests **Nearby devices** when connecting, with
`BLUETOOTH_SCAN` declared `neverForLocation` and `BLUETOOTH_CONNECT`. Android
11 and below require the legacy Bluetooth/location permissions. Camera is requested
only when tracking starts after a connection. See
[Android Bluetooth permissions](https://developer.android.com/develop/connectivity/bluetooth/bt-permissions).

Physical acceptance, with the phone connected to the computer:

1. Power on the Pico W without the phone mounted, as `firmware/README.md` directs;
   let it attach at neutral before mounting the phone. Retain the measured limits.
2. In **Settings > Developer > Robot lab**, choose **Connect** and personally
   answer the Nearby devices prompt. Confirm the `Wobot-Robot-*` connection.
3. Turn on **Watch the front camera** and personally answer the Camera prompt.
   Confirm face bounds, frame rate and latency. Without a connected robot this
   switch is disabled.
4. Turn on **Turn the robot toward the face**, then move a little left/right and
   up/down inside the safe range. Confirm the direction on the actual rig. Gaze
   uses `L`, not repeated `M` moves; the two command layers remain independent.
5. Cover the camera: after five seconds without a face it should look ahead. Turn
   tracking off: `L 0 0` is sent. Disconnect or background the app: the camera
   stops and `X` returns the head to neutral; lease expiry also covers lost links.
6. Retry the camera after a denial, restart tracking, and verify it resumes without
   reconnecting unnecessarily. Robot lab does not resume camera/motion by itself
   after returning from the background.
7. In Avatar mode, the remembered robot connects and face tracking starts alongside
   speech input and playback. Ask a question and confirm both voice and tracking.
   A camera error appears on the robot button; tap it to see the reason and retry.

Face recognition here means finding a face's location, not identifying a person.
Computed firmware status is a commanded pose, not physical position feedback.
Hardware direction, range and coexistence with speech require physical testing;
unit tests alone cannot establish those results.
