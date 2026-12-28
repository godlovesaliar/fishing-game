"""Builds the fish of Turner Pond, the 'Gwam and Onota and what they eat, and exports one .glb per fish to
assets/models/items/<category>/<id>.glb (<id> = the .tres name in data/, plus "bampy").
The menus (ItemView) and the side view (IsoSlice) both use these files.

Run inside Blender:

    exec(compile(open(path).read(), path, "exec"), {"__name__": "__main__"})
    ... {"__name__": "__main__", "ONLY": "black_crappie"}      # one fish (or a list)
    ... {"__name__": "__main__", "EXPORT": False}              # build to look at, write nothing
    ... {"__name__": "__main__", "DEBUG_DIR": r"C:\\some\\dir"}   # also save each texture as a .png there

How a fish is made
    Every fish is one unit long, nose at +X, Z up here (Y up in the file), centred on
    its body. A species is a dict (see SPECIES): the outline of its back and belly
    and its half width from above as points along the length, a colour ramp from
    belly to back, the fins, and a function that paints its markings.

    The texture is a side view of the whole fish painted from those numbers, so
    paint and shape cannot drift apart. The body is a loft that takes the picture
    from the side. Dorsal, anal and tail fins are one flat sheet standing in the
    middle of the fish, cut to shape by the picture's alpha (spines and forks cost
    no triangles). Pectoral and pelvic fins are small angled cards painted in a
    strip under the side view.

    A second picture, a normal map made from the same painting, raises each scale,
    fin ray and gill plate so they catch the light; a third says how wet or dull each
    part is (matte back, slick belly, glassy eye). The eyes are small domes that lie
    along the curve of the head, painted in their own cell of the strip. The
    mouth is real: the lower jaw is its own piece, dropped open, dark inside.

    Two materials share the texture: "<id>_body" is solid, "<id>_fins" is cut out.
    The game bends the mesh along X in a shader to swim it, so there are no bones;
    keep the nose at +X and the length at one unit.

The fish stay in the scene in a "Fish" collection, set to one side, to look at.
"""
import bpy, bmesh, math, os
import numpy as np

ROOT = globals().get("ROOT", r"C:\Users\Booker\Desktop\fishing-game")
OUT = os.path.join(ROOT, "assets", "models", "items")
ONLY = globals().get("ONLY", None)
EXPORT = globals().get("EXPORT", True)
DEBUG_DIR = globals().get("DEBUG_DIR", None)
SS = 2            # the texture is painted this many times larger, then averaged down
RING = 16         # points round the body
EYE_TILT = 28     # the most an eye may face upward, degrees
BUMP = 7.0        # how deep the normal map cuts (scales, fin rays, gill plates)
XL, XR = -0.012, 1.012


# ------------------------------------------------------------------ maths

class Curve:
	"""A smooth curve through (x, y) points that never overshoots them."""

	def __init__(self, pts):
		self.x = np.array([p[0] for p in pts], float)
		self.y = np.array([p[1] for p in pts], float)
		h = np.diff(self.x)
		d = np.diff(self.y) / h
		m = np.zeros_like(self.y)
		same = d[:-1] * d[1:] > 0
		m[1:-1] = np.where(same, 2 * d[:-1] * d[1:] / np.where(same, d[:-1] + d[1:], 1.0), 0.0)
		m[0], m[-1] = d[0], d[-1]
		self.m = m

	def __call__(self, x):
		x = np.clip(np.asarray(x, float), self.x[0], self.x[-1])
		i = np.clip(np.searchsorted(self.x, x, side="right") - 1, 0, len(self.x) - 2)
		h = self.x[i + 1] - self.x[i]
		t = (x - self.x[i]) / h
		t2, t3 = t * t, t * t * t
		return ((2 * t3 - 3 * t2 + 1) * self.y[i] + (t3 - 2 * t2 + t) * h * self.m[i]
				+ (-2 * t3 + 3 * t2) * self.y[i + 1] + (t3 - t2) * h * self.m[i + 1])


def sm(a, b, x):
	"""Smoothstep from a to b (a > b runs it backwards)."""
	t = np.clip((x - a) / (b - a), 0.0, 1.0)
	return t * t * (3 - 2 * t)


def _hash(ix, iz, seed):
	n = (ix.astype(np.int64) * 374761393 + iz.astype(np.int64) * 668265263 + int(seed) * 982451653) & 0xFFFFFFFF
	n = ((n ^ (n >> 13)) * 1274126177) & 0xFFFFFFFF
	return ((n ^ (n >> 16)) & 0xFFFF) / 65535.0


def vnoise(X, Z, cell, seed=0):
	gx, gz = X / cell, Z / cell
	x0, z0 = np.floor(gx), np.floor(gz)
	fx, fz = gx - x0, gz - z0
	fx, fz = fx * fx * (3 - 2 * fx), fz * fz * (3 - 2 * fz)
	x0, z0 = x0.astype(np.int64), z0.astype(np.int64)
	a, b = _hash(x0, z0, seed), _hash(x0 + 1, z0, seed)
	c, d = _hash(x0, z0 + 1, seed), _hash(x0 + 1, z0 + 1, seed)
	return (a * (1 - fx) + b * fx) * (1 - fz) + (c * (1 - fx) + d * fx) * fz


def fbm(X, Z, cell, seed=0, octaves=3):
	"""Cloudy noise 0..1 in fish lengths, so markings do not depend on texture size."""
	tot, amp, norm = 0.0, 1.0, 0.0
	for o in range(octaves):
		tot = tot + amp * vnoise(X, Z, cell / 2 ** o, seed + o * 17)
		norm += amp
		amp *= 0.5
	return tot / norm


def voronoi(X, Z, cell, seed=0):
	"""Distance to the nearest and second nearest of a scatter of points."""
	gx, gz = X / cell, Z / cell
	ix, iz = np.floor(gx).astype(np.int64), np.floor(gz).astype(np.int64)
	d1 = np.full(gx.shape, 9.0)
	d2 = np.full(gx.shape, 9.0)
	for dx in (-1, 0, 1):
		for dz in (-1, 0, 1):
			cx, cz = ix + dx, iz + dz
			d = np.hypot(gx - (cx + 0.15 + 0.7 * _hash(cx, cz, seed)), gz - (cz + 0.15 + 0.7 * _hash(cx, cz, seed + 7)))
			d2 = np.where(d < d1, d1, np.minimum(d2, d))
			d1 = np.minimum(d1, d)
	return d1, d2


def col(c):
	return np.array(c, float)


# ------------------------------------------------------------------ painting

class Ctx:
	"""What a species' paint function gets: X along the fish (0 nose, 1 tail tip),
	Z height, T from 0 on the belly line to 1 on the back, and rgb to paint into."""

	def __init__(self, sp, X, Z, top, bot):
		self.sp, self.X, self.Z = sp, X, Z
		self.topc, self.botc = top, bot
		self.top, self.bot = top(X), bot(X)
		self.T = self.t_at(X, Z)
		self.xpe = sp["top"][-1][0]
		self.xg = sp["gill"]
		self.rgb = None
		self.h = np.zeros_like(X)       # height, for the normal map
		if sp.get("scale"):
			self._scales(sp["scale"][0])

	def _scales(self, s):
		"""Lays overlapping round scales over the fish like shingles: each pixel belongs
		to the scale nearest the head that covers it, so only a scale's rear edge shows."""
		# rows wander a little instead of running ruler-straight
		X = self.X + 0.7 * s * (fbm(self.X, self.Z, 7 * s, 91, 2) - 0.5)
		Z = self.Z + 0.7 * s * (fbm(self.X, self.Z, 7 * s, 92, 2) - 0.5)
		r = 0.62 * s
		j0 = np.floor(Z / (0.5 * s))
		bx = np.full(X.shape, 1e9)
		bz = np.zeros(X.shape)
		for dj in (-2, -1, 0, 1, 2):
			j = j0 + dj
			off = np.mod(j, 2) * 0.5
			i0 = np.floor(X / s - off)
			pz = j * 0.5 * s
			for di in (-1, 0, 1):
				px = (i0 + di + off) * s
				hit = ((X - px) ** 2 + (Z - pz) ** 2 < r * r) & (px < bx)
				bx = np.where(hit, px, bx)
				bz = np.where(hit, pz, bz)
		self.sx, self.sz = bx, bz
		self.sd = np.clip(np.hypot(X - bx, Z - bz) / r, 0.0, 1.0)     # 0 at the scale's middle, 1 at its rim
		self.su = np.clip((X - bx) / r, -1.0, 1.0)                    # 1 at its rear edge
		ix, iz = np.round(bx / s * 2).astype(np.int64), np.round(bz / s * 2).astype(np.int64)
		self.sh = _hash(ix, iz, 77)                                   # a random number per scale
		self.sh2 = _hash(ix, iz, 78)

	def scaled(self):
		"""Where scales show: the body, and fainter on the gill cover."""
		mid, half = (self.top + self.bot) / 2, np.maximum((self.top - self.bot) / 2, 1e-5)
		zn = (self.Z - mid) / half
		cheek = sm(self.xg * 0.68, self.xg * 0.78, self.X) * sm(0.75, 0.5, np.abs(zn + 0.1))
		return np.maximum(self.body(), 0.5 * cheek)

	def t_at(self, X, Z):
		t, b = self.topc(X), self.botc(X)
		return np.clip((Z - b) / np.maximum(t - b, 1e-5), 0.0, 1.0)

	def blend(self, c, M):
		M = np.clip(M, 0.0, 1.0)[..., None]
		self.rgb[:] = self.rgb * (1 - M) + col(c) * M

	def mul(self, k, M):
		self.rgb *= (1 - np.clip(M, 0.0, 1.0) * (1 - k))[..., None]

	def fbm(self, cell, seed=0, octaves=3, stretch=1.0):
		return fbm(self.X / stretch, self.Z, cell, seed, octaves)

	def cells(self):
		"""Centre of the scale each pixel is on, so a marking can colour whole scales."""
		return self.sx, self.sz

	def body(self, lo=0.0):
		"""1 behind the gill cover, 0 on the head."""
		return sm(self.xg - 0.015 + lo, self.xg + 0.02 + lo, self.X)

	def stroke(self, x0, z0, x1, z1, w):
		dx, dz = x1 - x0, z1 - z0
		t = np.clip(((self.X - x0) * dx + (self.Z - z0) * dz) / (dx * dx + dz * dz), 0.0, 1.0)
		d = np.hypot(self.X - (x0 + dx * t), self.Z - (z0 + dz * t))
		return sm(w, w * 0.45, d)

	def disk(self, x, z, r):
		return np.hypot(self.X - x, self.Z - z) / r


def plain(base, edge=None, dusk=0.0):
	"""Fin colour: base at the body, edge at the rim, dusk darkens the rim."""
	base = col(base)
	edge = col(edge) if edge is not None else base

	def fn(u, v, X, Z):
		c = base + (edge - base) * (v ** 1.5)[..., None]
		return c * (1 - dusk * sm(0.75, 1.0, v))[..., None]
	return fn


def spotted(dark, pale, nu, nv, size=0.36, rim=None):
	"""A dark fin with rows of pale spots between the rays (crappie, sunfish)."""
	dark, pale = col(dark), col(pale)

	def fn(u, v, X, Z):
		gv = v * nv
		gu = u * nu + 0.5 * np.floor(gv)
		d = np.hypot((gu % 1.0) - 0.5, ((gv % 1.0) - 0.5) * 0.8)
		wob = fbm(X, Z, 0.02, 31, 2)
		m = sm(size, size * 0.55, d + (wob - 0.5) * 0.25)
		c = dark + (pale - dark) * m[..., None]
		if rim is not None:
			k = sm(0.86, 0.97, v)[..., None]
			c = c * (1 - k) + col(rim) * k
		return c
	return fn


def paint_base(c):
	sp, X, Z, T = c.sp, c.X, c.Z, c.T
	st = sp["grad"]
	ts = [s[0] for s in st]
	c.rgb = np.stack([np.interp(T, ts, [s[1][i] for s in st]) for i in range(3)], -1)
	# a soft sheen along the upper side and a darker ridge down the back
	c.rgb += (0.07 * np.exp(-((T - 0.66) / 0.09) ** 2))[..., None] * (1 - c.rgb)
	c.rgb *= (1 - 0.18 * sm(0.93, 1.0, T))[..., None]
	if sp.get("scale"):
		k = sp["scale"][1]
		on = c.scaled() * sm(0.04, 0.22, T)
		rim = sm(0.70, 1.0, c.sd)
		c.rgb *= (1 - 1.5 * k * rim * on)[..., None]
		glint = sm(-0.3, 0.7, c.su) * (1 - rim) * sm(0.97, 0.5, T)
		c.rgb += (0.45 * k * glint * on * (0.4 + 1.2 * c.sh2))[..., None] * (1 - c.rgb)
		c.h += on * (0.5 + 0.5 * c.su) * (1 - rim) * (0.35 + 0.4 * c.sh)
		# no two scales quite alike: lighter, darker, a touch warmer; a few dull ones
		c.rgb *= (1 + (c.sh - 0.5) * 0.20 * on)[..., None]
		c.rgb[..., 0] *= 1 + (c.sh2 - 0.5) * 0.08 * on
		c.rgb *= (1 - 0.22 * (c.sh2 < 0.02) * on)[..., None]
	else:
		c.h += 0.3 * c.fbm(0.012, 41, 2)       # bare skin, a little wrinkled
	# living skin is uneven: broad cloudy patches, pepper-fine pigment on the back
	# and sides, a faint warm flush low on the belly
	c.rgb *= (1 + (c.fbm(0.10, 83, 3) - 0.5) * 0.20)[..., None]
	c.rgb[..., 2] *= 1 + (c.fbm(0.16, 84, 2) - 0.5) * 0.12
	c.mul(0.80, (vnoise(X, Z, 0.0026, 85) > 0.82) * sm(0.3, 0.7, T) * (0.45 + 0.55 * c.body()))
	c.blend((0.93, 0.78, 0.70), sm(0.48, 0.30, c.fbm(0.06, 86, 2)) * sm(0.22, 0.05, T) * 0.16)


def paint_head(c):
	sp, X, Z = c.sp, c.X, c.Z
	xg = sp["gill"]
	ex, ez, er = sp["eye"]
	mid, half = (c.top + c.bot) / 2, np.maximum((c.top - c.bot) / 2, 1e-5)
	zn = (Z - mid) / half
	# gill cover: a raised plate with a dark edge bowed backwards, lit along its rim,
	# a shadow on the body behind it, and the cheek plate's fainter edge in front
	xarc = xg - 0.24 * xg * zn * zn
	on = sm(0.92, 0.7, np.abs(zn))
	dx = X - xarc
	c.mul(0.45, sm(0.004, 0.0012, np.abs(dx)) * on)
	c.mul(0.80, sm(0.035, 0.0, dx) * (dx > 0) * on)
	c.rgb += (0.10 * sm(-0.03, -0.004, dx) * (dx < 0) * on)[..., None] * (1 - c.rgb)
	c.h += 0.9 * sm(0.006, -0.002, dx) * sm(-0.09, -0.04, dx) * on
	xpre = xg * 0.72 - 0.2 * xg * (zn + 0.2) ** 2
	pre = sm(0.003, 0.001, np.abs(X - xpre)) * sm(0.75, 0.5, np.abs(zn + 0.15))
	c.mul(0.78, pre)
	c.h -= 0.4 * pre
	# mouth: the gape, a lip above it, the upper jaw bone, the line of the lower jaw
	mx, mz = sp["mouth"]
	mw = sp.get("mouth_w", 0.0045)
	z0 = float(c.topc(0.0) + c.botc(0.0)) / 2
	gape = c.stroke(0.004, z0 - 0.002, mx, mz, mw)
	c.rgb += (0.14 * c.stroke(0.006, z0 + mw * 1.7, mx, mz + mw * 1.9, mw * 1.2))[..., None] * (1 - c.rgb)
	c.blend((0.25, 0.13, 0.11), c.stroke(0.0, z0 - 0.0015, mx, mz - 0.0015, 0.0034))   # inside the mouth
	c.h -= 0.5 * gape
	c.mul(0.88, c.stroke(mx * 0.45, mz * 0.45 + 0.012, mx * 1.02, mz + 0.009, 0.004))
	jx = xg * 0.72
	c.mul(0.88, c.stroke(mx * 0.5, mz * 0.5 - 0.014, jx, float(c.botc(jx)) + 0.02, 0.003))
	# nostril
	nx = ex * 0.5
	nz = min(ez + er * 0.4, float(c.topc(nx)) - 0.008)
	c.mul(0.4, sm(1.0, 0.55, c.disk(nx, nz, 0.0036)))
	# the eye's socket: a shadow on the skin round it (the eye itself is its own piece)
	x0, y0, z0 = sp["eye_at"]
	d = np.sqrt((X - x0) ** 2 + (c.skin_y - y0) ** 2 + (Z - z0) ** 2) / er
	sock = sm(1.42, 1.05, d)
	c.mul(0.42, sock)
	c.h -= 0.6 * sock


EYE_CELL = 1.22       # how far the eye's picture reaches, in eye radii (past 1 is the dark rim)


def paint_eye(img, hmap, rect, iris):
	"""The eye in its own cell of the strip, nose side at the left: a streaked iris with a
	bright ring round the pupil, a glint, and a dark rim that runs under the skin."""
	x0, y0, w, h = rect
	U, V = np.meshgrid((2 * (np.arange(w) + 0.5) / w - 1) * EYE_CELL, (1 - 2 * (np.arange(h) + 0.5) / h) * EYE_CELL)
	d = np.hypot(U, V)
	iris = col(iris)
	ang = np.arctan2(V, U)
	streak = 0.84 + 0.32 * vnoise(np.cos(ang) * 3.0 + 9.0, np.sin(ang) * 3.0 + 9.0, 0.35, 5)
	shade = 0.70 + 0.30 * sm(0.5, -0.6, V)
	eye = iris[None, None, :] * (shade * streak)[..., None]
	eye = eye + (np.minimum(iris * 1.35, 1.0) - eye) * (sm(0.74, 0.62, d) * 0.7)[..., None]
	eye *= (1 - 0.45 * sm(0.80, 0.96, d))[..., None]

	def over(c_, M):
		eye[:] = eye * (1 - M[..., None]) + col(c_) * M[..., None]

	over((0.05, 0.05, 0.04), sm(0.93, 1.02, d))
	over((0.02, 0.02, 0.02), sm(0.58, 0.50, np.hypot((U - 0.04) * 0.94, V)))
	over((0.97, 0.98, 0.96), sm(0.19, 0.11, np.hypot(U + 0.2, V - 0.26)))
	img[y0:y0 + h, x0:x0 + w, :3] = eye
	img[y0:y0 + h, x0:x0 + w, 3] = 1.0
	hmap[y0:y0 + h, x0:x0 + w] = 0.5


