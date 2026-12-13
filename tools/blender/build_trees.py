"""Builds the woods for the 3D overworld and exports assets/models/trees/trees.glb.

Run inside Blender with the Easy Tree extension enabled (extensions.blender.org,
"Easy Tree" by Jacob Johnston). Easy Tree grows the branch skeletons of the
hardwoods and the pitch pine; this script turns each skeleton into a low-poly
trunk-and-limbs mesh and hangs clumps of foliage on it. White pine, cedar and
the shrub have skeletons made here, since Easy Tree only forks.

One game unit is a map tile (an angler is 0.78 tall), Z up here, Y up in the file.

Every tree comes as <Name>_full_L0..2 and, for the ones that drop their leaves,
<Name>_wood_L0..2 (the bare tree, with more twigs than the leafy one bothers with).
L0 is for the camera zoomed in and L1 for further out: the same clumps of leaves in
the same places with fewer triangles and fewer limbs, so the switch doesn't show.
L2 is a rough stand-in that the game only uses to cast shadows.

Vertex colors carry the look, there are no textures:
    rgb    bark color on wood; a grey shade on foliage (light on top, dark below)
    alpha  0 on wood; on foliage 0.5 under a clump rising to 1 on top of it.
           The game's tree shader multiplies foliage by the tree's leaf color for
           the season, so one mesh serves all four, and settles snow on the tops.

    exec(compile(open(path).read(), path, "exec"), {"__name__": "__main__"})
Set ONLY = "RedMapleA" (or a list) in the globals to rebuild a few and skip the export.
"""
import bpy, bmesh, math, os, random
from mathutils import Vector, Matrix, noise

ROOT = globals().get("ROOT", r"C:\Users\Booker\Desktop\fishing-game")
OUT = os.path.join(ROOT, "assets", "models", "trees", "trees.glb")
ONLY = globals().get("ONLY", None)
EXPORT = globals().get("EXPORT", ONLY is None)

EASY = {"branches": "Socket_25", "trunk": "Socket_40", "treetop": "Socket_26", "levels": "Socket_27",
		"length": "Socket_28", "angle": "Socket_29", "jitter": "Socket_30", "gravity": "Socket_31",
		"seed": "Socket_16"}


def lin(c):
	"""sRGB color to linear, only for the preview material here. The vertex colors
	themselves hold the numbers as picked: the game's 3D view uses them unconverted."""
	return tuple(((v + 0.055) / 1.055) ** 2.4 if v > 0.04045 else v / 12.92 for v in c)


# ------------------------------------------------------------------ skeletons

