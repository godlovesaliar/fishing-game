# Renders the three Mass Bass studio intros (1920x1080, 30 fps, Theora + Vorbis).
# usage: python3 build_studio_intros.py assets/video/studio [myster_b|claude|godot ...]
# Needs Pillow, numpy and ffmpeg (with libtheora + libvorbis) on PATH.
# The logo pieces in studio_layers/ were cut from stills of the Knockout Hockey
# intros. All the sound is synthesized here.
import sys, math, subprocess, wave, os, random, tempfile
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont, ImageChops

W, H, FPS, SR = 1920, 1080, 30, 44100
LAY = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'studio_layers') + os.sep
TMP = tempfile.mkdtemp()
OUT = sys.argv[1]


# ---------------------------------------------------------------- helpers
def clamp(x, a=0.0, b=1.0): return max(a, min(b, x))
def lerp(a, b, t): return a + (b - a) * t
def seg(t, a, b): return clamp((t - a) / (b - a))
def ease_out(t): return 1 - (1 - t) ** 3
def ease_in(t): return t ** 3
def ease_io(t): return 3 * t * t - 2 * t * t * t
def ease_back(t, s=1.9):
    t -= 1
    return t * t * ((s + 1) * t + s) + 1
def ease_elastic(t):
    if t <= 0: return 0.0
    if t >= 1: return 1.0
    return 2 ** (-9 * t) * math.sin((t - 0.075) * 2 * math.pi / 0.3) + 1


def place(canvas, layer, cx, cy, scale=1.0, rot=0.0, sx=1.0, sy=1.0, alpha=1.0):
    """Paste an RGBA layer centred at (cx, cy)."""
    im = layer
    w, h = im.size
    nw, nh = max(1, int(w * scale * sx)), max(1, int(h * scale * sy))
    if (nw, nh) != (w, h):
        im = im.resize((nw, nh), Image.LANCZOS)
    if abs(rot) > 0.01:
        im = im.rotate(rot, resample=Image.BICUBIC, expand=True)
    if alpha < 1:
        a = im.getchannel('A').point(lambda v: int(v * alpha))
        im = im.copy(); im.putalpha(a)
    canvas.alpha_composite(im, (int(round(cx - im.width / 2)), int(round(cy - im.height / 2))))


class Audio:
    def __init__(self, dur):
        self.buf = np.zeros(int(dur * SR) + SR, np.float64)
    def add(self, t, sig, vol=1.0):
        i = int(t * SR)
        if i < 0: sig = sig[-i:]; i = 0
        n = min(len(sig), len(self.buf) - i)
        if n > 0: self.buf[i:i + n] += sig[:n] * vol
    def save(self, path, dur):
        b = self.buf[:int(dur * SR)]
        # gentle fade on the tail so nothing clicks
        f = int(0.05 * SR); b[-f:] *= np.linspace(1, 0, f)
        peak = np.max(np.abs(b)) or 1
        b = b / peak * 0.85
        s = (np.clip(b, -1, 1) * 32767).astype(np.int16)
        st = np.repeat(s[:, None], 2, axis=1)
        with wave.open(path, 'wb') as w:
            w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR)
            w.writeframes(st.tobytes())


RNG = np.random.default_rng(7)
def tl(d): return np.arange(int(d * SR)) / SR
def env(d, a=0.005, decay=8.0):
    t = tl(d); e = np.exp(-t * decay)
    na = max(1, int(a * SR)); e[:na] *= np.linspace(0, 1, na)
    return e
def lowpass(x, k):
    y = np.empty_like(x); acc = 0.0
    for i, v in enumerate(x):
        acc += k * (v - acc); y[i] = acc
    return y
def lp(x, k):  # fast vectorised-ish one-pole via scipy-free cumulative trick (approx: 3 box blurs)
    n = max(1, int(1 / max(k, 1e-3)))
    ker = np.ones(n) / n
    for _ in range(2): x = np.convolve(x, ker, mode='same')
    return x
def hp(x, k): return x - lp(x, k)
def noise(d): return RNG.uniform(-1, 1, int(d * SR))
def sweep(d, f0, f1, shape='sin'):
    t = tl(d); f = np.geomspace(f0, f1, len(t)); ph = 2 * np.pi * np.cumsum(f) / SR
    return np.sin(ph)
def click(): return hp(noise(0.012), 0.5) * env(0.012, 0.0005, 300)
def pluck(freq, d=1.6, bright=0.5):
    n = int(SR / freq); buf = RNG.uniform(-1, 1, n) * 0.8
    out = np.zeros(int(d * SR));
    for i in range(len(out)):
        v = buf[i % n]; out[i] = v
        buf[i % n] = (v + buf[(i + 1) % n]) * 0.5 * (0.996 if bright > 0.4 else 0.99)
    return out * env(d, 0.002, 1.5)