def _rays(u, v, n, split=0.55, width=0.11):
	"""Fin rays: n along the fin, each forking in two toward the rim, as soft rays do."""
	if not n:
		return np.zeros(u.shape, bool)
	fine = np.where(v > split, 2.0, 1.0)
	fr = (u * n * fine) % 1.0
	return np.abs(fr - 0.5) < width * np.sqrt(fine)


def _membrane(c_, v, X, Z, ray, spine):
	"""Shades a fin: darker rays, pale spines, a dusky rim, a little unevenness."""
	c_ = c_ * np.where(ray, 0.78, 1.0)[..., None] * np.where(spine, 1.32, 1.0)[..., None]
	thin = (0.20 * sm(0.35, 0.95, v) * ~ray)[..., None]          # the web between rays lets light through
	c_ = c_ * (1 - thin) + col((0.80, 0.78, 0.64)) * thin
	c_ = c_ * (1 - 0.24 * sm(0.9, 1.0, v))[..., None]
	c_ = c_ * (0.84 + 0.32 * fbm(X, Z, 0.035, 56, 2))[..., None]
	return np.clip(c_ * (0.92 + 0.16 * fbm(X, Z, 0.01, 55, 2))[..., None], 0.0, 1.0)


def paint_fin(c, f, rgb, A, B, Hm):
	"""A dorsal (side 1) or anal (side -1) fin standing on the body outline."""
	X, Z = c.X, c.Z
	side = f["side"]
	base = c.topc if side > 0 else c.botc
	lean = f.get("lean", 0.4)
	xs = X - lean * np.maximum(side * (Z - base(X)), 0.0)
	hg = side * (Z - base(xs))
	s = (xs - f["x0"]) / (f["x1"] - f["x0"])
	sc = np.clip(s, 0.0, 1.0)
	env = Curve(f["env"])(sc) * (1 + 0.07 * (vnoise(sc * 60.0, sc * 0.0, 1.0, 13) - 0.5))    # a ragged rim
	env = env * (1 - 0.14 * sm(0.86, 0.95, vnoise(sc * 23.0, sc * 0.0, 1.0, 14)))                     # with a nick or two
	n, s_end, notch = f.get("spines", (0, 0.0, 0.0))
	spiny = sc < s_end
	H = env
	spine = np.zeros(X.shape, bool)
	if n:
		fr = (sc / s_end * n) % 1.0
		H = np.where(spiny, env * (1 - notch * (np.abs(fr - 0.5) * 2) ** 1.5), env)
		spine = spiny & (np.abs(fr - 0.5) < 0.1)
	nr = f.get("rays", 12)
	u2 = (sc - s_end) / max(1e-5, 1 - s_end)
	H = np.where(spiny, H, H * (1 - 0.05 * (np.abs(((u2 * nr) % 1.0) - 0.5) * 2) ** 2))
	M = (s >= 0.0) & (s <= 1.0) & (hg > -0.006) & (hg <= H) & ~B
	v = np.clip(hg / np.maximum(H, 1e-5), 0.0, 1.0)
	ray = ~spiny & _rays(u2, v, nr)
	c_ = _membrane(f["col"](sc, v, X, Z), v, X, Z, ray, spine)
	rgb[M] = c_[M]
	A[M] = 1.0
	Hm[M] = (0.25 + 0.5 * ray + 0.9 * spine)[M]


def paint_tail(c, cau, cz, hp, rgb, A, B, Hm):
	X, Z = c.X, c.Z
	xpe, th = c.xpe, cau["h"]
	r = (X - xpe) / (1 - xpe)
	hh = hp + (th - hp) * np.clip(r, 0.0, 1.0) ** cau.get("spread", 1.0)
	q = (Z - cz) / np.maximum(hh, 1e-5)
	qa = np.clip(np.abs(Z - cz) / th, 0.0, 1.0)
	rtr = 1 - cau.get("fork", 0.2) * (1 - qa) ** cau.get("fp", 1.4) - cau.get("rnd", 0.08) * qa ** 3
	rtr = rtr * (1 + 0.04 * (vnoise(q * 40.0, q * 0.0, 1.0, 17) - 0.5)) * (1 - 0.06 * sm(0.86, 0.95, vnoise(q * 9.0, q * 0.0, 1.0, 18)))
	M = (r > -0.2) & (r <= rtr) & (np.abs(q) <= 1.0) & ~B
	v = np.clip(r / np.maximum(rtr, 1e-5), 0.0, 1.0)
	ray = _rays(q * 0.5 + 0.5, v, cau.get("rays", 17), 0.5) & (r > 0.1)
	c_ = _membrane(cau["col"](q * 0.5 + 0.5, v, X, Z), v, X, Z, ray, np.zeros(X.shape, bool))
	rgb[M] = c_[M]
	A[M] = 1.0
	Hm[M] = (0.25 + 0.5 * ray)[M]


def paint_fan(img, hmap, rect, f):
	"""A pectoral or pelvic fin in its own cell of the strip: root at the left, rays fanning right."""
	x0, y0, w, h = rect
	a = ((np.arange(w) + 0.5) / w)[None, :] * np.ones((h, 1))
	b = (1 - 2 * (np.arange(h) + 0.5) / h)[:, None] * np.ones((1, w))
	w0 = f.get("root", 0.22)
	wf = w0 + (1 - w0) * a ** 0.7
	bb = b / wf
	M = (np.abs(bb) <= 1.0) & (a <= 1 - f.get("rnd", 0.25) * bb * bb - f.get("skew", 0.0) * (1 - bb) / 2) & (a > 0.02)
	ray = _rays(bb * 0.5 + 0.5, a, f.get("rays", 9), 0.6, 0.12) & (a > 0.12)
	c_ = _membrane(f["col"](bb * 0.5 + 0.5, a, a, b), a, a * 0.1, b * 0.05, ray, np.zeros(a.shape, bool))
	reg = img[y0:y0 + h, x0:x0 + w]
	reg[..., :3][M] = c_[M]
	reg[..., 3][M] = 1.0
	hmap[y0:y0 + h, x0:x0 + w][M] = (0.25 + 0.5 * ray)[M]


