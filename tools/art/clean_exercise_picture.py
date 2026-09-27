"""Turn a generated exercise picture on flat black into a 64x64 transparent pixel icon."""
import sys
from collections import deque
from PIL import Image

def clean(src, dst64, min_area=400):
    im = Image.open(src).convert("RGBA"); w, h = im.size; px = im.load()
    dark = lambda p: p[0] < 22 and p[1] < 22 and p[2] < 22
    seen = bytearray(w * h)
    for sy in range(h):
        for sx in range(w):
            if seen[sy * w + sx] or not dark(px[sx, sy]):
                continue
            comp, q = [], deque([(sx, sy)]); seen[sy * w + sx] = 1
            while q:
                x, y = q.popleft(); comp.append((x, y))
                for nx, ny in ((x+1, y), (x-1, y), (x, y+1), (x, y-1)):
                    if 0 <= nx < w and 0 <= ny < h and not seen[ny*w+nx] and dark(px[nx, ny]):
                        seen[ny*w+nx] = 1; q.append((nx, ny))
            if len(comp) >= min_area:
                for x, y in comp: px[x, y] = (0, 0, 0, 0)
    im = im.crop(im.getbbox()); side = max(im.size)
    sq = Image.new("RGBA", (side, side), (0, 0, 0, 0)); sq.paste(im, ((side - im.size[0]) // 2, (side - im.size[1]) // 2))
    small = sq.resize((64, 64), Image.BOX); small.putalpha(small.split()[3].point(lambda v: 255 if v > 110 else 0))
    small.save(dst64); return small

if __name__ == "__main__":
    clean(sys.argv[1], sys.argv[2])
