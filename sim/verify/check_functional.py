"""Generate stimuli or check simulator dumps from the repository root."""
from pathlib import Path
from itertools import accumulate
import re
import sys

REPO_ROOT = Path(__file__).resolve().parents[2]
out = REPO_ROOT / "build/verify"
N = 64*48
gray = 0x010101


def pattern(f, x, y):
    if f == 1:
        return 0xffffff if (x,y) == (32,24) else 0
    if f in (6,7,13):
        return 0
    if f == 12:
        return 0xffffff if y >= 46 and x & 2 else 0
    if f == 14:
        return 0xffffff if y == 24 else 0
    if f >= 15:
        return 0xffffff
    if f in (8,9):
        return (x << 16) | (y << 8) | (x ^ y)
    if f == 10:
        return 0xc0c0c0 | (x << 16) | (y << 8) | (x ^ y)
    return (4*x << 16) | (5*y << 8) | ((13*x+7*y) & 255)


def csc(p):
    r,g,b = p>>16, (p>>8)&255, p&255
    return ((77*r+150*g+29*b)>>8, (128*b-43*r-85*g+32768)>>8,
            (128*r-107*g-21*b+32768)>>8)


def rgb(y, u, v):
    uo, vo = u - 128, v - 128
    return sum(min(255, max(0, t >> 9)) << shift for shift, t in
               [(16, 512*y + 718*vo + 256),
                (8,  512*y - 176*uo - 366*vo + 256),
                (0,  512*y + 907*uo + 256)])


def cdf(frame):
    bins = [0]*256
    for y,u,v in frame:
        bins[y] += 1
    return [255*n//N for n in accumulate(bins)]


def sobel(frame, x, y):
    def sample(i,j):
        return frame[j*64+i][0] if 0 <= i < 64 and 0 <= j < 48 else 0
    gx = gy = 0
    for d,w in [(-1,1),(0,2),(1,1)]:
        gx += w*(sample(x+1,y+d)-sample(x-1,y+d))
        gy += w*(sample(x+d,y+1)-sample(x+d,y-1))
    return min(255,abs(gx)+abs(gy))*gray


def check(ok, msg, warn=False):
    print("[PASS]" if ok else "[WARN]" if warn else "[BUG]", msg)


def read(sim,f):
    words = (out/sim/f"frame_{f}.hex").read_text(encoding="utf-8").splitlines()
    if any(not re.fullmatch("[0-9a-fA-FxXzZ]{6}",w) for w in words):
        raise ValueError(f"malformed {sim} frame {f}")
    data = [None if re.search("[xz]",w,re.I) else int(w,16) for w in words]
    unknown = data.count(None)
    if unknown or len(data)!=N or f in (0,"start"):
        check(not unknown and len(data)==N, f"{sim} frame {f} count={len(data)} X/Z={unknown}", warn=f=="start")
    return (data+[None]*N)[:N]


modes = [2,3,0,0,1,1,2,2,2,2,2,2,3,3,3,2,2]
frames = [[pattern(f,i%64,i//64) for i in range(N)] for f in range(len(modes))]

def generate():
    out.mkdir(parents=True, exist_ok=True)
    (out/"input.hex").write_text("".join(f"{p:06x}\n" for frame in frames for p in frame), encoding="utf-8", newline="\n")


def verify_simulators(sims):
    yuv = [list(map(csc,frame)) for frame in frames]
    reference = {}
    for sim in sims:
        for f in ["start",*range(len(modes))]:
            data = read(sim,f)
            tag = f"{sim} frame {f}"
            if f not in reference:
                reference[f] = data
            else:
                diff = sum(a!=b for a,b in zip(reference[f],data))
                check(not diff, f"{tag} vs first simulator differences={diff} X/Z={data.count(None)}", warn=f=="start")
            if f == "start":
                continue
            mode = modes[f]
            lut = cdf(yuv[f-1]) if f else [0]*256
            expected = []
            for i,(y,u,v) in enumerate(yuv[f]):
                x = i%64
                if mode == 0 or (f in (5,11,14) and x<31):
                    p = frames[f][i]
                elif f in (5,11,14) and x<=32:
                    p = 0xffffff
                elif mode == 1:
                    p = y*gray
                elif mode == 2:
                    p = rgb(lut[y],u,v)
                else:
                    p = sobel(yuv[f],x,i//64)
                expected.append(p)
            errors = sum(a!=b for a,b in zip(expected,data))
            check(not errors,f"{tag} mode={mode} split={int(f in (3,5,11,14))} golden mismatches={errors}")
            if f == 1:
                hits = [(i%64,i//64) for i,p in enumerate(data) if p and 2<=i//64<46 and 2<=i%64<62]
                rows = sorted({y for x,y in hits})
                offsets = []
                for row,ideal in zip(rows,(23,24,25)):
                    xs = [x for x,y in hits if y==row]
                    offsets.append(((min(xs)+max(xs))/2-32,row-ideal))
                check(offsets==[(0,0)]*3 and len(hits)==8,
                      f"{tag} impulse (dx,dy) top/middle/bottom={offsets}")
            if f == 7:
                check(data==frames[f],f"{tag} uniform black -> white pixels={data.count(0xffffff)}", warn=True)
            if f == 10:
                now = cdf(yuv[f])
                changed = sum(p!=rgb(now[y],u,v) for p,(y,u,v) in zip(data,yuv[f]))
                check(not changed,f"{tag} scene cut vs current CDF differences={changed}", warn=True)
            if f == 13:
                rows = [sum(bool(p) for p in data[i:i+64]) for i in (0,64,128)]
                check(not any(rows),f"{tag} stripe bleed rows 0,1,2={rows} (0,2)={data[128]}")
            if f == 14:
                edges = [j for j in range(48) if data[j*64+33]]
                check(edges==[23,25],f"{tag} seam x33 edge rows={edges} dy={[j-23 for j in edges[:1]]}")

    delta = [((rgb(y,128,128)>>shift)&255)-y for y in range(256) for shift in (0,8,16)]
    red = rgb(*csc(0xff4000))
    # isp_csc truncates at >> 8, allowing one LSB per channel.
    color_error = max(abs(((red >> shift) & 255) - ((0xff4000 >> shift) & 255))
                      for shift in (0, 8, 16))
    check(not any(delta) and color_error <= 1,
          f"full-range inverse vs full gray max error={max(map(abs,delta))} Y16/235={rgb(16,128,128):06x}/{rgb(235,128,128):06x} ff4000->{red:06x} max channel error={color_error}")

if __name__ == "__main__":
    if sys.argv[1:] == ["generate"]:
        generate()
    else:
        verify_simulators(sys.argv[1:] or ["xsim"])
