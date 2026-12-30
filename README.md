# Hearsay for Android

**Private text to speech.** Hearsay reads web pages, posts and any text aloud with a natural voice, [Kokoro](https://github.com/hexgrad/kokoro), that runs on your phone. What you listen to is not sent to a speech service. The companion of the [Hearsay browser extension](https://github.com/pavakpaul/hearsay).

**This is an early version.** It has only been tested on a Xiaomi 15 Ultra and an Honor tablet.

## Privacy

- **Speech is made on your phone.** Your text is not sent anywhere to be read.
- **No account, no ads, and no analytics** in Hearsay.
- **It works offline** for text, once the voice is downloaded.
- **Few permissions.** It can't see your files, contacts, location or microphone.
- **Open source**, so you can check all of this.

Hearsay uses the internet for two things:

- **The voice** is downloaded once from GitHub.
- **Links you open** load from their website, as in a browser. That site sees your visit, and may have its own ads and trackers. Hearsay keeps its cookies, so that you stay logged in. To remove them, clear the app's storage in Android's settings. That removes the voice too.

## Install

Download the `.apk` file from the [latest release](https://github.com/pavakpaul/hearsay-app/releases/latest) and open it on your phone. It needs Android 9 or later and a 64-bit ARM processor. [Obtainium](https://github.com/ImranR98/Obtainium) can keep it up to date.

## Use

- **Share** a Reddit post, a comment or another link with Hearsay. It opens the page, takes the main text and reads it.
- **Select text** in an app and choose **Read with Hearsay** from the selection menu. It starts in the background, so you stay in that app.
- **Paste** text or a link.

It reads **English** (US and UK), **Chinese**, **French**, **Hindi**, **Italian**, **Japanese**, **Brazilian Portuguese** and **Spanish**. Choose the language of the text under the voice settings; Hearsay doesn't detect it. English sounds best, as Kokoro learned from much less speech in the others.

**Save audio** makes a recording to listen to later (Android 10 or later). That suits long texts, above all on slower phones. The **library** at the top of the screen plays your recordings and remembers where you stopped, also while the next one is being made. Tap the star to mark a favorite, long press a recording to rename or delete it, or swipe it to the left to delete it. They are `.m4a` files in the Downloads folder, so other apps can play them too. After you reinstall Hearsay, the files are still there, but Android no longer shows them to the library.

Reading goes on with the screen off or in another app. Pause, skip, go back 5 seconds and stop on the lock screen or with headset buttons.

The voice model is downloaded once from GitHub: 349 MB for the full one, or 132 MB for the compact one. **Save battery** makes speech on the GPU, which used about 37% less battery than the CPU in our test. It needs another 163 MB, and the phone may stutter slightly. Hearsay only offers it if the GPU supports 16-bit storage in Vulkan.

## Build

Needs [Flutter](https://docs.flutter.dev/get-started/install) and the Android SDK.

```sh
tool/onnxruntime/fetch.sh # for the GPU; leave it out for an app that only uses the CPU
flutter build apk --release --target-platform android-arm64
```

The APK is `build/app/outputs/flutter-apk/app-release.apk`. It is signed with the debug key of the computer that built it.

## Develop

```sh
flutter analyze
flutter test
```

`tool/bench.dart` times Kokoro on a Linux computer.

### Release

1. Raise both numbers of `version` in `pubspec.yaml`, such as `0.2.0+2`. Android needs the second one to go up.
2. Describe the changes in `CHANGELOG.md`, under a heading with the first number. They go in the release notes.
3. Commit and push that to `main`. Then push a tag with the first number, such as `v0.2.0`.

GitHub then tests, builds, signs and publishes the app. The signing key is in the secrets of the repository's `release` environment, as `SIGNING_KEY` (the `.p12` file in base64) and `SIGNING_PASSWORD`. Keep them out of the repository's own secrets, which every workflow on every branch can read. The environment has to require the owner's approval, or only allow `v*` tags that nobody else can create. Don't lose it: Android only installs an update that has the same key.

The tags `gpu-model-*` and `gpu-runtime-*` publish what the GPU needs. See `tool/gpu-model` for the model. For the library, push a tag such as `gpu-runtime-2`, then put its name and the checksum from the log in `tool/onnxruntime/fetch.sh`.

| Path | Purpose |
| --- | --- |
| `lib/main.dart` | The screen |
| `lib/player.dart` | The queue, playback and lock screen controls |
| `lib/speech.dart` | Kokoro, in an isolate |
| `lib/voices.dart` | The languages and voices |
| `lib/japanese.dart` | Turning Japanese text into sounds |
| `lib/gpu.dart`, `android/app/src/main/cpp` | Running Kokoro on the GPU |
| `lib/model.dart` | Downloading and checking the voice model |
| `lib/reader.dart`, `assets/extract.js` | Taking the main text from a page |
| `lib/text.dart` | Splitting text into parts |
| `lib/library.dart`, `lib/recordings.dart` | The library, and the saved audio files |
| `lib/help.dart` | The help page |
| `android/app/src/main/kotlin` | The share and text selection menus, and saving and finding audio files |

### iOS and Linux

The `ios` and `linux` folders are Flutter's templates and are untested. iOS needs a share extension that passes text over the `hearsay/share` channel, as `MainActivity.kt` does. Linux needs replacements for `just_audio` and `webview_flutter`, which don't support it.

## License

Hearsay's own source is [MIT](LICENSE). The built app includes eSpeak NG, through [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) 1.x, so the APK as a whole is distributed under GPL-3.0. The Kokoro model is Apache-2.0. [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) lists the parts and their sources.
