"""Independent normal-map check. NumPy timings exclude disk I/O, include byte packing."""
import json
from pathlib import Path
import statistics
import sys
import time
from PIL import Image
import numpy as np

def reference(height):
    k = height.shape[0]*.008
    dx = (np.roll(height,1,1)-np.roll(height,-1,1))*k
    dy = (np.roll(height,-1,0)-np.roll(height,1,0))*k
    inv = 127.5/np.sqrt(1 + dx*dx + dy*dy)
    dest = np.empty((*height.shape,4),dtype=np.uint8)
    dest[...,0] = 128+dx*inv
    dest[...,1] = 128+dy*inv
    dest[...,2] = 128+inv
    dest[...,3] = 255
    return dest

root = Path(sys.argv[1])
height = np.asarray(Image.open(root/"height.png"),dtype=np.float32)/65535
baseline = reference(height)
times=[]
for _ in range(10):
    start=time.perf_counter()
    actual=reference(height)
    times.append((time.perf_counter()-start)*1000)
delta=np.abs(np.asarray(Image.open(root/"normal.png"),dtype=np.int16)-actual[...,:3])
assert delta.max()<=1
print(json.dumps(dict(numpy=np.__version__,elapsed_ms=times,median_ms=statistics.median(times),
                      max_byte_error=int(delta.max()),size=height.shape[0]),indent=2))
