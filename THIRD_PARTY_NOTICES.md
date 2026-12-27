# Third-party notices

Hearsay's own source code is under the MIT License. The built app as a whole is distributed under the GNU General Public License, version 3, because it includes eSpeak NG. Hearsay's source and build scripts are at https://github.com/pavakpaul/hearsay-app, and `pubspec.lock` has the exact versions of the packages. The info button in the app shows the full license texts.

| Component | License | Source |
| --- | --- | --- |
| sherpa-onnx 1.13.8 | Apache-2.0 | https://github.com/k2-fsa/sherpa-onnx/tree/v1.13.8 |
| eSpeak NG, in sherpa-onnx | GPL-3.0-or-later | https://github.com/csukuangfj/espeak-ng (the version is in sherpa-onnx's `cmake/espeak-ng-for-piper.cmake`) |
| ONNX Runtime 1.32.0, changed by the patches in `tool/onnxruntime` | MIT | https://github.com/microsoft/onnxruntime/tree/v1.32.0 |
| Dawn, in ONNX Runtime, changed by a patch in `tool/onnxruntime` | BSD-3-Clause | https://dawn.googlesource.com/dawn |
| Flutter, and the packages in `pubspec.yaml` | BSD-3-Clause, MIT and Apache-2.0 | https://pub.dev |

The Kokoro-82M model (Apache-2.0) is not included. The app downloads it from the releases of sherpa-onnx, and the version for the GPU from Hearsay's own releases.