class Skel:
	"""A tree as a set of points, each hanging off a parent (the root has -1)."""

	def __init__(self, pos, parent):
		self.pos = [Vector(p) for p in pos]
		self.parent = list(parent)
		self.marks = {}      # anything a species wants to remember (boughs, whorls)
		self.refresh()

	def refresh(self):
		n = len(self.pos)
		self.kids = [[] for _ in range(n)]
		self.root = 0
		for i, p in enumerate(self.parent):
			if p < 0:
				self.root = i
			else:
				self.kids[p].append(i)
		# order from the root out, then the length of wood each point carries
		self.order = [self.root]
		for v in self.order:
			self.order.extend(self.kids[v])
		self.load = [0.0] * n
		for v in reversed(self.order):
			for c in self.kids[v]:
				self.load[v] += self.load[c] + (self.pos[c] - self.pos[v]).length
		for v in self.order:
			self.kids[v].sort(key=lambda c: -self.load[c])

	def radii(self, trunk, tip, power=0.5):
		"""Leonardo's rule: a limb is as thick as the wood past it adds up to."""
		top = max(self.load[self.root], 1e-6)
		self.raw = [trunk * (l / top) ** power for l in self.load]      # before the twig minimum, for pruning
		self.r = [max(tip, r) for r in self.raw]

	def copy(self):
		s = Skel(self.pos, self.parent)
		s.r = list(self.r)
		s.raw = list(self.raw)
		s.marks = self.marks
		return s

	def keep(self, alive):
		"""A new skeleton with only the points in `alive` (the root always stays)."""
		index = {}
		pos, parent, r, raw = [], [], [], []
		for v in self.order:
			p = self.parent[v]
			if v != self.root and (v not in alive or p not in index):
				continue
			index[v] = len(pos)
			pos.append(self.pos[v])
			parent.append(index[p] if p >= 0 else -1)
			r.append(self.r[v])
			raw.append(self.raw[v])
		s = Skel(pos, parent)
		s.r = r
		s.raw = raw
		s.marks = self.marks
		return s

	def thinned(self, count):
		"""Keeps the `count` longest limbs whole, root to tip, and drops the rest:
		a tree with fewer branches rather than one with every branch cut short."""
		reach = [0.0] * len(self.pos)      # how far the farthest tip is past each point
		for v in reversed(self.order):
			for c in self.kids[v]:
				reach[v] = max(reach[v], reach[c] + (self.pos[c] - self.pos[v]).length)
		def run(c):
			return reach[c] + (self.pos[c] - self.pos[self.parent[c]]).length
		limbs = []
		stack = [self.root]
		while stack:
			v = stack.pop()
			path = [v]
			length = run(v) if self.parent[v] >= 0 else reach[v] + 1e9
			while self.kids[v]:
				ks = sorted(self.kids[v], key=lambda c: -run(c))
				stack.extend(ks[1:])
				v = ks[0]
				path.append(v)
			limbs.append((length, path))
		limbs.sort(key=lambda l: -l[0])
		alive = set()
		for _, path in limbs[:count]:
			alive.update(path)
		return self.keep(alive), len(limbs)

	def pruned(self, r_cut):
		return self.keep({v for v in self.order if self.raw[v] >= r_cut})

	def simplified(self, eps):
		"""Drops points that sit nearly on the line between their neighbours."""
		parent = list(self.parent)
		kids = [list(k) for k in self.kids]
		gone = set()
		changed = True
		while changed:
			changed = False
			for v in self.order:
				if v in gone or parent[v] < 0 or len(kids[v]) != 1:
					continue
				p, c = parent[v], kids[v][0]
				a, b = self.pos[p], self.pos[c]
				ab = b - a
				t = max(0.0, min(1.0, (self.pos[v] - a).dot(ab) / max(ab.length_squared, 1e-9)))
				if (self.pos[v] - (a + ab * t)).length < eps:
					gone.add(v)
					parent[c] = p
					kids[p][kids[p].index(v)] = c
					changed = True
		keep = [v for v in self.order if v not in gone]
		index = {v: i for i, v in enumerate(keep)}
		s = Skel([self.pos[v] for v in keep], [index[parent[v]] if parent[v] >= 0 else -1 for v in keep])
		s.r = [self.r[v] for v in keep]
		s.raw = [self.raw[v] for v in keep]
		s.marks = self.marks
		return s

	def tips(self):
		return [v for v in self.order if not self.kids[v]]


def _easy_object():
	"""A hidden helper object whose modifier outputs Easy Tree's bare skeleton."""
	group = bpy.data.node_groups.get("FG Tree Skeleton")
	if group is None:
		src = bpy.data.node_groups.get("Simple Tree Generator")
		if src is None:
			import addon_utils
			mod = next(m for m in addon_utils.modules() if m.__name__.endswith("easy_tree"))
			blend = os.path.join(os.path.dirname(mod.__file__), "assets", "assets.blend")
			with bpy.data.libraries.load(blend, link=False) as (have, want):
				want.node_groups.append("Simple Tree Generator")
			src = bpy.data.node_groups["Simple Tree Generator"]
		group = src.copy()
		group.name = "FG Tree Skeleton"
		# skip "Tree to Mesh and Leaves": the skeleton comes out of the wind switch
		out = next(n for n in group.nodes if n.bl_idname == "NodeGroupOutput")
		switch = next(n for n in group.nodes if n.bl_idname == "GeometryNodeSwitch")
		for l in list(out.inputs[0].links):
			group.links.remove(l)
		group.links.new(switch.outputs[0], out.inputs[0])
	obj = bpy.data.objects.get("FG_TreeGen")
	if obj is None:
		obj = bpy.data.objects.new("FG_TreeGen", bpy.data.meshes.new("FG_TreeGen"))
		bpy.context.scene.collection.objects.link(obj)
		obj.modifiers.new("Tree", "NODES").node_group = group
	obj.hide_render = True
	return obj


