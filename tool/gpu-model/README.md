# The GPU model

Kokoro in half precision, which makes the GPU use less power, with the steps
that go wrong in half precision kept in full precision. It starts from
`onnx/model_fp16.onnx` in `onnx-community/Kokoro-82M-v1.0-ONNX` on Hugging Face
(Apache 2.0).

    pip install onnx==1.24.0
    ./build.sh work model.gpu.onnx

- `precision.py`: these steps overflow or give wrong sound on the GPU.
- `meta.py`: adds what sherpa-onnx wants to know about the model.
- `phase.py`: stops quiet moments from dividing 0 by 0.

To publish a new one, run `build.sh` first. The result is the same on every
computer. Put its SHA-256 checksum and the new address in `lib/model.dart`, and
change the file name there too, so that phones don't keep the old one. Then push
that, and a tag such as `gpu-model-2`. GitHub makes the file again, checks it
against `lib/model.dart`, and publishes it.
