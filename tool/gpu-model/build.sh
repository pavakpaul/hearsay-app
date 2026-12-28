#!/bin/sh
# Makes the GPU model: build.sh <work folder> <result>
# Needs curl, and Python with onnx 1.24.0.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
work=$1
mkdir -p "$work"
get() { # <address> <file> <sha256>
  [ -f "$work/$2" ] || {
    curl -fL --retry 3 -o "$work/$2.partial" "$1"
    echo "$3  $work/$2.partial" | sha256sum -c
    mv "$work/$2.partial" "$work/$2"
  }
  echo "$3  $work/$2" | sha256sum -c
}
get https://huggingface.co/onnx-community/Kokoro-82M-v1.0-ONNX/resolve/1939ad2a8e416c0acfeecc08a694d14ef25f2231/onnx/model_fp16.onnx \
  model_fp16.onnx ba4527a874b42b21e35f468c10d326fdff3c7fc8cac1f85e9eb6c0dfc35c334a
get https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/kokoro-multi-lang-v1_0.tar.bz2 \
  sherpa.tar.bz2 554078e536e7f426be00f3bda601307dbc26b3baa3607af962abe61fe167c25c
tar -xjf "$work/sherpa.tar.bz2" -C "$work" kokoro-multi-lang-v1_0/model.onnx
python3 "$here/precision.py" "$work" mixed.onnx LayerNormalization,ConvTranspose
python3 "$here/meta.py" "$work/kokoro-multi-lang-v1_0/model.onnx" "$work/mixed.onnx" "$work/meta.onnx"
python3 "$here/phase.py" "$work/meta.onnx" "$2"
