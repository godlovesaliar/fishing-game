class_name SideLure
extends Node3D
## The lure on the end of the line in the side view: its built model, moved the way that
## kind of lure moves. Hard baits, spoons and jig heads tip, wobble and dart as one piece
## (`Body`), blades spin, and everything soft is a chain of points dragged through the
## water, stopped by the bottom and stiff enough to straighten out again, that a shader
## bends the model along (assets/shaders/soft_bait.gdshader).
##
## Models come from tools/blender/build_lures.py. One lure is out at a time, and the chain
## is 14 points, so it costs next to nothing.
##
## Angles and the chain live in the lure's upright frame: +x toward the angler (the way the
## nose points), +y up, the line's knot at the origin.

const N := 14                      # points in the chain (the shader's N)
const SOFT := preload("res://assets/shaders/soft_bait.gdshader")
const STEP := 1.0 / 120.0
const DRAG := 7.0                  # how fast the water stops a loose point
const MAX_BEND := 0.42             # the most one link turns from the last (radians): no kinks
const GROUND := 0.075              # this near the bottom it settles right onto it

## size: how long the model is drawn. rest: nose angle hanging still (degrees, + up); floor:
## the same lying on the bottom. steady: the speed at which the water's push matches that
## (small = swings round easily). sit: how high the knot rides off the bottom (model units).
## steep: the most the nose tips down (70). ride: how far a floater's knot is above the surface.
## held: the part of the chain fixed to the hook, 0 front to 1 back. stiff: how hard the rest
## straightens. lift: + it floats, - it sinks. flutter: ripple of the loose end.
## wobble: [beats a second, yaw, roll] at a steady retrieve. fall: [beats, pitch, roll] sinking.
const KINDS := {
	"texas_worm": {"size": 0.40, "rest": -28.0, "floor": -20.0, "steady": 0.22, "sit": 0.085, "held": [0.0, 0.40], "stiff": 11.0, "lift": 0.40, "flutter": 0.022, "loose": 0.62},
	"stick_worm": {"size": 0.31, "rest": 0.0, "floor": 0.0, "steady": 1.6, "sit": 0.26, "held": [0.45, 0.55], "stiff": 12.0, "lift": -0.10, "shimmy": 1.8},
	"tube_jig": {"size": 0.23, "steep": 52.0, "rest": -14.0, "floor": 6.0, "steady": 0.45, "sit": 0.20, "held": [0.0, 0.52], "stiff": 7.0, "lift": 0.25, "flutter": 0.007, "loose": 0.5, "breathe": 0.5, "fall": [1.3, 0.10, 0.0]},
	"crappie_jig": {"size": 0.19, "steep": 40.0, "rest": -8.0, "floor": 4.0, "steady": 0.6, "sit": 0.21, "held": [0.0, 0.16], "stiff": 20.0, "lift": 0.1, "flutter": 0.007, "loose": 0.1, "breathe": 0.8},
	"spinnerbait": {"size": 0.29, "steep": 36.0, "rest": -12.0, "floor": -24.0, "steady": 0.6, "sit": 0.30, "held": [0.0, 0.3], "stiff": 20.0, "lift": 0.0, "flutter": 0.007, "loose": 0.2, "breathe": 0.7, "wobble": [11.0, 0.0, 0.10]},
	"inline_spinner": {"size": 0.25, "steep": 36.0, "rest": -10.0, "floor": -4.0, "steady": 0.35, "sit": 0.09, "held": [0.0, 0.2], "stiff": 20.0, "lift": 0.0, "flutter": 0.004, "loose": 0.1, "breathe": 0.6, "wobble": [13.0, 0.05, 0.10]},
	"bucktail_spinner": {"size": 0.33, "steep": 36.0, "rest": -10.0, "floor": -4.0, "steady": 0.35, "sit": 0.12, "held": [0.0, 0.28], "stiff": 20.0, "lift": 0.0, "flutter": 0.008, "loose": 0.1, "breathe": 0.7, "wobble": [9.0, 0.05, 0.10]},
	"weedless_spoon": {"size": 0.25, "rest": -20.0, "floor": 0.0, "steady": 0.35, "sit": 0.09, "wobble": [5.0, 0.25, 0.65], "fall": [1.7, 0.55, 0.8]},
	"casting_spoon": {"size": 0.27, "rest": -20.0, "floor": 0.0, "steady": 0.35, "sit": 0.09, "wobble": [4.5, 0.25, 0.75], "fall": [1.5, 0.60, 0.9]},
	"squarebill_crank": {"size": 0.24, "steep": 34.0, "rest": -4.0, "floor": -20.0, "steady": 0.8, "sit": 0.25, "dive": -24.0, "wobble": [8.0, 0.34, 0.42]},
	"jerkbait": {"size": 0.33, "steep": 24.0, "rest": -4.0, "floor": -10.0, "steady": 0.8, "sit": 0.18, "dive": -12.0, "wobble": [8.0, 0.14, 0.38], "dart": 0.85},
	"chug_popper": {"size": 0.27, "ride": 0.022, "rest": 9.0, "floor": 9.0, "steady": 9.0, "sit": 0.0, "dive": -20.0, "dip": -0.75, "held": [0.0, 0.12], "stiff": 6.0, "lift": -0.05, "flutter": 0.003, "loose": 0.1, "breathe": 0.8, "wobble": [3.0, 0.16, 0.12]},
	"hollow_frog": {"size": 0.31, "ride": 0.012, "rest": 5.0, "floor": 5.0, "steady": 9.0, "sit": 0.0, "dip": -0.25, "held": [0.0, 0.08], "stiff": 3.0, "lift": -0.12, "flutter": 0.006, "loose": 0.1, "breathe": 0.6, "dart": 0.6},
	"crayfish": {"size": 0.33, "steep": 26.0, "rest": -10.0, "floor": 0.0, "steady": 1.2, "sit": 0.11, "tilt": 0.55, "held": [0.0, 0.16], "stiff": 9.0, "lift": -0.05, "curl": -3.0},
	"trout_dough": {"size": 0.115, "hang": true},
	"bread_ball": {"size": 0.110, "hang": true},
}