def normal_map(hmap, n):
	"""Height picture -> tangent-space normal map, n times smaller."""
	hm_ = (hmap + np.roll(hmap, 1, 0) + np.roll(hmap, -1, 0) + np.roll(hmap, 1, 1) + np.roll(hmap, -1, 1)) / 5.0
	gy, gx = np.gradient(hm_)
	v = np.stack([-gx * BUMP, gy * BUMP, np.ones_like(hm_)], -1)
	v /= np.linalg.norm(v, axis=-1, keepdims=True)
	H, W = hmap.shape
	v = v.reshape(H // n, n, W // n, n, 3).mean(axis=(1, 3))
	v /= np.linalg.norm(v, axis=-1, keepdims=True)
	out = np.ones((H // n, W // n, 4))
	out[..., :3] = v * 0.5 + 0.5
	return out


def dilate(img, rounds=12):
	"""Spreads colour out under the cut-out edges so they do not pick up a dark fringe."""
	filled = img[..., 3] > 0
	for _ in range(rounds):
		for ax, sh in ((0, 1), (0, -1), (1, 1), (1, -1)):
			take = np.roll(filled, sh, ax) & ~filled
			img[..., :3][take] = np.roll(img[..., :3], sh, ax)[take]
			filled |= take


# ------------------------------------------------------------------ one fish

class Mesh:
	def __init__(self):
		self.v, self.f = [], []       # f: (indices, uvs, material, smooth)

	def add(self, p):
		self.v.append((float(p[0]), float(p[1]), float(p[2])))
		return len(self.v) - 1

	def face(self, idx, uvs, mat=0, smooth=True):
		self.f.append((tuple(idx), [tuple(u) for u in uvs], mat, smooth))


def build_fish(name, sp):
	top, bot, wid = Curve(sp["top"]), Curve(sp["bot"]), Curve(sp["wid"])
	xpe = sp["top"][-1][0]
	cz = float(top(xpe) + bot(xpe)) / 2
	hp = float(top(xpe) - bot(xpe)) / 2
	cau = sp["caudal"]
	xd = np.linspace(0, xpe, 200)
	sect = sp.get("sect", 0.9)

	def surf_y(x, z):
		"""Half the body's width at (x, z); 0 off the outline. Takes numbers or arrays."""
		t_, b_ = top(x), bot(x)
		cs = np.clip((z - (t_ + b_) / 2) / np.maximum((t_ - b_) / 2, 1e-6), -1.0, 1.0)
		cs = np.sign(cs) * np.abs(cs) ** (1 / sect)
		return wid(x) * np.sqrt(1 - cs * cs) ** sect * (1 + sp.get("shoulder", 0.12) * cs)

	def skin_normal(x, z, h=0.0015):
		"""Straight out of the skin on the +Y side."""
		n = np.array([-(surf_y(x + h, z) - surf_y(x - h, z)), 2 * h, -(surf_y(x, z + h) - surf_y(x, z - h))], float)
		return n / np.linalg.norm(n)

	# An eye sits on the side of the head: bring it down off the crown until the skin
	# there faces mostly sideways.
	ex, ez, er = sp["eye"]
	ez = min(ez, float(top(ex)) - er * 1.3)
	while skin_normal(ex, ez)[2] > math.sin(math.radians(EYE_TILT)):
		ez -= er * 0.02
	sp = dict(sp, eye=(ex, ez, er), eye_at=(ex, float(surf_y(ex, ez)), ez))
	ups = [f for f in sp["fins"] if f["side"] > 0]
	dns = [f for f in sp["fins"] if f["side"] < 0]
	zhi = max(float(top(xd).max()) + max([max(h for _, h in f["env"]) * 0.75 for f in ups] + [0.0]), cz + cau["h"]) + 0.012
	zlo = min(float(bot(xd).min()) - max([max(h for _, h in f["env"]) * 0.75 for f in dns] + [0.0]), cz - cau["h"]) - 0.012
	for f in sp["fins"]:   # a tall fin on a shallow part of the body can reach further
		xm = np.linspace(f["x0"], f["x1"], 24)
		e = Curve(f["env"])(np.linspace(0, 1, 24))
		if f["side"] > 0:
			zhi = max(zhi, float((top(xm) + e).max()) + 0.012)
		else:
			zlo = min(zlo, float((bot(xm) - e).min()) - 0.012)
	W, Hh = sp.get("tex", (1024, 512))
	Hs = Hh // 5
	Hm = Hh - Hs
	w, hm, hs = W * SS, Hm * SS, Hs * SS
	img = np.zeros((Hh * SS, w, 4))
	X, Z = np.meshgrid(XL + (np.arange(w) + 0.5) / w * (XR - XL), zhi - (np.arange(hm) + 0.5) / hm * (zhi - zlo))

	# ---- the side view
	c = Ctx(sp, X, Z, top, bot)
	B = (Z < c.top) & (Z > c.bot) & (X >= 0.0) & (X <= xpe + 0.002)
	c.skin_y = surf_y(X, Z)
	paint_base(c)
	if sp.get("pattern"):
		sp["pattern"](c)
	if sp.get("marks"):
		sp["marks"](c)
	paint_head(c)
	c.rgb *= (1 + (c.fbm(0.012, 77, 2) - 0.5) * 0.10 + (c.fbm(0.004, 78, 1) - 0.5) * 0.05)[..., None]
	rgb = img[:hm, :, :3]
	A = img[:hm, :, 3]
	hmap = np.full((Hh * SS, w), 0.25)
	paint_tail(c, cau, cz, hp, rgb, A, B, hmap[:hm])
	for f in sp["fins"]:
		paint_fin(c, f, rgb, A, B, hmap[:hm])
	rgb[B] = c.rgb[B]
	A[B] = 1.0
	hmap[:hm][B] = c.h[B]
	# ---- the strip: pectoral, pelvic, a swatch, the eye
	# (kept clear of the side view above it, or small copies of the texture smear the two together)
	cw = w // 4
	pad = 5 * SS * W // 512
	paint_fan(img, hmap, (pad, hm + pad, cw - 2 * pad, hs - 2 * pad), sp["pectoral"])
	if sp["pelvic"]:
		paint_fan(img, hmap, (cw + pad, hm + pad, cw - 2 * pad, hs - 2 * pad), sp["pelvic"])
	if sp.get("barbels"):
		img[hm + hs // 2:, 2 * cw + cw // 4:3 * cw - cw // 4, :3] = col(sp.get("swatch", (0.1, 0.1, 0.1)))
		img[hm + hs // 2:, 2 * cw + cw // 4:3 * cw - cw // 4, 3] = 1.0
	eye_rect = (3 * cw + pad, hm + pad, cw - 2 * pad, hs - 2 * pad)
	paint_eye(img, hmap, eye_rect, sp.get("iris", (0.8, 0.66, 0.25)))
	dilate(img, 12 * W // 512)
	img = np.clip(img.reshape(Hh, SS, W, SS, 4).mean(axis=(1, 3)), 0.0, 1.0)
	nrm = normal_map(hmap, SS)
	# how wet each part looks: matte back, slick belly, cloudy patches of slime, a glassy eye
	rb = np.interp(c.T, [0.0, 0.3, 0.7, 1.0], [0.36, 0.46, 0.62, 0.72]) + (c.fbm(0.05, 61, 3) - 0.5) * 0.36
	if sp.get("scale"):
		rb = rb + (c.sh - 0.5) * 0.24 * c.scaled()
	rough = np.full((Hh * SS, w), 0.66)
	rough[:hm][B] = np.clip(rb, 0.05, 0.95)[B]
	rough[hm:, 3 * cw:] = 0.08
	orm = np.zeros((Hh, W, 4))
	orm[..., 0] = 1.0
	orm[..., 1] = rough.reshape(Hh, SS, W, SS).mean(axis=(1, 3))
	orm[..., 3] = 1.0

	def uv(x, z):
		return ((x - XL) / (XR - XL), (Hs + (z - zlo) / (zhi - zlo) * Hm) / Hh)

	def uv_fan(cell, a, b):
		a = 0.04 + a * 0.92
		b = b * 0.92
		return ((cell + (pad / SS + a * (W / 4 - 2 * pad / SS)) / (W / 4)) / 4, ((b * 0.5 + 0.5) * (Hs - 2 * pad / SS) + pad / SS) / Hh)

	def uv_eye(a, b):
		"""a, b in eye radii from the pupil, a toward the tail, b up."""
		x0, y0, w_, h_ = eye_rect
		return ((x0 + (a / EYE_CELL * 0.5 + 0.5) * w_) / w, 1 - (y0 + (0.5 - b / EYE_CELL * 0.5) * h_) / (Hh * SS))

	# ---- the body
	m = Mesh()
	e = sect
	st = [k * xpe for k in (0.01, 0.03, 0.06, 0.095, 0.135, 0.18, 0.23, 0.285, 0.34, 0.40, 0.46, 0.52, 0.58, 0.64, 0.70, 0.76, 0.82, 0.87, 0.92, 0.96, 0.985, 1.0)]
	if sp.get("rings"):        # a body that snakes needs even rings all the way down
		st = sorted(set(st[:7] + [xpe * k for k in np.linspace(0.23, 0.985, sp["rings"])] + [xpe]))
	z0 = float(top(0.0) + bot(0.0)) / 2
	# The mouth is cut in: forward of its corner the head keeps only what lies above
	# the mouth line (flat underneath, the roof of the mouth), and the lower jaw is a
	# piece of its own holding what lies below, dropped open and pushed forward a
	# little. Roof and jaw top take the dark inside-of-the-mouth paint.
	mx, mz = sp["mouth"]
	gape, jut = sp.get("gape", 0.01), sp.get("jut", 0.003)

	def zmouth(x):
		return z0 + (mz - z0) * min(1.0, max(0.0, x) / mx)

	nose = m.add((0.0, 0.0, z0 + 0.002))
	uvs = {nose: uv(0.004, z0 + 0.003)}
	jaw_tip = m.add((-jut, 0.0, z0 - gape - 0.004))
	uvs[jaw_tip] = uv(0.004, z0 - 0.006)
	rings, jaws = [], []
	jaw_done = False
	for x in st:
		t_, b_, w_ = float(top(x)), float(bot(x)), float(wid(x))
		zc, hh = (t_ + b_) / 2, (t_ - b_) / 2
		in_mouth = x < mx
		zm = zmouth(x)
		open_ = gape * max(0.0, 1 - x / mx)
		ring, jaw = [], []
		jaw_end = not in_mouth and not jaw_done
		jaw_done = not in_mouth
		for k in range(RING):
			th = 2 * math.pi * k / RING
			sn, cs = math.sin(th), math.cos(th)
			y = w_ * math.copysign(abs(sn) ** e, sn) * (1 + sp.get("shoulder", 0.12) * cs)
			z = zc + hh * math.copysign(abs(cs) ** e, cs)
			skin = uv(x, zc + (z - zc) * 0.95)
			inside = uv(max(x, 0.004), zm - 0.0015)
			i = m.add((x, y, max(z, zm) if in_mouth else z))
			uvs[i] = inside if in_mouth and z < zm else skin
			ring.append(i)
			if in_mouth or jaw_end:                      # the jaw runs one ring past the corner, into the head
				j = m.add((x - jut * max(0.0, 1 - x / mx), y, min(z, zm) - open_))
				uvs[j] = inside if z > zm else skin
				jaw.append(j)
		if jaw:
			jaws.append(jaw)
		rings.append(ring)
	tailv = m.add((xpe + 0.012, 0.0, cz))
	uvs[tailv] = uv(xpe + 0.008, cz)
	for k in range(RING):
		k2 = (k + 1) % RING
		m.face((nose, rings[0][k], rings[0][k2]), [uvs[nose], uvs[rings[0][k]], uvs[rings[0][k2]]])
		for a, b in zip(rings, rings[1:]):
			idx = (a[k], b[k], b[k2], a[k2])
			m.face(idx, [uvs[i] for i in idx])
		idx = (rings[-1][k], tailv, rings[-1][k2])
		m.face(idx, [uvs[i] for i in idx])
		m.face((jaw_tip, jaws[0][k], jaws[0][k2]), [uvs[jaw_tip], uvs[jaws[0][k]], uvs[jaws[0][k2]]])
		for a, b in zip(jaws, jaws[1:]):
			idx = (a[k], b[k], b[k2], a[k2])
			m.face(idx, [uvs[i] for i in idx])

	# ---- eyes: a low dome each side, lying along the skin so nothing stands off the head
	# from above or in front. It swells a little in the middle to catch a real highlight,
	# and its rim tucks in under the skin all the way round.
	at = np.array(sp["eye_at"])
	n = skin_normal(ex, ez)
	back = np.array((1.0, 0.0, 0.0)) - n * n[0]
	back /= np.linalg.norm(back)
	up = np.cross(back, n)
	up *= math.copysign(1.0, up[2])

	def skin_drop(p):
		"""How far under p, straight in, the skin is."""
		lo, hi = 0.0, er * 2.5
		for _ in range(24):
			mid = (lo + hi) / 2
			q = p - n * mid
			if q[1] > float(surf_y(q[0], q[2])):
				lo = mid
			else:
				hi = mid
		return hi

	EYE_N = 12
	drop = [skin_drop(at + (back * math.cos(a) + up * math.sin(a)) * er) / er for a in np.linspace(0, 2 * math.pi, EYE_N, endpoint=False)]
	for s in (-1.0, 1.0):
		def eye_v(p):
			return m.add((p[0], s * p[1], p[2]))

		pupil = eye_v(at + n * er * 0.26)
		loops = []
		for rad, lift in ((0.38, 0.225), (0.72, 0.135), (1.0, 0.02), (1.16, -0.14)):
			loop = []
			for k in range(EYE_N):
				a = 2 * math.pi * k / EYE_N
				ca, sa = math.cos(a), math.sin(a)
				loop.append((eye_v(at + (back * ca + up * sa) * er * rad + n * er * (lift - drop[k] * rad * rad)), uv_eye(ca * rad, sa * rad)))
			loops.append(loop)
		for k in range(EYE_N):
			k2 = (k + 1) % EYE_N
			m.face((pupil, loops[0][k][0], loops[0][k2][0]), [uv_eye(0, 0), loops[0][k][1], loops[0][k2][1]])
			for la, lb in zip(loops, loops[1:]):
				m.face((la[k][0], lb[k][0], lb[k2][0], la[k2][0]), [la[k][1], lb[k][1], lb[k2][1], la[k2][1]])

	# ---- the fin sheet: a band over the back, one under the belly, the tail
	def band(fins, edge, sign, zout):
		if not fins:
			return
		xa = max(0.0, min(f["x0"] for f in fins) - 0.012)
		xb = xpe - 0.02
		prev = None
		for x in np.linspace(xa, xb, sp.get("rings", 9)):
			zin = float(edge(x)) - sign * min(0.02, 0.35 * float(top(x) - bot(x)) / 2)
			cur = (m.add((x, 0.0, zin)), m.add((x, 0.0, zout)), uv(x, zin), uv(x, zout))
			if prev:
				m.face((prev[0], cur[0], cur[1], prev[1]), [prev[2], cur[2], cur[3], prev[3]], 1, False)
			prev = cur

	band(ups, top, 1.0, zhi - 0.003)
	band(dns, bot, -1.0, zlo + 0.003)
	za, zb = max(zlo + 0.003, cz - cau["h"] - 0.008), min(zhi - 0.003, cz + cau["h"] + 0.008)
	prev = None
	for x in (xpe - 0.03, xpe + (1 - xpe) * 0.3, xpe + (1 - xpe) * 0.65, 1.008):
		cur = (m.add((x, 0.0, za)), m.add((x, 0.0, zb)), uv(x, za), uv(x, zb))
		if prev:
			m.face((prev[0], cur[0], cur[1], prev[1]), [prev[2], cur[2], cur[3], prev[3]], 1, False)
		prev = cur

	# ---- paired fins
	def card(cell, root, D, A0, length, half):
		D = np.array(D, float)
		D /= np.linalg.norm(D)
		Aa = np.array(A0, float)
		Aa = Aa - D * Aa.dot(D)
		Aa /= np.linalg.norm(Aa)
		P = np.array(root, float)
		pts = [P - Aa * half, P + D * length - Aa * half, P + D * length + Aa * half, P + Aa * half]
		m.face([m.add(p) for p in pts], [uv_fan(cell, 0, -1), uv_fan(cell, 1, -1), uv_fan(cell, 1, 1), uv_fan(cell, 0, 1)], 1, False)

	pc, pv = sp["pectoral"], sp["pelvic"]
	for s in (-1.0, 1.0):
		x, z = pc["at"]
		out, dn = math.radians(pc.get("out", 32)), math.radians(pc.get("down", 18))
		card(0, (x, s * float(wid(x)) * pc.get("on", 0.86), z),
			(-math.cos(out) * math.cos(dn), s * math.sin(out), -math.sin(dn)), (0, 0, 1), pc["len"], pc["len"] * pc.get("wide", 0.42))
		if not pv:                 # (eels have none)
			continue
		x = pv["at"]
		out, dn = math.radians(pv.get("out", 24)), math.radians(pv.get("down", 38))
		card(1, (x, s * float(wid(x)) * pv.get("on", 0.3), float(bot(x)) + 0.012),
			(-math.cos(dn), s * math.sin(out) * math.sin(dn), -math.sin(dn) * math.cos(out)), (1, 0, 0), pv["len"], pv["len"] * pv.get("wide", 0.36))

	# ---- whiskers
	sw = (2.5 / 4, (Hs * 0.2) / Hh)
	for pts, radii in sp.get("barbels", []):
		for s in (-1.0, 1.0):
			P = [np.array((p[0], p[1] * s, p[2]), float) for p in pts]
			rs = []
			for i, p in enumerate(P):
				d = P[min(i + 1, len(P) - 1)] - P[max(i - 1, 0)]
				d /= np.linalg.norm(d)
				u = np.cross(d, (0.3, 0.2, 1.0))
				u /= np.linalg.norm(u)
				v = np.cross(d, u)
				rs.append([m.add(p + (u * math.cos(a) + v * math.sin(a)) * radii[i]) for a in (0.0, 2.094, 4.189)])
			for a, b in zip(rs, rs[1:]):
				for k in range(3):
					m.face((a[k], b[k], b[(k + 1) % 3], a[(k + 1) % 3]), [sw] * 4)

	# centre on the body and turn the nose to +X (everything above counts x back from the nose)
	zmid = float((top(xd) + bot(xd))[np.argmax(top(xd) - bot(xd))]) / 2
	m.v = [(0.5 - x, y, z - zmid) for x, y, z in m.v]
	return m, img, nrm, orm


# ------------------------------------------------------------------ markings

def lateral_line(c, dip=0.0, k=0.8, hi=0.56):
	"""The lateral line: a thin row of darker scales from the gill cover to the tail."""
	x = c.X
	t = np.clip((x - c.xg) / (c.xpe - c.xg), 0.0, 1.0)
	zl = c.bot + (c.top - c.bot) * (hi - dip * np.sin(np.pi * t) ** 0.8)
	c.mul(k, sm(0.004, 0.0015, np.abs(c.Z - zl)) * c.body())


def teardrop(c, w=0.009, k=0.85, lean=0.012):
	"""The dark bar under the eye of pickerel and banded sunfish."""
	ex, ez, er = c.sp["eye"]
	c.blend(c.sp["dark"], c.stroke(ex, ez - er, ex - lean, float(c.botc(ex)) + 0.01, w) * k)


def largemouth_marks(band=(0.09, 0.12, 0.06), strength=0.88):
	def fn(c):
		Xc, Zc = c.cells()
		Tc = c.t_at(Xc, Zc)
		n = fbm(Xc, Zc, 0.07, 5, 2)
		lump = 0.5 + 0.5 * np.sin(Xc * 2 * np.pi / 0.085 + 4.0 * fbm(Xc, Zc * 0.0, 0.11, 3, 1))
		wb = 0.03 + 0.11 * lump * (0.15 + 1.3 * n) + 0.03 * sm(0.55, 0.85, Xc)
		on = sm(c.xg - 0.05, c.xg + 0.04, Xc)
		drift = 0.07 * (fbm(Xc, Zc * 0.0, 0.16, 29, 2) - 0.5)       # the stripe wanders a little
		ragged = 0.75 + 0.25 * (_hash(np.floor(Xc * 900).astype(np.int64), np.floor(Zc * 900).astype(np.int64), 8) > 0.25)
		c.blend(band, sm(wb + 0.012, wb - 0.012, np.abs(Tc - 0.53 + drift)) * on * strength * ragged)
		# the stripe carries on through the eye to the snout
		ex, ez, er = c.sp["eye"]
		c.blend(band, c.stroke(0.02, ez - er * 0.9, c.xg, float(c.botc(c.xg) + (c.topc(c.xg) - c.botc(c.xg)) * 0.53), 0.011) * (1 - on) * 0.38)
		# broken dark mottling on the back, rows of dark scales under the stripe
		c.blend(band, (Tc > 0.66) * (fbm(Xc, Zc, 0.04, 11, 2) < 0.43) * c.body() * 0.42)
		h = _hash(np.floor(Xc * 900).astype(np.int64), np.floor(Zc * 900).astype(np.int64), 3)
		c.blend(band, (Tc > 0.17) * (Tc < 0.40) * (h < 0.3) * c.body() * 0.3)
		lateral_line(c, 0.0, 0.9)
	return fn


def crappie_marks(c):
	black = (0.05, 0.06, 0.04)
	Xc, Zc = c.cells()
	Tc = c.t_at(Xc, Zc)
	v = fbm(Xc, Zc, 0.036, 3, 2) * 0.65 + _hash(np.floor(Xc * 700).astype(np.int64), np.floor(Zc * 700).astype(np.int64), 9) * 0.35
	dens = np.interp(Tc, [0.0, 0.07, 0.2, 0.45, 0.75, 1.0], [0.0, 0.0, 0.14, 0.30, 0.42, 0.62])
	thr = 0.5 + (dens - 0.5) * 0.62
	on = sm(0.03, 0.09, c.X)
	c.blend(black, sm(thr + 0.035, thr - 0.035, v) * on * 0.92)
	# the head is marked finer than the body, the cheek stays pale gold
	hv = c.fbm(0.02, 21, 3)
	hd = np.interp(c.T, [0.0, 0.25, 0.6, 1.0], [0.0, 0.12, 0.34, 0.6])
	c.blend(black, (hv < 0.5 + (hd - 0.5) * 0.5) * (1 - c.body()) * on * 0.8)
	lateral_line(c, -0.06, 0.85, 0.60)


def pickerel_marks(c):
	d1, d2 = voronoi(c.X / 2.6 + c.fbm(0.05, 2, 2) * 0.01, c.Z, 0.0175, 4)
	net = sm(0.17, 0.05, d2 - d1)
	on = sm(c.xg - 0.03, c.xg + 0.03, c.X) * sm(0.14, 0.26, c.T) * sm(0.93, 0.8, c.T)
	c.blend(c.sp["dark"], net * on * 0.82)
	c.blend((0.78, 0.80, 0.40), sm(0.25, 0.6, d2 - d1) * on * 0.35)      # brassy links
	c.blend(c.sp["dark"], (c.fbm(0.03, 8, 2, 2.0) < 0.45) * (1 - c.body()) * sm(0.45, 0.6, c.T) * 0.4)
	teardrop(c, 0.008, 0.9, 0.004)


def perch_marks(c):
	dark = c.sp["dark"]
	wob = (c.fbm(0.03, 6, 2) - 0.5) * 0.012
	M = np.zeros_like(c.X)
	for i in range(7):
		xi = 0.255 + i * 0.094
		reach = 0.20 if i % 2 == 0 else 0.34
		half = (0.021 - 0.002 * i) * np.clip((c.T - reach) / 0.5, 0.0, 1.0) ** 0.6
		M = np.maximum(M, sm(half, half * 0.6, np.abs(c.X - xi + wob + (1 - c.T) * 0.012)) * (half > 0.001))
	c.blend(dark, M * 0.9)
	lateral_line(c, -0.05, 0.88, 0.62)


def bullhead_marks(c):
	n = c.fbm(0.048, 2, 3, 1.4)
	up = sm(0.2, 0.45, c.T)
	c.blend(c.sp["dark"], sm(0.47, 0.40, n) * up * 0.55)
	c.blend((0.60, 0.50, 0.27), sm(0.58, 0.68, n) * up * sm(0.95, 0.7, c.T) * 0.4)
	c.mul(0.82, (c.fbm(0.006, 12, 1) < 0.3) * up)
	lateral_line(c, 0.0, 0.85, 0.55)


def sunfish_marks(c):
	dark = c.sp["dark"]
	Xc, Zc = c.cells()
	Tc = c.t_at(Xc, Zc)
	wob = (fbm(Xc, Zc, 0.04, 6, 2) - 0.5) * 0.02
	M = np.zeros_like(c.X)
	for i in range(6):
		xi = 0.33 + i * 0.088
		M = np.maximum(M, (np.abs(Xc - xi + wob) < 0.021 - 0.002 * i).astype(float))
	c.blend(dark, M * sm(0.04, 0.14, Tc) * 0.8)
	# rows of pale gold-green flecks, one to a scale
	h = _hash(np.floor(Xc * 800).astype(np.int64), np.floor(Zc * 800).astype(np.int64), 5)
	fleck = sm(0.0055, 0.003, np.hypot(c.X - Xc, c.Z - Zc)) * (h < 0.42) * c.body() * sm(0.08, 0.2, c.T) * sm(0.95, 0.8, c.T)
	c.blend((0.80, 0.82, 0.56), fleck * 0.75)
	c.blend((0.62, 0.50, 0.62), fleck * (h < 0.12) * 0.5)      # a few catch the light purple
	c.blend(dark, (c.fbm(0.018, 23, 2) < 0.43) * (1 - c.body()) * sm(0.3, 0.6, c.T) * 0.35)   # a mottled head
	teardrop(c, 0.011, 0.9)
	# the ear flap: a black spot with a pale edge
	ez = c.sp["eye"][1]
	d = c.disk(c.xg - 0.012, ez - 0.004, 0.02)
	c.blend((0.78, 0.76, 0.52), sm(1.35, 1.1, d) * 0.7)
	c.blend((0.04, 0.04, 0.04), sm(1.0, 0.85, d))


def smallmouth_marks(c):
	dark = c.sp["dark"]
	Xc, Zc = c.cells()
	Tc = c.t_at(Xc, Zc)
	wob = (fbm(Xc, Zc, 0.05, 6, 2) - 0.5) * 0.03
	ph = ((Xc + wob - 0.30) / 0.05) % 1.0
	c.blend(dark, (np.abs(ph - 0.5) < 0.2) * (Tc > 0.2) * (Tc < 0.9) * c.body() * (0.3 + 0.35 * fbm(Xc, Zc, 0.06, 2, 2)))
	ex, ez, er = c.sp["eye"]
	for dz in (0.012, -0.022, -0.055):      # three bars fanning back over the cheek
		c.blend(dark, c.stroke(ex + er, ez + dz * 0.2, c.xg - 0.02, ez + dz, 0.006) * 0.55)
	lateral_line(c, 0.0, 0.9)


def shiner_marks(c):
	c.blend((0.36, 0.36, 0.18), sm(0.035, 0.0, np.abs(c.T - 0.6)) * c.body() * 0.25)   # the dusky side stripe of a young one
	lateral_line(c, 0.24, 0.72, 0.55)


def killifish_marks(c):
	ph = ((c.X - 0.34) / 0.037) % 1.0
	on = (c.X > 0.34) * (c.X < c.xpe) * sm(0.12, 0.25, c.T) * sm(0.92, 0.75, c.T)
	c.blend((0.82, 0.84, 0.70), (np.abs(ph - 0.5) < 0.16) * on * 0.6)
	h = c.fbm(0.012, 4, 1)
	c.blend((0.86, 0.84, 0.62), (h > 0.72) * sm(0.2, 0.4, c.T) * 0.45)


# ------------------------------------------------------------------ species

def fin(side, x0, x1, env, colr, lean=0.4, spines=(0, 0.0, 0.0), rays=12):
	return {"side": side, "x0": x0, "x1": x1, "env": env, "col": colr, "lean": lean, "spines": spines, "rays": rays}


def fan(at, length, colr, **kw):
	return dict({"at": at, "len": length, "col": colr}, **kw)


SPECIES = {}

# Largemouth bass, Micropterus salmoides: jaw runs back past the eye, spiny and soft
# dorsal nearly separate, ragged dark stripe down an olive side.
_lm_fin = (0.30, 0.35, 0.17)
SPECIES["species/largemouth_bass"] = dict(
	top=[(0, 0.004), (0.03, 0.032), (0.10, 0.072), (0.22, 0.112), (0.36, 0.128), (0.50, 0.118), (0.65, 0.088), (0.76, 0.060), (0.84, 0.050)],
	bot=[(0, -0.004), (0.02, -0.034), (0.08, -0.072), (0.20, -0.108), (0.36, -0.128), (0.50, -0.122), (0.62, -0.094), (0.74, -0.060), (0.84, -0.048)],
	wid=[(0, 0.004), (0.03, 0.032), (0.10, 0.056), (0.25, 0.076), (0.40, 0.076), (0.60, 0.054), (0.75, 0.030), (0.84, 0.016)],
	grad=[(0.0, (0.96, 0.95, 0.88)), (0.16, (0.93, 0.93, 0.82)), (0.34, (0.72, 0.76, 0.46)), (0.52, (0.50, 0.58, 0.26)),
		(0.74, (0.32, 0.41, 0.16)), (0.9, (0.19, 0.25, 0.10)), (1.0, (0.13, 0.17, 0.08))],
	scale=(0.0145, 0.14), gill=0.27, eye=(0.108, 0.044, 0.021), iris=(0.74, 0.52, 0.22), mouth=(0.135, -0.052), mouth_w=0.0055,
	dark=(0.09, 0.12, 0.06), marks=largemouth_marks(),
	fins=[
		fin(1, 0.36, 0.555, [(0, 0.012), (0.12, 0.05), (0.32, 0.074), (0.6, 0.058), (0.85, 0.028), (1, 0.014)], plain(_lm_fin, (0.24, 0.28, 0.14)), 0.35, (10, 1.0, 0.3)),
		fin(1, 0.56, 0.725, [(0, 0.03), (0.2, 0.074), (0.5, 0.088), (0.8, 0.07), (1, 0.03)], plain(_lm_fin, (0.25, 0.30, 0.15), 0.25), 0.45, rays=13),
		fin(-1, 0.585, 0.715, [(0, 0.016), (0.2, 0.05), (0.5, 0.078), (0.8, 0.064), (1, 0.03)], plain((0.50, 0.54, 0.30), (0.34, 0.38, 0.20)), 0.5, (3, 0.2, 0.2), 11),
	],
	caudal=dict(h=0.125, fork=0.2, rnd=0.1, col=plain((0.33, 0.38, 0.19), (0.17, 0.20, 0.10), 0.35)),
	pectoral=fan((0.285, -0.028), 0.10, plain((0.62, 0.64, 0.36), (0.50, 0.53, 0.30)), rnd=0.3),
	pelvic=fan(0.335, 0.085, plain((0.86, 0.86, 0.70), (0.66, 0.68, 0.46)), skew=0.25),
)

# Bampy, the old giant of the Swimming Hole: the same fish grown heavy. Deep belly,
# thick shoulders, big head, colours gone dark with age.
_b = dict(SPECIES["species/largemouth_bass"])
_b.update(
	top=[(0, 0.004), (0.03, 0.036), (0.10, 0.082), (0.22, 0.128), (0.36, 0.146), (0.50, 0.134), (0.65, 0.098), (0.76, 0.066), (0.84, 0.056)],
	bot=[(0, -0.004), (0.02, -0.040), (0.08, -0.084), (0.20, -0.132), (0.36, -0.166), (0.48, -0.168), (0.60, -0.130), (0.73, -0.070), (0.84, -0.054)],
	wid=[(0, 0.005), (0.03, 0.040), (0.10, 0.070), (0.25, 0.098), (0.42, 0.102), (0.60, 0.070), (0.75, 0.036), (0.84, 0.019)],
	grad=[(0.0, (0.90, 0.89, 0.80)), (0.14, (0.86, 0.86, 0.72)), (0.32, (0.60, 0.64, 0.38)), (0.52, (0.38, 0.45, 0.20)),
		(0.74, (0.23, 0.30, 0.12)), (0.9, (0.13, 0.18, 0.08)), (1.0, (0.09, 0.12, 0.06))],
	eye=(0.112, 0.050, 0.019), mouth=(0.150, -0.062), mouth_w=0.0065, gill=0.29, marks=largemouth_marks((0.06, 0.08, 0.04), 0.92),
	caudal=dict(h=0.135, fork=0.18, rnd=0.12, col=plain((0.24, 0.29, 0.14), (0.11, 0.13, 0.07), 0.4)),
)
SPECIES["species/bampy"] = _b

# Smallmouth bass, Micropterus dolomieu (not in Turner Pond; kept for the other map).
_sm_fin = (0.42, 0.33, 0.16)
SPECIES["species/smallmouth_bass"] = dict(
	top=[(0, 0.004), (0.03, 0.030), (0.10, 0.066), (0.22, 0.104), (0.36, 0.118), (0.50, 0.110), (0.65, 0.084), (0.76, 0.058), (0.84, 0.048)],
	bot=[(0, -0.004), (0.02, -0.030), (0.08, -0.064), (0.20, -0.098), (0.36, -0.116), (0.50, -0.110), (0.62, -0.088), (0.74, -0.058), (0.84, -0.046)],
	wid=[(0, 0.004), (0.03, 0.030), (0.10, 0.052), (0.25, 0.070), (0.40, 0.070), (0.60, 0.050), (0.75, 0.028), (0.84, 0.015)],
	grad=[(0.0, (0.93, 0.90, 0.78)), (0.16, (0.88, 0.83, 0.66)), (0.36, (0.70, 0.60, 0.36)), (0.56, (0.56, 0.45, 0.22)),
		(0.78, (0.38, 0.30, 0.14)), (1.0, (0.20, 0.16, 0.08))],
	scale=(0.017, 0.16), gill=0.26, eye=(0.10, 0.042, 0.019), iris=(0.80, 0.22, 0.12), mouth=(0.092, -0.040),
	dark=(0.20, 0.15, 0.07), marks=smallmouth_marks,
	fins=[
		fin(1, 0.36, 0.555, [(0, 0.012), (0.15, 0.04), (0.4, 0.056), (0.75, 0.05), (1, 0.04)], plain(_sm_fin, (0.34, 0.26, 0.12)), 0.35, (10, 1.0, 0.25)),
		fin(1, 0.555, 0.725, [(0, 0.04), (0.2, 0.07), (0.5, 0.082), (0.8, 0.066), (1, 0.03)], plain(_sm_fin, (0.30, 0.23, 0.11), 0.25), 0.45, rays=13),
		fin(-1, 0.585, 0.715, [(0, 0.016), (0.2, 0.048), (0.5, 0.072), (0.8, 0.06), (1, 0.03)], plain((0.56, 0.45, 0.24), (0.40, 0.31, 0.16)), 0.5, (3, 0.2, 0.2), 11),
	],
	caudal=dict(h=0.115, fork=0.22, rnd=0.1, col=plain((0.44, 0.35, 0.17), (0.22, 0.17, 0.08), 0.35)),
	pectoral=fan((0.275, -0.026), 0.095, plain((0.66, 0.56, 0.32), (0.54, 0.44, 0.24)), rnd=0.3),
	pelvic=fan(0.33, 0.08, plain((0.84, 0.78, 0.60), (0.62, 0.52, 0.32)), skew=0.25),
)

# Black crappie, Pomoxis nigromaculatus: deep and thin as a plate, dished forehead,
# dorsal and anal fins nearly mirror each other. Turner Pond's run green-gold under
# black mottling, with pale green spots through dark fins.
_cr_spot = spotted((0.10, 0.12, 0.07), (0.66, 0.72, 0.38), 9, 4.2, 0.36, (0.34, 0.42, 0.30))
SPECIES["species/black_crappie"] = dict(
	top=[(0, 0.004), (0.035, 0.026), (0.09, 0.040), (0.15, 0.066), (0.23, 0.136), (0.33, 0.190), (0.45, 0.208), (0.57, 0.186), (0.69, 0.122), (0.77, 0.066), (0.83, 0.050)],
	bot=[(0, -0.004), (0.03, -0.042), (0.10, -0.092), (0.20, -0.150), (0.32, -0.192), (0.44, -0.202), (0.56, -0.176), (0.68, -0.116), (0.77, -0.060), (0.83, -0.048)],
	wid=[(0, 0.004), (0.03, 0.022), (0.10, 0.038), (0.25, 0.052), (0.42, 0.054), (0.60, 0.040), (0.75, 0.022), (0.83, 0.013)],
	grad=[(0.0, (0.92, 0.92, 0.76)), (0.10, (0.88, 0.89, 0.66)), (0.30, (0.78, 0.80, 0.44)), (0.52, (0.66, 0.69, 0.31)),
		(0.74, (0.47, 0.52, 0.21)), (0.9, (0.26, 0.31, 0.13)), (1.0, (0.12, 0.15, 0.08))],
	scale=(0.0155, 0.20), gill=0.275, eye=(0.108, 0.036, 0.029), iris=(0.82, 0.68, 0.24), mouth=(0.088, -0.050),
	dark=(0.05, 0.06, 0.04), marks=crappie_marks, sect=0.95, shoulder=0.06,
	fins=[
		fin(1, 0.355, 0.725, [(0, 0.016), (0.12, 0.050), (0.30, 0.096), (0.52, 0.142), (0.72, 0.150), (0.9, 0.11), (1, 0.05)], _cr_spot, 0.32, (8, 0.36, 0.22), 15),
		fin(-1, 0.385, 0.725, [(0, 0.016), (0.12, 0.052), (0.30, 0.096), (0.52, 0.136), (0.72, 0.142), (0.9, 0.10), (1, 0.05)], _cr_spot, 0.36, (6, 0.30, 0.22), 17),
	],
	caudal=dict(h=0.15, fork=0.2, rnd=0.12, col=spotted((0.11, 0.13, 0.08), (0.62, 0.68, 0.36), 9, 3.6, 0.36, (0.20, 0.25, 0.16))),
	pectoral=fan((0.295, -0.040), 0.125, plain((0.66, 0.68, 0.34), (0.52, 0.56, 0.28)), rnd=0.4, wide=0.34),
	pelvic=fan(0.315, 0.115, plain((0.86, 0.86, 0.52), (0.62, 0.66, 0.34), 0.3), skew=0.3),
)

# Chain pickerel, Esox niger: a long duck-billed arrow, fins set far back, dark
# chain links over brassy green, a black bar straight down from the eye.
_pk_fin = (0.47, 0.50, 0.25)
SPECIES["species/chain_pickerel"] = dict(
	tex=(1024, 256),
	top=[(0, 0.004), (0.03, 0.016), (0.12, 0.035), (0.20, 0.051), (0.30, 0.062), (0.50, 0.069), (0.68, 0.065), (0.78, 0.050), (0.86, 0.030)],
	bot=[(0, -0.004), (0.03, -0.020), (0.12, -0.040), (0.22, -0.058), (0.40, -0.071), (0.60, -0.070), (0.74, -0.056), (0.86, -0.028)],
	wid=[(0, 0.004), (0.03, 0.020), (0.12, 0.034), (0.25, 0.044), (0.50, 0.047), (0.70, 0.038), (0.80, 0.024), (0.86, 0.012)],
	grad=[(0.0, (0.95, 0.94, 0.84)), (0.16, (0.90, 0.90, 0.72)), (0.34, (0.72, 0.74, 0.38)), (0.6, (0.60, 0.64, 0.27)),
		(0.84, (0.34, 0.40, 0.15)), (1.0, (0.15, 0.20, 0.08))],
	scale=(0.009, 0.08), gill=0.275, eye=(0.142, 0.031, 0.0135), iris=(0.92, 0.82, 0.30), mouth=(0.125, -0.014), mouth_w=0.0035,
	dark=(0.11, 0.16, 0.06), marks=pickerel_marks, sect=0.95, shoulder=0.05,
	fins=[
		fin(1, 0.665, 0.79, [(0, 0.02), (0.25, 0.062), (0.55, 0.076), (0.85, 0.06), (1, 0.03)], plain(_pk_fin, (0.36, 0.40, 0.19), 0.2), 0.55, rays=14),
		fin(-1, 0.665, 0.785, [(0, 0.016), (0.25, 0.056), (0.55, 0.07), (0.85, 0.056), (1, 0.03)], plain((0.60, 0.60, 0.32), (0.44, 0.46, 0.22)), 0.55, rays=13),
	],
	caudal=dict(h=0.088, fork=0.46, fp=1.1, rnd=0.06, col=plain((0.44, 0.48, 0.22), (0.25, 0.29, 0.12), 0.3), rays=19),
	pectoral=fan((0.285, -0.046), 0.07, plain((0.70, 0.70, 0.42), (0.58, 0.58, 0.32)), rnd=0.35, down=30, out=22),
	pelvic=fan(0.49, 0.062, plain((0.74, 0.72, 0.44), (0.58, 0.58, 0.32)), skew=0.2),
)

# Yellow perch, Perca flavescens: gold sides, olive saddles tapering toward the
# belly, two separate dorsals with a dark blotch at the back of the first, orange
# fins underneath.
_orange = (0.93, 0.46, 0.12)


def _perch_dorsal(u, v, X, Z):
	c_ = plain((0.36, 0.38, 0.17), (0.28, 0.30, 0.13))(u, v, X, Z)
	k = (sm(0.68, 0.84, u) * sm(0.75, 0.3, v))[..., None]
	return c_ * (1 - k) + col((0.06, 0.07, 0.04)) * k


SPECIES["species/yellow_perch"] = dict(
	top=[(0, 0.004), (0.04, 0.030), (0.12, 0.064), (0.20, 0.104), (0.30, 0.124), (0.45, 0.114), (0.60, 0.090), (0.75, 0.056), (0.85, 0.036)],
	bot=[(0, -0.004), (0.03, -0.030), (0.10, -0.068), (0.22, -0.104), (0.36, -0.118), (0.50, -0.108), (0.64, -0.080), (0.76, -0.050), (0.85, -0.034)],
	wid=[(0, 0.004), (0.03, 0.026), (0.10, 0.044), (0.25, 0.060), (0.40, 0.060), (0.60, 0.044), (0.76, 0.024), (0.85, 0.013)],
	grad=[(0.0, (0.97, 0.96, 0.90)), (0.14, (0.95, 0.90, 0.66)), (0.32, (0.90, 0.78, 0.30)), (0.58, (0.84, 0.72, 0.21)),
		(0.8, (0.52, 0.52, 0.17)), (1.0, (0.22, 0.27, 0.10))],
	scale=(0.014, 0.14), gill=0.25, eye=(0.088, 0.030, 0.019), iris=(0.90, 0.76, 0.26), mouth=(0.078, -0.030),
	dark=(0.13, 0.16, 0.06), marks=perch_marks,
	fins=[
		fin(1, 0.275, 0.525, [(0, 0.02), (0.12, 0.06), (0.3, 0.084), (0.6, 0.07), (0.85, 0.04), (1, 0.016)], _perch_dorsal, 0.3, (13, 1.0, 0.25)),
		fin(1, 0.555, 0.715, [(0, 0.04), (0.2, 0.07), (0.5, 0.072), (0.8, 0.05), (1, 0.024)], plain((0.50, 0.50, 0.20), (0.38, 0.40, 0.16)), 0.45, rays=13),
		fin(-1, 0.585, 0.695, [(0, 0.02), (0.25, 0.06), (0.55, 0.07), (0.85, 0.05), (1, 0.024)], plain(_orange, (0.96, 0.62, 0.20)), 0.5, (2, 0.15, 0.2), 8),
	],
	caudal=dict(h=0.10, fork=0.3, rnd=0.08, col=plain((0.56, 0.54, 0.22), (0.34, 0.36, 0.15), 0.25)),
	pectoral=fan((0.27, -0.034), 0.085, plain((0.86, 0.72, 0.36), (0.78, 0.64, 0.30)), rnd=0.35),
	pelvic=fan(0.315, 0.088, plain(_orange, (0.97, 0.60, 0.18)), skew=0.25),
)

# Brown bullhead, Ameiurus nebulosus: broad flat head, eight dark whiskers, a spine
# in the short dorsal, a fleshy adipose fin, long anal fin, square tail, no scales.
_bh_fin = (0.24, 0.19, 0.11)
SPECIES["species/brown_bullhead"] = dict(
	top=[(0, 0.006), (0.015, 0.030), (0.08, 0.054), (0.20, 0.094), (0.30, 0.112), (0.45, 0.106), (0.60, 0.086), (0.75, 0.060), (0.85, 0.045)],
	bot=[(0, -0.006), (0.015, -0.026), (0.08, -0.050), (0.20, -0.092), (0.35, -0.114), (0.50, -0.108), (0.62, -0.084), (0.75, -0.055), (0.85, -0.042)],
	wid=[(0, 0.012), (0.02, 0.058), (0.10, 0.086), (0.22, 0.092), (0.40, 0.076), (0.60, 0.046), (0.75, 0.025), (0.85, 0.013)],
	grad=[(0.0, (0.94, 0.89, 0.70)), (0.16, (0.90, 0.83, 0.58)), (0.34, (0.66, 0.56, 0.32)), (0.56, (0.44, 0.36, 0.19)),
		(0.8, (0.29, 0.23, 0.12)), (1.0, (0.17, 0.13, 0.07))],
	gill=0.235, eye=(0.078, 0.036, 0.0105), iris=(0.62, 0.54, 0.30), mouth=(0.045, -0.012),
	dark=(0.14, 0.10, 0.06), marks=bullhead_marks, sect=0.8, shoulder=0.0, swatch=(0.10, 0.08, 0.05),
	fins=[
		fin(1, 0.335, 0.435, [(0, 0.05), (0.2, 0.095), (0.5, 0.10), (0.8, 0.075), (1, 0.03)], plain(_bh_fin, (0.17, 0.13, 0.08), 0.2), 0.3, (1, 0.14, 0.0), 6),
		fin(1, 0.665, 0.745, [(0, 0.008), (0.3, 0.026), (0.7, 0.034), (1, 0.020)], plain((0.26, 0.20, 0.11)), 1.1, rays=0),
		fin(-1, 0.545, 0.765, [(0, 0.02), (0.15, 0.056), (0.5, 0.074), (0.85, 0.06), (1, 0.028)], plain((0.36, 0.29, 0.16), (0.20, 0.16, 0.09), 0.2), 0.35, rays=21),
	],
	caudal=dict(h=0.098, fork=0.05, fp=1.0, rnd=0.10, spread=0.8, col=plain((0.30, 0.24, 0.13), (0.15, 0.12, 0.07), 0.3), rays=17),
	pectoral=fan((0.245, -0.048), 0.085, plain((0.34, 0.27, 0.15), (0.22, 0.17, 0.10)), rnd=0.3, out=42, down=14),
	pelvic=fan(0.475, 0.066, plain((0.56, 0.47, 0.28), (0.36, 0.29, 0.16)), rnd=0.4),
	barbels=[
		([(0.030, 0.056, -0.006), (0.062, 0.100, -0.020), (0.130, 0.124, -0.050), (0.190, 0.118, -0.078)], [0.0065, 0.0055, 0.004, 0.0015]),
		([(0.034, 0.030, 0.030), (0.038, 0.040, 0.064), (0.054, 0.046, 0.086)], [0.0045, 0.0035, 0.0012]),
		([(0.030, 0.036, -0.028), (0.046, 0.050, -0.074), (0.072, 0.054, -0.100)], [0.0045, 0.0035, 0.0012]),
		([(0.026, 0.014, -0.030), (0.036, 0.020, -0.068), (0.056, 0.022, -0.088)], [0.004, 0.003, 0.0012]),
	],
)

# Banded sunfish, Enneacanthus obesus: a small round sunfish with a rounded tail
# (the others' are forked), dark bars, pale flecks, a black ear spot and a bar under the eye.
_bs_spot = spotted((0.15, 0.16, 0.09), (0.66, 0.68, 0.44), 9, 3.2, 0.30)
SPECIES["species/banded_sunfish"] = dict(
	top=[(0, 0.004), (0.04, 0.046), (0.12, 0.110), (0.22, 0.170), (0.36, 0.212), (0.50, 0.208), (0.62, 0.168), (0.74, 0.096), (0.82, 0.062)],
	bot=[(0, -0.004), (0.04, -0.050), (0.12, -0.110), (0.24, -0.178), (0.38, -0.214), (0.50, -0.204), (0.62, -0.158), (0.73, -0.090), (0.82, -0.058)],
	wid=[(0, 0.005), (0.03, 0.030), (0.10, 0.050), (0.25, 0.066), (0.42, 0.066), (0.60, 0.046), (0.74, 0.026), (0.82, 0.015)],
	grad=[(0.0, (0.82, 0.76, 0.50)), (0.14, (0.76, 0.72, 0.46)), (0.36, (0.56, 0.56, 0.32)), (0.6, (0.40, 0.42, 0.22)),
		(0.84, (0.25, 0.28, 0.14)), (1.0, (0.13, 0.15, 0.08))],
	scale=(0.026, 0.16), gill=0.31, eye=(0.122, 0.040, 0.030), iris=(0.60, 0.38, 0.18), mouth=(0.062, -0.038),
	dark=(0.08, 0.09, 0.05), marks=sunfish_marks, sect=0.95, shoulder=0.06,
	fins=[
		fin(1, 0.335, 0.745, [(0, 0.016), (0.1, 0.05), (0.3, 0.07), (0.52, 0.074), (0.7, 0.108), (0.88, 0.10), (1, 0.05)], _bs_spot, 0.3, (9, 0.55, 0.2), 11),
		fin(-1, 0.495, 0.745, [(0, 0.016), (0.15, 0.06), (0.45, 0.10), (0.78, 0.10), (1, 0.05)], _bs_spot, 0.35, (3, 0.28, 0.2), 10),
	],
	caudal=dict(h=0.135, fork=0.0, rnd=0.30, spread=0.7, col=spotted((0.16, 0.17, 0.10), (0.62, 0.64, 0.42), 8, 3.2, 0.30)),
	pectoral=fan((0.33, -0.040), 0.105, plain((0.60, 0.60, 0.36), (0.48, 0.50, 0.28)), rnd=0.45),
	pelvic=fan(0.345, 0.10, plain((0.50, 0.50, 0.30), (0.22, 0.24, 0.14), 0.3), skew=0.25),
)

# Golden shiner, Notemigonus crysoleucas: deep, thin, small-headed minnow with big
# brassy scales, a lateral line that sags toward the belly and a long sickle anal fin.
_gs_fin = (0.80, 0.68, 0.30)
SPECIES["lures/shiners"] = dict(
	tex=(512, 256),
	top=[(0, 0.003), (0.03, 0.024), (0.10, 0.058), (0.22, 0.104), (0.38, 0.128), (0.52, 0.114), (0.66, 0.076), (0.76, 0.046), (0.82, 0.036)],
	bot=[(0, -0.003), (0.03, -0.026), (0.10, -0.070), (0.22, -0.120), (0.38, -0.150), (0.52, -0.140), (0.64, -0.100), (0.75, -0.050), (0.82, -0.034)],
	wid=[(0, 0.004), (0.03, 0.018), (0.10, 0.030), (0.25, 0.040), (0.42, 0.040), (0.60, 0.030), (0.75, 0.016), (0.82, 0.010)],
	grad=[(0.0, (0.97, 0.96, 0.90)), (0.2, (0.94, 0.90, 0.70)), (0.45, (0.88, 0.77, 0.38)), (0.68, (0.76, 0.66, 0.28)),
		(0.86, (0.46, 0.46, 0.18)), (1.0, (0.24, 0.28, 0.11))],
	scale=(0.022, 0.20), gill=0.20, eye=(0.068, 0.016, 0.021), iris=(0.92, 0.86, 0.56), mouth=(0.03, -0.016), mouth_w=0.003,
	dark=(0.30, 0.30, 0.14), marks=shiner_marks, sect=0.95, shoulder=0.05,
	fins=[
		fin(1, 0.47, 0.585, [(0, 0.03), (0.2, 0.10), (0.4, 0.105), (0.75, 0.06), (1, 0.03)], plain(_gs_fin, (0.58, 0.52, 0.24), 0.15), 0.5, rays=8),
		fin(-1, 0.565, 0.745, [(0, 0.03), (0.15, 0.088), (0.4, 0.07), (0.75, 0.04), (1, 0.02)], plain((0.88, 0.72, 0.30), (0.72, 0.56, 0.22)), 0.45, rays=13),
	],
	caudal=dict(h=0.12, fork=0.5, fp=1.1, rnd=0.06, col=plain((0.78, 0.68, 0.30), (0.50, 0.46, 0.20), 0.2), rays=19),
	pectoral=fan((0.21, -0.058), 0.08, plain((0.88, 0.78, 0.40), (0.80, 0.68, 0.32)), rnd=0.3, down=30),
	pelvic=fan(0.425, 0.07, plain((0.90, 0.74, 0.32), (0.78, 0.60, 0.24)), skew=0.25),
)

# Killifish ("mumpers"): stout, flat on top of the head, mouth at the top, fins and
# tail rounded and set well back, thin silver bars down an olive side.
_kf_fin = (0.58, 0.56, 0.28)
SPECIES["lures/mumpers"] = dict(
	tex=(512, 256),
	top=[(0, 0.004), (0.03, 0.020), (0.12, 0.044), (0.30, 0.084), (0.50, 0.094), (0.65, 0.086), (0.76, 0.070), (0.83, 0.060)],
	bot=[(0, -0.004), (0.03, -0.026), (0.12, -0.066), (0.30, -0.110), (0.50, -0.114), (0.65, -0.090), (0.76, -0.068), (0.83, -0.058)],
	wid=[(0, 0.006), (0.03, 0.034), (0.12, 0.056), (0.30, 0.066), (0.50, 0.060), (0.68, 0.040), (0.78, 0.024), (0.83, 0.014)],
	grad=[(0.0, (0.94, 0.88, 0.58)), (0.18, (0.88, 0.82, 0.52)), (0.4, (0.62, 0.62, 0.36)), (0.66, (0.44, 0.47, 0.24)),
		(0.86, (0.29, 0.32, 0.15)), (1.0, (0.18, 0.20, 0.10))],
	scale=(0.02, 0.14), gill=0.24, eye=(0.082, 0.030, 0.018), iris=(0.86, 0.78, 0.42), mouth=(0.032, -0.008), mouth_w=0.003,
	dark=(0.16, 0.18, 0.09), marks=killifish_marks, sect=0.85, shoulder=0.1,
	fins=[
		fin(1, 0.565, 0.705, [(0, 0.03), (0.25, 0.076), (0.6, 0.086), (0.88, 0.064), (1, 0.03)], plain(_kf_fin, (0.40, 0.40, 0.20), 0.2), 0.45, rays=11),
		fin(-1, 0.60, 0.715, [(0, 0.03), (0.25, 0.076), (0.6, 0.084), (0.88, 0.06), (1, 0.03)], plain((0.84, 0.76, 0.40), (0.66, 0.60, 0.30)), 0.45, rays=10),
	],
	caudal=dict(h=0.105, fork=0.0, rnd=0.24, spread=0.7, col=plain((0.60, 0.58, 0.30), (0.38, 0.38, 0.19), 0.25)),
	pectoral=fan((0.25, -0.040), 0.08, plain((0.78, 0.72, 0.40), (0.66, 0.60, 0.32)), rnd=0.45),
	pelvic=fan(0.475, 0.05, plain((0.86, 0.78, 0.42), (0.70, 0.62, 0.32)), rnd=0.4),
)


# ------------------------------------------------------------------ the 'Gwam (map two)

def white_perch_marks(c):
	# faint broken lines along the upper side, silver below
	for k, zt in enumerate((0.62, 0.70, 0.78)):
		w = (c.fbm(0.02, 40 + k, 2) > 0.38) * c.body()
		c.blend((0.36, 0.40, 0.38), sm(0.016, 0.004, np.abs(c.T - zt)) * w * 0.35)
	c.blend((0.92, 0.94, 0.95), sm(0.2, 0.0, np.abs(c.T - 0.35)) * c.body() * 0.25)   # the silver flank
	lateral_line(c, -0.04, 0.85, 0.66)


def bluegill_marks(c):
	dark = c.sp["dark"]
	Xc, Zc = c.cells()
	Tc = c.t_at(Xc, Zc)
	wob = (fbm(Xc, Zc, 0.05, 7, 2) - 0.5) * 0.02
	M = np.zeros_like(c.X)
	for i in range(6):
		xi = 0.32 + i * 0.075
		M = np.maximum(M, (np.abs(Xc - xi + wob) < 0.018).astype(float))
	c.blend(dark, M * sm(0.2, 0.35, Tc) * 0.35)              # faint bars down the side
	c.blend((0.86, 0.56, 0.24), sm(0.3, 0.05, c.T) * sm(0.1, 0.24, c.X) * sm(0.5, 0.3, c.X) * 0.55)   # copper chest
	c.blend((0.30, 0.38, 0.62), sm(0.03, 0.0, np.abs(c.Z - float(c.botc(0.1)) - 0.03)) * (1 - c.body()) * 0.5)   # blue chin
	ez = c.sp["eye"][1]
	d = c.disk(c.xg - 0.004, ez - 0.010, 0.032)                # the ear flap: all black
	c.blend((0.03, 0.03, 0.04), sm(1.0, 0.85, d))
	lateral_line(c, 0.0, 0.9, 0.6)


def pumpkinseed_marks(c):
	Xc, Zc = c.cells()
	h = _hash(np.floor(Xc * 650).astype(np.int64), np.floor(Zc * 650).astype(np.int64), 13)
	spot = sm(0.006, 0.003, np.hypot(c.X - Xc, c.Z - Zc)) * (h < 0.5) * c.body() * sm(0.15, 0.3, c.T) * sm(0.95, 0.8, c.T)
	c.blend((0.88, 0.52, 0.18), spot * 0.8)                    # orange freckles
	c.blend((0.96, 0.62, 0.20), sm(0.32, 0.06, c.T) * c.body() * 0.6)   # the orange belly
	# wavy blue lines across the cheek
	cheek = (1 - c.body()) * sm(0.2, 0.35, c.T) * sm(0.8, 0.6, c.T) * (c.X > 0.03)
	for k in range(4):
		zl = float(c.botc(0.1)) + 0.025 + k * 0.02 + 0.006 * np.sin(c.X * 120 + k)
		c.blend((0.25, 0.50, 0.78), sm(0.004, 0.0015, np.abs(c.Z - zl)) * cheek * 0.85)
	ez = c.sp["eye"][1]
	d = c.disk(c.xg - 0.006, ez - 0.008, 0.026)                # ear flap, black with a red tip
	c.blend((0.03, 0.03, 0.03), sm(1.0, 0.85, d))
	c.blend((0.90, 0.12, 0.08), sm(1.0, 0.8, c.disk(c.xg + 0.012, ez - 0.008, 0.012)))
	lateral_line(c, 0.0, 0.9, 0.6)


def carp_marks(c):
	# big scales, each with a dark rim at its back edge (a net over the side)
	Xc, Zc = c.cells()
	edge = sm(0.0, 0.006, np.abs(c.X - Xc + 0.009)) * 0.0 + sm(0.012, 0.004, c.X - Xc + 0.012)
	c.blend((0.30, 0.22, 0.10), (1 - edge) * c.scaled() * sm(0.15, 0.35, c.T) * 0.45)
	c.blend((0.88, 0.70, 0.36), sm(0.25, 0.45, c.T) * sm(0.75, 0.5, c.T) * c.body() * 0.25)   # brassy shine
	lateral_line(c, 0.0, 0.88, 0.52)


def bowfin_marks(c):
	n = c.fbm(0.04, 51, 3)
	up = sm(0.25, 0.5, c.T)
	c.blend(c.sp["dark"], sm(0.48, 0.38, n) * up * 0.6)        # olive mottling
	c.blend((0.70, 0.74, 0.42), sm(0.6, 0.7, n) * up * sm(0.95, 0.75, c.T) * 0.3)
	# the eyespot at the base of the tail: black, ringed orange
	xt = c.xpe - 0.02
	zt = float(c.topc(xt)) - (float(c.topc(xt)) - float(c.botc(xt))) * 0.28
	d = c.disk(xt, zt, 0.022)
	c.blend((0.92, 0.58, 0.16), sm(1.35, 1.1, d) * 0.85)
	c.blend((0.02, 0.02, 0.02), sm(1.0, 0.85, d))
	c.blend((0.84, 0.86, 0.66), sm(0.2, 0.05, c.T) * c.body() * 0.3)   # pale cream belly


def sucker_marks(c):
	c.blend((0.30, 0.28, 0.22), sm(0.55, 0.85, c.T) * c.body() * 0.35)   # dusky back
	c.mul(0.9, (c.fbm(0.008, 31, 1) < 0.32) * sm(0.4, 0.6, c.T) * c.body())
	lateral_line(c, 0.0, 0.86, 0.5)


def eel_marks(c):
	n = c.fbm(0.03, 71, 3, 2.0)
	up = sm(0.35, 0.6, c.T)
	c.blend(c.sp["dark"], sm(0.50, 0.40, n) * up * 0.16)        # soft muddy clouding, no pattern
	c.blend((0.88, 0.76, 0.36), sm(0.42, 0.24, c.T) * c.body() * 0.30)   # yellow low on the side
	lateral_line(c, 0.0, 0.86, 0.52)


# White perch, Morone americana: deep, silver, a striper's cousin; the two dorsals
# just touch, and a forked tail.
SPECIES["species/white_perch"] = dict(
	top=[(0, 0.004), (0.04, 0.034), (0.12, 0.074), (0.22, 0.120), (0.34, 0.142), (0.48, 0.132), (0.62, 0.098), (0.75, 0.060), (0.85, 0.040)],
	bot=[(0, -0.004), (0.03, -0.034), (0.10, -0.076), (0.22, -0.118), (0.36, -0.134), (0.50, -0.122), (0.64, -0.088), (0.76, -0.054), (0.85, -0.038)],
	wid=[(0, 0.004), (0.03, 0.022), (0.10, 0.038), (0.25, 0.052), (0.40, 0.052), (0.60, 0.038), (0.76, 0.020), (0.85, 0.011)],
	grad=[(0.0, (0.97, 0.97, 0.95)), (0.2, (0.92, 0.93, 0.92)), (0.45, (0.80, 0.82, 0.80)), (0.68, (0.60, 0.64, 0.60)),
		(0.86, (0.40, 0.45, 0.42)), (1.0, (0.24, 0.28, 0.27))],
	scale=(0.016, 0.16), gill=0.26, eye=(0.090, 0.034, 0.022), iris=(0.88, 0.86, 0.78), mouth=(0.07, -0.026),
	dark=(0.20, 0.24, 0.22), marks=white_perch_marks, sect=0.9, shoulder=0.06,
	fins=[
		fin(1, 0.30, 0.50, [(0, 0.016), (0.15, 0.07), (0.35, 0.09), (0.7, 0.06), (1, 0.02)], plain((0.50, 0.54, 0.52), (0.36, 0.40, 0.38)), 0.32, (9, 1.0, 0.25)),
		fin(1, 0.50, 0.68, [(0, 0.02), (0.2, 0.07), (0.5, 0.072), (0.8, 0.05), (1, 0.024)], plain((0.52, 0.56, 0.54), (0.38, 0.42, 0.40)), 0.45, rays=12),
		fin(-1, 0.56, 0.69, [(0, 0.02), (0.25, 0.064), (0.55, 0.072), (0.85, 0.05), (1, 0.024)], plain((0.84, 0.84, 0.80), (0.66, 0.68, 0.64)), 0.5, (3, 0.25, 0.2), 9),
	],
	caudal=dict(h=0.115, fork=0.35, fp=1.05, rnd=0.06, col=plain((0.56, 0.60, 0.58), (0.36, 0.40, 0.38), 0.25)),
	pectoral=fan((0.27, -0.03), 0.085, plain((0.86, 0.86, 0.82), (0.72, 0.74, 0.70)), rnd=0.35),
	pelvic=fan(0.32, 0.08, plain((0.92, 0.92, 0.88), (0.76, 0.76, 0.72)), skew=0.25),
)

# Bluegill, Lepomis macrochirus: round as a dinner plate, an all-black ear flap, a
# dark blotch at the back of the soft dorsal, coppery chest, slightly forked tail.
def _bg_dorsal(u, v, X, Z):
	c_ = plain((0.30, 0.36, 0.30), (0.22, 0.27, 0.22))(u, v, X, Z)
	k = (sm(0.78, 0.92, u) * sm(0.85, 0.35, v))[..., None]
	return c_ * (1 - k) + col((0.05, 0.06, 0.05)) * k


SPECIES["species/bluegill"] = dict(
	top=[(0, 0.004), (0.04, 0.050), (0.12, 0.118), (0.22, 0.184), (0.36, 0.226), (0.50, 0.220), (0.62, 0.176), (0.74, 0.100), (0.82, 0.062)],
	bot=[(0, -0.004), (0.04, -0.054), (0.12, -0.118), (0.24, -0.188), (0.38, -0.224), (0.50, -0.212), (0.62, -0.160), (0.73, -0.092), (0.82, -0.058)],
	wid=[(0, 0.005), (0.03, 0.028), (0.10, 0.046), (0.25, 0.060), (0.42, 0.060), (0.60, 0.042), (0.74, 0.024), (0.82, 0.014)],
	grad=[(0.0, (0.94, 0.86, 0.62)), (0.14, (0.86, 0.78, 0.52)), (0.36, (0.56, 0.62, 0.50)), (0.6, (0.38, 0.46, 0.40)),
		(0.84, (0.24, 0.30, 0.28)), (1.0, (0.12, 0.16, 0.16))],
	scale=(0.022, 0.16), gill=0.30, eye=(0.115, 0.042, 0.028), iris=(0.52, 0.34, 0.20), mouth=(0.055, -0.03),
	dark=(0.10, 0.12, 0.10), marks=bluegill_marks, sect=0.95, shoulder=0.06,
	fins=[
		fin(1, 0.33, 0.75, [(0, 0.016), (0.1, 0.05), (0.3, 0.066), (0.52, 0.07), (0.7, 0.11), (0.88, 0.10), (1, 0.05)], _bg_dorsal, 0.3, (10, 0.55, 0.2), 11),
		fin(-1, 0.50, 0.75, [(0, 0.016), (0.15, 0.06), (0.45, 0.10), (0.78, 0.10), (1, 0.05)], plain((0.40, 0.44, 0.38), (0.26, 0.30, 0.26)), 0.35, (3, 0.28, 0.2), 10),
	],
	caudal=dict(h=0.14, fork=0.2, rnd=0.15, spread=0.75, col=plain((0.34, 0.40, 0.34), (0.22, 0.26, 0.22), 0.25)),
	pectoral=fan((0.33, -0.040), 0.13, plain((0.70, 0.66, 0.46), (0.58, 0.54, 0.36)), rnd=0.25, wide=0.3),
	pelvic=fan(0.345, 0.10, plain((0.36, 0.38, 0.30), (0.18, 0.20, 0.16), 0.3), skew=0.25),
)

# Pumpkinseed, Lepomis gibbosus: orange-bellied and freckled, blue lines on the
# cheek, a black ear flap with a bright red tip.
_ps = dict(SPECIES["species/bluegill"])
_ps.update(
	grad=[(0.0, (0.98, 0.72, 0.30)), (0.18, (0.94, 0.66, 0.28)), (0.38, (0.66, 0.68, 0.40)), (0.6, (0.48, 0.56, 0.32)),
		(0.84, (0.30, 0.36, 0.22)), (1.0, (0.16, 0.20, 0.12))],
	iris=(0.70, 0.30, 0.16), marks=pumpkinseed_marks, gill=0.29,
	fins=[
		fin(1, 0.33, 0.75, [(0, 0.016), (0.1, 0.05), (0.3, 0.066), (0.52, 0.07), (0.7, 0.10), (0.88, 0.09), (1, 0.05)], spotted((0.30, 0.34, 0.20), (0.62, 0.56, 0.30), 8, 3.0, 0.3), 0.3, (10, 0.55, 0.2), 11),
		fin(-1, 0.50, 0.75, [(0, 0.016), (0.15, 0.06), (0.45, 0.09), (0.78, 0.09), (1, 0.05)], plain((0.66, 0.56, 0.30), (0.46, 0.42, 0.24)), 0.35, (3, 0.28, 0.2), 10),
	],
	caudal=dict(h=0.13, fork=0.15, rnd=0.18, spread=0.75, col=spotted((0.32, 0.36, 0.22), (0.62, 0.56, 0.30), 8, 3.0, 0.3)),
	pelvic=fan(0.345, 0.10, plain((0.90, 0.62, 0.26), (0.66, 0.46, 0.20), 0.3), skew=0.25),
)
SPECIES["species/pumpkinseed"] = _ps

# Common carp, Cyprinus carpio: heavy and bronze, big scales, a long dorsal with a
# serrated first spine, two little barbels each side of a small sucking mouth.
SPECIES["species/common_carp"] = dict(
	top=[(0, 0.004), (0.03, 0.030), (0.10, 0.070), (0.22, 0.120), (0.34, 0.140), (0.50, 0.130), (0.66, 0.092), (0.78, 0.056), (0.86, 0.044)],
	bot=[(0, -0.004), (0.03, -0.034), (0.10, -0.074), (0.22, -0.110), (0.38, -0.126), (0.52, -0.116), (0.66, -0.082), (0.78, -0.050), (0.86, -0.040)],
	wid=[(0, 0.006), (0.03, 0.034), (0.10, 0.060), (0.25, 0.080), (0.42, 0.078), (0.60, 0.054), (0.76, 0.028), (0.86, 0.015)],
	grad=[(0.0, (0.96, 0.90, 0.68)), (0.18, (0.90, 0.80, 0.52)), (0.4, (0.74, 0.60, 0.30)), (0.64, (0.58, 0.46, 0.22)),
		(0.84, (0.40, 0.32, 0.15)), (1.0, (0.24, 0.20, 0.10))],
	scale=(0.026, 0.24), gill=0.24, eye=(0.078, 0.036, 0.016), iris=(0.86, 0.70, 0.30), mouth=(0.02, -0.006), mouth_w=0.003,
	dark=(0.24, 0.18, 0.08), marks=carp_marks, sect=0.9, shoulder=0.08, swatch=(0.42, 0.32, 0.16),
	fins=[
		fin(1, 0.36, 0.72, [(0, 0.03), (0.06, 0.10), (0.2, 0.08), (0.5, 0.05), (0.85, 0.04), (1, 0.02)], plain((0.42, 0.34, 0.18), (0.28, 0.22, 0.12)), 0.35, (1, 0.25, 0.0), 18),
		fin(-1, 0.64, 0.74, [(0, 0.03), (0.15, 0.085), (0.5, 0.07), (0.85, 0.04), (1, 0.02)], plain((0.66, 0.44, 0.24), (0.48, 0.30, 0.16)), 0.4, (1, 0.25, 0.0), 6),
	],
	caudal=dict(h=0.13, fork=0.4, fp=1.05, rnd=0.06, col=plain((0.56, 0.40, 0.20), (0.36, 0.26, 0.12), 0.25), rays=19),
	pectoral=fan((0.26, -0.07), 0.09, plain((0.70, 0.52, 0.30), (0.56, 0.40, 0.22)), rnd=0.35, down=24),
	pelvic=fan(0.40, 0.08, plain((0.74, 0.50, 0.28), (0.56, 0.38, 0.20)), skew=0.2),
	barbels=[
		([(0.012, -0.004, 0.016), (0.026, -0.012, 0.024), (0.040, -0.016, 0.026)], [0.003, 0.0022, 0.001]),
		([(0.024, 0.002, 0.020), (0.036, -0.004, 0.030), (0.046, -0.006, 0.032)], [0.0025, 0.0018, 0.0008]),
	],
)

# Bowfin, Amia calva: a long olive cylinder, a ribbon dorsal from the shoulder nearly
# to the tail, a rounded tail with a black eyespot ringed orange, a big toothy mouth.
SPECIES["species/bowfin"] = dict(
	tex=(1024, 384),
	top=[(0, 0.006), (0.03, 0.030), (0.10, 0.058), (0.22, 0.082), (0.40, 0.088), (0.58, 0.082), (0.72, 0.068), (0.82, 0.056), (0.88, 0.050)],
	bot=[(0, -0.006), (0.03, -0.030), (0.10, -0.060), (0.22, -0.084), (0.40, -0.088), (0.58, -0.078), (0.72, -0.064), (0.82, -0.054), (0.88, -0.048)],
	wid=[(0, 0.008), (0.03, 0.038), (0.10, 0.058), (0.25, 0.066), (0.45, 0.062), (0.65, 0.046), (0.80, 0.030), (0.88, 0.018)],
	grad=[(0.0, (0.90, 0.88, 0.70)), (0.18, (0.82, 0.82, 0.60)), (0.38, (0.56, 0.60, 0.34)), (0.6, (0.42, 0.48, 0.24)),
		(0.84, (0.28, 0.34, 0.16)), (1.0, (0.16, 0.20, 0.09))],
	scale=(0.012, 0.12), gill=0.22, eye=(0.085, 0.030, 0.014), iris=(0.70, 0.58, 0.28), mouth=(0.10, -0.022), mouth_w=0.005,
	dark=(0.12, 0.16, 0.08), marks=bowfin_marks, sect=0.85, shoulder=0.02, swatch=(0.30, 0.32, 0.18),
	fins=[
		fin(1, 0.38, 0.86, [(0, 0.02), (0.06, 0.06), (0.3, 0.066), (0.7, 0.064), (0.95, 0.05), (1, 0.02)], spotted((0.24, 0.30, 0.14), (0.44, 0.52, 0.26), 22, 2.5, 0.3), 0.2, rays=48),
		fin(-1, 0.70, 0.84, [(0, 0.02), (0.25, 0.06), (0.6, 0.066), (0.9, 0.05), (1, 0.02)], plain((0.40, 0.46, 0.24), (0.26, 0.30, 0.14)), 0.35, rays=10),
	],
	caudal=dict(h=0.11, fork=0.0, rnd=0.35, spread=0.7, col=spotted((0.24, 0.30, 0.14), (0.46, 0.52, 0.26), 8, 3.0, 0.3)),
	pectoral=fan((0.23, -0.05), 0.08, plain((0.52, 0.58, 0.32), (0.40, 0.46, 0.24)), rnd=0.45),
	pelvic=fan(0.46, 0.065, plain((0.56, 0.60, 0.34), (0.42, 0.46, 0.24)), rnd=0.4),
	barbels=[
		([(0.006, 0.010, 0.012), (0.010, 0.020, 0.016)], [0.003, 0.0012]),   # the little tube nostrils
	],
)

# White sucker, Catostomus commersonii: a long round body, small scales, a soft
# mouth turned down under the snout, short dorsal, forked tail.
SPECIES["species/white_sucker"] = dict(
	top=[(0, 0.004), (0.03, 0.026), (0.10, 0.056), (0.22, 0.086), (0.36, 0.098), (0.50, 0.092), (0.65, 0.070), (0.78, 0.046), (0.86, 0.036)],
	bot=[(0, -0.008), (0.03, -0.032), (0.10, -0.060), (0.22, -0.084), (0.38, -0.092), (0.52, -0.086), (0.66, -0.064), (0.78, -0.042), (0.86, -0.034)],
	wid=[(0, 0.006), (0.03, 0.030), (0.10, 0.052), (0.25, 0.064), (0.42, 0.062), (0.60, 0.046), (0.76, 0.024), (0.86, 0.013)],
	grad=[(0.0, (0.96, 0.95, 0.90)), (0.22, (0.90, 0.89, 0.84)), (0.45, (0.66, 0.64, 0.56)), (0.68, (0.48, 0.46, 0.38)),
		(0.86, (0.34, 0.32, 0.26)), (1.0, (0.22, 0.20, 0.16))],
	scale=(0.011, 0.12), gill=0.23, eye=(0.090, 0.024, 0.014), iris=(0.84, 0.78, 0.56), mouth=(0.03, -0.036), mouth_w=0.0035,
	dark=(0.20, 0.18, 0.14), marks=sucker_marks, sect=0.85, shoulder=0.04,
	fins=[
		fin(1, 0.38, 0.54, [(0, 0.03), (0.15, 0.09), (0.4, 0.08), (0.8, 0.04), (1, 0.02)], plain((0.40, 0.38, 0.30), (0.28, 0.26, 0.20)), 0.4, rays=12),
		fin(-1, 0.68, 0.76, [(0, 0.03), (0.2, 0.075), (0.6, 0.06), (1, 0.02)], plain((0.66, 0.60, 0.50), (0.50, 0.44, 0.36)), 0.45, rays=7),
	],
	caudal=dict(h=0.11, fork=0.42, fp=1.05, rnd=0.05, col=plain((0.46, 0.44, 0.36), (0.30, 0.28, 0.22), 0.25), rays=18),
	pectoral=fan((0.23, -0.06), 0.085, plain((0.70, 0.64, 0.52), (0.56, 0.50, 0.40)), rnd=0.35, down=28),
	pelvic=fan(0.47, 0.07, plain((0.74, 0.66, 0.54), (0.58, 0.50, 0.40)), skew=0.2),
)

# American eel, Anguilla rostrata: a yellow eel, the stage that lives in ponds. Snake
# long, a small head with the lower jaw a little ahead, tiny pectorals, no pelvics,
# and one low fin running down the back, round the tail and up the belly.
_eel_fin = plain((0.27, 0.25, 0.14), (0.38, 0.34, 0.19))
SPECIES["species/american_eel"] = dict(
	tex=(1536, 256), rings=34,
	top=[(0, 0.003), (0.012, 0.010), (0.04, 0.017), (0.09, 0.025), (0.14, 0.030), (0.25, 0.033), (0.45, 0.033), (0.62, 0.029), (0.78, 0.021), (0.90, 0.012), (0.965, 0.005)],
	bot=[(0, -0.004), (0.012, -0.010), (0.04, -0.017), (0.09, -0.025), (0.14, -0.030), (0.25, -0.033), (0.45, -0.033), (0.62, -0.028), (0.78, -0.020), (0.90, -0.011), (0.965, -0.005)],
	wid=[(0, 0.005), (0.012, 0.011), (0.04, 0.017), (0.09, 0.022), (0.14, 0.027), (0.30, 0.030), (0.50, 0.028), (0.70, 0.020), (0.88, 0.009), (0.965, 0.003)],
	grad=[(0.0, (0.90, 0.85, 0.62)), (0.16, (0.84, 0.75, 0.43)), (0.36, (0.62, 0.54, 0.26)), (0.58, (0.40, 0.37, 0.18)),
		(0.8, (0.26, 0.25, 0.13)), (1.0, (0.16, 0.16, 0.09))],
	gill=0.125, eye=(0.032, 0.0065, 0.0052), iris=(0.72, 0.60, 0.26), mouth=(0.036, -0.004), mouth_w=0.002,
	dark=(0.13, 0.13, 0.07), marks=eel_marks, sect=0.95, shoulder=0.0,
	fins=[
		fin(1, 0.33, 0.965, [(0, 0.001), (0.08, 0.009), (0.4, 0.014), (0.8, 0.016), (1, 0.0115)], _eel_fin, 0.0, rays=90),
		fin(-1, 0.45, 0.965, [(0, 0.001), (0.08, 0.009), (0.4, 0.014), (0.8, 0.016), (1, 0.0115)], _eel_fin, 0.0, rays=74),
	],
	caudal=dict(h=0.0168, fork=0.0, rnd=0.85, spread=0.01, col=_eel_fin, rays=9),
	pectoral=fan((0.138, 0.002), 0.034, plain((0.46, 0.41, 0.22), (0.34, 0.31, 0.17)), rnd=0.45, wide=0.40),
	pelvic=None,
)

# ------------------------------------------------------------------ Onota Lake (map four)

def pike_marks(c):
	# rows of pale bean spots on a dark green side (the pickerel has it the other way round)
	Xw = c.X + 0.010 * (c.fbm(0.05, 61, 2) - 0.5)
	Zw = c.Z + 0.006 * (c.fbm(0.05, 62, 2) - 0.5)
	pale = np.zeros_like(c.X)
	for k in range(7):
		zt = 0.24 + k * 0.10
		zl = c.bot + (c.top - c.bot) * zt
		ph = Xw / 0.032 + 0.5 * (k % 2) + 0.35 * _hash(np.full(c.X.shape, k), np.floor(Xw / 0.032), 63)
		u = np.abs((ph % 1.0) - 0.5) / 0.30
		w = (Zw - zl) / 0.0042
		pale = np.maximum(pale, sm(1.15, 0.7, np.hypot(u, w)))
	on = c.body() * sm(0.16, 0.24, c.T) * sm(0.96, 0.86, c.T)
	c.blend((0.88, 0.88, 0.56), pale * on * 0.85)
	c.blend((0.84, 0.84, 0.52), (c.fbm(0.018, 64, 2, 2.4) > 0.60) * (1 - c.body()) * sm(0.2, 0.4, c.T) * 0.45)


def _spots(c, cell, size, seed, keep, stretch=1.0):
	"""Scattered round spots: 1 inside a spot. keep = share of cells that have one."""
	gx, gz = c.X / (cell * stretch), c.Z / cell
	out = np.zeros_like(c.X)
	for dx in (-1, 0, 1):
		for dz in (-1, 0, 1):
			ix, iz = np.floor(gx).astype(np.int64) + dx, np.floor(gz).astype(np.int64) + dz
			px = (ix + 0.2 + 0.6 * _hash(ix, iz, seed)) * cell * stretch
			pz = (iz + 0.2 + 0.6 * _hash(ix, iz, seed + 1)) * cell
			r = size * (0.7 + 0.6 * _hash(ix, iz, seed + 2))
			hit = sm(1.15, 0.75, np.hypot(c.X - px, c.Z - pz) / r) * (_hash(ix, iz, seed + 3) < keep)
			out = np.maximum(out, hit)
	return out


def rainbow_marks(c):
	band = sm(0.17, 0.05, np.abs(c.T - 0.52 + 0.04 * (c.fbm(0.1, 65, 2) - 0.5)))
	c.blend((0.86, 0.36, 0.42), band * sm(0.10, 0.2, c.X) * (0.5 + 0.35 * c.fbm(0.05, 66, 2)))
	c.blend((0.10, 0.12, 0.10), _spots(c, 0.017, 0.0036, 67, 0.75) * sm(0.40, 0.62, c.T) * 0.9)
	lateral_line(c, 0.0, 0.9, 0.52)


def brown_marks(c):
	big = _spots(c, 0.030, 0.0085, 71, 0.75)
	on = sm(0.30, 0.45, c.T)
	c.blend((0.90, 0.82, 0.60), _spots(c, 0.030, 0.0125, 71, 0.75) * on * c.body() * 0.45)   # pale halos
	c.blend((0.16, 0.11, 0.07), big * on * 0.92)
	red = _spots(c, 0.050, 0.0058, 75, 0.6)
	c.blend((0.80, 0.20, 0.12), red * sm(0.28, 0.38, c.T) * sm(0.66, 0.54, c.T) * c.body() * 0.95)
	lateral_line(c, 0.0, 0.9, 0.52)


def _worms(c, cell, seed):
	"""Wandering pale lines, the back of a char."""
	n = c.fbm(cell, seed, 2, 1.7) * 2.0
	return np.maximum(sm(0.12, 0.05, np.abs(n - 0.78)), sm(0.12, 0.05, np.abs(n - 1.22)))


def brook_marks(c):
	c.blend((0.72, 0.74, 0.42), _worms(c, 0.026, 81) * sm(0.55, 0.72, c.T) * 0.8)
	on = sm(0.24, 0.34, c.T) * sm(0.76, 0.62, c.T) * c.body()
	c.blend((0.82, 0.78, 0.46), _spots(c, 0.028, 0.0072, 82, 0.6) * on * 0.8)
	c.blend((0.42, 0.52, 0.78), _spots(c, 0.044, 0.0100, 86, 0.7) * on * 0.85)     # blue rings
	c.blend((0.86, 0.16, 0.14), _spots(c, 0.044, 0.0052, 86, 0.7) * on)
	c.blend((0.94, 0.46, 0.16), sm(0.36, 0.14, c.T) * sm(0.2, 0.34, c.X) * 0.55)   # orange belly


def tiger_marks(c):
	c.blend((0.30, 0.20, 0.09), sm(0.35, 0.5, c.T) * 0.35)
	c.blend((0.93, 0.80, 0.42), _worms(c, 0.034, 91) * sm(0.16, 0.30, c.T) * sm(0.06, 0.16, c.X) * 0.95)
	c.blend((0.94, 0.56, 0.20), sm(0.30, 0.08, c.T) * c.body() * 0.45)


def rock_bass_marks(c):
	Xc, Zc = c.cells()
	Tc = c.t_at(Xc, Zc)
	row = sm(0.0075, 0.0045, np.hypot(c.X - Xc, c.Z - Zc)) * c.body() * sm(0.06, 0.14, c.T) * sm(0.72, 0.6, c.T)
	c.blend((0.10, 0.09, 0.05), row * 0.75)                            # a dark spot on each scale: rows of them
	blotch = fbm(Xc, Zc, 0.10, 95, 2)
	c.blend((0.20, 0.17, 0.09), (blotch < 0.45) * sm(0.35, 0.55, Tc) * c.body() * 0.55)
	ez = c.sp["eye"][1]
	c.blend((0.05, 0.05, 0.04), sm(1.0, 0.8, c.disk(c.xg - 0.010, ez - 0.004, 0.017)) * 0.85)
	lateral_line(c, 0.0, 0.9, 0.6)


def redbreast_marks(c):
	c.blend((0.96, 0.44, 0.14), sm(0.46, 0.12, c.T) * sm(0.12, 0.26, c.X) * sm(0.72, 0.5, c.X) * 0.85)
	cheek = (1 - c.body()) * sm(0.25, 0.4, c.T) * sm(0.85, 0.65, c.T) * (c.X > 0.03)
	for k in range(3):
		zl = float(c.botc(0.1)) + 0.045 + k * 0.024 + 0.004 * np.sin(c.X * 90 + k)
		c.blend((0.30, 0.56, 0.74), sm(0.004, 0.0015, np.abs(c.Z - zl)) * cheek * 0.8)
	h = _hash(np.floor(c.sx * 650).astype(np.int64), np.floor(c.sz * 650).astype(np.int64), 97)
	fleck = sm(0.006, 0.003, np.hypot(c.X - c.sx, c.Z - c.sz)) * (h < 0.35) * c.body() * sm(0.3, 0.45, c.T) * sm(0.95, 0.8, c.T)
	c.blend((0.84, 0.44, 0.20), fleck * 0.6)
	# the ear flap: long, narrow and black right to its tip
	ez = c.sp["eye"][1]
	d = np.hypot((c.X - c.xg - 0.026) / 0.046, (c.Z - ez + 0.006) / 0.014)
	c.blend((0.03, 0.03, 0.04), sm(1.0, 0.88, d))
	lateral_line(c, 0.0, 0.9, 0.62)


def channel_cat_marks(c):
	c.blend((0.12, 0.13, 0.14), _spots(c, 0.040, 0.0042, 101, 0.5) * sm(0.30, 0.42, c.T) * sm(0.92, 0.8, c.T) * c.body() * 0.85)
	lateral_line(c, 0.0, 0.82, 0.55)


def smelt_marks(c):
	c.blend((0.96, 0.97, 0.99), sm(0.12, 0.03, np.abs(c.T - 0.52)) * c.body() * 0.75)   # the silver stripe
	c.blend((0.62, 0.52, 0.72), sm(0.05, 0.0, np.abs(c.T - 0.66)) * c.body() * 0.35)


# Northern pike, Esox lucius: the pickerel's big cousin. Longer and heavier, pale beans
# on dark green, reddish fins barred dark.
_np_fin = spotted((0.62, 0.42, 0.20), (0.24, 0.22, 0.10), 6, 3.0, 0.34)
_np = dict(SPECIES["species/chain_pickerel"])
_np.update(
	top=[(0, 0.005), (0.03, 0.017), (0.12, 0.034), (0.20, 0.052), (0.30, 0.068), (0.48, 0.078), (0.66, 0.074), (0.78, 0.054), (0.87, 0.031)],
	bot=[(0, -0.006), (0.03, -0.022), (0.12, -0.044), (0.22, -0.064), (0.40, -0.082), (0.60, -0.080), (0.74, -0.060), (0.87, -0.029)],
	wid=[(0, 0.006), (0.03, 0.026), (0.12, 0.040), (0.25, 0.050), (0.48, 0.054), (0.70, 0.042), (0.80, 0.026), (0.87, 0.012)],
	grad=[(0.0, (0.96, 0.95, 0.86)), (0.13, (0.90, 0.89, 0.68)), (0.26, (0.56, 0.60, 0.30)), (0.55, (0.34, 0.42, 0.19)),
		(0.84, (0.20, 0.27, 0.11)), (1.0, (0.10, 0.15, 0.07))],
	dark=(0.08, 0.12, 0.05), marks=pike_marks, eye=(0.146, 0.032, 0.0115), gill=0.27, mouth=(0.128, -0.016),
	fins=[
		fin(1, 0.675, 0.80, [(0, 0.02), (0.25, 0.066), (0.55, 0.080), (0.85, 0.062), (1, 0.03)], _np_fin, 0.5, rays=16),
		fin(-1, 0.685, 0.80, [(0, 0.016), (0.25, 0.058), (0.55, 0.074), (0.85, 0.058), (1, 0.03)], _np_fin, 0.5, rays=14),
	],
	caudal=dict(h=0.094, fork=0.42, fp=1.1, rnd=0.08, col=_np_fin, rays=19),
	pectoral=fan((0.28, -0.052), 0.066, plain((0.74, 0.54, 0.28), (0.58, 0.40, 0.20)), rnd=0.4, down=30, out=22),
	pelvic=fan(0.50, 0.060, plain((0.76, 0.52, 0.26), (0.58, 0.38, 0.18)), skew=0.2),
)
SPECIES["species/northern_pike"] = _np


# The trout share a build: a torpedo with a soft dorsal amidships, the little fleshy
# adipose fin, small scales and a nearly square tail.
def _trout(grad, marks, dark, fincol, low, tail, iris=(0.82, 0.70, 0.36), fork=0.14, deep=1.0, adipose=None):
	k = deep
	return dict(
		tex=(1024, 384),
		top=[(0, 0.005), (0.03, 0.026 * k), (0.10, 0.056 * k), (0.22, 0.088 * k), (0.36, 0.106 * k), (0.52, 0.098 * k), (0.67, 0.070 * k), (0.78, 0.047), (0.86, 0.040)],
		bot=[(0, -0.005), (0.03, -0.028 * k), (0.10, -0.060 * k), (0.22, -0.090 * k), (0.38, -0.108 * k), (0.54, -0.098 * k), (0.67, -0.070 * k), (0.78, -0.046), (0.86, -0.039)],
		wid=[(0, 0.005), (0.03, 0.026), (0.10, 0.044), (0.25, 0.058), (0.42, 0.058), (0.60, 0.044), (0.76, 0.023), (0.86, 0.012)],
		grad=grad, scale=(0.0075, 0.07), gill=0.215, eye=(0.074, 0.026, 0.0155), iris=iris, mouth=(0.092, -0.026), mouth_w=0.004,
		dark=dark, marks=marks, sect=0.95, shoulder=0.04,
		fins=[
			fin(1, 0.395, 0.535, [(0, 0.03), (0.18, 0.082), (0.4, 0.084), (0.8, 0.05), (1, 0.024)], fincol, 0.42, rays=12),
			fin(1, 0.705, 0.745, [(0, 0.006), (0.35, 0.026), (0.75, 0.034), (1, 0.018)], adipose or fincol, 1.3, rays=0),
			fin(-1, 0.645, 0.745, [(0, 0.03), (0.2, 0.074), (0.5, 0.066), (0.85, 0.042), (1, 0.02)], low, 0.42, rays=10),
		],
		caudal=dict(h=0.104, fork=fork, fp=1.1, rnd=0.05, col=tail, rays=19),
		pectoral=fan((0.225, -0.056), 0.090, low, rnd=0.3, down=28),
		pelvic=fan(0.50, 0.070, low, skew=0.22),
	)


def _white_edge(base, mid):
	"""A brook trout's lower fins: red-orange, a black line, then a clean white front edge."""
	base, mid = col(base), col(mid)

	def fn(u, v, X, Z):
		c_ = base[None, None, :] + (mid - base)[None, None, :] * v[..., None]
		edge = np.minimum(u, 1.0)
		k = sm(0.24, 0.20, edge)[..., None]
		c_ = c_ * (1 - k) + col((0.06, 0.05, 0.05)) * k
		k = sm(0.13, 0.09, edge)[..., None]
		return c_ * (1 - k) + col((0.97, 0.96, 0.93)) * k
	return fn


SPECIES["species/rainbow_trout"] = _trout(
	[(0.0, (0.97, 0.97, 0.95)), (0.22, (0.90, 0.91, 0.89)), (0.45, (0.76, 0.78, 0.74)), (0.66, (0.52, 0.60, 0.48)),
		(0.85, (0.30, 0.40, 0.29)), (1.0, (0.18, 0.26, 0.20))],
	rainbow_marks, (0.10, 0.12, 0.10), spotted((0.44, 0.50, 0.40), (0.12, 0.14, 0.12), 8, 3.4, 0.28),
	plain((0.82, 0.72, 0.62), (0.70, 0.58, 0.50)), spotted((0.42, 0.48, 0.38), (0.12, 0.14, 0.12), 11, 4.0, 0.28), fork=0.20,
	adipose=plain((0.34, 0.42, 0.32)))
SPECIES["species/brown_trout"] = _trout(
	[(0.0, (0.95, 0.90, 0.72)), (0.2, (0.92, 0.82, 0.52)), (0.45, (0.80, 0.66, 0.34)), (0.68, (0.58, 0.45, 0.22)),
		(0.86, (0.36, 0.27, 0.13)), (1.0, (0.22, 0.16, 0.08))],
	brown_marks, (0.16, 0.11, 0.07), spotted((0.56, 0.44, 0.22), (0.20, 0.14, 0.08), 7, 3.0, 0.28),
	plain((0.84, 0.64, 0.30), (0.70, 0.50, 0.22)), plain((0.54, 0.40, 0.20), (0.36, 0.26, 0.13), 0.2), fork=0.06, deep=1.06,
	adipose=plain((0.70, 0.40, 0.18), (0.78, 0.26, 0.12)))
SPECIES["species/brook_trout"] = _trout(
	[(0.0, (0.96, 0.90, 0.80)), (0.16, (0.94, 0.70, 0.42)), (0.38, (0.52, 0.48, 0.34)), (0.62, (0.32, 0.37, 0.27)),
		(0.84, (0.21, 0.27, 0.18)), (1.0, (0.13, 0.17, 0.11))],
	brook_marks, (0.10, 0.13, 0.08), spotted((0.36, 0.40, 0.24), (0.12, 0.14, 0.08), 6, 3.0, 0.34),
	_white_edge((0.92, 0.46, 0.16), (0.84, 0.30, 0.12)), spotted((0.44, 0.40, 0.24), (0.16, 0.16, 0.10), 9, 3.4, 0.3), fork=0.05, deep=1.04)
SPECIES["species/tiger_trout"] = _trout(
	[(0.0, (0.96, 0.88, 0.70)), (0.18, (0.94, 0.74, 0.40)), (0.42, (0.66, 0.50, 0.26)), (0.66, (0.46, 0.34, 0.17)),
		(0.85, (0.31, 0.23, 0.11)), (1.0, (0.20, 0.15, 0.08))],
	tiger_marks, (0.18, 0.12, 0.06), spotted((0.30, 0.22, 0.11), (0.86, 0.72, 0.38), 6, 3.0, 0.3),
	_white_edge((0.90, 0.56, 0.24), (0.76, 0.42, 0.18)), spotted((0.36, 0.27, 0.13), (0.84, 0.70, 0.38), 8, 3.4, 0.26), fork=0.05, deep=1.08)

# Rock bass, Ambloplites rupestris: a chunky, big-mouthed sunfish with a red eye and
# rows of dark spots, brassy with blotches it can turn up or down.
_rb_spot = spotted((0.36, 0.32, 0.17), (0.16, 0.14, 0.08), 9, 3.4, 0.32)
_rb = dict(SPECIES["species/bluegill"])
_rb.update(
	top=[(0, 0.004), (0.04, 0.042), (0.12, 0.096), (0.22, 0.148), (0.36, 0.178), (0.50, 0.172), (0.63, 0.136), (0.75, 0.080), (0.83, 0.056)],
	bot=[(0, -0.004), (0.04, -0.048), (0.12, -0.100), (0.24, -0.150), (0.38, -0.174), (0.50, -0.166), (0.62, -0.130), (0.74, -0.078), (0.83, -0.053)],
	wid=[(0, 0.005), (0.03, 0.034), (0.10, 0.056), (0.25, 0.070), (0.42, 0.068), (0.60, 0.048), (0.75, 0.026), (0.83, 0.015)],
	grad=[(0.0, (0.90, 0.86, 0.68)), (0.16, (0.84, 0.77, 0.50)), (0.38, (0.68, 0.60, 0.32)), (0.62, (0.50, 0.44, 0.22)),
		(0.84, (0.32, 0.29, 0.15)), (1.0, (0.18, 0.17, 0.09))],
	gill=0.30, eye=(0.112, 0.044, 0.030), iris=(0.86, 0.14, 0.10), mouth=(0.115, -0.050), mouth_w=0.005, dark=(0.12, 0.11, 0.06), marks=rock_bass_marks,
	fins=[
		fin(1, 0.35, 0.755, [(0, 0.016), (0.1, 0.045), (0.3, 0.060), (0.52, 0.066), (0.7, 0.094), (0.88, 0.086), (1, 0.045)], _rb_spot, 0.3, (11, 0.58, 0.25), 11),
		fin(-1, 0.49, 0.755, [(0, 0.016), (0.15, 0.052), (0.45, 0.076), (0.78, 0.088), (1, 0.045)], _rb_spot, 0.35, (6, 0.45, 0.25), 10),
	],
	caudal=dict(h=0.125, fork=0.12, rnd=0.16, spread=0.75, col=_rb_spot),
	pectoral=fan((0.325, -0.036), 0.10, plain((0.66, 0.58, 0.34), (0.52, 0.45, 0.26)), rnd=0.35, wide=0.3),
	pelvic=fan(0.345, 0.095, plain((0.62, 0.54, 0.32), (0.34, 0.29, 0.16), 0.3), skew=0.25),
)
SPECIES["species/rock_bass"] = _rb

# Redbreast sunfish, Lepomis auritus: longer than a bluegill, orange breast, blue lines
# on the cheek, and a long narrow ear flap that's black to the tip.
_rs = dict(SPECIES["species/bluegill"])
_rs.update(
	top=[(0, 0.004), (0.04, 0.044), (0.12, 0.100), (0.22, 0.156), (0.36, 0.188), (0.50, 0.182), (0.62, 0.146), (0.74, 0.088), (0.82, 0.058)],
	bot=[(0, -0.004), (0.04, -0.048), (0.12, -0.102), (0.24, -0.158), (0.38, -0.186), (0.50, -0.178), (0.62, -0.138), (0.73, -0.082), (0.82, -0.054)],
	grad=[(0.0, (0.98, 0.66, 0.26)), (0.18, (0.94, 0.62, 0.28)), (0.40, (0.64, 0.60, 0.40)), (0.62, (0.42, 0.48, 0.34)),
		(0.84, (0.26, 0.33, 0.24)), (1.0, (0.14, 0.18, 0.14))],
	iris=(0.66, 0.24, 0.14), marks=redbreast_marks, gill=0.28,
	fins=[
		fin(1, 0.33, 0.75, [(0, 0.016), (0.1, 0.048), (0.3, 0.062), (0.52, 0.066), (0.7, 0.094), (0.88, 0.086), (1, 0.05)], plain((0.44, 0.38, 0.22), (0.72, 0.38, 0.16)), 0.3, (10, 0.55, 0.2), 11),
		fin(-1, 0.50, 0.75, [(0, 0.016), (0.15, 0.056), (0.45, 0.086), (0.78, 0.086), (1, 0.05)], plain((0.66, 0.48, 0.24), (0.80, 0.42, 0.16)), 0.35, (3, 0.28, 0.2), 10),
	],
	caudal=dict(h=0.128, fork=0.18, rnd=0.16, spread=0.75, col=plain((0.52, 0.40, 0.22), (0.80, 0.40, 0.16), 0.1)),
	pectoral=fan((0.32, -0.038), 0.10, plain((0.80, 0.62, 0.34), (0.66, 0.50, 0.28)), rnd=0.35, wide=0.3),
	pelvic=fan(0.345, 0.095, plain((0.92, 0.54, 0.20), (0.78, 0.40, 0.14), 0.2), skew=0.25),
)
SPECIES["species/redbreast_sunfish"] = _rs

# Channel catfish, Ictalurus punctatus: slimmer than the bullhead, slate grey with a
# scatter of small dark spots, whiskers, and a deeply forked tail.
_cc_fin = plain((0.40, 0.42, 0.42), (0.24, 0.25, 0.26), 0.2)
_ccat = dict(SPECIES["species/brown_bullhead"])
_ccat.update(
	tex=(1024, 384),
	top=[(0, 0.006), (0.015, 0.024), (0.08, 0.048), (0.20, 0.082), (0.30, 0.098), (0.45, 0.092), (0.60, 0.072), (0.75, 0.046), (0.85, 0.034)],
	bot=[(0, -0.008), (0.015, -0.026), (0.08, -0.046), (0.20, -0.076), (0.35, -0.092), (0.50, -0.088), (0.62, -0.068), (0.75, -0.043), (0.85, -0.032)],
	wid=[(0, 0.012), (0.02, 0.046), (0.10, 0.070), (0.22, 0.076), (0.40, 0.066), (0.60, 0.042), (0.75, 0.022), (0.85, 0.012)],
	grad=[(0.0, (0.96, 0.95, 0.91)), (0.20, (0.88, 0.88, 0.84)), (0.42, (0.62, 0.65, 0.64)), (0.64, (0.44, 0.48, 0.49)),
		(0.84, (0.30, 0.33, 0.35)), (1.0, (0.20, 0.22, 0.24))],
	eye=(0.088, 0.026, 0.0110), iris=(0.70, 0.66, 0.44), mouth=(0.040, -0.018), dark=(0.12, 0.13, 0.14), marks=channel_cat_marks,
	swatch=(0.14, 0.14, 0.15), gill=0.215,
	fins=[
		fin(1, 0.315, 0.405, [(0, 0.05), (0.2, 0.108), (0.45, 0.10), (0.8, 0.062), (1, 0.026)], _cc_fin, 0.35, (1, 0.14, 0.0), 6),
		fin(1, 0.675, 0.735, [(0, 0.008), (0.3, 0.024), (0.7, 0.034), (1, 0.020)], plain((0.36, 0.39, 0.40)), 1.2, rays=0),
		fin(-1, 0.535, 0.745, [(0, 0.02), (0.15, 0.052), (0.45, 0.070), (0.8, 0.056), (1, 0.022)], plain((0.60, 0.62, 0.60), (0.40, 0.42, 0.42), 0.2), 0.35, rays=25),
	],
	caudal=dict(h=0.112, fork=0.56, fp=1.1, rnd=0.05, spread=0.95, col=_cc_fin, rays=19),
	pectoral=fan((0.225, -0.046), 0.082, plain((0.50, 0.52, 0.51), (0.36, 0.38, 0.38)), rnd=0.3, out=42, down=14),
	pelvic=fan(0.465, 0.060, plain((0.74, 0.74, 0.70), (0.56, 0.57, 0.55)), rnd=0.4),
)
SPECIES["species/channel_catfish"] = _ccat

# Rainbow smelt, Osmerus mordax: a slim silver bait of deep cold lakes (not caught, only
# chased: see PreyField).
SPECIES["prey/smelt"] = dict(
	tex=(512, 128),
	top=[(0, 0.004), (0.03, 0.018), (0.12, 0.042), (0.30, 0.066), (0.50, 0.064), (0.68, 0.046), (0.80, 0.028), (0.86, 0.024)],
	bot=[(0, -0.006), (0.03, -0.022), (0.12, -0.046), (0.30, -0.070), (0.50, -0.068), (0.68, -0.048), (0.80, -0.028), (0.86, -0.023)],
	wid=[(0, 0.004), (0.03, 0.018), (0.12, 0.030), (0.30, 0.038), (0.50, 0.035), (0.70, 0.022), (0.86, 0.008)],
	grad=[(0.0, (0.97, 0.97, 0.97)), (0.35, (0.90, 0.92, 0.94)), (0.6, (0.70, 0.76, 0.74)), (0.82, (0.44, 0.52, 0.46)), (1.0, (0.28, 0.36, 0.30))],
	scale=(0.016, 0.08), gill=0.19, eye=(0.070, 0.016, 0.018), iris=(0.90, 0.90, 0.84), mouth=(0.075, -0.018), mouth_w=0.003,
	dark=(0.26, 0.32, 0.28), marks=smelt_marks, sect=0.95, shoulder=0.05,
	fins=[
		fin(1, 0.44, 0.54, [(0, 0.03), (0.2, 0.074), (0.45, 0.07), (0.8, 0.04), (1, 0.02)], plain((0.74, 0.78, 0.76), (0.58, 0.62, 0.60)), 0.45, rays=9),
		fin(-1, 0.63, 0.75, [(0, 0.03), (0.2, 0.054), (0.6, 0.04), (1, 0.018)], plain((0.84, 0.86, 0.84), (0.72, 0.74, 0.72)), 0.45, rays=13),
	],
	caudal=dict(h=0.092, fork=0.5, fp=1.1, rnd=0.06, col=plain((0.66, 0.70, 0.68), (0.46, 0.50, 0.48), 0.2), rays=17),
	pectoral=fan((0.20, -0.034), 0.07, plain((0.88, 0.90, 0.88), (0.80, 0.82, 0.80)), rnd=0.3, down=28),
	pelvic=fan(0.46, 0.06, plain((0.90, 0.91, 0.90), (0.80, 0.82, 0.80)), skew=0.25),
)

# How far each mouth hangs open, and how far the lower jaw sticks out past the snout.
for _k, _gape, _jut in (("species/largemouth_bass", 0.014, 0.006), ("species/bampy", 0.018, 0.007), ("species/smallmouth_bass", 0.010, 0.004),
		("species/black_crappie", 0.011, 0.006), ("species/chain_pickerel", 0.007, 0.004), ("species/yellow_perch", 0.007, 0.001),
		("species/brown_bullhead", 0.008, -0.003), ("species/banded_sunfish", 0.006, 0.002), ("lures/shiners", 0.004, 0.001),
		("lures/mumpers", 0.004, 0.002), ("species/white_perch", 0.008, 0.003), ("species/bluegill", 0.004, 0.001),
		("species/pumpkinseed", 0.004, 0.001), ("species/common_carp", 0.004, -0.002), ("species/bowfin", 0.012, 0.003),
		("species/white_sucker", 0.003, -0.004), ("species/american_eel", 0.003, 0.002),
		("species/northern_pike", 0.009, 0.005), ("species/rainbow_trout", 0.007, 0.002), ("species/brown_trout", 0.009, 0.003),
		("species/brook_trout", 0.008, 0.003), ("species/tiger_trout", 0.008, 0.003), ("species/rock_bass", 0.010, 0.005),
		("species/redbreast_sunfish", 0.004, 0.001), ("species/channel_catfish", 0.006, -0.005), ("prey/smelt", 0.007, 0.003)):
	SPECIES[_k]["gape"], SPECIES[_k]["jut"] = _gape, _jut


# ------------------------------------------------------------------ crayfish

def build_crayfish():
	"""A pond crayfish, head at +X, feet on z 0, about one unit from claw tip to tail fan."""
	m = Mesh()
	n = 64
	img = np.zeros((n * SS, n * SS, 4))
	yy, xx = np.mgrid[0:n * SS, 0:n * SS] / float(n * SS)
	noise = fbm(xx, yy, 0.12, 4, 3)
	shell, pale, rust = col((0.34, 0.26, 0.13)), col((0.66, 0.56, 0.34)), col((0.62, 0.30, 0.12))
	# v (down the image) runs from the dark top of the shell to the pale underside;
	# the right-hand quarter is the claws, tipped rust
	base = shell[None, None, :] + (pale - shell)[None, None, :] * sm(0.35, 1.0, yy)[..., None]
	base *= (0.8 + 0.4 * noise)[..., None]
	claw = sm(0.74, 0.78, xx)[..., None]
	tip = (sm(0.45, 0.9, yy) * claw[..., 0])[..., None]
	img[..., :3] = base * (1 - tip) + (rust * (0.85 + 0.3 * noise[..., None])) * tip
	img[..., :3] *= (1 - 0.35 * (np.abs(((xx * 9) % 1.0) - 0.5) < 0.06) * (xx < 0.7))[..., None]   # segment joints
	img[..., 3] = 1.0
	img = np.clip(img.reshape(n, SS, n, SS, 4).mean(axis=(1, 3)), 0.0, 1.0)

	def loft(rings, uv0=0.0, uv1=0.7, seg=8, shade=(0.05, 0.85)):
		"""rings: (centre xyz, half width y, half height z). u runs along, v round from top to belly."""
		rs = []
		for j, (cpt, ry, rz) in enumerate(rings):
			ring = []
			for k in range(seg):
				th = 2 * math.pi * k / seg
				ring.append((m.add((cpt[0], cpt[1] + ry * math.sin(th), cpt[2] + rz * math.cos(th))),
					(uv0 + (uv1 - uv0) * j / (len(rings) - 1), 1 - (shade[0] + (shade[1] - shade[0]) * (0.5 - 0.5 * math.cos(th))))))
			rs.append(ring)
		for a, b in zip(rs, rs[1:]):
			for k in range(seg):
				k2 = (k + 1) % seg
				m.face((a[k][0], b[k][0], b[k2][0], a[k2][0]), [a[k][1], b[k][1], b[k2][1], a[k2][1]])
		for ring, flip in ((rs[0], True), (rs[-1], False)):
			idx = [r[0] for r in ring]
			uvs = [r[1] for r in ring]
			m.face(idx[::-1] if flip else idx, uvs[::-1] if flip else uvs)

	def limb(pts, radii, uv0, uv1, seg=4, shade=(0.3, 0.9)):
		loft([(p, r, r) for p, r in zip(pts, radii)], uv0, uv1, seg, shade)

	h = 0.085     # the body rides this high on its legs
	# carapace (head and thorax), pointed rostrum in front
	loft([((0.30, 0, h + 0.012), 0.004, 0.004), ((0.24, 0, h + 0.008), 0.030, 0.026), ((0.17, 0, h + 0.004), 0.058, 0.046),
		((0.06, 0, h + 0.008), 0.072, 0.066), ((-0.04, 0, h + 0.004), 0.066, 0.060), ((-0.08, 0, h), 0.056, 0.050)], 0.0, 0.3, 8)
	# abdomen: five plates stepping down to the tail
	x, w_, t_ = -0.08, 0.052, 0.040
	rings = []
	for i in range(6):
		rings.append(((x, 0, h - 0.004 - 0.006 * i), w_, t_))
		x -= 0.042
		w_ *= 0.93
		t_ *= 0.88
	loft(rings, 0.3, 0.7, 8)
	# tail fan: a flat spread of five plates
	tx, tz = x + 0.042, h - 0.036
	fan_pts = [m.add((tx + 0.01, 0.0, tz))]
	for a in (-60, -30, 0, 30, 60):
		r = math.radians(a)
		fan_pts.append(m.add((tx - 0.095 * math.cos(r), 0.095 * math.sin(r) * 1.1, tz - 0.03 * math.cos(r))))
	for i in range(1, 5):
		m.face((fan_pts[0], fan_pts[i], fan_pts[i + 1]), [(0.6, 0.6), (0.68, 0.5), (0.68, 0.7)], 0, False)
	for s in (-1.0, 1.0):
		# claw arm: two joints out and forward, then the pincer
		limb([(0.19, s * 0.05, h - 0.01), (0.27, s * 0.12, h - 0.02), (0.36, s * 0.10, h - 0.015)], [0.016, 0.018, 0.02], 0.8, 0.86, 5, (0.1, 0.5))
		loft([((0.36, s * 0.10, h - 0.015), 0.022, 0.016), ((0.42, s * 0.095, h - 0.012), 0.052, 0.032), ((0.48, s * 0.085, h - 0.01), 0.046, 0.027),
			((0.56, s * 0.075, h - 0.008), 0.006, 0.005)], 0.8, 0.98, 6, (0.1, 0.95))
		limb([(0.47, s * 0.050, h - 0.010), (0.52, s * 0.045, h - 0.009), (0.56, s * 0.058, h - 0.008)], [0.010, 0.008, 0.003], 0.9, 0.98, 4, (0.5, 0.95))   # the thumb
		# four walking legs
		for i in range(4):
			lx = 0.13 - i * 0.055
			limb([(lx, s * 0.05, h - 0.03), (lx + 0.01 - i * 0.012, s * 0.13, h - 0.01), (lx + 0.02 - i * 0.02, s * 0.17, 0.0)], [0.012, 0.010, 0.004], 0.35, 0.5, 3, (0.55, 0.95))
		# feelers and eyes
		limb([(0.27, s * 0.02, h + 0.02), (0.38, s * 0.06, h + 0.06), (0.50, s * 0.13, h + 0.05)], [0.004, 0.003, 0.001], 0.05, 0.2, 3, (0.2, 0.4))
		limb([(0.255, s * 0.03, h + 0.022), (0.265, s * 0.04, h + 0.04)], [0.007, 0.008], 0.0, 0.02, 4, (0.0, 0.05))
	xs_ = [v[0] for v in m.v]
	c0 = (max(xs_) + min(xs_)) / 2
	k = 1.0 / (max(xs_) - min(xs_))
	m.v = [((x - c0) * k, y * k * 1.35, z * k * 1.35) for x, y, z in m.v]
	return m, img, None, None


# ------------------------------------------------------------------ blender

def collection(name):
	coll = bpy.data.collections.get(name)
	if coll is None:
		coll = bpy.data.collections.new(name)
		bpy.context.scene.collection.children.link(coll)
	return coll


def drop(name):
	ob = bpy.data.objects.get(name)
	if ob:
		me = ob.data
		bpy.data.objects.remove(ob, do_unlink=True)
		if me and me.users == 0:
			bpy.data.meshes.remove(me)
	for mat in [mt for mt in bpy.data.materials if mt.name in (name + "_body", name + "_fins")]:
		bpy.data.materials.remove(mat)
	for suffix in ("_tex", "_nrm", "_orm"):
		img = bpy.data.images.get(name + suffix)
		if img:
			bpy.data.images.remove(img)


def image(name, a, data=False):
	h, w = a.shape[:2]
	img = bpy.data.images.new(name, w, h, alpha=True, is_data=data)
	img.alpha_mode = "STRAIGHT"
	img.pixels.foreach_set(a[::-1].astype(np.float32).ravel())
	img.update()
	img.pack()
	return img


def material(name, img, cut, nrm=None, orm=None):
	mat = bpy.data.materials.new(name)
	try:
		mat.use_nodes = True
	except Exception:
		pass
	nt = mat.node_tree
	bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
	bsdf.inputs["Roughness"].default_value = 0.5 if cut else 0.38      # wet skin
	tex = nt.nodes.new("ShaderNodeTexImage")
	tex.image = img
	tex.location = (-500, 200)
	nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
	if nrm is not None:
		nt_img = nt.nodes.new("ShaderNodeTexImage")
		nt_img.image = nrm
		nt_img.location = (-700, -300)
		nm = nt.nodes.new("ShaderNodeNormalMap")
		nm.location = (-300, -300)
		nt.links.new(nt_img.outputs["Color"], nm.inputs["Color"])
		nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
	if orm is not None:
		o_img = nt.nodes.new("ShaderNodeTexImage")
		o_img.image = orm
		o_img.location = (-700, -50)
		sep = nt.nodes.new("ShaderNodeSeparateColor")
		sep.location = (-300, -50)
		nt.links.new(o_img.outputs["Color"], sep.inputs[0])
		nt.links.new(sep.outputs[1], bsdf.inputs["Roughness"])
		nt.links.new(sep.outputs[2], bsdf.inputs["Metallic"])
	if cut:
		rnd = nt.nodes.new("ShaderNodeMath")     # round(alpha): the glTF exporter reads this as a cut-out
		rnd.operation = "ROUND"
		rnd.location = (-220, 0)
		nt.links.new(tex.outputs["Alpha"], rnd.inputs[0])
		nt.links.new(rnd.outputs[0], bsdf.inputs["Alpha"])
		try:
			mat.surface_render_method = "DITHERED"
		except Exception:
			pass
	return mat


def to_object(name, m, img_a, nrm_a, orm_a, coll, two=True):
	drop(name)
	img = image(name + "_tex", img_a)
	nrm = image(name + "_nrm", nrm_a, True) if nrm_a is not None else None
	orm = image(name + "_orm", orm_a, True) if orm_a is not None else None
	me = bpy.data.meshes.new(name)
	me.from_pydata(m.v, [], [f[0] for f in m.f])
	uvl = me.uv_layers.new(name="UVMap")
	for poly, f in zip(me.polygons, m.f):
		for li, uvc in zip(poly.loop_indices, f[1]):
			uvl.data[li].uv = uvc
		poly.material_index = f[2] if two else 0
		poly.use_smooth = f[3]
	me.materials.append(material(name + "_body", img, False, nrm, orm))
	if two:
		me.materials.append(material(name + "_fins", img, True, nrm, orm))
	bm = bmesh.new()
	bm.from_mesh(me)
	bmesh.ops.recalc_face_normals(bm, faces=[f for f in bm.faces if f.material_index == 0])
	bm.to_mesh(me)
	bm.free()
	me.update()
	ob = bpy.data.objects.new(name, me)
	coll.objects.link(ob)
	return ob, (img, nrm, orm)


def export(ob, imgs, path):
	os.makedirs(os.path.dirname(path), exist_ok=True)
	keep = [i.name if i else "" for i in imgs]
	for i, short in zip(imgs, ("tex", "nrm", "orm")):      # Godot names the extracted pictures <file>_<image>.png
		if i:
			i.name = short
	bpy.ops.object.select_all(action="DESELECT")
	ob.hide_set(False)
	ob.select_set(True)
	bpy.context.view_layer.objects.active = ob
	bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_animations=False, export_yup=True)
	for i, name in zip(imgs, keep):
		if i:
			i.name = name


def main():
	if bpy.context.mode != "OBJECT":
		bpy.ops.object.mode_set(mode="OBJECT")
	active = bpy.context.view_layer.objects.active
	active = active.name if active else ""
	coll = collection("Fish")
	only = [ONLY] if isinstance(ONLY, str) else ONLY
	jobs = [(k, None) for k in SPECIES] + [("prey/crayfish", "crayfish")]
	done = []
	for i, (key, kind) in enumerate(jobs):
		name = key.split("/")[1]
		if only and name not in only:
			continue
		m, img_a, nrm_a, orm_a = build_crayfish() if kind else build_fish(name, SPECIES[key])
		ob, imgs = to_object(name, m, img_a, nrm_a, orm_a, coll, two=kind is None)
		img = imgs[0]
		if DEBUG_DIR:
			img.filepath_raw = os.path.join(DEBUG_DIR, name + ".png")
			img.file_format = "PNG"
			img.save()
			img.pack()
		if EXPORT:
			export(ob, imgs, os.path.join(OUT, key + ".glb"))
		ob.location = (-6.0, 0.0, 6.0 - i * 0.6)      # set aside from the trees, stacked to look at
		done.append((name, len(m.v), sum(len(f[0]) - 2 for f in m.f)))
	bpy.ops.object.select_all(action="DESELECT")
	if active in bpy.context.view_layer.objects:
		bpy.context.view_layer.objects.active = bpy.context.view_layer.objects[active]
	return done


if __name__ == "__main__":
	RESULT = main()
	for r in RESULT:
		print("%-18s %4d verts %4d tris" % r)
