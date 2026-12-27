class_name PreyField
extends Node2D
## The food in the side view: baitfish schools, crayfish on the bottom and bugs
## on the surface, taken from the lake (FishPopulation.prey) along the cast line.
## Fish hunt them (FishActor HUNT). Baitfish scatter from a hunting fish, a
## hooked fish or a fast lure; crayfish tail-flip away; bugs sit and twitch.
## Each item: {id, kind, pos, lat, vel, rec, alive, panic, phase, anchor}.

const SHINER_SPEED := 26.0
const MAX_ITEMS := 60

var view   # UnderwaterView (untyped to avoid a cyclic class reference)
var items: Array = []
var rng := RandomNumberGenerator.new()
var _t := 0.0
var _next_id := 1


func _ready() -> void:
	rng.randomize()


func spawn() -> void:
	items.clear()
	_t = 0.0
	var pop = view.population
	if pop == null:
		return
	var to_px := LakeMap.TILE / LakeMap.TILE_METERS
	var len_px: float = absf(view.far_x - view.start_x) / view.hppm * to_px
	var near: Array = pop.prey_in_corridor(view._origin, view._line_dir, 1.0 * to_px, len_px, UnderwaterView.CORRIDOR_M * to_px)
	var bug_k: float = pop.bug_activity()
	for n in near:
		var r: Dictionary = n.rec
		var count := int(r.n)
		if r.kind == "bugs":
			count = int(round(count * bug_k))
		var x: float = view.start_x + view.dir * float(n.along) / to_px * view.hppm
		var lat: float = float(n.lateral) / to_px * view.dir
		for i in count:
			if items.size() >= MAX_ITEMS:
				return
			var p := Vector2(x, 0.0)
			match String(r.kind):
				"shiners":
					p += Vector2(rng.randf_range(-14, 14), UnderwaterView.SURF_Y + float(r.depth) * view.vppm + rng.randf_range(-5, 5))
				"crayfish":
					p.x += rng.randf_range(-20, 20)
					p.y = view.bottom_y(p.x) - 2.0
				_:
					p += Vector2(rng.randf_range(-24, 24), UnderwaterView.SURF_Y - 1.0)
			if view.depth_at_x(p.x) < 0.25:
				continue
			if r.kind != "bugs":
				p = view.clamp_to_water(p)
			items.append({
				"id": _next_id, "kind": String(r.kind), "pos": p, "lat": lat + rng.randf_range(-0.4, 0.4),
				"vel": Vector2.ZERO, "rec": r, "alive": true, "panic": 0.0,
				"phase": rng.randf() * TAU, "anchor": p,
				"herring": bool(r.get("herring", false)), "young": bool(r.get("young", false)), "smelt": bool(r.get("smelt", false)),
			})
			_next_id += 1


func tick(dt: float) -> void:
	_t += dt
	var threats := _threats()
	for it in items:
		if not it.alive:
			continue
		it.panic = maxf(0.0, float(it.panic) - dt)
		match String(it.kind):
			"shiners":
				_tick_shiner(it, dt, threats)
			"crayfish":
				_tick_cray(it, dt, threats)
			_:
				_tick_bug(it, dt)
	items = items.filter(func(i): return i.alive)
	if visible and not view.render_3d:
		queue_redraw()


## Things baitfish run from: a fish closing in to eat, the fish on the line,
## and a lure ripping past.
func _threats() -> Array:
	var out: Array = []
	for f in view.fish:
		if not is_instance_valid(f):
			continue
		if f.state in [FishActor.State.HUNT, FishActor.State.STRIKE, FishActor.State.HOOKED, FishActor.State.SPOOKED, FishActor.State.GUARD]:
			out.append({"pos": f.position, "lat": f.lateral_m, "r": 46.0})
	if view.lure_speed_norm() > 0.7 and not view.lure.uses_bobber:
		out.append({"pos": view.lure_pos, "lat": 0.0, "r": 26.0})
	return out


func _dist(it: Dictionary, pos: Vector2, lat: float) -> float:
	var dl: float = (float(it.lat) - lat) * view.hppm
	return sqrt(Vector2(it.pos).distance_squared_to(pos) + dl * dl)