var kind: Dictionary
var scale_k := 1.0
var _model: Node3D                 # scaled, the knot at the origin; turned as one piece
var _soft: Array[ShaderMaterial] = []
var _blades: Array[Node3D] = []
var _pts := PackedVector2Array()   # the chain, relative to nothing: x toward the angler, y up
var _old := PackedVector2Array()
var _home := PackedVector2Array()  # where each point sits on the straight model, from the knot
var _link := 0.0                   # chain spacing
var _r0 := 0
var _r1 := N - 1
var _at := Vector2.INF             # the knot now (same frame as _pts)
var _vel := Vector2.ZERO
var _pitch := 0.0
var _pitch_v := 0.0
var _beat := 0.0
var _flap := 0.0                   # ripple phase
var _spin := 0.0
var _kick := 0.0                   # just twitched, easing to 0
var _dart := 0.0
var _side := 1.0                   # darts go left, then right
var _t := 0.0


## Which model a lure or bait shows on the line, "" for the ones drawn another way.
static func model_id(l: LureData) -> String:
	var id := String(l.id)
	return "bread_ball" if id == "bread" else id


static func has(l: LureData) -> bool:
	return KINDS.has(model_id(l))


static func make(l: LureData) -> SideLure:
	var s := SideLure.new()
	s._build(model_id(l))
	return s


func _build(id: String) -> void:
	kind = KINDS[id]
	var dir := "prey/" if id == "crayfish" else "lures/"
	_model = (load(ItemView.MODEL_DIR + dir + id + ".glb") as PackedScene).instantiate() as Node3D
	var box := ItemView._bounds(_model)
	scale_k = float(kind.size) / maxf(box.size.x, box.size.y)
	var tie := (_model.find_child("Tie") as Node3D).position
	var turn := Node3D.new()
	turn.name = "Turn"
	add_child(turn)
	turn.add_child(_model)
	_model.scale = Vector3.ONE * scale_k
	_model.position = -tie * scale_k
	for b in _model.find_children("Blade*", "MeshInstance3D", true, false):
		_blades.append(b)
	var soft := _model.find_child("Soft") as MeshInstance3D
	if soft == null or not kind.has("held"):
		_model = turn
		return
	var sb := soft.mesh.get_aabb()     # (its origin is the model's)
	var front := sb.end.x
	var axis_y := (_model.find_child("Spine") as Node3D).position.y
	_link = sb.size.x * scale_k / (N - 1)
	for i in N:
		_home.append((Vector2(front - sb.size.x * i / (N - 1), axis_y) - Vector2(tie.x, tie.y)) * scale_k)
	_r0 = roundi(float(kind.held[0]) * (N - 1))
	_r1 = maxi(_r0 + 1, roundi(float(kind.held[1]) * (N - 1)))
	soft.owner = null
	soft.get_parent().remove_child(soft)
	add_child(soft)                    # the shader places it itself, straight from the chain
	soft.transform = Transform3D.IDENTITY
	soft.custom_aabb = AABB(Vector3.ONE * -float(kind.size) * 1.6, Vector3.ONE * float(kind.size) * 3.2)
	for i in soft.mesh.get_surface_count():
		var src := soft.mesh.surface_get_material(i) as BaseMaterial3D
		var m := ShaderMaterial.new()
		m.shader = SOFT
		m.set_shader_parameter("tex", src.albedo_texture)
		m.set_shader_parameter("rough", src.roughness)
		m.set_shader_parameter("front", front)
		m.set_shader_parameter("span", sb.size.x)
		m.set_shader_parameter("axis_y", axis_y)
		m.set_shader_parameter("size", scale_k)
		m.set_shader_parameter("loose", float(kind.get("loose", 1.0)))
		soft.set_surface_override_material(i, m)
		_soft.append(m)
	_model = turn