def easy_skeleton(seed, height, spread=1.0, **params):
	"""Grows a tree with Easy Tree and returns its skeleton, `height` units tall."""
	obj = _easy_object()
	inputs = obj.modifiers[0].properties.inputs
	params["seed"] = seed
	for key, val in params.items():
		getattr(inputs, EASY[key]).value = val
	obj.update_tag()
	bpy.context.view_layer.update()
	dg = bpy.context.evaluated_depsgraph_get()
	ev = obj.evaluated_get(dg)
	bm = bmesh.new()
	bm.from_mesh(ev.to_mesh())
	ev.to_mesh_clear()
	bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.008)
	bm.verts.ensure_lookup_table()
	root = min(bm.verts, key=lambda v: v.co.length)
	parent = {root.index: -1}
	queue = [root]
	for v in queue:
		for e in v.link_edges:
			o = e.other_vert(v)
			if o.index not in parent:
				parent[o.index] = v.index
				queue.append(o)
	order = [v.index for v in queue]
	index = {v: i for i, v in enumerate(order)}
	top = max(v.co.z for v in queue)
	k = height / top
	pos = [Vector((bm.verts[v].co.x * k * spread, bm.verts[v].co.y * k * spread, bm.verts[v].co.z * k)) for v in order]
	par = [index[parent[v]] if parent[v] >= 0 else -1 for v in order]
	bm.free()
	return Skel(pos, par)


def white_pine_skeleton(rng, height):
	"""A straight mast with whorls of level boughs, longest low down, tips swept up."""
	pos, parent = [Vector((0, 0, 0))], [-1]
	lean = Vector((rng.uniform(-0.03, 0.03), rng.uniform(-0.03, 0.03), 0))
	whorls = 6
	zs = [height * (0.36 + 0.56 * i / (whorls - 1)) for i in range(whorls)]
	boughs, rings = [], []
	last = 0
	for z0 in (height * 0.12, height * 0.24):      # bare trunk, with a dead stub or two
		pos.append(lean * (z0 / height) + Vector((0, 0, z0)))
		parent.append(last)
		last = len(pos) - 1
		a = rng.uniform(0, math.tau)
		pos.append(pos[last] + Vector((math.cos(a), math.sin(a), 0.25)) * 0.16)
		parent.append(last)
	for i, z in enumerate(zs):
		t = i / (whorls - 1)
		pos.append(lean * (z / height) + Vector((0, 0, z)))
		parent.append(last)
		last = len(pos) - 1
		reach = height * (0.30 - 0.21 * t) * rng.uniform(0.9, 1.1)
		count = 4 if i < whorls - 1 else 3
		a0 = rng.uniform(0, math.tau)
		rings.append((pos[last].copy(), reach))
		for b in range(count):
			a = a0 + math.tau * b / count + rng.uniform(-0.3, 0.3)
			out = Vector((math.cos(a), math.sin(a), 0))
			length = reach * rng.uniform(0.75, 1.15)
			droop = -0.10 if i == 0 else 0.04
			mid = pos[last] + out * length * 0.5 + Vector((0, 0, length * droop))
			end = pos[last] + out * length + Vector((0, 0, length * (droop + 0.16)))
			pos.append(mid)
			parent.append(last)
			pos.append(end)
			parent.append(len(pos) - 2)
			boughs.append((mid, end, length, a))
	pos.append(lean + Vector((0, 0, height)))
	parent.append(last)
	s = Skel(pos, parent)
	s.marks = {"boughs": boughs, "rings": rings, "top": pos[-1]}
	return s


def cedar_skeleton(rng, height):
	"""Atlantic white cedar: a thin straight pole, a few dead stubs under the green."""
	pos, parent = [Vector((0, 0, 0))], [-1]
	last = 0
	for i in range(1, 6):
		z = height * i / 5.0
		pos.append(Vector((rng.uniform(-0.02, 0.02), rng.uniform(-0.02, 0.02), z)))
		parent.append(last)
		last = len(pos) - 1
		if i == 1:
			for k in range(2):
				a = rng.uniform(0, math.tau)
				pos.append(pos[last] + Vector((math.cos(a), math.sin(a), -0.2)) * rng.uniform(0.1, 0.18) + Vector((0, 0, k * 0.12)))
				parent.append(last)
	return Skel(pos, parent)


def shrub_skeleton(rng, height):
	"""Highbush blueberry / pepperbush: a handful of stems splaying from one crown."""
	pos, parent = [Vector((0, 0, 0))], [-1]
	stems = 5
	a0 = rng.uniform(0, math.tau)
	for i in range(stems):
		a = a0 + math.tau * i / stems + rng.uniform(-0.4, 0.4)
		out = Vector((math.cos(a), math.sin(a), 0))
		h = height * rng.uniform(0.7, 1.0)
		mid = out * h * 0.28 + Vector((0, 0, h * 0.5))
		pos.append(mid)
		parent.append(0)
		m = len(pos) - 1
		for k in range(2):
			b = a + rng.uniform(-0.9, 0.9)
			pos.append(mid + Vector((math.cos(b), math.sin(b), 0)) * h * rng.uniform(0.2, 0.34) + Vector((0, 0, h * rng.uniform(0.3, 0.5))))
			parent.append(m)
	return Skel(pos, parent)


