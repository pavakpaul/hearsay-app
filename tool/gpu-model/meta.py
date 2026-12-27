"""Adds what sherpa-onnx wants to know to the GPU model: meta.py <sherpa model> <gpu model> <out>"""
import sys, onnx
source, model = onnx.load(sys.argv[1]), onnx.load(sys.argv[2])
del model.metadata_props[:]
model.metadata_props.extend(source.metadata_props)
onnx.checker.check_model(model)
onnx.save(model, sys.argv[3])
