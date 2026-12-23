class_name CanoePaddle
extends Node3D
## The canoe's single-blade paddle, and how it is worked. A child of the canoe model,
## so everything here is in canoe metres: +X the bow, +Y up, +Z starboard.
##
## Lying in the canoe when nobody holds it. In the paddler's hands it rests across his
## knees, and under way it follows the boat's stroke (Boat.stroke, paddle_side):
## the blade goes in ahead, pulls back along the hull, lifts out and swings forward
## flat to the water, and it is carried over the bow to change sides. The angler's
## arms follow it (AnglerPose), with the lean and twist of the torso given here.

const MODEL := "res://assets/models/boat/paddle.glb"
const LENGTH := 1.45          # grip to blade tip, down the paddle's -Y
const LOWER := 0.50           # the lower hand's hold, down the shaft from the grip
const SEAT := Vector3(-1.30, 0.11, 0.0)    # where the angler sits (feet-level origin): hip joints over the middle of the stern seat, to paddle and to fish
## Lying along the floor to starboard, grip under the bow seat, blade aft.
const REST := Transform3D(Basis(Vector3(0.096, 0, 0.995), Vector3(0.995, 0, -0.096), Vector3(0, 1, 0)), Vector3(1.50, 0.135, 0.10))
## One stroke: [phase, grip, where the blade tip is], as (ahead, up, out to the
## paddle's side) from SEAT. 0 the catch, 0.5 the end of the pull, then the recovery.
const KEYS := [
	[0.00, Vector3(0.45, 0.95, 0.10), Vector3(0.88, -0.28, 0.72)],
	[0.25, Vector3(0.44, 0.93, 0.13), Vector3(0.44, -0.35, 0.81)],
	[0.50, Vector3(0.40, 0.80, 0.14), Vector3(-0.35, -0.21, 0.85)],
	[0.65, Vector3(0.40, 0.72, 0.04), Vector3(-0.18, 0.35, 1.31)],
	[0.85, Vector3(0.38, 0.80, 0.00), Vector3(0.74, 0.24, 1.30)],
]
## Across the knees in front of the paddler.
const LAP_GRIP := Vector3(0.26, 0.60, -0.34)
const LAP_TIP := Vector3(0.26, 0.56, 1.11)

var paddle: Node3D
var hold := 0.0      # 0 lying in the canoe, 1 in the paddler's hands
var side := 1.0      # +1 starboard, -1 port, passing through 0 as it crosses over
var hand_side := 1.0 # the side the hands are set for (the lower hand is on this side)
var work := 0.0      # 0 resting across the knees, 1 stroking
var lean := 0.0      # torso forward (radians)
var twist := 0.0     # torso turned to starboard (radians)
var water_y := 0.0   # the pond's surface, world space
var _grip := LAP_GRIP
var _tip := LAP_TIP
var _wet := false
var _drops: CPUParticles3D
var _ring: CPUParticles3D


func _init() -> void:
	if ResourceLoader.exists(MODEL):
		paddle = (load(MODEL) as PackedScene).instantiate() as Node3D
	else:
		paddle = Node3D.new()
	add_child(paddle)
	paddle.transform = REST
	_drops = _burst(false)
	_ring = _burst(true)


func _burst(flat: bool) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.top_level = true              # laid on the water where the blade was, not carried along
	p.emitting = false
	p.one_shot = true
	p.explosiveness = 0.9
	p.amount = 5 if flat else 9
	p.lifetime = 1.3 if flat else 0.5
	p.direction = Vector3.UP
	p.spread = 180.0 if flat else 40.0
	p.flatness = 1.0 if flat else 0.0
	p.gravity = Vector3.ZERO if flat else Vector3(0, -2.4, 0)
	p.initial_velocity_min = 0.03 if flat else 0.3
	p.initial_velocity_max = 0.08 if flat else 0.6
	var size := 0.09 if flat else 0.03
	if flat:
		var pm := PlaneMesh.new()
		pm.size = Vector2(size, size)
		pm.material = BoatWake.dab(false)
		p.mesh = pm
	else:
		var qm := QuadMesh.new()
		qm.size = Vector2(size, size)
		qm.material = BoatWake.dab(true)
		p.mesh = qm
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.5 if flat else 1.0))
	grow.add_point(Vector2(1.0, 1.9 if flat else 0.4))
	p.scale_amount_curve = grow
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.0))
	fade.add_point(0.12, Color(1, 1, 1, 0.55 if flat else 0.9))
	fade.set_color(fade.get_point_count() - 1, Color(1, 1, 1, 0.0))
	p.color_ramp = fade
	add_child(p)
	return p


## Every frame. `held`: the paddler is seated with the paddle in hand.
func tick(dt: float, b: Boat, held: bool) -> void:
	hold = move_toward(hold, 1.0 if held else 0.0, dt / 0.4)
	side = move_toward(side, b.paddle_side, dt * 2.0 / Boat.SWITCH_TIME)
	hand_side = b.paddle_side
	work = move_toward(work, 1.0 if held and b.stroke_power > 0.08 else 0.0, dt / 0.35)
	var ph := b.stroke if b.stroke_dir > 0.0 else fposmod(1.0 - b.stroke, 1.0)   # backing: the stroke run the other way
	var over := 1.0 - absf(side)          # crossing over the bow: lift the blade clear
	var g := LAP_GRIP.lerp(_sample(ph, 1), work)
	var t := LAP_TIP.lerp(_sample(ph, 2), work)
	g.z *= side
	t.z *= side
	t.y += over * 2.0
	t.x += over * 0.6
	var k := 1.0 - exp(-dt * 16.0)
	_grip = _grip.lerp(g, k)
	_tip = _tip.lerp(t, k)
	var dir := (_tip - _grip).normalized()
	# the blade faces the pull, and lies flat to the water on the way forward and at rest
	var flat := lerpf(1.0, smoothstep(0.5, 0.62, ph) * (1.0 - smoothstep(0.9, 1.0, ph)), work)
	var n := Vector3(1, 0, 0).lerp(Vector3.UP, flat)
	var z := (n - dir * n.dot(dir)).normalized()
	var active := Transform3D(Basis((-dir).cross(z), -dir, z), SEAT + _grip)
	paddle.transform = REST.interpolate_with(active, smoothstep(0.0, 1.0, hold))
	lean = work * hold * (0.10 + 0.14 * cos(ph * TAU))
	twist = work * hold * side * -0.25 * cos(ph * TAU)
	# a splash going in, drops and a swirl coming out
	var tip := paddle.global_transform * Vector3(0, -LENGTH, 0)
	var wet := hold > 0.5 and tip.y < water_y - 0.02
	if wet != _wet:
		_wet = wet
		if wet and work > 0.3:
			Sfx.play_any("paddle_canoe", 0.25 + 0.25 * b.stroke_power)
		for p in ([_drops] if wet else [_drops, _ring]):
			p.global_position = Vector3(tip.x, water_y + 0.03, tip.z)
			p.restart()
			p.emitting = true


func _sample(ph: float, col: int) -> Vector3:
	var n := KEYS.size()
	for i in n:
		var a: Array = KEYS[i]
		var b: Array = KEYS[(i + 1) % n]
		var t1: float = b[0] if i < n - 1 else 1.0
		if ph <= t1:
			var w: float = (ph - a[0]) / (t1 - a[0])
			return (a[col] as Vector3).cubic_interpolate(b[col], KEYS[(i + n - 1) % n][col], KEYS[(i + 2) % n][col], w)
	return KEYS[0][col]