# ------------------------------------------------------------------ meshes

class Builder:
	"""Collects one mesh: wood tubes and foliage clumps, with a color per point."""

	def __init__(self):
		self.bm = bmesh.new()
		self.col = self.bm.verts.layers.float_color.new("Col")
		self.normal_to = []      # per vert: None for wood, or the point its normal leans away from

	def vert(self, co, color, lean=None):
		v = self.bm.verts.new(co)
		v[self.col] = color
		self.normal_to.append(lean)
		return v

	def tris(self):
		return sum(len(f.verts) - 2 for f in self.bm.faces)

	# --- wood
	def _ring(self, center, axis, xref, radius, n, color):
		x = xref - axis * xref.dot(axis)
		if x.length < 1e-4:
			x = axis.orthogonal()
		x.normalize()
		y = axis.cross(x)
		ring = []
		for i in range(n):
			a = math.tau * i / n
			ring.append(self.vert(center + (x * math.cos(a) + y * math.sin(a)) * radius, color(center, radius)))
		return ring, x

	def wood(self, sk, sides, color, bury=0.18):
		"""Tubes along the skeleton. `sides(radius)` picks how round a limb is."""
		root = sk.root
		up = Vector((0, 0, 1))
		n0 = sides(sk.r[root])
		base, x = self._ring(sk.pos[root] - up * bury, up, Vector((1, 0, 0)), sk.r[root] * 1.45, n0, color)
		foot, x = self._ring(sk.pos[root] + up * sk.r[root] * 1.2, up, x, sk.r[root] * 1.05, n0, color)
		for i in range(n0):
			self.bm.faces.new((base[i], base[(i + 1) % n0], foot[(i + 1) % n0], foot[i]))
		stack = [(root, foot, x)]
		while stack:
			v, ring, x = stack.pop()
			for i, c in enumerate(sk.kids[v]):
				d = sk.pos[c] - sk.pos[v]
				if d.length < 1e-5:
					continue
				d.normalize()
				n = sides(sk.r[c])
				if i == 0 and len(ring) == n:
					start, sx = ring, x
				else:
					r0 = sk.r[v] if i == 0 else min(sk.r[v], sk.r[c] * 1.2)
					start, sx = self._ring(sk.pos[v], d, x, r0, n, color)
				if not sk.kids[c]:
					tip = self.vert(sk.pos[c], color(sk.pos[c], 0.0))
					for k in range(n):
						self.bm.faces.new((start[k], start[(k + 1) % n], tip))
					continue
				nxt = sk.pos[sk.kids[c][0]] - sk.pos[c]
				axis = d + nxt.normalized() if nxt.length > 1e-5 else d
				end, ex = self._ring(sk.pos[c], axis.normalized(), sx, sk.r[c], n, color)
				for k in range(n):
					self.bm.faces.new((start[k], start[(k + 1) % n], end[(k + 1) % n], end[k]))
				stack.append((c, end, ex))

	# --- foliage
	_ico = {}

	def blob(self, rng, center, rx, ry, rz, detail=1, amp=0.22, under=0.6, yaw=None, crown=None, shade=1.0):
		"""A lumpy ball of leaves. `crown` = (lowest z, highest z, middle) of the whole
		crown, for shading top to bottom and for leaning the normals outward."""
		if detail not in Builder._ico:
			t = bmesh.new()
			bmesh.ops.create_icosphere(t, subdivisions=detail, radius=1.0)
			t.verts.index_update()
			Builder._ico[detail] = ([v.co.copy() for v in t.verts], [[v.index for v in f.verts] for f in t.faces])
			t.free()
		units, faces = Builder._ico[detail]
		turn = Matrix.Rotation(rng.uniform(0, math.tau), 3, (rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1)))
		spin = Matrix.Rotation(rng.uniform(0, math.tau) if yaw is None else yaw, 3, "Z")
		seed = Vector((rng.uniform(0, 50), rng.uniform(0, 50), rng.uniform(0, 50)))
		tone = shade * rng.uniform(0.94, 1.04)
		lo, hi, mid = crown if crown else (center.z - rz, center.z + rz, center)
		made = []
		for u in units:
			u = turn @ u
			p = u * (1.0 + amp * noise.noise(u * 1.7 + seed))
			if p.z < 0.0:
				p.z *= under
			co = center + spin @ Vector((p.x * rx, p.y * ry, p.z * rz))
			h = max(0.0, min(1.0, (co.z - lo) / max(hi - lo, 1e-4)))
			lit = 0.5 + 0.5 * u.z
			s = max(0.6, min(1.0, (0.68 + 0.17 * h + 0.15 * lit) * tone))
			# sunlit tops lean warm, the undersides cool
			# alpha: 0.5 on the underside of a clump up to 1 on top (the game settles snow by it)
			color = (s * (0.95 + 0.05 * lit), s, s * (1.0 - 0.10 * lit), 0.5 + 0.5 * lit)
			made.append(self.vert(co, color, lean=(mid, spin @ u)))
		for f in faces:
			self.bm.faces.new([made[i] for i in f])

	def finish(self, name, collection):
		bm = self.bm
		bmesh.ops.triangulate(bm, faces=bm.faces)
		for f in bm.faces:
			f.smooth = True
		me = bpy.data.meshes.new(name)
		bm.to_mesh(me)
		bm.free()
		normals = []
		for v, lean in zip(me.vertices, self.normal_to):
			if lean is None:
				normals.append(v.normal.copy())
			else:
				mid, own = lean
				away = v.co - mid
				away = away.normalized() if away.length > 1e-5 else own
				# leaning out from the middle of the crown and up at the sky, so a crown
				# lights as one soft mass instead of a pile of separate balls
				normals.append((away * 0.5 + own * 0.45 + Vector((0, 0, 0.32))).normalized())
		me.normals_split_custom_set_from_vertices(normals)
		me.color_attributes.active_color = me.color_attributes["Col"]
		me.color_attributes.render_color_index = 0
		me.materials.append(preview_material())
		old = bpy.data.objects.get(name)
		if old:
			data = old.data
			bpy.data.objects.remove(old)
			if data.users == 0:
				bpy.data.meshes.remove(data)
		me.name = name
		obj = bpy.data.objects.new(name, me)
		collection.objects.link(obj)
		return obj


