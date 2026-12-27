#!/bin/sh
# Downloads the library that build.sh makes. GitHub built it from this
# repository, see .github/workflows/gpu-runtime.yml.
set -eu
release=gpu-runtime-1
sha256=56464af5b59f3fa2d6ad15abdc2d3710450ba8254015053660a050fcaa9bdd6b
libs="$(cd "$(dirname "$0")/../.." && pwd)/android/app/src/main/jniLibs/arm64-v8a"
mkdir -p "$libs"
curl -fL --retry 3 -o "$libs/download.partial" \
  "https://github.com/pavakpaul/hearsay-app/releases/download/$release/libonnxruntime_webgpu.so"
echo "$sha256  $libs/download.partial" | sha256sum -c
mv "$libs/download.partial" "$libs/libonnxruntime_webgpu.so"
