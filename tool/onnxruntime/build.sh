#!/bin/sh
# Builds ONNX Runtime with WebGPU for Android, with two changes: it can keep
# little work queued (so that it can stop quickly), and it can give the screen
# priority. Usage: ANDROID_NDK=<path> ANDROID_SDK=<path> build.sh <work folder>
# Needs git, cmake, ninja, python3 and patchelf.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$1" && cd "$1"
[ -d onnxruntime ] || {
  rm -rf onnxruntime.partial
  git clone --depth 1 --branch v1.32.0 https://github.com/microsoft/onnxruntime onnxruntime.partial
  # A tag can be moved, but this can't.
  test "$(git -C onnxruntime.partial rev-parse HEAD)" = fab30a46491a40f5e4c968b80e8a59acbbb91b53
  git -C onnxruntime.partial apply "$here/webgpu-in-flight.patch"
  mv onnxruntime.partial onnxruntime
}
build() {
  (cd onnxruntime && python3 tools/ci_build/build.py --build_dir ../out --config Release \
    --android --android_sdk_path "$ANDROID_SDK" --android_ndk_path "$ANDROID_NDK" \
    --android_abi arm64-v8a --android_api 28 --cmake_generator Ninja \
    --build_shared_lib --use_webgpu static_lib --skip_tests "$@")
}
build --update # downloads Dawn
dawn=out/Release/_deps/dawn-src
grep -q DAWN_VULKAN_LOW_PRIORITY "$dawn/src/dawn/native/vulkan/DeviceVk.cpp" ||
  patch -d "$dawn" -p1 < "$here/dawn-low-priority.patch"
build --build
libs="$here/../../android/app/src/main/jniLibs/arm64-v8a"
mkdir -p "$libs"
"$ANDROID_NDK"/toolchains/llvm/prebuilt/*/bin/llvm-strip --strip-unneeded \
  -o "$libs/libonnxruntime_webgpu.so" out/Release/libonnxruntime.so
patchelf --page-size 16384 --set-soname libonnxruntime_webgpu.so "$libs/libonnxruntime_webgpu.so"