def preview_material():
	"""Shows the vertex colors in Blender roughly as the game will: foliage tinted green."""
	mat = bpy.data.materials.get("FG_TreePreview")
	if mat:
		return mat
	mat = bpy.data.materials.new("FG_TreePreview")
	mat.use_nodes = True
	nt = mat.node_tree
	bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
	attr = nt.nodes.new("ShaderNodeAttribute")
	attr.attribute_name = "Col"
	mix = nt.nodes.new("ShaderNodeMix")
	mix.data_type = "RGBA"
	mix.blend_type = "MULTIPLY"
	mix.inputs[7].default_value = (*lin((0.36, 0.60, 0.22)), 1.0)
	nt.links.new(attr.outputs["Alpha"], mix.inputs[0])
	nt.links.new(attr.outputs["Color"], mix.inputs[6])
	nt.links.new(mix.outputs[2], bsdf.inputs["Base Color"])
	bsdf.inputs["Roughness"].default_value = 1.0
	return mat


def bark(base, mottle=None, bands=0.0):
	"""A color-per-point function for wood: `base` with a little wander, darker
	toward the twigs; `mottle` adds birch-style dark marks."""
	b = base
	m = mottle

	def color(co, radius):
		n = noise.noise(co * 6.0)
		k = 0.9 + 0.16 * n
		c = [v * k for v in b]
		if m and radius > 0.0 and noise.noise(Vector((co.x * 3.0, co.y * 3.0, co.z * 9.0)) + Vector((7, 3, 1))) > 0.28 - bands:
			c = list(m)
		return (c[0], c[1], c[2], 0.0)
	return color


def sides_for(trunk_r, big, mid, small):
	def sides(r):
		return big if r > trunk_r * 0.55 else (mid if r > trunk_r * 0.2 else small)
	return sides


def fit_wood(sk, budget, sides, eps, trunk_r, tip_r):
	"""As many whole limbs of the skeleton, longest first, as fit the triangle budget."""
	lo, hi = 1, sk.thinned(1)[1]
	best = None
	while lo <= hi:
		count = (lo + hi) // 2
		s = sk.thinned(count)[0]
		s.refresh()
		s.radii(trunk_r, tip_r)
		s = s.simplified(eps)
		b = Builder()
		b.wood(s, sides, lambda co, r: (0, 0, 0, 0))
		n = b.tris()
		b.bm.free()
		if n <= budget or best is None:
			best = s
		if n <= budget:
			lo = count + 1
		else:
			hi = count - 1
	return best