def whoosh(d, f0=0.02, f1=0.3):
    x = noise(d); e = np.sin(np.linspace(0, np.pi, len(x))) ** 2
    lo = lp(x, f0 * 3); hi = lp(x, f1)
    return (hi - lo * 0.5) * e


def encode(name, frames_fn, nframes, audio, dur):
    wav = os.path.join(TMP, f'{name}.wav')
    audio.save(wav, dur)
    out = os.path.join(OUT, f'{name}.ogv')
    p = subprocess.Popen(['ffmpeg', '-v', 'error', '-y', '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-s', f'{W}x{H}',
                          '-r', str(FPS), '-i', '-', '-i', wav, '-c:v', 'libtheora', '-q:v', '8',
                          '-c:a', 'libvorbis', '-q:a', '5', '-shortest', out], stdin=subprocess.PIPE)
    for i in range(nframes):
        fr = frames_fn(i / FPS)
        p.stdin.write(fr.convert('RGB').tobytes())
    p.stdin.close(); p.wait()
    print('wrote', out)


# ================================================================ MYSTER-B
def myster_b():
    DUR = 6.0
    B = Image.open(LAY + 'mb_B.png'); HAT = Image.open(LAY + 'mb_hat.png'); TXT = Image.open(LAY + 'mb_text.png')
    Bc = (780 + B.width / 2, 340 + B.height / 2)
    Hc = (720 + HAT.width / 2, 160 + HAT.height / 2)
    Tc = (390 + TXT.width / 2, 690 + TXT.height / 2)
    PIV = (1118, 366)       # where the rod slides out from under the brim
    L, HID = 360, 0
    HOOK = (1518, 742)      # top of the last S, where the lure bites

    def rod_state(t):
        e = 0.0; th = 0.0; bend = 0.0; vis = False
        if 0.9 <= t < 4.75:
            vis = True
            e = ease_out(seg(t, 0.9, 1.3)) * (1 - ease_in(seg(t, 4.4, 4.72)))
            th = 28.0
            th = lerp(th, -6, ease_io(seg(t, 1.35, 1.72)))
            fw = seg(t, 1.72, 1.95)
            th = lerp(th, 68, ease_out(fw)) if t >= 1.72 else th
            bend = -22 * math.sin(math.pi * fw) if 1.72 <= t < 1.95 else 0
            if t < 1.72: bend = 10 * ease_io(seg(t, 1.45, 1.72))
            if 1.95 <= t < 2.3: bend = 14 * math.sin((t - 1.95) * 30) * math.exp(-(t - 1.95) * 10)
            # hooked: bends toward the line
            pull = seg(t, 2.5, 2.62) * (1 - seg(t, 3.6, 3.72))
            th = th - 14 * ease_io(seg(t, 2.62, 3.6)) * (1 - seg(t, 3.6, 4.0)) if t >= 2.62 else th
            bend += 38 * pull * (0.8 + 0.2 * math.sin(t * 23))
            if t >= 3.95: th = lerp(th, 28, ease_io(seg(t, 3.95, 4.35)))
        return vis, e, th, bend

    def rod_points(t, hat_dy, hat_rot):
        vis, e, th, bend = rod_state(t)
        if not vis or e <= 0.01: return None
        px, py = PIV[0], PIV[1] + hat_dy
        s0 = L * (1 - e)          # arc length still hidden under the brim
        pts = []; ang = []; ss = []
        n = 28
        x, y = px, py
        for i in range(n + 1):
            s_ = s0 + (L - s0) * i / n
            a = th + bend * (s_ / L) ** 2
            pts.append((x, y)); ang.append(a); ss.append(s_)
            step = (L - s0) / n
            x += math.sin(math.radians(a)) * step; y -= math.cos(math.radians(a)) * step
        return pts, ang, ss
    def lure_shape(d, cx, cy, ang, s=2):
        # small crankbait silhouette, pointing along ang (radians)
        ca, sa = math.cos(ang), math.sin(ang)
        def tr(x, y): return (cx + (x * ca - y * sa)) * s, (cy + (x * sa + y * ca)) * s
        body = [tr(math.cos(k / 16 * 2 * math.pi) * 26, math.sin(k / 16 * 2 * math.pi) * 11) for k in range(16)]
        d.polygon(body, fill=255)
        d.polygon([tr(24, -6), tr(40, 2), tr(36, 8), tr(22, 4)], fill=255)  # lip
        d.line([tr(-26, 0), tr(-34, 0)], fill=255, width=3 * s)
        ex, ey = tr(14, -3); d.ellipse([ex - 3 * s, ey - 3 * s, ex + 3 * s, ey + 3 * s], fill=0)
        # hooks
        for hx in (-6, 8):
            a0, b0 = tr(hx, 10); a1, b1 = tr(hx, 20)
            d.line([(a0, b0), (a1, b1)], fill=255, width=2 * s)

    def lure_pos(t, tip, text_dx):
        if t < 1.9: return None
        if t < 2.5:
            k = seg(t, 1.9, 2.5)
            x = lerp(tip[0], 2150, k); y = lerp(tip[1], 520, k) - 380 * math.sin(math.pi * k) * 0.6
            return x, y, math.atan2(1, 2) * (1 - k) + 0.2
        if t < 3.68:
            return HOOK[0] + text_dx, HOOK[1], 0.25 - 0.15 * seg(t, 3.4, 3.68)
        if t < 4.05:   # pops free, swings back up to the tip
            k = ease_io(seg(t, 3.68, 4.05))
            x0, y0 = HOOK
            x = lerp(x0, tip[0], k); y = lerp(y0, tip[1] + 30, k) - 120 * math.sin(math.pi * k)
            return x, y, 0.25 + 2.5 * k
        return tip[0], tip[1] + 30, 1.57

    def frame(t):
        fade = seg(t, 5.25, 6.0)
        bgv = int(lerp(250, 0, ease_io(fade)))
        c = Image.new('RGBA', (W, H), (250, 250, 250, 255))
        # B pops in
        if t >= 0.0:
            k = seg(t, 0.0, 0.42)
            s = max(0.03, ease_back(k, 2.2)) if k < 1 else 1.0
            sq = 1.0
            land = seg(t, 0.74, 0.92)
            if 0 < land < 1: sq = 1 - 0.07 * math.sin(math.pi * land)
            place(c, B, Bc[0], Bc[1] + (1 - sq) * 150, s, sx=1 + (1 - sq) * 0.6, sy=sq)
        # hat drops
        hat_dy = -900; hat_rot = 0
        if t >= 0.42:
            k = seg(t, 0.42, 0.76)
            hat_dy = -700 * (1 - ease_in(k)) if k < 1 else 0
            b = seg(t, 0.76, 1.0)
            if 0 < b < 1: hat_dy = -26 * math.sin(math.pi * b) * (1 - b)
            pull = seg(t, 2.5, 2.62) * (1 - seg(t, 3.6, 3.72))
            hat_rot = -3.5 * pull * (1 + 0.3 * math.sin(t * 19))
            hop = seg(t, 4.7, 4.95)
            if 0 < hop < 1: hat_dy = -22 * math.sin(math.pi * hop)
            rs = seg(t, 1.72, 1.9)
            if 0 < rs < 1: hat_rot += 3 * math.sin(math.pi * rs)
        # vector layer (rod, line, lure) at 2x
        rp = rod_points(t, hat_dy, hat_rot) if t >= 0.9 else None
        text_dx = 1500 * (1 - ease_out(seg(t, 2.62, 3.62))) if t < 3.62 else 0
        if t < 2.62: text_dx = 99999
        if rp:
            vl = Image.new('L', (W * 2, H * 2), 0); d = ImageDraw.Draw(vl)
            pts, ang, ss = rp
            n = len(pts)
            for i in range(n - 1):
                wdt = int(lerp(36, 12, ss[i] / L))
                d.line([(pts[i][0] * 2, pts[i][1] * 2), (pts[i + 1][0] * 2, pts[i + 1][1] * 2)], fill=255, width=wdt)
                d.ellipse([pts[i + 1][0] * 2 - wdt / 2, pts[i + 1][1] * 2 - wdt / 2, pts[i + 1][0] * 2 + wdt / 2, pts[i + 1][1] * 2 + wdt / 2], fill=255)
            def at(sv):
                for i in range(n - 1):
                    if ss[i] <= sv <= ss[i + 1]:
                        return pts[i], ang[i]
                return None
            def below(a_deg):
                a = math.radians(a_deg)
                return (math.cos(a), math.sin(a)) if a_deg >= 0 else (-math.cos(a), -math.sin(a))
            for sv in (150, 215, 275, 325):
                r_ = at(sv)
                if not r_: continue
                (gx, gy), ga = r_; nx, ny = below(ga)
                d.line([(gx * 2, gy * 2), ((gx + nx * 12) * 2, (gy + ny * 12) * 2)], fill=255, width=4)
                d.ellipse([(gx + nx * 15) * 2 - 9, (gy + ny * 15) * 2 - 9, (gx + nx * 15) * 2 + 9, (gy + ny * 15) * 2 + 9], outline=255, width=4)
            r_ = at(72)
            if r_:   # reel hangs below the rod
                (rx, ry), ra = r_; nx, ny = below(ra)
                sx_, sy_ = rx + nx * 40, ry + ny * 40
                d.line([(rx * 2, ry * 2), (sx_ * 2, sy_ * 2)], fill=255, width=16)
                d.ellipse([sx_ * 2 - 56, sy_ * 2 - 56, sx_ * 2 + 56, sy_ * 2 + 56], fill=255)
                d.ellipse([sx_ * 2 - 20, sy_ * 2 - 20, sx_ * 2 + 20, sy_ * 2 + 20], fill=0)
                crank = t * (34 if 2.62 <= t < 3.62 else 4)
                hx, hy = sx_ + math.cos(crank) * 40, sy_ + math.sin(crank) * 40
                d.line([(sx_ * 2, sy_ * 2), (hx * 2, hy * 2)], fill=255, width=10)
                d.ellipse([hx * 2 - 16, hy * 2 - 16, hx * 2 + 16, hy * 2 + 16], fill=255)
            tip = pts[-1]
            lp_ = lure_pos(t, tip, text_dx if t < 3.62 else 0)
            ll = Image.new('L', (W * 2, H * 2), 0); dl = ImageDraw.Draw(ll)
            if lp_:
                lx, ly, la = lp_
                taut = seg(t, 2.45, 2.6) * (1 - seg(t, 3.66, 3.75))
                sag = lerp(120, 0, taut)
                if t < 2.45: sag = 60
                if t > 4.05: sag = 0
                mx, my = (tip[0] + lx) / 2, (tip[1] + ly) / 2 + sag
                prev = tip
                for k in range(1, 25):
                    u = k / 24
                    bx = (1 - u) ** 2 * tip[0] + 2 * (1 - u) * u * mx + u * u * lx
                    by = (1 - u) ** 2 * tip[1] + 2 * (1 - u) * u * my + u * u * ly
                    dl.line([(prev[0] * 2, prev[1] * 2), (bx * 2, by * 2)], fill=255, width=6)
                    prev = (bx, by)
                if t < 4.4: lure_shape(dl, lx, ly, la)
            rod_a = vl.resize((W, H), Image.LANCZOS)
            line_a = ll.resize((W, H), Image.LANCZOS)
            black = Image.new('RGBA', (W, H), (0, 0, 0, 255))
            c.paste(black, (0, 0), rod_a)
        if t >= 0.42:
            place(c, HAT, Hc[0], Hc[1] + hat_dy, rot=hat_rot)
        if text_dx < 3000:
            land = seg(t, 3.62, 3.85)
            sy = 1 - 0.09 * math.sin(math.pi * land) if 0 < land < 1 else 1
            place(c, TXT, Tc[0] + text_dx, Tc[1] + (1 - sy) * 90, sx=1 + (1 - sy) * 0.4, sy=sy)
        if rp:
            c.paste(Image.new('RGBA', (W, H), (0, 0, 0, 255)), (0, 0), line_a)
        if fade > 0:
            k = ease_io(fade)
            ov = Image.new('RGBA', (W, H), (0, 0, 0, int(255 * k)))
            c.alpha_composite(ov)
        return c

    a = Audio(DUR)
    a.add(0.0, sweep(0.09, 700, 180) * env(0.09, 0.002, 25), 0.7); a.add(0.0, click(), 0.5)
    a.add(0.74, sweep(0.2, 140, 55) * env(0.2, 0.002, 18), 0.9); a.add(0.74, lp(noise(0.15), 0.08) * env(0.15, 0.002, 25), 0.6)
    a.add(0.9, whoosh(0.4, 0.05, 0.4) * np.linspace(0.3, 1, int(0.4 * SR)), 0.35)
    a.add(1.68, whoosh(0.35, 0.03, 0.25), 0.9)
    zz = sweep(0.55, 2600, 1800) * env(0.55, 0.01, 4) * 0.12 + hp(noise(0.55), 0.3) * env(0.55, 0.01, 5) * 0.25
    a.add(1.92, zz)
    for k in range(int(1.0 * 22)):
        tt = 2.62 + k / 22 * (1 - 0.3 * k / 22)
        a.add(tt, click(), 0.45 + 0.1 * RNG.random())
    a.add(3.62, sweep(0.08, 900, 700) * env(0.08, 0.001, 40), 0.6)
    a.add(3.64, sweep(0.12, 220, 90) * env(0.12, 0.001, 20), 0.6)
    a.add(3.7, whoosh(0.3, 0.05, 0.5), 0.35)
    a.add(4.35, whoosh(0.35, 0.05, 0.4)[::-1], 0.3)
    a.add(4.7, sweep(0.12, 160, 70) * env(0.12, 0.002, 22), 0.5)
    for i, f in enumerate([392.0, 493.9, 587.3, 784.0]):
        a.add(4.85 + i * 0.07, pluck(f, 1.2), 0.35)
    encode('studio_myster_b', frame, int(DUR * FPS), a, DUR)