func _tick_shiner(it: Dictionary, dt: float, threats: Array) -> void:
	var rp := float(it.rec.phase)
	for th in threats:
		if _dist(it, th.pos, th.lat) < float(th.r):
			var away: Vector2 = (Vector2(it.pos) - Vector2(th.pos)).normalized()
			if away == Vector2.ZERO:
				away = Vector2(rng.randf_range(-1, 1), -0.3).normalized()
			if float(it.panic) <= 0.0 and Vector2(it.pos).y < UnderwaterView.SURF_Y + 14.0 and rng.randf() < 0.35:
				view._splashes.append({"pos": Vector2(it.pos.x, UnderwaterView.SURF_Y), "age": 0.0})   # nervous water
			it.vel = away * 80.0
			it.anchor = view.clamp_to_water(Vector2(it.anchor) + away * 26.0)
			it.lat = float(it.lat) + signf(float(it.lat) - float(th.lat) + 0.01) * 0.3
			it.panic = 0.9
			break
	# The school drifts together; each fish keeps its own spot in it.
	var target: Vector2 = Vector2(it.anchor) + Vector2(sin(_t * 0.45 + rp) * 30.0, sin(_t * 0.8 + rp) * 6.0)
	target += Vector2(sin(_t * 3.1 + float(it.phase)) * 3.0, cos(_t * 2.3 + float(it.phase)) * 2.0)
	var want: Vector2 = (target - Vector2(it.pos)) * 2.0
	if want.length() > SHINER_SPEED:
		want = want.normalized() * SHINER_SPEED
	it.vel = Vector2(it.vel).lerp(want, clampf(dt * (1.5 if float(it.panic) > 0.0 else 4.0), 0.0, 1.0))
	it.pos = view.clamp_to_water(Vector2(it.pos) + Vector2(it.vel) * dt)


func _tick_cray(it: Dictionary, dt: float, threats: Array) -> void:
	if float(it.panic) <= 0.0:
		for th in threats:
			if _dist(it, th.pos, th.lat) < 24.0:
				# tail flip: shoots backward and up, then settles
				var sx := signf(float(it.pos.x) - float(th.pos.x))
				it.vel = Vector2((sx if sx != 0.0 else 1.0) * 90.0, -45.0)
				it.panic = 0.7
				break
	var p: Vector2 = it.pos
	var floor_y: float = view.bottom_y(p.x) - 2.0
	if float(it.panic) > 0.0 or p.y < floor_y - 0.5:
		it.vel = Vector2(it.vel).lerp(Vector2(0, 30.0), clampf(dt * 3.0, 0.0, 1.0))
		p += Vector2(it.vel) * dt
		p.y = minf(p.y, floor_y)
	else:
		it.vel = Vector2.ZERO
		p.x += sin(_t * 0.4 + float(it.phase)) * 4.0 * dt   # picking along the bottom
		p.y = floor_y
	p.x = clampf(p.x, 6.0, view.world_w - 6.0)
	it.pos = p


func _tick_bug(it: Dictionary, dt: float) -> void:
	var p: Vector2 = it.pos
	p.x += sin(_t * 0.2 + float(it.phase)) * 3.0 * dt
	p.y = UnderwaterView.SURF_Y - 1.0 + sin(_t * 6.0 + float(it.phase)) * 0.4
	it.pos = p


## The best food in reach for a fish: what it likes, weighed by how close it is.
func find(f, diet: Dictionary, range_px: float) -> Dictionary:
	var best: Dictionary = {}
	var best_s := 0.0
	for it in items:
		if not it.alive or not diet.has(it.kind):
			continue
		var d := _dist(it, f.position, f.lateral_m)
		if d > range_px:
			continue
		var s: float = float(diet[it.kind]) / (1.0 + d / 40.0)
		if s > best_s:
			best_s = s
			best = it
	return best


func count_near(kind: String, at: Vector2, radius: float) -> int:
	var n := 0
	for it in items:
		if it.alive and it.kind == kind and Vector2(it.pos).distance_to(at) < radius:
			n += 1
	return n


func eat(it: Dictionary) -> void:
	it.alive = false
	if view.population:
		view.population.eat_prey(it.rec)
	if Vector2(it.pos).y < UnderwaterView.SURF_Y + 10.0:
		view._splashes.append({"pos": Vector2(it.pos.x, UnderwaterView.SURF_Y), "age": 0.0})


## A missed lunge: the rest of that school bolts.
func scatter(at: Vector2, lat: float) -> void:
	for it in items:
		if it.alive and it.kind == "shiners" and _dist(it, at, lat) < 60.0:
			var away: Vector2 = (Vector2(it.pos) - at).normalized()
			it.vel = away * 90.0
			it.anchor = view.clamp_to_water(Vector2(it.anchor) + away * 30.0)
			it.panic = 1.0


func _draw() -> void:
	var tint: Color = WorldClock.tint()
	for it in items:
		var p: Vector2 = it.pos
		match String(it.kind):
			"shiners":
				if it.get("herring", false) and not it.get("young", false):   # (the 'Gwam's spring herring: bigger, silver)
					draw_rect(Rect2(p + Vector2(-4, -1), Vector2(7, 2)), Color(0.74, 0.8, 0.84) * tint)
				else:
					draw_rect(Rect2(p + Vector2(-2, -1), Vector2(4, 2)), Color(0.85, 0.82, 0.62) * tint)
			"crayfish":
				draw_rect(Rect2(p + Vector2(-3, -2), Vector2(6, 2)), Color(0.45, 0.3, 0.2) * tint)
				draw_rect(Rect2(p + Vector2(2, -3), Vector2(2, 1)), Color(0.45, 0.3, 0.2) * tint)
			_:
				draw_rect(Rect2(p + Vector2(-1, -1), Vector2(2, 1)), Color(0.15, 0.13, 0.1) * tint)
