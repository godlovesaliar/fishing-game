class_name NetThrow
extends Node3D
## The seine in the world: gathered in the angler's hands, slung out so it opens in the
## air, down on the water with its floats bobbing, then drawn in by its two ropes with
## whatever's in it. Runs alongside the angler's "net" chore (AnglerPose), then frees
## itself. World units (a tile is 1); the water is at y 0.

signal landed
signal done

const NU := 17                 # points across, and front to back
const NV := 9
const HALF_W := 0.62           # half its size, open
const HALF_D := 0.36
const FLIGHT := 0.62           # seconds in the air
const ARC := 0.42
const FLOATS := 9
const WATER := 0.03

var _angler: Angler
var _t := 0.0
var _edge := Vector3.ZERO      # the water's edge in front of the angler
var _target := Vector3.ZERO    # where the net comes down
var _fwd := Vector3.FORWARD
var _side := Vector3.RIGHT
var _bank := 0.0               # the ground's height at the angler's feet
var _grip := Vector3.ZERO
var _from := Vector3.ZERO      # the hands as they let go
var _down := false
var _net: MeshInstance3D
var _mesh := ArrayMesh.new()
var _rope: MeshInstance3D
var _rope_mesh := ImmediateMesh.new()
var _floats: Array[MeshInstance3D] = []
var _fish: Array[MeshInstance3D] = []
var _ring: MeshInstance3D
var _ring_mat: StandardMaterial3D


## `edge` and `target` in map tiles; `caught` how many fish show in it coming in.
func throw(angler: Angler, edge: Vector2, target: Vector2, bank: float, caught: int) -> void:
	_angler = angler
	_edge = Vector3(edge.x, WATER, edge.y)
	_target = Vector3(target.x, WATER, target.y)
	_fwd = (_target - _edge).normalized()
	_side = _fwd.cross(Vector3.UP).normalized()
	_bank = bank
	_net = MeshInstance3D.new()
	_net.mesh = _mesh
	var m := BaitGear.net_material(BaitGear.TWINE.lightened(0.4), Vector2(9, 5))
	m.render_priority = 12     # (after the transparent water)
	_net.material_override = m
	add_child(_net)
	_rope = MeshInstance3D.new()
	_rope.mesh = _rope_mesh
	var rm := ItemView._mat(Color(0.8, 0.74, 0.58), 1.0)
	rm.cull_mode = BaseMaterial3D.CULL_DISABLED
	_rope.material_override = rm
	add_child(_rope)
	for i in FLOATS:
		_floats.append(ItemView._add(self, ItemView._sph(0.022), Vector3.ZERO, BaitGear.CORK))
	for i in mini(caught, 7):
		var f := ItemView._add(self, ItemView._sph(0.03), Vector3.ZERO, Color(0.82, 0.86, 0.84), Vector3(1.6, 0.5, 0.45))
		f.visible = false
		_fish.append(f)
	var tm := TorusMesh.new()
	tm.inner_radius = 0.93
	tm.outer_radius = 1.0
	_ring = ItemView._add(self, tm, _target, Color.WHITE)
	_ring_mat = StandardMaterial3D.new()
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_mat.render_priority = 11
	_ring.material_override = _ring_mat
	_ring.visible = false
	LookMask.tag(self)
	_process(0.0)


func _process(dt: float) -> void:
	if _angler == null or not is_instance_valid(_angler):
		queue_free()
		return
	# the angler's own clock, so the net leaves the hands as they let go
	var with_angler := _angler.pose.chore == "net"
	_t = _angler.pose.chore_t if with_angler else _t + dt
	_grip = _angler.skeleton.global_transform * _angler.pose.net_grip
	if _t < AnglerPose.NET_RELEASE:
		_from = _grip
	if not _down and _t >= AnglerPose.NET_RELEASE + FLIGHT:
		_down = true
		_splash()
		landed.emit()
	if _t >= AnglerPose.NET_LEN:
		done.emit()
		queue_free()
		return
	_shape()


## How far through hauling it in, 0..1.
func _hauled() -> float:
	return smoothstep(AnglerPose.NET_HAUL, AnglerPose.NET_IN, _t)


