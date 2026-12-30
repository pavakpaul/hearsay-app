# Working on Hearsay for Android

A Flutter app that reads text aloud with Kokoro, on the phone. `README.md` has the build steps, the release steps and a table of what each file does. This file has what you can't easily see from the code.

## Goals

- Android first. Keep the Dart code portable, so that others can do iOS and Linux.
- The GPU is there to save battery, not for speed. The CPU has to work without it.
- No Google account or Play services. Dependencies need a license that fits GPL-3.0, and our own code stays MIT.
- Text never leaves the phone. Only opening a shared link and downloading models use the network.

## Before you commit

Run `flutter analyze` and `flutter test`. The tests only cover plain functions, so try changes to playback, sharing or the GPU on a real phone. Speech made on an emulator says nothing about speed or battery.

Add changes that people will notice to `CHANGELOG.md`, under the next version.

## Things that are easy to break

- **`sherpa_onnx` stays on 1.13.8.** 2.x drops eSpeak NG and skips words it doesn't know.
- **The GPU library is our own build** of ONNX Runtime with two patches in `tool/onnxruntime`. They keep the GPU queue short and its priority low. Without them, the whole phone stutters while speech is made.
- **`libonnxruntime.so` is a small adapter** (`android/app/src/main/cpp/runtime.cc`), which stands in for ONNX Runtime and loads the GPU library. Without the GPU library, the app is built for the CPU only.
- **The GPU model is not a plain fp16 export.** Some steps overflow or give wrong sound on the GPU. See `tool/gpu-model`.
- **The CPU speaks first.** The GPU is slower, so it only takes over once enough speech is ready (`_enoughForGpu` in `lib/player.dart`). At high playback speeds the CPU does most of the work.
- **Parts of the text are made ahead, up to a limit,** so that a long page doesn't heat the phone. `lib/pace.dart` decides when speech can start without a pause later.
- **Interruptions are handled in `lib/player.dart`,** not by `just_audio`. During a call the app tells Android that it still plays, because Android may refuse to let it start again from the background. A real pause gives up the foreground service and the wake lock.
- **The app needs its foreground service** to go on with the screen off, and `SelectionActivity` has to stay invisible, so that people stay in the app they were in.
- **A recording can play while an audio file is being made.** `Reader` has one run for reading or making, and a separate `_recording`. The player belongs to the recording if there is one. When it is paused, Android is still told that something plays, or it could put the app to sleep before the file is ready.

## Testing on a phone

- An Adreno 610 has no 16-bit storage, so "Save battery" is hidden there. `hearsay_gpu_supported` in `runtime.cc` asks for the same features as Dawn. Don't ask for more: an Adreno 830 lacks `uniformAndStorageBuffer16BitAccess`, and works.
- An app signed on your computer can't update one from GitHub, or the other way round. Uninstalling also removes the downloaded models.
- Xiaomi's Android lets media apps play at the same time and doesn't tell them. To test an interruption, use sound of another kind, such as a call.
- Some phones only brighten a dimmed screen on the first tap. A tap from `adb` that seems to be ignored may be that.

## Releases

- A tag publishes to everyone, so only push one when the owner asks. The version in `pubspec.yaml` and the heading in `CHANGELOG.md` have to match it.
- Push each tag on its own, after `main`. Tags pushed together with new workflows didn't start them.
- Never put the signing key or its password in the repository, a log or a chat. They are only in the secrets of the repository's `release` environment and with the owner.