# ================================================================ CLAUDE CODE
CRIT = ["..############..",
        "..############..",
        "..##.######.##..",
        "..##.######.##..",
        "################",
        "################",
        "..############..",
        "..############..",
        "...#.#....#.#...",
        "...#.#....#.#..."]

def claude():
    DUR = 6.5
    LW, LH, PX = 240, 135, 8
    YW = 84           # water line (low-res rows)
    ORANGE = np.array([215, 119, 87])
    WATER = np.array([10, 20, 34])
    font = ImageFont.truetype(os.environ.get('MONO_FONT', '/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf' if os.name != 'nt' else 'C:/Windows/Fonts/consolab.ttf'), 54)
    TEXT = "> Made with Claude Code"
    tw = font.getlength(TEXT); tx0 = (W - tw) / 2 - 20; ty = 880
    rnd = random.Random(3)
    drops = [(rnd.uniform(-1, 1) * 38, -rnd.uniform(25, 70), rnd.random() < 0.35) for _ in range(26)]
    sparks = [(rnd.uniform(0, LW), rnd.uniform(YW + 3, LH - 4), rnd.uniform(2, 6), rnd.uniform(0, 6)) for _ in range(14)]
    T_HIT = 1.2
    ripples = [T_HIT, T_HIT + 0.3, T_HIT + 0.65, 4.75, 5.05, 5.55]

    def crit_center(t):
        if t < 0.35: return None
        if t < T_HIT:
            k = seg(t, 0.35, T_HIT)
            x = lerp(-40, 120, k)
            y = lerp(-30, YW - 4, k) - 70 * math.sin(math.pi * k) * (1 - k * 0.3)
            return x, y
        rest = YW - 4
        dt = t - T_HIT
        y = rest + 13 * math.exp(-3.2 * dt) * math.sin(9 * dt + 0.6)
        for nt, amt in ((4.75, 4), (5.05, 5)):
            if nt <= t < nt + 0.25: y += amt * math.sin(math.pi * seg(t, nt, nt + 0.25))
        if t >= 5.55: y += 40 * ease_in(seg(t, 5.55, 6.1))
        return 120, y

    def frame(t):
        img = np.zeros((LH, LW, 3), np.float64)
        img[YW:] = WATER
        img[YW] = [36, 62, 92]
        img[YW + 1] = [20, 36, 56]
        for (sx, sy, ln, ph) in sparks:
            x = int((sx + t * 6) % LW); y = int(sy)
            a = 0.5 + 0.5 * math.sin(t * 2 + ph)
            img[y, x:x + int(ln)] = img[y, x:x + int(ln)] * (1 - 0.5 * a) + np.array([40, 70, 100]) * 0.5 * a
        # ripples on the surface
        cc = crit_center(t)
        for r0 in ripples:
            age = t - r0
            if 0 <= age < 1.6:
                r = 10 + 60 * age; ry = max(1.5, r * 0.16); a = (1 - age / 1.6) ** 1.5
                col = np.array([70, 115, 160]) * a
                for k in range(160):
                    ang = k / 160 * 2 * math.pi
                    x = int(120 + math.cos(ang) * r); y = int(YW + 1 + math.sin(ang) * ry)
                    if 0 <= x < LW and YW <= y < LH and abs(x - 120) > 30:
                        img[y, x] = np.maximum(img[y, x], col + WATER * (1 - a))
        # the critter
        if cc:
            cx, cy = cc
            x0 = int(round(cx - 32)); y0 = int(round(cy - 20))
            for r, row in enumerate(CRIT):
                for cpos, ch in enumerate(row):
                    if ch != '#': continue
                    for yy in range(4):
                        y = y0 + r * 4 + yy
                        if not (0 <= y < LH): continue
                        under = y > YW
                        wob = int(round(math.sin(y * 0.9 + t * 7) * 1.0)) if under else 0
                        for xx in range(4):
                            x = x0 + cpos * 4 + xx + wob
                            if 0 <= x < LW:
                                img[y, x] = ORANGE * 0.42 + WATER * 0.58 if under else ORANGE
            # surface line drawn back over the body so it looks like it sits in the water
            if t >= T_HIT:
                img[YW, x0 - 2:x0 + 66] = [120, 150, 175]
        # splash
        age = t - T_HIT
        if 0 <= age < 1.0:
            for (vx, vy, orange) in drops:
                x = 120 + vx * age * 1.6; y = YW - 2 + vy * age * 1.6 + 95 * age * age
                if y < YW:
                    xi, yi = int(x), int(y)
                    col = ORANGE if orange else np.array([170, 200, 225])
                    img[max(0, yi):max(0, yi + 2), max(0, xi):max(0, xi + 2)] = col
            if age < 0.25:
                hgt = int(22 * math.sin(math.pi * age / 0.25))
                for k in range(hgt):
                    img[YW - k, 104 + (k % 3):106 + (k % 3)] = [150, 185, 215]
                    img[YW - k, 134 - (k % 3):136 - (k % 3)] = [150, 185, 215]
        big = Image.fromarray(img.clip(0, 255).astype(np.uint8)).resize((W, H), Image.NEAREST).convert('RGBA')
        d = ImageDraw.Draw(big)
        # fishing line, off to the upper left where the cast came from
        if cc:
            ax, ay = -120, -260
            ex, ey = cc[0] * PX, (cc[1] - 20) * PX
            slack = 90 if t >= T_HIT else 20
            mx, my = (ax + ex) / 2 + 40, (ay + ey) / 2 + slack
            if t >= 5.55: slack = 0
            prev = (ax, ay)
            for k in range(1, 30):
                u = k / 29
                bx = (1 - u) ** 2 * ax + 2 * (1 - u) * u * mx + u * u * ex
                by = (1 - u) ** 2 * ay + 2 * (1 - u) * u * my + u * u * ey
                d.line([prev, (bx, by)], fill=(205, 205, 205, 255), width=3)
                prev = (bx, by)
        # terminal line
        n = int(clamp((t - 2.35) / 0.085, 0, len(TEXT))) if t >= 2.35 else 0
        s = TEXT[:n]
        d.text((tx0, ty), s, font=font, fill=(236, 236, 236, 255))
        blink = (int(t * 2.2) % 2 == 0) or (2.35 <= t < 2.35 + len(TEXT) * 0.085)
        if blink:
            cx_ = tx0 + font.getlength(s) + 6
            d.rectangle([cx_, ty + 4, cx_ + 30, ty + 66], fill=(236, 236, 236, 255))
        fade = ease_io(seg(t, 5.7, 6.5))
        if fade > 0:
            big.alpha_composite(Image.new('RGBA', (W, H), (0, 0, 0, int(255 * fade))))
        return big

    a = Audio(DUR)
    a.add(0.35, whoosh(0.8, 0.03, 0.3), 0.35)
    a.add(0.4, sweep(0.8, 2400, 1700) * env(0.8, 0.02, 3) * 0.08)
    sp = lp(noise(0.7), 0.15) * env(0.7, 0.003, 6)
    a.add(T_HIT, sp, 1.0)
    a.add(T_HIT, sweep(0.25, 320, 120) * env(0.25, 0.003, 10), 0.7)
    a.add(T_HIT + 0.05, hp(noise(0.4), 0.2) * env(0.4, 0.002, 9), 0.35)
    for k in range(len(TEXT)):
        tt = 2.35 + k * 0.085 + RNG.uniform(-0.01, 0.01)
        if TEXT[k] != ' ':
            a.add(tt, click(), 0.5 + 0.3 * RNG.random())
            a.add(tt, sweep(0.03, 2200, 1800) * env(0.03, 0.001, 120), 0.08)
    for nt in (4.75, 5.05):
        a.add(nt, sweep(0.12, 950, 520) * env(0.12, 0.002, 25), 0.55)
    a.add(5.55, sweep(0.35, 300, 90) * env(0.35, 0.003, 7), 0.8)
    a.add(5.55, lp(noise(0.5), 0.12) * env(0.5, 0.01, 5), 0.6)
    for k in range(20):
        a.add(5.6 + k * 0.04, click(), 0.45 * (1 - k / 20))
    encode('studio_claude', frame, int(DUR * FPS), a, DUR)


