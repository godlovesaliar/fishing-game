extends Node2D
## Surface activity you can read from above: swirls near cover when fish are
## active, and scattering baitfish over drop-offs at dawn and dusk.

var map: LakeMap
var map_data: MapData
var _rings: Array = []   # {pos, age, life, kind}
var _timer := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	z_index = 1


func _process(dt: float) -> void:
	if not visible:
		return
	_timer -= dt
	if _timer <= 0.0:
		_timer = 0.25
		_maybe_spawn()
	for r in _rings:
		r.age += dt
	_rings = _rings.filter(func(r): return r.age < r.life)
	queue_redraw()


func _activity() -> float:
	var a := 0.0
	for s in map_data.species:
		a = maxf(a, s.activity_at(WorldClock.hour(), WorldClock.weather, WorldClock.water_temp_f()))
	return a


func _maybe_spawn() -> void:
	var act := _activity()
	if _rng.randf() > act * 0.9:
		return
	var cam := get_viewport().get_camera_2d()
	var center := cam.get_screen_center_position() if cam else Vector2.ZERO
	for _i in 6:
		var p := center + Vector2(_rng.randf_range(-240, 240), _rng.randf_range(-135, 135))
		var t := LakeMap.to_tile(p)
		if not map.is_water(t):
			continue
		var cv := map.cover_at_tile(t)
		var d := map.depth_at_tile(t)
		if cv != "" and _rng.randf() < 0.7:
			_rings.append({"pos": p, "age": 0.0, "life": 1.6, "kind": "swirl"})
			return
		if d >= 2.0 and d <= 5.0 and act > 0.7 and _rng.randf() < 0.4:
			_rings.append({"pos": p, "age": 0.0, "life": 0.9, "kind": "bait"})
			return


func _draw() -> void:
	for r in _rings:
		var k: float = r.age / r.life
		var a := (1.0 - k) * 0.6
		if r.kind == "swirl":
			draw_arc(r.pos, 1.0 + k * 7.0, 0, TAU, 14, Color(1, 1, 1, a), 1.0)
			if k < 0.3:
				draw_rect(Rect2(r.pos - Vector2(1, 1), Vector2(2, 2)), Color(1, 1, 1, a))
		else:
			for i in 5:
				var ang := float(i) * 1.3 + float(r.pos.x)
				var p: Vector2 = r.pos + Vector2(cos(ang), sin(ang)) * (2.0 + k * 9.0)
				draw_rect(Rect2(p, Vector2(1, 1)), Color(0.9, 0.95, 1.0, a))
