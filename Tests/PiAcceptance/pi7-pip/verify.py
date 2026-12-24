"""Verify the actual frame widths as well as the rounded display shares."""
import re
from pathlib import Path
import sys
log = Path(sys.argv[1] if len(sys.argv)>1 else "build/scenarios/pip-pinch-resize/stdout.log").read_text()
def frame(name):
    result=re.findall(r"Cra pip "+name+r": windows=1 .*? width=(\d+) .*? frame=[^\n]*? onScreen=1",log)
    if len(result)!=1:
        raise ValueError(f"{name} requires exactly one on-screen frame")
    return int(result[0])
before,larger,smallest,again,largest=map(frame,("before","larger","smallest","again","largest"))
expected=before*1.10**(5*1.4)
if abs(expected-larger)>1.5 or not smallest<before<larger<largest or abs(smallest-again)>1:
    raise ValueError((before,expected,larger,smallest,again,largest))
print(f"PASS Width {before} × 1.1^7 = {expected:.2f} pt, observed {larger} pt. Minimum {smallest} pt, reopened {again} pt, maximum {largest} pt.")
