# Third-party notices

Hearsay's own source code is under the MIT License. The built app as a whole is distributed under the GNU General Public License, version 3, because it includes eSpeak NG. Hearsay's source and build scripts are at https://github.com/pavakpaul/hearsay-app, and `pubspec.lock` has the exact versions of the packages. The info button in the app shows the full license texts.

| Component | License | Source |
| --- | --- | --- |
| sherpa-onnx 1.13.8 | Apache-2.0 | https://github.com/k2-fsa/sherpa-onnx/tree/v1.13.8 |
| eSpeak NG, in sherpa-onnx | GPL-3.0-or-later | https://github.com/csukuangfj/espeak-ng (the version is in sherpa-onnx's `cmake/espeak-ng-for-piper.cmake`) |
| Other parts of sherpa-onnx: OpenFst, kaldifst, kaldi-decoder, kaldi-native-fbank, simple-sentencepiece, piper-phonemize, hclust-cpp and JSON for Modern C++ | Apache-2.0, MIT and BSD-2-Clause | `assets/licenses/sherpa-onnx-parts.txt`, and the versions are in sherpa-onnx's `cmake` folder |
| ONNX Runtime 1.32.0, changed by the patches in `tool/onnxruntime` | MIT | https://github.com/microsoft/onnxruntime/tree/v1.32.0 |
| Dawn, in ONNX Runtime, changed by a patch in `tool/onnxruntime` | BSD-3-Clause | https://dawn.googlesource.com/dawn |
| Other parts of ONNX Runtime, such as Abseil, Protocol Buffers and Eigen | Various, among them Apache-2.0, BSD-3-Clause, MIT and MPL-2.0 | `assets/licenses/onnxruntime-parts.txt` |
| SPIRV-Headers, SPIRV-Tools and Vulkan-Headers, in Dawn | Apache-2.0, MIT and others | `assets/licenses/dawn-parts.txt` |
| Japanese dictionary (IPADIC), in the package `kuromoji` | NAIST and ICOT licenses | `assets/licenses/japanese.txt`, https://github.com/Lexedia/kuromoji |
| Rules for the sounds of Japanese, from Cutlet and Misaki | MIT and Apache-2.0 | https://github.com/polm/cutlet, https://github.com/hexgrad/misaki |
| Flutter, and the packages in `pubspec.yaml` | BSD-3-Clause, MIT and Apache-2.0 | https://pub.dev |

The Kokoro-82M model (Apache-2.0) is not included. The app downloads it from the releases of sherpa-onnx, and the version for the GPU from Hearsay's own releases.

Some of Kokoro's voices were made from recordings under CC BY: the French voice from [SIWIS](https://datashare.ed.ac.uk/handle/10283/2353), and the Japanese voices Gongitsune, Nezumi, Tebukuro and Kumo from [Koniwa](https://github.com/koniwa/koniwa).
