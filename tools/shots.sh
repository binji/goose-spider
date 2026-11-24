#!/bin/sh
# tools/shots.sh OUT.png FRAMES SHOTS [args...]: runs the game headless, screenshots
# at the frames listed, and tiles them into OUT.png.
out=$1; frames=$2; shots=$3; shift 3
dir=$(dirname "$out"); base=$(basename "$out" .png)
rm -f "$dir/${base}"_*.png
tools/run.sh spider.goose -- --frames "$frames" --screenshot "$dir/$base.png" --shots "$shots" "$@" | grep -v '^building'
python3 - "$dir" "$base" <<'PY'
import sys, glob, re
from PIL import Image
d, b = sys.argv[1], sys.argv[2]
fs = sorted(glob.glob(f"{d}/{b}_*.png"), key=lambda f: int(re.findall(r'_(\d+)\.png$', f)[0]))
if not fs: sys.exit("no shots")
ims = [Image.open(f).resize((720, 450)) for f in fs]
W = Image.new('RGB', (720 * 2, 450 * ((len(ims) + 1) // 2)))
for k, im in enumerate(ims): W.paste(im, ((k % 2) * 720, (k // 2) * 450))
W.save(f"{d}/{b}_grid.png")
PY