def inside(sk, clumps):
	"""The skeleton without the limbs that would poke out bare past the leaves."""
	# always as far as the point nearest the leaves, so no crown ever floats off its trunk
	alive = {min(sk.order, key=lambda v: min((sk.pos[v] - c).length - r for c, r in clumps))}
	for v in reversed(sk.order):
		if v in alive or any((sk.pos[v] - c).length < r * 0.85 for c, r in clumps):
			alive.add(v)
			if sk.parent[v] >= 0:
				alive.add(sk.parent[v])
	for v in reversed(sk.order):      # and everything between a kept point and the root
		if v in alive and sk.parent[v] >= 0:
			alive.add(sk.parent[v])
	return sk.keep(alive)


def clusters(points, k, rng):
	"""k-means, started from points spread far apart."""
	k = min(k, len(points))
	cents = [points[rng.randrange(len(points))].copy()]
	while len(cents) < k:
		cents.append(max(points, key=lambda p: min((p - c).length_squared for c in cents)).copy())
	groups = []
	for _ in range(14):
		groups = [[] for _ in cents]
		for p in points:
			groups[min(range(len(cents)), key=lambda i: (p - cents[i]).length_squared)].append(p)
		for i, g in enumerate(groups):
			if g:
				cents[i] = sum(g, Vector()) / len(g)
	out = []
	for c, g in zip(cents, groups):
		if g:
			out.append((c, math.sqrt(sum((p - c).length_squared for p in g) / len(g))))
	return out


# ------------------------------------------------------------------ species

BARK_MAPLE = (0.40, 0.36, 0.33)
BARK_OAK = (0.33, 0.28, 0.24)
BARK_BIRCH = (0.86, 0.85, 0.80)
BARK_BIRCH_MARK = (0.20, 0.18, 0.17)
BARK_PITCH = (0.36, 0.27, 0.22)
BARK_WPINE = (0.34, 0.29, 0.26)
BARK_CEDAR = (0.46, 0.36, 0.30)
BARK_SHRUB = (0.36, 0.28, 0.24)

# triangles allowed for the wood of a leafy tree, and of a bare one, per LOD
WOOD_FULL = (230, 90, 26)
WOOD_BARE = (430, 210, 80)
EPS = (0.012, 0.03, 0.07)


def hardwood(name, seed, height, spread, trunk_r, bark_fn, easy, clumps=(7, 7, 3), flat=0.8, puff=1.0, lift=0.0):
	"""Red maple, oak, birch: an Easy Tree skeleton under clumps of leaves."""
	def build(lod, bare, rng):
		sk = easy_skeleton(seed, height, spread, **easy)
		tip_r = (0.017, 0.022, 0.03)[lod] if bare else 0.014      # bare twigs stay thick enough to see from afar
		sk.radii(trunk_r, tip_r)
		sides = sides_for(trunk_r, *((6, 4, 3), (5, 3, 3), (4, 3, 3))[lod])
		b = Builder()
		wood = fit_wood(sk, (WOOD_BARE if bare else WOOD_FULL)[lod], sides, EPS[lod] * height / 2.2, trunk_r, tip_r)
		if bare:
			b.wood(wood, sides, bark_fn)
			return b
		top = sk.load[sk.root]
		twigs = [sk.pos[v] for v in sk.order if sk.load[v] < top * 0.10]
		lo = min(p.z for p in twigs)
		hi = max(p.z for p in twigs)
		mid = sum(twigs, Vector()) / len(twigs)
		pad = 0.04 * height
		clumps_here = []
		for c, rms in clusters(twigs, clumps[lod], rng):
			r = min(max(rms * 1.1 + pad, 0.11 * height), 0.20 * height) * puff * (1.0, 1.08, 1.25)[lod]
			clumps_here.append((c + Vector((0, 0, lift * height)), r))
		b.wood(inside(wood, clumps_here), sides, bark_fn)
		for c, r in clumps_here:
			b.blob(rng, c, r, r, r * flat, detail=2 if lod == 0 else 1, amp=0.26, under=0.62, crown=(lo - pad, hi + pad, mid))
		return b
	return {"name": name, "build": build, "bare": True}