## One point of the net, `u` -1..1 across and `v` 0 (the float line, toward shore) .. 1.
func _point(u: float, v: float) -> Vector3:
	# gathered up in the hands, hanging in folds
	var fold := _side * (u * 0.05 + 0.02 * sin(v * 9.0 + u * 7.0)) + _fwd * 0.025 * sin(u * 11.0 + v * 3.0)
	var held := _grip + fold - Vector3(0, v * 0.17 * (1.0 - 0.35 * absf(u)), 0)
	var f := (_t - AnglerPose.NET_RELEASE) / FLIGHT
	if f <= 0.0:
		return held
	# in the air: it opens as it goes, the edges trailing the middle
	var open := smoothstep(0.0, 0.85, f)
	var c := _from.lerp(_target, minf(f, 1.0)) + Vector3(0, ARC * 4.0 * f * (1.0 - f) if f < 1.0 else 0.0, 0)
	var h := _hauled()
	var wide := HALF_W * lerpf(0.12, 1.0, open) * lerpf(1.0, 0.38, h)
	var deep := HALF_D * lerpf(0.15, 1.0, open) * lerpf(1.0, 0.6, h)
	if h > 0.0:
		c = _target.lerp(_edge - _fwd * 0.12, h)
	var z := v * 2.0 - 1.0
	var round_off := 1.0 - 0.22 * z * z
	var p := c + _side * u * wide * round_off + _fwd * z * deep * (1.0 - 0.25 * u * u)
	if f < 1.0:
		var rim := maxf(u * u, z * z)
		p += Vector3(0, (0.10 * (1.0 - rim) - 0.05 * rim) * open + 0.03 * sin(u * 6.0 + v * 5.0 + _t * 16.0) * (1.0 - f), 0)
		p.y = maxf(p.y, WATER)
		return (_from + fold - Vector3(0, v * 0.17, 0)).lerp(p, smoothstep(0.0, 0.35, f))
	# on the water: the ropes draw the ends in first, the middle bags out behind
	p += _fwd * (1.0 - u * u) * 0.3 * sin(PI * minf(h * 1.2, 1.0))
	p.y = WATER + 0.006 * sin(_t * 3.0 + u * 4.0 + z * 3.0)
	var past := (_edge - p).dot(_fwd)
	if past > 0.0:             # up the bank
		p.y = lerpf(WATER, _bank + 0.03, smoothstep(0.0, 0.25, past))
	var up := smoothstep(AnglerPose.NET_IN - 0.1, AnglerPose.NET_IN + 0.3, _t)   # and into the hands
	return p.lerp(held, up)


func _shape() -> void:
	var pts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var nrm := PackedVector3Array()
	var idx := PackedInt32Array()
	for j in NV:
		for i in NU:
			pts.append(_point(i / float(NU - 1) * 2.0 - 1.0, j / float(NV - 1)))
			uvs.append(Vector2(i / float(NU - 1), j / float(NV - 1)))
			nrm.append(Vector3.UP)
			if i < NU - 1 and j < NV - 1:
				var a := j * NU + i
				idx.append_array([a, a + NU + 1, a + 1, a, a + NU, a + NU + 1])   # (wound to face up)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = pts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_NORMAL] = nrm
	arr[Mesh.ARRAY_INDEX] = idx
	_mesh.clear_surfaces()
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	for i in FLOATS:
		_floats[i].position = _point(i / float(FLOATS - 1) * 2.0 - 1.0, 0.0) + Vector3(0, 0.008, 0)
	# the ropes from the hands to its two ends
	_rope_mesh.clear_surfaces()
	if _t > AnglerPose.NET_RELEASE:
		_rope_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		for s in [-1.0, 1.0]:
			_line(_grip, _point(s, 0.0), 0.10 * (1.0 - _hauled()))
		_rope_mesh.surface_end()
	# the catch, flipping about in it as it comes ashore
	var h := _hauled()
	for i in _fish.size():
		var f := _fish[i]
		f.visible = h > 0.45 and _t < AnglerPose.NET_IN + 0.15
		if f.visible:
			var at := _point(0.7 * sin(i * 2.4), 0.45 + 0.3 * cos(i * 1.7))
			f.position = at + Vector3(0, 0.02 + 0.05 * absf(sin(_t * (9.0 + i) + i)), 0)
			f.rotation = Vector3(sin(_t * 17.0 + i) * 0.8, i * 1.3 + _t * 3.0, 0)
	if _down:
		var r := (_t - AnglerPose.NET_RELEASE - FLIGHT) / 0.9
		_ring.visible = r < 1.0
		_ring.scale = Vector3(lerpf(0.35, 0.95, r), 0.05, lerpf(0.25, 0.75, r))
		_ring.rotation.y = atan2(-_side.z, _side.x)
		_ring_mat.albedo_color = Color(0.92, 0.97, 1.0, 0.55 * (1.0 - r))


## A thin ribbon from a to b with some sag.
func _line(a: Vector3, b: Vector3, sag: float) -> void:
	var w := _side * 0.005 + Vector3(0, 0.003, 0)
	var last := a
	for k in range(1, 9):
		var f := k / 8.0
		var p := a.lerp(b, f) - Vector3(0, sag * 4.0 * f * (1.0 - f), 0)
		p.y = maxf(p.y, WATER + 0.004)
		for v in [last - w, last + w, p + w, last - w, p + w, p - w]:
			_rope_mesh.surface_set_normal(Vector3.UP)
			_rope_mesh.surface_add_vertex(v)
		last = p


func _splash() -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = 26
	p.lifetime = 0.55
	p.explosiveness = 1.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(HALF_W * 0.7, 0.0, HALF_D * 0.7)
	p.direction = Vector3.UP
	p.spread = 35.0
	p.initial_velocity_min = 0.5
	p.initial_velocity_max = 1.1
	p.gravity = Vector3(0, -4.5, 0)
	var s := ItemView._sph(0.011)
	s.radial_segments = 6
	s.rings = 3
	s.material = ItemView._mat(Color(0.88, 0.95, 1.0), 0.3)
	p.mesh = s
	p.position = _target
	add_child(p)
	p.emitting = true
