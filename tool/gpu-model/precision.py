import onnx,sys
from onnx import helper,TensorProto as T
S,out,ops=sys.argv[1],sys.argv[2],set(sys.argv[3].split(','))
m=onnx.load(S+'/model_fp16.onnx'); g=m.graph
# LayerNormalization is always half precision here; so are the ReduceMeans, unless a Cast made their input full precision.
full={o for n in g.node if n.op_type=='Cast' and any(a.name=='to' and a.i!=T.FLOAT16 for a in n.attribute) for o in n.output}
new=[];c=0
for n in g.node:
    if n.op_type in ops and not (set(n.input)&full):
        for i in range(len(n.input) if n.op_type in ('LayerNormalization','ConvTranspose') else 1):
            if n.input[i]:
                x=f'{n.output[0]}_in{i}_f32'; new.append(helper.make_node('Cast',[n.input[i]],[x],name=x,to=T.FLOAT)); n.input[i]=x
        o=n.output[0]; n.output[0]=o+'_f32'; new.append(n); new.append(helper.make_node('Cast',[o+'_f32'],[o],name=o+'_f16',to=T.FLOAT16)); c+=1
    else: new.append(n)
del g.node[:]; g.node.extend(new); del g.value_info[:]
onnx.save(m,S+'/'+out); print(out,c,'steps kept in full precision')
