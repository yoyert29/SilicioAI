"""
Times the int8 inference of the 16x16 network in Python, to compare with the FPGA.
Same weights as the hardware (out16/*.mif), same 50 test vectors (out16/test_vectors.txt).
Three versions: plain Python loops (like mif_reference16.py), NumPy one image at a time,
and NumPy with the 50 images at once. Each version is first checked against the
expected digit and 10 logits. Time per image = median of many repetitions over the 50 images.

Run from work_python/training_Python:   python bench_inference.py
"""
import os,re,sys,time,statistics
import numpy as np
OUT=os.path.join(os.path.dirname(os.path.abspath(__file__)),"out16")
def read_mif(name,width):
    vals=[]
    for line in open(os.path.join(OUT,name)):
        m=re.match(r"\s*(\d+)\s*:\s*([0-9A-Fa-f]+);",line)
        if m:
            v=int(m.group(2),16)
            if v>=1<<(width-1): v-=1<<width
            vals.append(v)
    return vals
txt=open(os.path.join(OUT,"nn_params_pkg.sv")).read()
P=lambda n:int(re.search(rf"{n}\s*=\s*(\d+)",txt).group(1))
N_IN,N_HID,M1,SH=P("N_IN"),P("N_HID"),P("M1"),P("SHIFT")
w1,w2,b1,b2=read_mif("w1.mif",8),read_mif("w2.mif",8),read_mif("b1.mif",32),read_mif("b2.mif",32)
X=[];E=[];L=[]
for line in open(os.path.join(OUT,"test_vectors.txt")):
    if line.startswith("#") or not line.strip(): continue
    p=line.split(); X.append([int(c) for c in p[0]]); E.append(int(p[2])); L.append([int(v) for v in p[3:13]])
def run_py(x):
    h=[]
    for n in range(N_HID):
        acc=b1[n]+sum(w1[n*N_IN+i]*x[i] for i in range(N_IN))
        h.append(min(127,(acc*M1)>>SH) if acc>0 else 0)
    lg=[b2[d]+sum(w2[d*N_HID+n]*h[n] for n in range(N_HID)) for d in range(10)]
    best=0
    for d in range(1,10):
        if lg[d]>lg[best]: best=d
    return best,lg
W1=np.array(w1,np.int64).reshape(N_HID,N_IN); W2=np.array(w2,np.int64).reshape(10,N_HID)
B1=np.array(b1,np.int64); B2=np.array(b2,np.int64); XA=np.array(X,np.int64)
def run_np(x):
    acc=B1+W1@x
    h=np.minimum(127,(np.maximum(acc,0)*M1)>>SH)
    lg=B2+W2@h
    return int(np.argmax(lg)),lg
def run_np_batch(xs):
    acc=xs@W1.T+B1
    h=np.minimum(127,(np.maximum(acc,0)*M1)>>SH)
    lg=h@W2.T+B2
    return np.argmax(lg,axis=1),lg
# correctness
assert all(run_py(x)==(E[i],L[i]) for i,x in enumerate(X))
assert all(run_np(XA[i])[0]==E[i] and list(run_np(XA[i])[1])==L[i] for i in range(50))
b,lg=run_np_batch(XA); assert list(b)==E and lg.tolist()==L
def per_image(fn,reps):
    ts=[]
    for _ in range(reps):
        t=time.perf_counter()
        for i in range(50): fn(X[i] if fn is run_py else XA[i])
        ts.append((time.perf_counter()-t)/50)
    return statistics.median(ts)
def batch(reps):
    ts=[]
    for _ in range(reps):
        t=time.perf_counter(); run_np_batch(XA); ts.append((time.perf_counter()-t)/50)
    return statistics.median(ts)
for _ in range(3): run_np_batch(XA); run_np(XA[0])
r={"python_loops":per_image(run_py,7),"numpy_one":per_image(run_np,201),"numpy_batch50":batch(2001)}
for k,v in r.items(): print(f"{k}: {v*1e6:.1f} us per image")
print("python",sys.version.split()[0],"numpy",np.__version__)
