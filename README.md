# Hearsay for Android

Reads shared posts, web pages and text aloud with [Kokoro](https://github.com/hexgrad/kokoro), on your phone. The companion of the [Hearsay browser extension](https://github.com/pavakpaul/hearsay).

**This is an early test build.** It exists to find out how fast Kokoro runs on a phone and how well sharing works. It reads English only.

- **Share** a Reddit post, a comment or another link with Hearsay. It opens the page, takes the main text and reads it.
- **Select text** in an app and choose **Read with Hearsay** from the selection menu. It starts in the background, so you stay in that app.
- **Paste** text or a link.

Reading goes on with the screen off or in another app. Pause, skip and stop on the lock screen or with headset buttons.

The voice model is downloaded once from GitHub: 349 MB for the full one, or 132 MB for the compact one. After that, speech is made on the phone, and your text is not sent anywhere. Opening a shared link loads that page from its website, as a browser would.

## Build

Needs [Flutter](https://docs.flutter.dev/get-started/install) and the Android SDK.

```sh
flutter build apk --release --target-platform android-arm64
```

The APK is `build/app/outputs/flutter-apk/app-release.apk`. It is signed with the debug key of the computer that built it.

## Develop

```sh
flutter analyze
flutter test
```

`tool/bench.dart` times Kokoro on a Linux computer.

| Path | Purpose |
| --- | --- |
| `lib/main.dart` | The screen |
| `lib/player.dart` | The queue, playback and lock screen controls |
| `lib/speech.dart` | Kokoro, in an isolate |
| `lib/model.dart` | Downloading and checking the voice model |
| `lib/reader.dart`, `assets/extract.js` | Taking the main text from a page |
| `lib/text.dart` | Splitting text into parts |
| `android/app/src/main/kotlin` | The share and text selection menus |

### iOS and Linux

The `ios` and `linux` folders are Flutter's templates and are untested. iOS needs a share extension that passes text over the `hearsay/share` channel, as `MainActivity.kt` does. Linux needs replacements for `just_audio` and `webview_flutter`, which don't support it.

## License

Hearsay's own source is [MIT](LICENSE). The built app includes eSpeak NG, through [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) 1.x, so the APK as a whole is distributed under GPL-3.0. The Kokoro model is Apache-2.0.