## Drops it straight to a new place with no swing (a fresh cast).
func reset() -> void:
	_at = Vector2.INF


## The rod just twitched it.
func twitch() -> void:
	_kick = 1.0
	_side = -_side
	_dart = _side


## Where the line is tied on, in the slice's space.
func knot() -> Vector3:
	return position


## Moves it. goal: where the 2D game has the lure (slice space). way: +1 when the nose
## points right. bottom: the bed's height at an x. air: still flying out on the cast.
func tick(dt: float, goal: Vector3, way: float, bottom: Callable, air := false) -> void:
	dt = clampf(dt, 0.0, 0.05)
	_t += dt
	var to := Vector2(goal.x * way, goal.y)
	var bed: float = bottom.call(goal.x)
	var down: bool = not air and not kind.get("hang", false) and to.y - bed < GROUND and float(kind.get("sit", 0.0)) > 0.0
	to.y += float(kind.get("ride", 0.0)) if not air else 0.0
	if down:
		var near: float = (float(bottom.call(goal.x + 0.12)) - float(bottom.call(goal.x - 0.12))) * way / 0.24
		_slope = lerpf(_slope, clampf(atan(near), -0.8, 0.8), 1.0 - exp(-dt * 10.0))
		to.y = bed + float(kind.sit) * scale_k
	if _at == Vector2.INF or _at.distance_to(to) > 1.5:
		_at = to
		_vel = Vector2.ZERO
		_pitch = deg_to_rad(float(kind.get("rest", 0.0)))
		_pitch_v = 0.0
		_lay_out()
	if dt > 0.0:
		var was := _at
		_at = to if air else _at.lerp(to, 1.0 - exp(-dt * 18.0))
		_vel = _vel.lerp((_at - was) / dt, 1.0 - exp(-dt * 20.0))
	_kick = maxf(0.0, _kick - dt * 2.6)
	_dart = move_toward(_dart, 0.0, dt * 1.5)
	var pull := clampf(_vel.x / 0.7, 0.0, 1.2)              # towed: 1 is a brisk retrieve
	var sink := clampf(-_vel.y / 0.3, 0.0, 1.0) * (1.0 - clampf(pull, 0.0, 1.0)) * (0.0 if down or air else 1.0)
	_turn(dt, pull, sink, down)
	position = Vector3(_at.x * way, _at.y, goal.z)
	basis = Basis(Vector3.RIGHT, float(kind.get("tilt", 0.0)) * way) * Basis(Vector3.UP, 0.0 if way > 0.0 else PI)
	if _soft.is_empty():
		return
	var beds := PackedFloat32Array()
	for p in _pts:
		beds.append(-INF if air else float(bottom.call(p.x * way)) + 0.022)
	var n := clampi(ceili(dt / STEP), 1, 6)
	var from := _anchor_was
	for s in n:
		_swim(dt / n, from.lerp(_at, float(s + 1) / n), beds, sink)
	_anchor_was = _at
	var rel := PackedVector2Array()
	for p in _pts:
		rel.append(p - _at)
	# the loose end ripples with the water going past it
	var past := clampf(_vel.length() / 0.35, 0.0, 1.6)
	_flap += dt * (3.0 + 15.0 * past + 8.0 * _kick)
	var open: float = kind.get("breathe", 1.0)              # skirts and hair fold when pulled, open at rest
	for m in _soft:
		m.set_shader_parameter("spine", rel)
		m.set_shader_parameter("phase", _flap)
		m.set_shader_parameter("flutter", float(kind.get("flutter", 0.0)) * (0.22 + 0.78 * minf(past, 1.0)))
		if open < 1.0:
			m.set_shader_parameter("breathe", lerpf(1.22 + 0.10 * sin(_t * 1.7), open, clampf(past, 0.0, 1.0)))


var _anchor_was := Vector2.ZERO


