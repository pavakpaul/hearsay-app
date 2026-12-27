"""Keeps the phase of the sound in full precision: phase.py <in> <out>

In half precision, quiet moments round to 0, and 0 / 0 spoils the whole clip.
"""
import sys, onnx
from onnx import helper, TensorProto as T
m = onnx.load(sys.argv[1]); g = m.graph
base = '/decoder/decoder/generator/'
new = []; seen = 0
for n in g.node:
    if n.name == base + 'Div':
        a, b = n.input
        new += [helper.make_node('Cast', [a], [a + '_phase'], name=a + '_phase', to=T.FLOAT),
                helper.make_node('Cast', [b], [b + '_phase'], name=b + '_phase', to=T.FLOAT),
                helper.make_node('Constant', [], ['phase_tiny'], name='phase_tiny', value=helper.make_tensor('phase_tiny_v', T.FLOAT, [], [1e-12])),
                helper.make_node('Add', [b + '_phase', 'phase_tiny'], [b + '_nonzero'], name='phase_nonzero')]
        n.input[0], n.input[1] = a + '_phase', b + '_nonzero'; seen += 1
    elif n.name == base + 'Atan':
        o = n.output[0]
        n.output[0] = o + '_full'
        new += [n, helper.make_node('Cast', [o + '_full'], [o], name=o + '_half', to=T.FLOAT16)]
        seen += 1
        continue
    new.append(n)
assert seen == 2
del g.node[:]; g.node.extend(new); del g.value_info[:]
onnx.checker.check_model(m); onnx.save(m, sys.argv[2]); print('ok')