def pitch_pine(name, seed, height, spread, easy):
	"""Pitch pine: crooked limbs with open, flat tufts of needles at their ends."""
	trunk_r = 0.075
	def build(lod, bare, rng):
		sk = easy_skeleton(seed, height, spread, **easy)
		sk.radii(trunk_r, 0.014)
		sides = sides_for(trunk_r, *((6, 4, 3), (5, 3, 3), (4, 3, 3))[lod])
		b = Builder()
		wood = fit_wood(sk, (260, 110, 30)[lod], sides, EPS[lod] * height / 2.2, trunk_r, 0.014)
		top = sk.load[sk.root]
		twigs = [sk.pos[v] for v in sk.order if sk.load[v] < top * 0.06]
		lo = min(p.z for p in twigs)
		hi = max(p.z for p in twigs)
		mid = sum(twigs, Vector()) / len(twigs)
		tufts = []
		for c, rms in clusters(twigs, (9, 9, 3)[lod], rng):
			r = min(max(rms * 1.1 + 0.04 * height, 0.10 * height), 0.19 * height) * (1.0, 1.1, 1.3)[lod]
			tufts.append((c + Vector((0, 0, 0.03 * height)), r))
		b.wood(inside(wood, tufts), sides, bark(BARK_PITCH))
		for c, r in tufts:
			b.blob(rng, c, r, r, r * 0.5, detail=2 if lod == 0 else 1, amp=0.34, under=0.45, crown=(lo, hi + 0.1, mid))
		return b
	return {"name": name, "build": build, "bare": False}


def white_pine(name, seed, height):
	trunk_r = 0.085
	def build(lod, bare, rng):
		sk = white_pine_skeleton(random.Random(seed), height)
		sk.radii(trunk_r, 0.016, power=0.62)
		sides = sides_for(trunk_r, *((6, 3, 3), (5, 3, 3), (4, 3, 3))[lod])
		b = Builder()
		wood = sk if lod == 0 else sk.pruned((0.0, 0.03, 0.05)[lod]).simplified(EPS[lod])
		b.wood(wood, sides, bark(BARK_WPINE))
		rings = sk.marks["rings"]
		crown = (rings[0][0].z - 0.2, height, Vector((0, 0, height * 0.6)))
		if lod < 2:
			for mid, end, length, a in sk.marks["boughs"]:
				c = mid.lerp(end, 0.45) + Vector((0, 0, 0.05))
				b.blob(rng, c, length * 0.50, length * 0.34, 0.085 + length * 0.10, detail=1, amp=0.32, under=0.5, yaw=a, crown=crown)
		else:
			for c, reach in rings[::2]:
				b.blob(rng, c + Vector((0, 0, 0.07)), reach * 1.05, reach * 1.05, 0.13 + reach * 0.3,
						detail=1, amp=0.36, under=0.5, crown=crown)
		b.blob(rng, sk.marks["top"] - Vector((0, 0, 0.12)), 0.13, 0.13, 0.24, detail=1, amp=0.2, under=1.0, crown=crown)
		return b
	return {"name": name, "build": build, "bare": False}


def cedar(name, seed, height):
	trunk_r = 0.055
	def build(lod, bare, rng):
		sk = cedar_skeleton(random.Random(seed), height)
		sk.radii(trunk_r, 0.014, power=0.7)
		sides = sides_for(trunk_r, *((5, 3, 3), (4, 3, 3), (3, 3, 3))[lod])
		b = Builder()
		wood = sk if lod == 0 else sk.pruned(0.03).simplified(0.1)
		b.wood(wood, sides, bark(BARK_CEDAR))
		crown = (height * 0.2, height, Vector((0, 0, height * 0.55)))
		n = (5, 5, 1)[lod]
		for i in range(n):
			t = (i + 0.5) / n
			z = height * (0.30 + 0.56 * t)
			w = (0.30 - 0.15 * t) * rng.uniform(0.9, 1.1) * (1.0, 1.05, 1.1)[lod]
			tall = height * 0.62 / n * (1.25 if n > 1 else 1.0)
			off = Vector((rng.uniform(-0.05, 0.05), rng.uniform(-0.05, 0.05), 0)) if n > 1 else Vector()
			b.blob(rng, Vector((0, 0, z)) + off, w, w, tall, detail=1, amp=0.24, under=1.0, crown=crown)
		if lod < 2:
			b.blob(rng, Vector((0, 0, height * 0.93)), 0.08, 0.08, height * 0.11, detail=1, amp=0.1, under=1.0, crown=crown)
		return b
	return {"name": name, "build": build, "bare": False}