## Which way the stiff part points: into the water it's being drawn through, against the way
## it hangs when nothing moves it.
func _turn(dt: float, pull: float, sink: float, down: bool) -> void:
	var goal: float
	if kind.get("hang", false):
		goal = clampf(-_vel.x * 1.2, -0.7, 0.7) + sin(_t * 1.9) * 0.05    # (bait under a bobber swings off the line)
	else:
		var rest := deg_to_rad(float(kind.floor)) + _slope * 0.8 if down else deg_to_rad(float(kind.rest))
		var into := _vel + Vector2.from_angle(rest) * float(kind.steady)
		goal = into.angle() if into.x > 0.0 else signf(into.y) * 1.1
		goal += deg_to_rad(float(kind.get("dive", 0.0))) * minf(pull, 1.0)
		goal = clampf(goal, -deg_to_rad(float(kind.get("steep", 70.0))), 1.1)
		goal += float(kind.get("dip", 0.0)) * _kick * _kick
	_pitch_v += ((goal - _pitch) * 150.0 - _pitch_v * 17.0) * dt
	_pitch += _pitch_v * dt
	var pitch := _pitch
	var yaw := float(kind.get("dart", 0.0)) * _dart * absf(_dart)
	var roll := 0.0
	if kind.has("wobble"):
		var w: Array = kind.wobble
		_beat += dt * TAU * float(w[0]) * (0.45 + 0.55 * minf(pull, 1.0))
		var k := clampf(pull * 1.5, 0.0, 1.0)
		yaw += sin(_beat) * float(w[1]) * k
		roll += sin(_beat + 0.6) * float(w[2]) * k
	if kind.has("fall") and sink > 0.0:
		var f: Array = kind.fall
		pitch += sin(_t * TAU * float(f[0])) * float(f[1]) * sink
		roll += sin(_t * TAU * float(f[0]) * 0.5 + 0.9) * float(f[2]) * sink
	if not _soft.is_empty():
		yaw *= 0.0 if _r1 - _r0 > 3 else 1.0               # (the soft part only bends in the side-on plane)
	_model.basis = Basis(Vector3.BACK, pitch) * Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, roll)
	_head = pitch
	if not _blades.is_empty():
		_spin += dt * (clampf(pull, 0.0, 1.0) * 34.0 + sink * 20.0)
		for i in _blades.size():
			_blades[i].rotation.x = _spin * (1.0 + 0.23 * i)


var _head := 0.0
var _slope := 0.0                  # the bed under it, nose up +


func _lay_out() -> void:
	_pts.resize(_home.size())
	for i in _home.size():
		_pts[i] = _at + _home[i].rotated(_pitch)
	_old = _pts.duplicate()
	_anchor_was = _at


## One small step of the chain. The held points go with the hook; from there outward each
## one drifts, is slowed by the water, kept off the bottom, and hauled along by its neighbour.
func _swim(dt: float, at: Vector2, beds: PackedFloat32Array, sink: float) -> void:
	for i in range(_r0, _r1 + 1):
		_pts[i] = at + _home[i].rotated(_head)
		_old[i] = _pts[i]
	var keep := exp(-DRAG * dt)
	var bend := 1.0 - exp(-float(kind.stiff) * dt)
	var lift: float = kind.get("lift", 0.0)
	var curl := float(kind.get("curl", 0.0)) * (1.0 + 2.5 * _kick)
	var shim := float(kind.get("shimmy", 0.0)) * sink
	for out in [-1, 1]:
		var i := (_r0 if out < 0 else _r1) + int(out)
		var before: Vector2 = _pts[_r0] - _pts[_r0 + 1] if out < 0 else _pts[_r1] - _pts[_r1 - 1]
		var way := before.normalized()
		var steps := 1
		while i >= 0 and i < N:
			var p := _pts[i]
			var far := float(steps) / (N - 1)
			var push := Vector2(0.0, lift + sin(_t * 1.4 - far * 3.0) * 0.12)
			if shim > 0.0:                                 # a stick worm's ends quiver as it sinks
				push.y += sin(_t * 21.0 - far * 4.0 + (0.0 if out < 0 else 2.4)) * shim * far * 2.0
			var q := p + (p - _old[i]) * keep + push * dt * dt
			_old[i] = p
			q.y = maxf(q.y, beds[i])
			var from := _pts[i - int(out)]
			var d := (q - from).normalized()
			if d == Vector2.ZERO:
				d = way
			# it straightens itself out, softer toward the tip
			var turn := way.rotated(curl * _link * 1.5 * out) if curl != 0.0 else way
			var off := turn.angle_to(d) * (1.0 - bend * (1.0 - 0.45 * far))
			d = turn.rotated(clampf(off, -MAX_BEND, MAX_BEND))
			q = from + d * _link
			if q.y < beds[i]:                              # lying on the bottom, still its full length
				q.y = beds[i]
				var h := clampf((q.y - from.y) / _link, -1.0, 1.0)
				q = from + Vector2(signf(d.x if d.x != 0.0 else -1.0) * sqrt(1.0 - h * h), h) * _link
			_pts[i] = q
			way = (q - from).normalized()
			i += int(out)
			steps += 1
