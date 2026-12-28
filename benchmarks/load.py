"""Measure one local CPU batch, with system GPU utilization sampled via IOKit."""
import json
import os
import re
import resource
import statistics
import subprocess
import sys
import time
from pathlib import Path

def read_gpu():
    data = subprocess.check_output(["ioreg", "-r", "-c", "IOAccelerator", "-l"])
    sample = re.search(rb'"Device Utilization %"=(\d+)', data)
    return int(sample[1]) if sample else None

def measure(directory):
    root = Path(__file__).resolve().parents[1]
    command = [root/"bin/textureforge", "variations", "--material", "silver", "--count","100",
               "--seed","42000","--size","256","--out",directory]
    samples = []
    baseline = [read_gpu() for _ in range(5)]
    start = time.perf_counter()
    task = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    while True:
        pid, status, usage = os.wait4(task.pid, os.WNOHANG)
        if pid:
            break
        samples.append(read_gpu())
        time.sleep(.036)
    task.returncode = os.waitstatus_to_exitcode(status)
    if task.returncode:
        raise RuntimeError(task.stderr.read())
    response = json.loads(task.stdout.read())
    seconds = response["elapsed_ms"]/1000
    return dict(**response, wall_with_polling=time.perf_counter()-start,
                process_cpu_pct_of_one_core=100*(usage.ru_utime+usage.ru_stime)/seconds,
                maxrss_bytes_macos=usage.ru_maxrss,
                gpu_device_pct_baseline=baseline, gpu_device_pct_samples=samples,
                gpu_mean_pct=statistics.mean(samples) if samples and None not in samples else None,
                output_bytes=sum(f.stat().st_size for f in directory.rglob('*') if f.is_file()),
                backend="cpu", note="GPU metrics are system-wide, not attributable to TextureForge.")

if __name__ == "__main__":
    print(json.dumps(measure(Path(sys.argv[1])),indent=2))