# ================================================================ GODOT
def godot():
    DUR = 7.0
    HEAD = Image.open(LAY + 'gd_head.png'); TXT = Image.open(LAY + 'gd_text.png')
    HC = (960, 410)
    MOUTH = (220 - HEAD.width / 2, 312 - HEAD.height / 2)  # hook point, relative to head centre
    yy, xx = np.mgrid[0:H, 0:W]
    r = np.sqrt(((xx - 960) / 1.15) ** 2 + (yy - 470) ** 2) / 900
    k = np.clip(r, 0, 1) ** 1.2
    bg = (np.array([46, 72, 118])[None, None] * (1 - k[..., None]) + np.array([9, 14, 25])[None, None] * k[..., None])
    grains = [RNG.normal(0, 3.0, (H // 2, W // 2)) for _ in range(4)]
    grains = [np.kron(g, np.ones((2, 2)))[..., None] for g in grains]
    # head variants
    hr = np.asarray(HEAD).astype(np.float64)
    gray = hr[..., :3].mean(2, keepdims=True)
    dim = hr.copy(); dim[..., :3] = (gray * 0.85 + hr[..., :3] * 0.15) * 0.62
    DIM = Image.fromarray(dim.clip(0, 255).astype(np.uint8))
    ga = Image.new('L', (HEAD.width * 2, HEAD.height * 2), 0); ga.paste(HEAD.getchannel('A'), (HEAD.width // 2, HEAD.height // 2))
    glow_a = ga.resize((ga.width // 4, ga.height // 4)).filter(ImageFilter.GaussianBlur(10)).resize(ga.size, Image.BILINEAR)
    GLOW = Image.new('RGBA', glow_a.size, (110, 170, 235, 0)); GLOW.putalpha(glow_a.point(lambda v: int(v * 0.55)))
    KEYS = [(0.0, 1280, 700, 22), (0.45, 690, 600, -26), (0.95, 1200, 640, 20), (1.35, 800, 720, -16),
            (1.8, 1130, 560, 26), (2.25, 740, 640, -22), (2.65, 1080, 700, 16), (3.05, 860, 620, -12),
            (3.4, 1010, 740, 6), (3.7, 990, 760, 0)]
    T_SNAP = 3.7
    # pre-simulate the head (spring toward darting targets)
    state = []
    x, y, rot, vx, vy, vr = 1350, 760, 25, 0, 0, 0
    snap0 = None
    dt = 1 / FPS
    for i in range(int(DUR * FPS) + 1):
        t = i * dt
        tgt = KEYS[0]
        for kk in KEYS:
            if t >= kk[0]: tgt = kk
        if t < T_SNAP:
            stiff, damp = 70, 9
            ax_ = stiff * (tgt[1] - x) - damp * vx; ay_ = stiff * (tgt[2] - y) - damp * vy
            ar = 60 * (tgt[3] - rot) - 9 * vr
            vx += ax_ * dt; vy += ay_ * dt; vr += ar * dt
            x += vx * dt; y += vy * dt; rot += vr * dt
        else:
            kq = ease_elastic(seg(t, T_SNAP + 0.05, T_SNAP + 1.0))
            if snap0 is None: snap0 = (x, y, rot)
            sx0, sy0, sr0 = snap0
            x = lerp(sx0, HC[0], kq); y = lerp(sy0, HC[1], kq) - 60 * math.sin(math.pi * seg(t, T_SNAP, T_SNAP + 0.35)) * (1 - seg(t, T_SNAP, T_SNAP + 0.35)) ; rot = lerp(sr0, 0, kq)
        shake = 7 * math.sin(t * 42) * (0.5 + 0.5 * math.sin(t * 5.3)) if t < T_SNAP else 0
        state.append((x, y, rot + shake, math.hypot(vx, vy)))
    rnd = random.Random(11)
    bubbles = []   # (t0, x, y, size, drift)
    for i in range(0, int(T_SNAP * FPS)):
        sp = state[i][3]
        for _ in range(int(sp / 700) + (1 if rnd.random() < 0.3 else 0)):
            hx, hy = state[i][0] + rnd.uniform(-170, 170), state[i][1] + rnd.uniform(-150, 120)
            bubbles.append((i * dt, hx, hy, rnd.uniform(4, 13), rnd.uniform(0, 6.28)))
    specks = [(rnd.uniform(0, W), rnd.uniform(0, H), rnd.uniform(1.5, 3.5), rnd.uniform(8, 25)) for _ in range(40)]

    def mouth_world(st):
        x, y, rot, _ = st
        a = math.radians(-rot)
        mx, my = MOUTH
        return x + mx * math.cos(a) - my * math.sin(a), y + mx * math.sin(a) + my * math.cos(a)

    def frame(t):
        i = int(round(t * FPS)); st = state[i]
        arr = bg + grains[i % 4]
        c = Image.fromarray(arr.clip(0, 255).astype(np.uint8)).convert('RGBA')
        d = ImageDraw.Draw(c)
        for (sx, sy, sz, sp) in specks:
            yy_ = (sy - t * sp) % H
            d.ellipse([sx - sz, yy_ - sz, sx + sz, yy_ + sz], fill=(120, 160, 205, 70))
        reveal = seg(t, T_SNAP + 0.05, T_SNAP + 0.6)
        # glow + ring after the snap
        if reveal > 0:
            place(c, GLOW, st[0], st[1], alpha=ease_out(reveal))
            ring_age = t - T_SNAP
            if 0 < ring_age < 1.2:
                rr = 200 + ring_age * 700; a = int(120 * (1 - ring_age / 1.2))
                d.ellipse([HC[0] - rr, HC[1] - rr, HC[0] + rr, HC[1] + rr], outline=(150, 195, 240, a), width=5)
        # bubbles
        for (t0, bx, by, bs, ph) in bubbles:
            age = t - t0
            if 0 <= age < 1.4:
                yb = by - age * 230; xb = bx + math.sin(age * 6 + ph) * 12
                a = int(160 * (1 - age / 1.4))
                d.ellipse([xb - bs, yb - bs, xb + bs, yb + bs], outline=(170, 210, 245, a), width=2)
        # head (dim while fighting, colour floods in once it breaks free)
        if reveal < 1:
            place(c, DIM, st[0], st[1], rot=st[2])
        if reveal > 0:
            place(c, HEAD, st[0], st[1], rot=st[2], alpha=ease_io(reveal))
        # the line
        mx, my = mouth_world(st)
        ax, ay = 960 + (st[0] - 960) * -0.25, -60
        if t < T_SNAP:
            tension = 0.6 + 0.4 * seg(t, 2.6, T_SNAP)
            n = 40; pts = []
            dx, dy = mx - ax, my - ay; ln = math.hypot(dx, dy); nx, ny = -dy / ln, dx / ln
            for k in range(n + 1):
                u = k / n
                wob = math.sin(u * math.pi) * math.sin(t * 90 + u * 30) * (2 + 4 * tension)
                pts.append((ax + dx * u + nx * wob, ay + dy * u + ny * wob))
            v = int(lerp(190, 250, tension))
            if t > 3.45 and int(t * 30) % 2: v = 255
            d.line(pts, fill=(v, v, v, 255), width=3)
            # hook
            d.arc([mx - 12, my - 4, mx + 12, my + 22], 0, 200, fill=(200, 205, 215, 255), width=4)
        else:
            age = t - T_SNAP
            if age < 0.9:
                # top half whips up and away
                sx_, sy_ = lerp(ax, mx, 0.45), lerp(ay, my, 0.45)
                up = ease_out(seg(age, 0, 0.35))
                ex, ey = lerp(sx_, ax + 40, up), lerp(sy_, -80, up)
                pts = []
                for k in range(21):
                    u = k / 20
                    curl = math.sin(u * math.pi * 2) * 60 * (1 - up)
                    pts.append((lerp(ax, ex, u) + curl, lerp(ay, ey, u)))
                if up < 1: d.line(pts, fill=(230, 230, 230, 255), width=3)
                # bottom half goes slack and sinks away
                a = int(255 * (1 - seg(age, 0.2, 0.9)))
                if a > 0:
                    sx2, sy2 = sx_, sy_ + age * 260
                    pts = []
                    m0 = mouth_world(state[min(i, int(T_SNAP * FPS) - 1)])
                    hx, hy = m0[0] + age * 40, m0[1] + age * 300
                    for k in range(21):
                        u = k / 20
                        sag = math.sin(u * math.pi) * 90 * ease_out(seg(age, 0, 0.5))
                        pts.append((lerp(sx2, hx, u) + sag, lerp(sy2, hy, u)))
                    d.line(pts, fill=(220, 220, 220, a), width=3)
                    d.arc([hx - 12, hy - 4, hx + 12, hy + 22], 0, 200, fill=(200, 205, 215, a), width=4)
            # flash
            fl = 1 - seg(age, 0, 0.22)
            if fl > 0:
                c.alpha_composite(Image.new('RGBA', (W, H), (220, 235, 255, int(110 * fl))))
        # MADE IN GODOT
        ta = seg(t, 4.35, 4.95)
        if ta > 0:
            place(c, TXT, 960, 830 + 30 * (1 - ease_out(ta)), alpha=ease_io(ta))
        fade = ease_io(seg(t, 6.2, 7.0))
        if fade > 0:
            c.alpha_composite(Image.new('RGBA', (W, H), (0, 0, 0, int(255 * fade))))
        return c

    a = Audio(DUR)
    amb = lp(noise(T_SNAP + 0.3), 0.02) * 2.2
    amb *= np.minimum(1, np.linspace(0, 6, len(amb))); amb[-int(0.3 * SR):] *= np.linspace(1, 0, int(0.3 * SR))
    a.add(0.0, amb, 0.6)
    # reel drag screaming, faster when the head runs
    tt = 0.0
    while tt < T_SNAP:
        sp = state[int(tt * FPS)][3]
        a.add(tt, click(), 0.35)
        tt += 1 / (18 + min(sp, 1500) / 30)
    # line strain hum rising to the snap
    hum_t = tl(T_SNAP)
    f = 160 + 90 * (hum_t / T_SNAP) ** 2 + 6 * np.sin(hum_t * 40)
    hum = np.sign(np.sin(2 * np.pi * np.cumsum(f) / SR)) * 0.5
    hum = lp(hum, 0.1) * (0.15 + 0.85 * (hum_t / T_SNAP) ** 2) * np.minimum(1, hum_t * 3)
    a.add(0.0, hum, 0.18)
    for (t0, bx, by, bs, ph) in bubbles[::7]:
        a.add(t0, sweep(0.05, 500 + bs * 40, 900 + bs * 60) * env(0.05, 0.002, 60), 0.12)
    a.add(T_SNAP, hp(noise(0.03), 0.6) * env(0.03, 0.0003, 120), 1.2)
    a.add(T_SNAP, sweep(0.5, 1400, 260) * env(0.5, 0.001, 7), 0.55)
    a.add(T_SNAP + 0.02, whoosh(0.35, 0.05, 0.5), 0.4)
    for i, fq in enumerate([261.6, 329.6, 392.0, 523.3, 659.3]):
        a.add(T_SNAP + 0.15 + i * 0.08, pluck(fq, 2.2), 0.32)
    pad_t = tl(2.6)
    pad = sum(np.sin(2 * np.pi * fq * pad_t) for fq in (130.8, 196.0, 261.6, 329.6)) / 4
    pad *= np.minimum(1, pad_t / 0.6) * np.exp(-pad_t * 0.9)
    a.add(T_SNAP + 0.1, pad, 0.25)
    a.add(4.4, pluck(784.0, 1.4), 0.2)
    encode('studio_godot', frame, int(DUR * FPS), a, DUR)


os.makedirs(OUT, exist_ok=True)
which = sys.argv[2:] or ['myster_b', 'claude', 'godot']
for w in which:
    globals()[w]()