def shrub(name, seed, height):
	def build(lod, bare, rng):
		sk = shrub_skeleton(random.Random(seed), height)
		sk.radii(0.03, 0.012 if not bare else 0.016, power=0.6)
		b = Builder()
		wood = sk if (lod == 0 or bare and lod == 1) else sk.keep({v for v in sk.order if sk.kids[v]})
		b.wood(wood, lambda r: 3, bark(BARK_SHRUB), bury=0.06)
		if bare:
			return b
		tips = [sk.pos[v] for v in sk.tips()]
		crown = (height * 0.3, height * 1.1, Vector((0, 0, height * 0.5)))
		for c, rms in clusters(tips, (4, 4, 1)[lod], rng):
			r = (rms + height * (0.26, 0.27, 0.5)[lod])
			b.blob(rng, c - Vector((0, 0, height * 0.05)), r, r, r * 0.75, detail=1, amp=0.3, under=0.7, crown=crown)
		return b
	return {"name": name, "build": build, "bare": True}


MAPLE = dict(branches="Two Branches", trunk=2, treetop=3, levels=5, length=6, angle=0.46, jitter=0.2, gravity=0.35)
OAK = dict(branches="Two Branches", trunk=1, treetop=3, levels=5, length=7, angle=0.56, jitter=0.25, gravity=0.22)
BIRCH = dict(branches="Two Branches", trunk=2, treetop=3, levels=5, length=6, angle=0.36, jitter=0.2, gravity=0.2)
PITCH = dict(branches="Two Branches", trunk=4, treetop=3, levels=4, length=6, angle=0.8, jitter=0.35, gravity=1.1)

SPECIES = [
	hardwood("RedMapleA", 11, 2.20, 0.95, 0.070, bark(BARK_MAPLE), MAPLE),
	hardwood("RedMapleB", 23, 2.00, 1.05, 0.065, bark(BARK_MAPLE), MAPLE),
	hardwood("OakA", 5, 2.10, 0.85, 0.090, bark(BARK_OAK), OAK, flat=0.72),
	hardwood("OakB", 41, 1.95, 0.90, 0.085, bark(BARK_OAK), OAK, flat=0.72),
	hardwood("Birch", 7, 1.95, 0.72, 0.045, bark(BARK_BIRCH, BARK_BIRCH_MARK), BIRCH, clumps=(6, 6, 2), puff=0.9),
	pitch_pine("PitchPineA", 3, 2.10, 1.10, PITCH),
	pitch_pine("PitchPineB", 19, 1.90, 1.25, PITCH),
	white_pine("WhitePineA", 2, 2.90),
	white_pine("WhitePineB", 9, 2.55),
	cedar("CedarA", 4, 2.45),
	cedar("CedarB", 8, 2.15),
	shrub("Shrub", 6, 0.40),
]


def collection(name):
	col = bpy.data.collections.get(name)
	if col is None:
		col = bpy.data.collections.new(name)
		bpy.context.scene.collection.children.link(col)
	return col


def build_all():
	col = collection("Trees")
	only = [ONLY] if isinstance(ONLY, str) else ONLY
	report = []
	for column, sp in enumerate(SPECIES):
		if only and sp["name"] not in only:
			continue
		for kind in (("full", "wood") if sp["bare"] else ("full",)):
			for lod in range(3):
				rng = random.Random(column * 131 + 5)      # the same clumps at every LOD, as far as the counts allow
				b = sp["build"](lod, kind == "wood", rng)
				n = b.tris()
				obj = b.finish("%s_%s_L%d" % (sp["name"], kind, lod), col)
				# laid out for looking at: species along X, LODs back along Y, bare trees further back
				obj.location = (column * 3.2, lod * 4.0 + (13.0 if kind == "wood" else 0.0), 0.0)
				report.append("%-12s %s L%d %4d tris" % (sp["name"], kind, lod, n))
	gen = bpy.data.objects.get("FG_TreeGen")
	if gen:
		gen.hide_set(True)
	return report


def export():
	os.makedirs(os.path.dirname(OUT), exist_ok=True)
	col = collection("Trees")
	spots = {}
	for o in bpy.data.objects:
		o.select_set(False)
	for o in col.objects:
		spots[o.name] = o.location.copy()
		o.location = (0, 0, 0)
		o.select_set(True)
	try:
		bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", use_selection=True, export_yup=True,
				export_normals=True, export_texcoords=False, export_materials="NONE",
				export_vertex_color="ACTIVE", export_all_vertex_colors=False,
				export_active_vertex_color_when_no_material=True, export_animations=False)
	finally:
		for o in col.objects:
			o.location = spots[o.name]
			o.select_set(False)


if __name__ == "__main__":
	REPORT = build_all()
	print("\n".join(REPORT))
	bpy.app.driver_namespace["fg_tree_report"] = REPORT
	if EXPORT:
		export()
		print("exported", OUT)
