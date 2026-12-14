class_name BoatWake
extends Node3D
## The water the boat throws when under way: prop wash boiling out astern, a V of
## foam trailing from the stern quarters, and spray off the bow once it is moving
## fast. Sits on the water at the boat (bow down +X) and is driven with the boat's
## speed as a 0..1 ratio; everything fades in with speed and is off at rest.
## Sizes are world units for the jon boat (about 1.56 long, 0.6 wide).

const HALF_LEN := 0.78
const HALF_BEAM := 0.27

var _wash: CPUParticles3D
var _arms: Array[CPUParticles3D] = []
var _spray: Array[CPUParticles3D] = []
var _ratio := 0.0
var _prop := true     # false: a paddled hull, which leaves only a faint V


func _init() -> void:
	var foam := dab(false)
	var drops := dab(true)
	_wash = _emitter(Vector3(-HALF_LEN - 0.08, 0, 0), Vector3(-1, 0, 0), 34.0, 56, 1.6, foam, 0.16, true)
	_wash.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_wash.emission_box_extents = Vector3(0.03, 0.0, 0.07)
	for s in [-1.0, 1.0]:
		var arm := _emitter(Vector3(-HALF_LEN * 0.92, 0, s * HALF_BEAM), Vector3(-0.15, 0, s).normalized(), 28.0, 46, 2.8, foam, 0.13, true)
		_arms.append(arm)
		var sp := _emitter(Vector3(HALF_LEN * 0.7, 0.02, s * HALF_BEAM * 0.8), Vector3(0.15, 0.85, s * 0.7).normalized(), 20.0, 18, 0.55, drops, 0.045, false)
		sp.gravity = Vector3(0, -2.4, 0)
		_spray.append(sp)


## Fits the wake to another hull (world units): half its length, the half beam where
## the V starts, and whether a propeller drives it.
func set_hull(half_len: float, half_beam: float, prop: bool) -> void:
	_prop = prop
	_wash.position.x = -half_len - 0.08
	for i in 2:
		var s := -1.0 if i == 0 else 1.0
		_arms[i].position = Vector3(-half_len * 0.92, 0, s * half_beam)
		_spray[i].position = Vector3(half_len * 0.7, 0.02, s * half_beam * 0.8)


## A soft white dab for foam (flat on the water) or droplets (billboard).
static func dab(billboard: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.albedo_color = Color(0.96, 0.98, 1.0)
	m.render_priority = 10          # after the (transparent) water surface
	var blob := GradientTexture2D.new()          # a soft round dab, so foam reads as foam and not tiles
	blob.width = 32
	blob.height = 32
	blob.fill = GradientTexture2D.FILL_RADIAL
	blob.fill_from = Vector2(0.5, 0.5)
	blob.fill_to = Vector2(1.0, 0.5)
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.add_point(0.55, Color(1, 1, 1, 0.85))
	g.set_color(g.get_point_count() - 1, Color(1, 1, 1, 0))
	blob.gradient = g
	m.albedo_texture = blob
	if billboard:
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.billboard_keep_scale = true
	return m


func _emitter(at: Vector3, dir: Vector3, spread: float, amount: int, life: float, mat: Material, size: float, flat: bool) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.position = at
	p.emitting = false
	p.local_coords = false          # foam stays where it was laid while the boat moves on
	p.amount = amount
	p.lifetime = life
	p.direction = dir
	p.spread = spread
	p.flatness = 1.0 if flat else 0.0
	p.gravity = Vector3.ZERO
	p.damping_min = 0.4 if flat else 0.0
	p.damping_max = 0.8 if flat else 0.0
	if flat:
		var pm := PlaneMesh.new()   # lies on the water
		pm.size = Vector2(size, size)
		pm.material = mat
		p.mesh = pm
	else:
		var qm := QuadMesh.new()
		qm.size = Vector2(size, size)
		qm.material = mat
		p.mesh = qm
	p.set_meta("size", 1.0)
	var grow := Curve.new()         # foam spreads as it ages; droplets shrink
	grow.add_point(Vector2(0.0, 0.55 if flat else 1.0))
	grow.add_point(Vector2(1.0, 1.7 if flat else 0.4))
	p.scale_amount_curve = grow
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.0))
	fade.add_point(0.12, Color(1, 1, 1, 0.8 if flat else 0.95))
	fade.set_color(fade.get_point_count() - 1, Color(1, 1, 1, 0.0))
	p.color_ramp = fade
	add_child(p)
	return p


## Call every frame with |speed| / top speed.
func drive(ratio: float, dt: float) -> void:
	_ratio = lerpf(_ratio, clampf(ratio, 0.0, 1.0), clampf(dt * 4.0, 0.0, 1.0))
	var r := _ratio
	if not _prop:
		_wash.emitting = false
		for a in _arms:
			a.emitting = r > 0.3
			a.initial_velocity_min = 0.05 * r
			a.initial_velocity_max = 0.16 * r
			a.scale_amount_min = 0.35 + 0.3 * r
			a.scale_amount_max = 0.5 + 0.4 * r
		for s in _spray:
			s.emitting = false
		return
	_wash.emitting = r > 0.1
	_wash.initial_velocity_min = 0.25 * r
	_wash.initial_velocity_max = 0.65 * r
	_wash.scale_amount_min = 0.5 + 0.7 * r
	_wash.scale_amount_max = 0.8 + 1.0 * r
	for a in _arms:
		a.emitting = r > 0.18
		a.initial_velocity_min = 0.12 * r
		a.initial_velocity_max = 0.42 * r
		a.scale_amount_min = 0.5 + 0.6 * r
		a.scale_amount_max = 0.7 + 0.9 * r
	for s in _spray:
		s.emitting = r > 0.55
		s.initial_velocity_min = 0.5 * r
		s.initial_velocity_max = 0.95 * r
		s.scale_amount_min = 0.6
		s.scale_amount_max = 1.2
