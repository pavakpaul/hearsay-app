# The GPU model

Kokoro in half precision, which makes the GPU use less power, with the steps
that go wrong in half precision kept in full precision. It starts from
`onnx/model_fp16.onnx` in `onnx-community/Kokoro-82M-v1.0-ONNX` on Hugging Face
(Apache 2.0). With Python's `onnx` package, and that file in `work/`:

    python precision.py work mixed.onnx LayerNormalization,ConvTranspose
    python meta.py <sherpa's kokoro-multi-lang-v1_0>/model.onnx work/mixed.onnx work/meta.onnx
    python phase.py work/meta.onnx model.gpu.onnx

- `precision.py`: these steps overflow or give wrong sound on the GPU.
- `meta.py`: adds what sherpa-onnx wants to know about the model.
- `phase.py`: stops quiet moments from dividing 0 by 0.
