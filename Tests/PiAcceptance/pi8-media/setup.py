from pathlib import Path
import sys
p=Path(sys.argv[1])/'scripts/scenario.sh'
s=p.read_text()
a=s.index('mkdir -p "$DATA/home/Downloads"')
i=s.index('\n',a)+1
s=s[:i]+'''python3 -IS - "$DATA/home/Downloads" "$FIXTURES/HomeBackground/night.png" <<'PYMEDIA'
import os,sys,shutil
from pathlib import Path
for n in range(24):
    path=Path(sys.argv[1])/f'image{n:02}.png'
    shutil.copyfile(sys.argv[2],path)
    os.utime(path,(1800000000-n,1800000000-n))
PYMEDIA
'''+s[i:]
i=s.index('    cra://*)',s.index('while IFS= read -r raw'))
s=s[:i]+'''    remove-original) mv "$DATA/home/Downloads/image10.png" "$DATA/removed.png" || exit 1 ;;
'''+s[i:]
p.write_text(s)
