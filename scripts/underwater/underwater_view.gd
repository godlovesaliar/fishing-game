class_name UnderwaterView
extends Node2D
## Side-view cross-section along the cast line. The lure lands on the far side
## and reels back toward the angler, so a cast to the left lands on the left
## edge and reels left to right. Handles the retrieve, fish, bites and the fight.

signal finished(result: Dictionary)

const W := 480.0
const H := 270.0
const SURF_Y := 70.0
const PPM_V := 21.0          # true scale: pixels per meter (horizontal always)
## Vertical pixels per meter for this cast. Over shallow water the water column is
## stretched (up to MAX_VPPM) so a few feet of water still fills the view; deep water
## stays at true scale. Depths in meters (lure, fish, bottom) are unchanged.
const MAX_VPPM := 72.0
var vppm := PPM_V
const SAMPLES := 96
const PAST_LURE_M := 9.0     # the slice runs this far past where the lure lands
const ANGLER_MARGIN := 34.0  # px from the end of the slice to the angler
const CORRIDOR_M := 3.0      # fish this close to the cast line (either side) show in the slice
const MAX_FISH := 10

enum Phase { RETRIEVE, BITE, FIGHT, SNAGGED, DONE, CAST }   # CAST: the lure still in the air

var phase: Phase = Phase.DONE
var map_data: MapData
var lure: LureData
var rod: RodData
var line: LineData
var in_boat := false
## From the bank, metres of dry ground between the angler and the water along the
## cast line (0 in a boat, on a dock or wading). Fish, lures and junk come in only to
## the water's edge, and a fish is landed there instead of being dragged over land.
var edge_m := 0.0
var on_dock := false
var dir := 1.0               # +1: lure lands on the right, angler on the left
var angler_x := 36.0
var land_x := 440.0
var hppm := vppm            # horizontal pixels per meter: true scale, same as depth
var far_x := 440.0           # end of the slice away from the angler
## Where the slice begins on screen (samples[0], at _origin on the map): the angler, except
## out on the ice, where the slice runs both ways from the hole.
var start_x := 36.0
## Fishing down a hole in the ice (Onota in winter): the line hangs straight down from
## hole_x, and reeling works it up and down instead of along.
var ice := false
var in_shack := false        # (main sets it: inside Wayne's ice shack)
var hole_x := 0.0
var ice_len := 0.0           # metres of line let out below the ice: where the lure hangs
var _dropping := false       # just let go: it falls till you turn the handle or it's near the bottom
var _side := 1.0             # which way the hooked fish is off to, under the ice
var _swing := 0.0            # and how far off straight down (radians)
const ICE_HALF_M := 14.0     # how much of the lake shows to each side of the hole
const ICE_ANGLER := 40.0     # px from the hole to the angler
const ICE_UNDER := 9.0       # px of ice below the waterline
const ICE_FALL := 1.5        # m/s a lure sinks down the hole, at least
const ICE_LOWER := 1.6       # m/s letting line back out
const ICE_JIG := 0.5         # m a twitch lifts it
var world_w := W             # slice width in px; wider than the screen on long casts
var cam_x := 0.0             # left edge of the screen within the slice
## Water deeper than the screen (Onota's basin): the slice is taller than the view, which
## follows the lure down.
var cam_y := 0.0             # top edge of the screen within the slice
var world_h := H             # slice height in px, the bed's lowest point included
## The lake's fish (set by main). Without one, fish are made up for this cast.
var population: FishPopulation
var _lake: LakeMap
var _origin := Vector2.ZERO
var _line_dir := Vector2.RIGHT
var clarity := 0.75
var samples: Array = []
var fish: Array = []
var prey: PreyField          # baitfish, crayfish and bugs along the cast line
var rng := RandomNumberGenerator.new()

# lure / rig state
var lure_pos := Vector2.ZERO
var lure_vel_px := 0.0
var _speed_mps := 0.0
var _still_t := 0.0
var _twitch_t := 0.0
var bobber_pos := Vector2.ZERO
var bait_pos := Vector2.ZERO
## The bobber is clipped to the line this many px above the bait. It floats (seam at
## SURF_Y) until a fish pulls it under; with a fish on it rides the tight line.
var bobber_drop := 25.0
var _bait_drift := Vector2.ZERO   # bait swinging back under the bobber after a missed bite
var _bite_t := 0.0
var _clip_k := 0.0                # 0..1: how far the bobber has slid from the bite onto the tight line
const BOBBER_TOP := 5.2           # px from the seam up to the button, and down to the bottom
const BOBBER_BASE := 3.3
var bait_life := 0.0
var bait_alive := true
var panic := false
var _t := 0.0
var _splashes: Array = []    # {pos, age}
var _taps: Array = []        # {pos, age, text}

# bite / snag / fight
var biter: FishActor
var bite_window := 0.0
var snag_tension := 0.0
## Junk on the bottom along this cast ({id, kind, x}) and the piece on the hook, if any.
## Reeled all the way in it counts toward cleaning up the lake (GameState.junk_cleaned).
var junk: Array = []
var snag_junk: Dictionary = {}
const JUNK_WEIGHT := {"tire": 1.0, "cart": 1.3, "bucket": 0.6, "boot": 0.35, "board": 0.3, "bottle": 0.15}
var fight: FightLogic
var hooked: FishActor
var fight_msg := ""
var _fight_y := 0.0
var _last_phase: Phase = Phase.DONE
## The end of the cast, seen from the side (3D view only): the rod comes through, the lure
## leaves the tip at CAST_LETGO and lands CAST_AIR later; then the line settles on the water.
const CAST_LETGO := 0.15
const CAST_AIR := 0.5
const CAST_APEX := 13.0           # px the lure climbs above a straight line
var _cast_t := 0.0
var _cast_from := Vector2.ZERO
var _line_sag := 0.0              # + the line bellies up behind a flying lure, - it droops, easing to 0
var _landing := Vector2.ZERO
var _bail_open := false     # the first turn of the handle closes the bail
var _spike := 0.0          # extra rumble from fight events (hook set, jumps)
var _spike_t := 0.0
var reel_view: ReelView     # the reel in the corner: line on the spool, drag, tension ring
const REEL_C := Vector2(W - 42, H - 50)   # its centre on screen

var front: Node2D
var overlay: Node2D
var fish_layer: Node2D
## True when IsoSlice draws the water, bed, angler, lure and fish in 3D;
## this view then draws only the fishing line, splashes and the fight UI.
var render_3d := false


func _ready() -> void:
	rng.randomize()
	fish_layer = Node2D.new()
	add_child(fish_layer)
	prey = PreyField.new()
	prey.view = self
	fish_layer.add_child(prey)
	front = Node2D.new()
	add_child(front)
	front.draw.connect(_draw_front)
	overlay = Node2D.new()
	add_child(overlay)
	overlay.draw.connect(_draw_overlay)
	visible = false
	set_process(false)


# ---------------------------------------------------------------- setup

## params: map (LakeMap), map_data, origin, landing (overworld px), in_boat
func start(lake: LakeMap, data: MapData, origin: Vector2, landing: Vector2, boat: bool) -> void:
	map_data = data
	lure = GameState.lure()
	rod = GameState.rod()
	line = GameState.line()
	clarity = data.clarity
	in_boat = boat
	on_dock = lake.char_at(LakeMap.to_tile(origin)) == "D"
	ice = lake.frozen
	var cast_vec := landing - origin
	if absf(cast_vec.x) > 4.0:
		dir = signf(cast_vec.x)
	else:
		dir = 1.0
	# One true-scale slice of the lake along the cast line, from the angler out
	# past the lure. A short and a long cast the same way show the same slice.
	_lake = lake
	_origin = origin
	_line_dir = cast_vec.normalized() if cast_vec.length() > 0.5 else Vector2.RIGHT
	hppm = PPM_V  # (horizontal: true scale)
	var cast_m := origin.distance_to(landing) / LakeMap.TILE * LakeMap.TILE_METERS
	var len_m := maxf(cast_m + PAST_LURE_M, (W - ANGLER_MARGIN) / hppm)
	world_w = ANGLER_MARGIN + len_m * hppm
	angler_x = ANGLER_MARGIN if dir > 0.0 else world_w - ANGLER_MARGIN
	far_x = angler_x + dir * len_m * hppm
	land_x = angler_x + dir * cast_m * hppm
	start_x = angler_x
	if ice:
		len_m = ICE_HALF_M * 2.0
		world_w = len_m * hppm
		start_x = 0.0 if dir > 0.0 else world_w
		far_x = world_w - start_x
		hole_x = world_w * 0.5
		land_x = hole_x
		angler_x = hole_x - dir * ICE_ANGLER
		_origin = origin - _line_dir * (ICE_HALF_M / LakeMap.TILE_METERS * LakeMap.TILE)
	var far := _origin + _line_dir * (len_m / LakeMap.TILE_METERS * LakeMap.TILE)
	samples = lake.sample_line(_origin, far, SAMPLES)
	_find_junk(lake, _origin, len_m)
	if ice:
		junk.clear()
	var deepest := 0.5
	for smp in samples:
		deepest = maxf(deepest, float(smp.depth))
	vppm = clampf((H - SURF_Y - 24.0) / deepest, PPM_V, MAX_VPPM)
	# the camera starts on the angler and follows the cast out to the lure
	world_h = maxf(H, SURF_Y + deepest * vppm + 24.0)
	cam_x = hole_x - W * 0.5 if ice else (0.0 if dir > 0.0 else world_w - W)
	cam_y = 0.0
	position = Vector2(-cam_x, 0.0)
	overlay.position = Vector2(cam_x, 0.0)
	if in_boat:
		# The boat floats over water; keep the near end from reading as land.
		for s in samples:
			s.depth = maxf(float(s.depth), 0.6)
	edge_m = 0.0
	if not in_boat and not on_dock and not ice:
		for s in samples:
			if bool(s.water) and float(s.depth) > 0.05:
				edge_m = float(s.t) * len_m
				break

	if reel_view:
		reel_view.queue_free()
	GameState.wear_line(0.004)   # every cast wears the line a little
	reel_view = ReelView.make(GameState.reel(), line, Vector2(84, 84))
	reel_view.capacity_m = GameState.line_capacity()
	reel_view.spooled_m = GameState.spooled_m()
	reel_view.position = REEL_C - Vector2(42, 42)
	reel_view.drag = GameState.drag
	overlay.add_child(reel_view)

	far_bass = null
	for f in fish:
		f.queue_free()
	fish.clear()
	_splashes.clear()
	_taps.clear()
	biter = null
	hooked = null
	fight = null
	fight_msg = ""
	snag_tension = 0.0
	_t = 0.0
	_twitch_t = 0.0
	_still_t = 0.0
	panic = false
	bait_alive = true
	bait_life = lure.bait_stamina

	lure_pos = Vector2(land_x, SURF_Y)
	bobber_pos = Vector2(land_x, SURF_Y)
	ice_len = GameState.bobber_depth_m if lure.uses_bobber else 0.0
	_dropping = ice and not lure.uses_bobber
	_side = dir
	_swing = 0.0
	_bait_drift = Vector2.ZERO
	_clip_k = 0.0
	_update_bait_anchor(0.0)
	_bail_open = true
	_landing = landing
	_line_sag = 0.0
	_spawn_fish(landing, lake)
	prey.spawn()
	_spawn_bait_fish()
	if render_3d and fly_in and not ice:
		phase = Phase.CAST
		_cast_t = 0.0
		_hang_lure()
	else:
		_splash_down()
	fish_layer.visible = not render_3d
	if not render_3d:
		modulate.a = 1.0
	visible = true
	set_process(true)


## Tests that start from the landing turn this off.
var fly_in := true


## The lure hits the water and the retrieve begins.
func _splash_down() -> void:
	_splashes.append({"pos": Vector2(land_x, SURF_Y), "age": 0.0})
	if ice:
		Sfx.play("splash_bobber_01", 0.6)
	elif lure.uses_bobber:
		Sfx.play("splash_bobber_01")
	elif lure.size == "large" or lure.size == "medium" or lure.weight_oz >= 0.4:
		Sfx.play("splash_lure_big_01")
	else:
		Sfx.play("splash_lure_small_01")
	Sfx.play("uw_transition_in_01", 0.35)
	PadFX.cast_landing(lure.weight_oz, true)
	_splash_reaction()
	phase = Phase.RETRIEVE


## Before it lets go, the lure hangs off the rod tip.
func _hang_lure() -> void:
	_cast_from = rod_tip()
	lure_pos = _cast_from + Vector2(0, 4)
	bobber_pos = lure_pos
	bait_pos = lure_pos + Vector2(-dir * 3.0, 6.0)


func _cast(dt: float) -> void:
	if Input.is_action_just_pressed("cancel"):
		_end({"result": "empty", "message": "Reeled in."})
		return
	_cast_t += minf(dt, 0.034)   # (the first frame carries the time it took to build the view)
	if _cast_t < CAST_LETGO:
		_hang_lure()
		return
	var k := clampf((_cast_t - CAST_LETGO) / CAST_AIR, 0.0, 1.0)
	var to := Vector2(land_x, SURF_Y)
	var fly := 1.0 - pow(1.0 - k, 1.35)     # leaves fast, slowing as the line drags on it
	var p := _cast_from.lerp(to, fly)
	p.y = lerpf(_cast_from.y, SURF_Y, k * k) - sin(k * PI) * CAST_APEX
	lure_pos = p
	bobber_pos = p
	bait_pos = p + Vector2(-dir * lerpf(3.0, 9.0, k), lerpf(6.0, -4.0, k))   # the bait trails the bobber
	_line_sag = sin(minf(k * 1.4, 1.0) * PI * 0.5) * 15.0
	PadFX.cast_line_out(1.0 - k)
	if k < 1.0:
		return
	lure_pos = to
	bobber_pos = to
	_update_bait_anchor(0.0)
	if not (lure.swims and bait_alive):
		_bait_drift = Vector2(-dir * 4.0, 4.0 - bobber_drop)   # and sinks from the surface
		_update_bait_anchor(0.0)
	_splash_down()


## Junk lying within about a tile of the cast line, placed along the slice.
var junk_total := 0   # pieces of water junk in this lake, for "Junk Cleared (n/total)"


func _find_junk(lake: LakeMap, origin: Vector2, len_m: float) -> void:
	junk.clear()
	snag_junk = {}
	junk_total = 0
	for sp in lake.spots:
		var kind: String = sp.kind
		if not kind.begins_with("wjunk_"):
			continue
		junk_total += 1
		var args: PackedFloat32Array = sp.args
		var id := "w%d" % int(args[0] if args.size() > 0 else 0)
		if GameState.junk_cleaned.has(id):
			continue
		var rel: Vector2 = (sp.pos as Vector2) * LakeMap.TILE - origin
		var along := rel.dot(_line_dir)
		var side := absf(rel.cross(_line_dir))
		var m := along / LakeMap.TILE * LakeMap.TILE_METERS
		if m < 1.0 or m > len_m or side > LakeMap.TILE * 1.1:
			continue
		junk.append({"id": id, "kind": kind.substr(6), "x": start_x + dir * m * hppm})


func _check_junk() -> void:
	if lure.uses_bobber or not snag_junk.is_empty():
		return
	var depth := (lure_pos.y - SURF_Y) / vppm
	if depth < depth_at_x(lure_pos.x) - 0.45:
		return
	for j in junk:
		if absf(lure_pos.x - float(j.x)) < 10.0:
			snag_junk = j
			phase = Phase.SNAGGED
			snag_tension = 0.0
			_tap(lure_pos, "snagged!")
			Sfx.play_any("snag", 0.6)
			return


## Hooked junk: no fight, just dead weight. Reel steady and it drags home along the
## bottom; crank too hard on something heavy and the line goes.
func _reel_junk(dt: float, reel: float) -> void:
	if snag_junk.is_empty():
		return
	var w: float = JUNK_WEIGHT.get(String(snag_junk.kind), 0.5)
	var speed := reel * lerpf(44.0, 10.0, clampf(w / 1.3, 0.0, 1.0))
	snag_tension = clampf(snag_tension + (reel * w * 0.7 - 0.32) * dt, 0.0, 1.2)
	lure_pos.x -= dir * speed * dt
	var by := bottom_y(lure_pos.x)
	var near := absf(lure_pos.x - angler_x) < 40.0
	lure_pos.y = lerpf(lure_pos.y, SURF_Y + 2.0 if near else by - 2.0, dt * 2.0)
	snag_junk.x = lure_pos.x
	if speed > 1.0 and rng.randf() < dt * 0.5:
		_tap(lure_pos, "heavy")
	if snag_tension >= 1.0:
		GameState.lose_rig(lure.id)
		snag_junk = {}
		_end({"result": "snap", "message": "Snap! Lost your %s." % lure.display_name})
		return
	if at_edge(lure_pos.x, 16.0):
		var kind := String(snag_junk.kind)
		var jid := String(snag_junk.id)
		GameState.clean_junk(jid)
		junk.erase(snag_junk)
		snag_junk = {}
		var n := 0
		for id in GameState.junk_cleaned:
			if String(id).begins_with("w"):
				n += 1
		_end({"result": "junk", "junk": kind, "id": jid, "message": "Junk Cleared (%d/%d)" % [n, junk_total]})


func _spawn_fish(landing: Vector2, lake: LakeMap) -> void:
	if population:
		_spawn_from_population(landing)
		return
	var hour := WorldClock.hour()
	var noise := GameState.noise_near(landing)
	var total := 0
	for i in map_data.species.size():
		var sp: FishSpecies = map_data.species[i]
		var weight := map_data.spawn_weights[i] if i < map_data.spawn_weights.size() else 1.0
		var band := sp.depth_band(WorldClock.season)
		var act := sp.activity_at(hour, WorldClock.weather, WorldClock.water_temp_f(band.x)) * Story.activity_mult()
		# habitat score per sample
		var scores: Array[float] = []
		var sum := 0.0
		for s in samples:
			var h := 0.0
			if s.water and float(s.t) > 0.12:
				h = _habitat(sp, band, float(s.depth), String(s.cover))
				if noise > 0.3 and float(s.depth) < 2.5:
					h *= 1.0 - noise * 0.8   # an outboard just roared through
			scores.append(h)
			sum += h
		var avg := sum / maxf(1.0, samples.size())
		var expected := weight * avg * 1.7 * (0.5 + 0.5 * act)
		var groups := int(floor(expected + rng.randf()))
		for g in groups:
			var idx := _weighted_pick(scores, sum)
			if idx < 0:
				break
			var n := rng.randi_range(sp.school_size.x, sp.school_size.y)
			for k in n:
				if total >= MAX_FISH:
					return
				var s: Dictionary = samples[idx]
				var x := _x_of_t(float(s.t)) + rng.randf_range(-30, 30)
				var usable := Vector2(0.4, maxf(0.5, float(s.depth) - 0.3))
				var dm := clampf(rng.randf_range(band.x, band.y), usable.x, usable.y)
				var pos := clamp_to_water(Vector2(x, SURF_Y + dm * vppm + rng.randf_range(-6, 6)))
				var f := FishActor.new()
				f.view = self
				var skew_mult := 1.0
				if lure.size == "medium" or lure.size == "large":
					skew_mult = 0.75
				elif lure.size == "tiny":
					skew_mult = 1.25
				var old_skew := sp.size_skew
				sp.size_skew = old_skew * skew_mult
				var w := sp.roll_weight(rng)
				sp.size_skew = old_skew
				f.setup(sp, w, pos, act, noise * 0.8)
				f.modulate = WorldClock.tint()
				fish_layer.add_child(f)
				fish.append(f)
				FishLog.mark_seen(sp.id)
				total += 1


## Story mode, after your first few fish: a good largemouth cruising just past where the
## lure came down, that never comes in. A couple of seconds of watching it with the lure in
## the water and you want a boat (Story.on_far_bass). No room for one out there: next cast.
const FAR_BASS_M := [5.5, 4.5, 6.5, 3.5]
const FAR_BASS_SECS := 2.0
var far_bass: FishActor
var _far_t := 0.0


func stage_far_bass() -> void:
	var sp: FishSpecies = DB.species.get(&"largemouth")
	if sp == null:
		return
	for past in FAR_BASS_M:
		var x := land_x + dir * float(past) * hppm
		var d := depth_at_x(x)
		if d < 0.8:
			continue
		var pos := clamp_to_water(Vector2(x, SURF_Y + minf(d * 0.55, 1.6) * vppm))
		far_bass = FishActor.new()
		far_bass.view = self
		far_bass.setup(sp, 4.5, pos, 0.6, 0.0)
		far_bass.far = true
		far_bass.modulate = WorldClock.tint()
		fish_layer.add_child(far_bass)
		fish.append(far_bass)
		FishLog.mark_seen(sp.id)
		_far_t = 0.0
		return


func _watch_far_bass(dt: float) -> void:
	if far_bass == null or phase != Phase.RETRIEVE:
		return
	if far_bass.position.x < cam_x + 12.0 or far_bass.position.x > cam_x + W - 12.0:
		return
	_far_t += dt
	if _far_t >= FAR_BASS_SECS:
		far_bass = null   # (it stays where it is, it's just been seen)
		Story.on_far_bass()


const BAIT_FISH_MAX := 8


## Bread on a light rod's small hook (RodData.catches_bait): the baitfish along the line
## will take it. The lake's bait decides which: golden shiners where it's shiners,
## mummichogs where it's mumpers. They're the shiner schools from the prey (taken out of
## PreyField, put in as fish), or a few strays in the shallows when no school is near.
## Landed, they go in the bait bucket (main.gd), not the creel.
func _spawn_bait_fish() -> void:
	if lure == null or lure.prey != "bread" or rod == null or not rod.catches_bait:
		return
	var sp: FishSpecies = null
	for s in DB.species.values():
		if s.bait_lure != &"" and s.bait_lure == map_data.trap_bait:
			sp = s
	if sp == null:
		return
	var act := sp.activity_at(WorldClock.hour(), WorldClock.weather, WorldClock.water_temp_f())
	var n := 0
	var keep: Array = []
	for it in prey.items:
		if n < BAIT_FISH_MAX and it.kind == "shiners" and not it.get("herring", false) and not it.get("smelt", false) and rng.randf() < 0.6:   # (herring and smelt never take bait)
			_add_bait_fish(sp, it.pos, float(it.lat), act)
			n += 1
		else:
			keep.append(it)
	prey.items = keep
	if n == 0 and rng.randf() < 0.5:
		for k in rng.randi_range(2, 4):
			var x := lerpf(start_x, land_x, rng.randf_range(0.25, 1.0))
			var d := depth_at_x(x)
			if d < 0.4:
				continue
			var y := SURF_Y + rng.randf_range(0.3, minf(1.5, d - 0.2)) * vppm
			_add_bait_fish(sp, clamp_to_water(Vector2(x, y)), rng.randf_range(-1.5, 1.5), act)


func _add_bait_fish(sp: FishSpecies, pos: Vector2, lat: float, act: float) -> void:
	var f := FishActor.new()
	f.view = self
	f.setup(sp, sp.roll_weight(rng), pos, act, 0.0)
	f.lateral_m = lat
	f.home_lateral = lat
	f.modulate = WorldClock.tint()
	fish_layer.add_child(f)
	fish.append(f)


## Shows the lake's own fish that are near the cast line, at true distance.
func _spawn_from_population(landing: Vector2) -> void:
	var noise := GameState.noise_near(landing)
	var len_px := absf(far_x - start_x) / hppm / LakeMap.TILE_METERS * LakeMap.TILE
	var corridor := CORRIDOR_M / LakeMap.TILE_METERS * LakeMap.TILE
	var near := population.in_corridor(_origin, _line_dir, 1.5 / LakeMap.TILE_METERS * LakeMap.TILE, len_px, corridor, MAX_FISH)
	for n in near:
		var r: Dictionary = n.rec
		if r.has("legend") and not Story.legend_can_bite():
			continue   # (story mode: Bampy waits for the dam and the Jeep rumor, the Grindle for Harry's rumors and the evening)
		var sp: FishSpecies = r.species
		var along_m := float(n.along) / LakeMap.TILE * LakeMap.TILE_METERS
		var x := start_x + dir * along_m * hppm
		var pos := clamp_to_water(Vector2(x, SURF_Y + population.depth_of(r) * vppm))
		if depth_at_x(pos.x) < 0.4:
			continue
		var act := sp.activity_at(WorldClock.hour(), WorldClock.weather, WorldClock.water_temp_f((pos.y - SURF_Y) / vppm)) * Story.activity_mult()
		var f := FishActor.new()
		f.view = self
		f.setup(sp, float(r.weight), pos, act, noise * 0.8)
		f.set_meta("rec", r)
		f.lateral_m = float(n.lateral) / LakeMap.TILE * LakeMap.TILE_METERS * dir
		f.home_lateral = f.lateral_m
		f.modulate = WorldClock.tint()
		fish_layer.add_child(f)
		fish.append(f)
		FishLog.mark_seen(sp.id)


## Hands what happened to each fish back to the lake's population.
func _sync_population(result: Dictionary) -> void:
	if not population:
		return
	for f in fish:
		if not is_instance_valid(f) or not f.has_meta("rec"):
			continue
		var r: Dictionary = f.get_meta("rec")
		if f == hooked:
			if result.get("result", "") == "landed":
				population.remove(r)   # kept or released at the dock, it's off this spot
			else:
				population.spook(r, _line_dir, _lake)
		elif f.state == FishActor.State.SPOOKED:
			population.spook(r, _line_dir, _lake)
		else:
			# Leave it where it is now, so the next cast nearby finds it there.
			var along_px: float = (f.position.x - start_x) * dir / hppm / LakeMap.TILE_METERS * LakeMap.TILE
			var side_px: float = f.lateral_m * dir / LakeMap.TILE_METERS * LakeMap.TILE
			var at: Vector2 = _origin + _line_dir * along_px + Vector2(-_line_dir.y, _line_dir.x) * side_px
			if _lake.is_water(LakeMap.to_tile(at)):
				population.settle(r, at, (f.position.y - SURF_Y) / vppm)


func _habitat(sp: FishSpecies, band: Vector2, depth_m: float, cover: String) -> float:
	return FishPopulation.habitat(sp, band, depth_m, cover)


func _weighted_pick(scores: Array[float], sum: float) -> int:
	if sum <= 0.0:
		return -1
	var r := rng.randf() * sum
	for i in scores.size():
		r -= scores[i]
		if r <= 0.0:
			return i
	return scores.size() - 1


func _splash_reaction() -> void:
	for f in fish:
		var d: float = f.position.distance_to(bait_point())
		if d < 30.0:
			if rng.randf() < f.species.wariness * 0.5 * (lure.weight_oz / 0.25):
				f.spook()
			elif f.effective_activity() > 0.6:
				f.state = FishActor.State.INTERESTED
				f.timer = 0.6


# ---------------------------------------------------------------- geometry

func _x_of_t(t: float) -> float:
	return start_x + (far_x - start_x) * t


func _t_of_x(x: float) -> float:
	return (x - start_x) / (far_x - start_x)


func depth_at_x(x: float) -> float:
	var t := clampf(_t_of_x(x), 0.0, 1.0) * (SAMPLES - 1)
	var i := int(floor(t))
	var j := mini(i + 1, SAMPLES - 1)
	return lerpf(float(samples[i].depth), float(samples[j].depth), t - i)


func cover_at_x(x: float) -> String:
	var t := clampf(_t_of_x(x), 0.0, 1.0) * (SAMPLES - 1)
	return String(samples[int(round(t))].cover)


func bottom_y(x: float) -> float:
	return SURF_Y + depth_at_x(x) * vppm


func clamp_to_water(p: Vector2) -> Vector2:
	var x := clampf(p.x, 6.0, world_w - 6.0)
	var by := bottom_y(x) - 4.0
	var top := SURF_Y + (ICE_UNDER + 4.0 if ice else 5.0)
	return Vector2(x, clampf(p.y, top, maxf(top, by)))


func away_dir() -> Vector2:
	return Vector2(dir, 0)


func near_angler(x: float, within: float) -> bool:
	if ice:
		return ice_len < 0.7   # (right up under the hole)
	return absf(x - angler_x) < within


## Within `within` px of the water's edge on the angler's side (or past it, ashore).
func at_edge(x: float, within: float) -> bool:
	return not ice and (x - angler_x) * dir < edge_m * hppm + within


## Where the 3D rod's tip shows (IsoSlice sets it every frame); INF: not drawn in 3D.
var rod_tip_3d := Vector2.INF
## Where the line is tied to the 3D lure (IsoSlice sets it every frame); INF: use lure_pos.
var lure_tie := Vector2.INF
## The 3D rod's blank on screen, grip to tip. It is thinner than a pixel at this size and the
## painterly filter wipes it out, so it's drawn again here, as the line is.
var rod_line := PackedVector2Array()
var rod_color := Color.BLACK
var rod_wrap := Color.BLACK
var rod_guides := PackedVector2Array()   # guide ring centres on screen (IsoSlice)
var rod_wraps := PackedVector2Array()    # where the thread wraps hold the guides on


func rod_tip() -> Vector2:
	if render_3d and rod_tip_3d.is_finite():
		return rod_tip_3d
	if render_3d:   # the 3D angler is drawn at true size next to the fish, so the rod is longer
		var h3 := 44.0 if in_boat else 52.0
		return Vector2(angler_x + dir * 34.0, SURF_Y - h3)
	var h := 20.0 if in_boat else 30.0
	return Vector2(angler_x + dir * 14.0, SURF_Y - h)


# ---------------------------------------------------------------- queries for fish

func bait_point() -> Vector2:
	return bait_pos if lure.uses_bobber else lure_pos


func lure_available() -> bool:
	return phase == Phase.RETRIEVE


func lure_speed_norm() -> float:
	return clampf(_speed_mps / 1.6, 0.0, 1.0)


func lure_paused() -> bool:
	return _still_t > 0.4


func twitched_recently() -> bool:
	return _twitch_t > 0.0


func bait_panicking() -> bool:
	return panic


func fit_for(f: FishActor) -> float:
	var gap_m := (f.position.y - bait_point().y) / vppm
	var speed := lure_speed_norm()
	if lure.uses_bobber:
		speed = 0.1
	if lure.depth_zone == "topwater" and twitched_recently():
		speed = maxf(speed, 0.6)
	return BaitFit.score(f.species, lure, line, f.effective_activity(), clarity, speed, gap_m, bait_alive, GameState.leader_on())


# ---------------------------------------------------------------- per frame

func _process(dt: float) -> void:
	_t += dt
	_twitch_t = maxf(0.0, _twitch_t - dt)
	for s in _splashes:
		s.age += dt
	_splashes = _splashes.filter(func(s): return s.age < 0.8)
	for tp in _taps:
		tp.age += dt
	_taps = _taps.filter(func(tp): return tp.age < 0.9)
	self_modulate = WorldClock.tint()

	if phase != _last_phase:
		if phase == Phase.BITE:
			PadFX.bite_feedback(true)
		elif _last_phase == Phase.BITE and phase != Phase.FIGHT:
			PadFX.bite_feedback(false)
		_last_phase = phase
	if phase != Phase.CAST:
		_line_sag = lerpf(_line_sag, 0.0, 1.0 - exp(-dt * (14.0 if phase in [Phase.BITE, Phase.FIGHT] else 4.5)))
	match phase:
		Phase.CAST:
			_cast(dt)
		Phase.RETRIEVE:
			_watch_far_bass(dt)
			_retrieve(dt)
		Phase.BITE:
			_bite(dt)
		Phase.SNAGGED:
			_snagged(dt)
		Phase.FIGHT:
			_fight(dt)
	_reel_sound()
	_water_sound(dt)
	if reel_view:
		reel_view.drag = GameState.drag
		reel_view.line_out_m = line_out_m()
	_follow_camera(dt)
	prey.tick(dt)
	for f in fish:
		if f != hooked:
			f.tick(dt)
	if phase == Phase.FIGHT:
		_fight_spooks(dt)
	else:
		_update_panic()
	queue_redraw()
	front.queue_redraw()
	overlay.queue_redraw()


var _drag_shown := 0.0   # seconds the drag setting stays up after you change it

func _retrieve(dt: float) -> void:
	var reel := GameInput.reel_strength() * Camp.reel_mult()
	if Input.is_action_just_pressed("cancel"):
		_end({"result": "empty", "message": "Reeled in."})
		return
	_drag_shown = maxf(0.0, _drag_shown - dt)
	if not ice:   # (L1 lets line down the hole)
		_drag_buttons()
	if GameInput.rod_pressed():
		_rod_action_retrieve()
	if ice:
		_work_hole(dt, reel)
	elif lure.uses_bobber:
		_move_bobber(dt, reel)
	else:
		_move_lure(dt, reel)
		_check_junk()
		if phase == Phase.RETRIEVE:
			_check_snag(dt, reel)
	if phase != Phase.RETRIEVE:
		return
	var p := bobber_pos if lure.uses_bobber else lure_pos
	if at_edge(p.x, 16.0) or (ice and ice_len <= 0.12 and reel > 0.05):
		var msg := "Nothing this time."
		if lure.uses_bobber and not bait_alive:
			GameState.consume(lure.id)
			msg = "Your bait gave out. Put on a fresh one."
		_end({"result": "empty", "message": msg})


func _rod_action_retrieve() -> void:
	# Pulling while a fish is mid-strike yanks the bait away from it.
	for f in fish:
		if f.state == FishActor.State.STRIKE:
			f.missed()
			_tap(f.position, "too soon!")
			Sfx.play_any("hookset_miss", 0.5)
	_twitch_t = 0.6
	Sfx.play_any("rod_twitch", 0.4)
	if ice:   # (up it hops, and flutters back down)
		if lure.uses_bobber:
			_bait_drift.y -= 0.25 * vppm
		else:
			lure_pos.y = maxf(SURF_Y, lure_pos.y - ICE_JIG * vppm)
		return
	if lure.uses_bobber:
		bobber_pos.x -= dir * 3.0
		return
	lure_pos.x -= dir * 8.0
	lure_pos.y -= 0.35 * vppm
	if lure.depth_zone == "topwater":
		_splashes.append({"pos": Vector2(lure_pos.x, SURF_Y), "age": 0.0})
		Sfx.play_any("lure_popper_chug", 0.6)
	lure_pos = _clamp_lure(lure_pos)


## Down the hole: the reel brings the lure up, Lower lets it back down, and it hangs there.
func _work_hole(dt: float, reel: float) -> void:
	var bottom := depth_at_x(hole_x)
	var depth := (lure_pos.y - SURF_Y) / vppm
	if reel > 0.05:
		if _dropping:
			ice_len = depth   # (the bail closes right where it's got to)
		_dropping = false
		ice_len -= reel * GameState.reel_speed() * dt
	elif Input.is_action_pressed("drag_down"):
		_dropping = false
		ice_len += ICE_LOWER * dt
	elif _dropping:
		ice_len = bottom - 0.3
		_dropping = depth < ice_len - 0.05
	ice_len = clampf(ice_len, 0.0, maxf(0.1, bottom - 0.08))
	if lure.uses_bobber:
		bobber_pos = Vector2(hole_x, move_toward(bobber_pos.y, SURF_Y, 45.0 * dt))
		_speed_mps = reel * 0.7
		_still_t = _still_t + dt if reel < 0.05 else 0.0
		_update_bait_anchor(dt)
		bobber_pos.x = hole_x
		return
	var before := depth
	depth = move_toward(depth, ice_len, (maxf(ICE_FALL, lure.sink_rate * 2.0) if ice_len > depth else 4.0) * dt)
	lure_pos = Vector2(hole_x + sin(_t * 1.3) * minf(depth, 4.0) * 0.5, SURF_Y + depth * vppm)
	_speed_mps = lerpf(_speed_mps, absf(depth - before) / maxf(dt, 0.0001), clampf(dt * 6.0, 0.0, 1.0))
	_still_t = _still_t + dt if _speed_mps < 0.15 else 0.0
	_touch_sound(dt, depth, bottom)
	if not _dropping:
		_check_snag(dt, reel)


func _move_lure(dt: float, reel: float) -> void:
	var before := lure_pos
	var px_per_s := reel * GameState.reel_speed() * hppm
	lure_pos.x -= dir * px_per_s * dt
	var depth := (lure_pos.y - SURF_Y) / vppm
	var bottom := depth_at_x(lure_pos.x)
	var dy := 0.0
	if lure.buoyant:
		if lure.dive_depth_m > 0.0 and reel > 0.05:
			var target := minf(lure.dive_depth_m * clampf(reel * 1.4, 0.0, 1.0), bottom - 0.1)
			dy = clampf(target - depth, -1.0, 1.0) * 1.2
		else:
			dy = lure.sink_rate   # negative: floats up
	else:
		dy = lure.sink_rate - lure.reel_lift * reel * 2.0
	# The line pulls the lure up as it nears the rod.
	var near := absf(lure_pos.x - angler_x)
	if near < 70.0:
		dy -= (1.0 - near / 70.0) * 1.2 * maxf(reel, 0.2)
	# Way down, the line runs up to the rod more than along: reeling brings the lure up.
	if depth > 5.0:
		var slant := depth / maxf(0.1, Vector2(near / hppm, depth).length())
		dy -= reel * GameState.reel_speed() * slant * smoothstep(5.0, 8.0, depth)
	depth = clampf(depth + dy * dt, 0.0, maxf(0.0, bottom - 0.08))
	lure_pos.y = SURF_Y + depth * vppm
	lure_pos = _clamp_lure(lure_pos)
	var moved := before.distance_to(lure_pos) / maxf(1.0, hppm) / maxf(dt, 0.0001)
	_speed_mps = lerpf(_speed_mps, moved, clampf(dt * 6.0, 0.0, 1.0))
	_still_t = _still_t + dt if _speed_mps < 0.15 else 0.0
	_touch_sound(dt, depth, bottom)


func _clamp_lure(p: Vector2) -> Vector2:
	var x := clampf(p.x, 4.0, world_w - 4.0)
	return Vector2(x, clampf(p.y, SURF_Y, maxf(SURF_Y, bottom_y(x) - 1.0)))


func _move_bobber(dt: float, reel: float) -> void:
	bobber_pos.x -= dir * reel * 0.7 * hppm * dt
	if bobber_pos.y > SURF_Y:   # let go: it pops back up
		bobber_pos.y = move_toward(bobber_pos.y, SURF_Y, 45.0 * dt)
		if bobber_pos.y <= SURF_Y:
			_splashes.append({"pos": Vector2(bobber_pos.x, SURF_Y), "age": 0.2})
	_speed_mps = reel * 0.7
	_still_t = _still_t + dt if reel < 0.05 else 0.0
	_update_bait_anchor(dt)


func _update_bait_anchor(dt: float) -> void:
	var depth := minf(ice_len if ice else GameState.bobber_depth_m, maxf(0.3, depth_at_x(bobber_pos.x) - 0.2))
	bobber_drop = depth * vppm
	_bait_drift *= exp(-3.0 * dt)
	var anchor := Vector2(bobber_pos.x, SURF_Y + bobber_drop) + _bait_drift
	if lure.swims and bait_alive:
		bait_life -= dt * (2.5 if panic else 1.0)
		if bait_life <= 0.0:
			bait_alive = false
		var amp := 1.8 if panic else 1.0
		var spd := 3.2 if panic else 1.0
		var off := Vector2(sin(_t * 1.6 * spd) * 13.0 + sin(_t * 4.1 * spd) * 3.0, cos(_t * 2.2 * spd) * 5.0) * amp
		bait_pos = anchor + off
		# A swimming bait drags the bobber around.
		bobber_pos.x += (bait_pos.x - bobber_pos.x) * 0.15 * dt
	else:
		bait_pos = anchor + Vector2(0, sin(_t * 2.0) * 1.0)
	bobber_pos.x = clampf(bobber_pos.x, 6.0, world_w - 6.0)


func _update_panic() -> void:
	panic = false
	if not (lure.uses_bobber and lure.swims and bait_alive):
		return
	for f in fish:
		if f.is_engaged() and f.position.distance_to(bait_pos) < 60.0:
			panic = true
			return


func bobber_draw_pos() -> Vector2:
	if ice and phase == Phase.FIGHT:   # (up out of the hole, the line running down through it)
		return bobber_pos.lerp(Vector2(hole_x, SURF_Y - 9.0), _clip_k)
	if phase == Phase.FIGHT:
		# clipped on: a fixed way up the line from the hook, wherever the fish takes it
		var up := _line_tip() - lure_pos
		var on_line := lure_pos + up.normalized() * minf(bobber_drop, maxf(0.0, up.length() - BOBBER_TOP - 2.0))
		return bobber_pos.lerp(on_line, _clip_k)
	if phase == Phase.BITE:
		return bobber_pos
	var p := bobber_pos
	var bob := sin(_t * 3.0) * 0.6
	if lure.swims and bait_alive:
		p.x += (bait_pos.x - bobber_pos.x) * 0.25
		bob += sin(_t * 9.0) * (1.6 if panic else 0.4)
		if panic:
			p.x += sin(_t * 23.0) * 2.0
	return Vector2(p.x, p.y - 1.6 + bob)


## Which way the bobber's button points (screen terms): up while it floats, back along
## the line when a fish has it.
func bobber_axis() -> Vector2:
	if phase == Phase.FIGHT:
		return (_line_tip() - lure_pos).normalized().lerp(_bite_axis(), 1.0 - _clip_k).normalized()
	if phase == Phase.BITE:
		return _bite_axis()
	return Vector2.UP.rotated(sin(_t * 2.1) * 0.08 + (sin(_t * 11.0) * 0.15 if panic else 0.0))


func _bite_axis() -> Vector2:
	var k := clampf((bobber_pos.y - SURF_Y) / 8.0, 0.0, 1.0)
	return Vector2.UP.lerp((bobber_pos - bait_pos).normalized(), k).normalized()


func _check_snag(dt: float, reel: float) -> void:
	if lure.weedless or _speed_mps < 0.05:
		return
	var cv := cover_at_x(lure_pos.x)
	var depth := (lure_pos.y - SURF_Y) / vppm
	var bottom := depth_at_x(lure_pos.x)
	var in_cover := false
	match cv:
		"weeds":
			in_cover = depth > 0.5
		"lily":
			in_cover = depth < 0.6
		"wood":
			in_cover = depth > bottom - 1.6
		"rock":
			in_cover = depth > bottom - 0.5
		"jeep":
			in_cover = depth > bottom - 0.8
	if not in_cover and depth > bottom - 0.15 and bottom > 0.5:
		in_cover = rng.randf() < 0.2   # dragging open hooks on bare bottom
	if not in_cover:
		return
	var chance := (0.45 if lure.hook == "treble" else 0.25) * (0.5 + reel)
	if rng.randf() < chance * dt:
		phase = Phase.SNAGGED
		snag_tension = 0.0
		_tap(lure_pos, "snagged!")
		Sfx.play_any("snag", 0.6)


func _snagged(dt: float) -> void:
	var reel := GameInput.reel_strength() * Camp.reel_mult()
	if not snag_junk.is_empty():
		if Input.is_action_just_pressed("cancel"):
			GameState.lose_rig(lure.id)
			snag_junk = {}
			_end({"result": "cut", "message": "Cut the line. Lost your %s." % lure.display_name})
			return
		_reel_junk(dt, reel)
		return
	snag_tension = maxf(0.0, snag_tension + (reel * 0.55 - 0.3) * dt)
	if Input.is_action_just_pressed("cancel"):
		GameState.lose_rig(lure.id)
		_end({"result": "cut", "message": "Cut the line. Lost your %s." % lure.display_name})
		return
	if GameInput.rod_pressed():
		if rng.randf() < 0.42:
			phase = Phase.RETRIEVE
			lure_pos.y -= 0.6 * vppm
			lure_pos.x -= dir * 6.0
			lure_pos = _clamp_lure(lure_pos)
			GameState.wear_line(0.05)   # dragged over the snag
			_tap(lure_pos, "free!")
			Sfx.play_any("snag_pop_free", 0.6)
			return
		snag_tension += 0.28
	if snag_tension >= 1.0:
		GameState.lose_rig(lure.id)
		_end({"result": "snap", "message": "Snap! The snag won. Lost your %s." % lure.display_name})


# ---------------------------------------------------------------- bites

func on_nip(f: FishActor) -> void:
	_tap(bait_point(), "tap")
	Sfx.play_any("bobber_bob" if lure.uses_bobber else "bite_tap", 0.5)
	if lure.uses_bobber:
		bobber_pos.y = SURF_Y + 5.0   # a quick tug, and it bobs back up
		_twitch_t = 0.0
	_rumble(0.3, 0.1)


func on_bite(f: FishActor) -> void:
	if phase != Phase.RETRIEVE:
		f.missed()
		return
	biter = f
	if lure.uses_bobber:
		bobber_pos = bobber_draw_pos()
		_splashes.append({"pos": Vector2(bobber_pos.x, SURF_Y), "age": 0.0})
	_bite_t = 0.0
	phase = Phase.BITE
	var base := {"treble": 0.75, "single": 0.5, "circle": 1.5}
	bite_window = float(base.get(lure.hook, 0.6)) + rod.sensitivity * 0.3
	_tap(bait_point(), "BITE!")
	if lure.uses_bobber:
		Sfx.play("bobber_plunge_01", 0.8)
	else:
		Sfx.play("bite_topwater_01" if lure.depth_zone == "topwater" else "bite_strike_01")
	_rumble(0.8, 0.25)
	for other in fish:
		if other != f and other.is_engaged():
			other.state = FishActor.State.CRUISE
			other.cooldown = 3.0


func _bite(dt: float) -> void:
	bite_window -= dt
	# The fish swims off with it.
	var away := away_dir() * 10.0 * dt
	if lure.uses_bobber:
		_bite_t += dt
		_drag_bobber(dt)
	else:
		lure_pos += away
	var set_hook := GameInput.hook_pressed()   # (pulled up on the rod)
	if lure.hook == "circle" and GameInput.reel_strength() > 0.3:
		set_hook = true   # circle hooks set themselves when you reel
	if set_hook:
		_start_fight()
		return
	if bite_window <= 0.0:
		var f := biter
		biter = null
		f.missed()
		if lure.is_live_bait and rng.randf() < 0.6:
			GameState.consume(lure.id)
			_end({"result": "stolen", "message": "Bait stolen! Something cleaned your hook."})
			return
		_tap(bait_point(), "spit it")
		Sfx.play_any("hookset_miss", 0.4)
		phase = Phase.RETRIEVE
		if lure.uses_bobber:
			var was := bait_pos
			_update_bait_anchor(0.0)
			_bait_drift += was - bait_pos
			bait_pos = was


## The take under a bobber: the fish grabs the bait and goes, and the bobber, clipped
## to the line, is pulled under after it.
func _drag_bobber(dt: float) -> void:
	var burst := clampf(1.0 - _bite_t / 0.6, 0.0, 1.0)
	bait_pos = clamp_to_water(bait_pos + Vector2(dir * (10.0 + 45.0 * burst) * (0.25 if ice else 1.0), 4.0 + 25.0 * burst) * dt)
	bobber_pos.y = move_toward(bobber_pos.y, maxf(bobber_pos.y, SURF_Y + minf(15.0, bobber_drop * 0.6)), 55.0 * dt)
	var off := bobber_pos - bait_pos
	if off.length() > bobber_drop:
		bobber_pos = bait_pos + off.normalized() * bobber_drop
	if ice:
		bobber_pos.x = hole_x   # (it goes down the hole)


# ---------------------------------------------------------------- fight

func _start_fight() -> void:
	hooked = biter
	biter = null
	hooked.state = FishActor.State.HOOKED
	fight = FightLogic.new()
	fight.rng.randomize()
	var dist_m := absf(hooked.position.x - angler_x) / hppm
	if ice:   # (all the line out is what's down the hole)
		dist_m = Vector2((hooked.position.x - hole_x) / hppm, (hooked.position.y - SURF_Y) / vppm).length()
		fight.under_ice = true
		_side = -1.0 if rng.randf() < 0.5 else 1.0
	fight.setup(hooked.species, hooked.weight_lb, rod, line, lure.hook, GameState.drag, maxf(2.0, dist_m))
	fight.land_m = edge_m   # from the bank, the fish is landed at the water's edge
	fight.distance_m = maxf(fight.distance_m, edge_m + 2.0)
	var reel_d := GameState.reel()
	fight.reel_speed_m = rod.reel_speed * reel_d.retrieve_mult
	fight.drag_quality = reel_d.drag_quality
	fight.sharp_teeth = hooked.species.sharp_teeth
	fight.bite_proof = GameState.leader_holds(hooked.weight_lb) or (line.strength_lb >= 20.0 and hooked.weight_lb < GameState.BIG_TEETH_LB)
	fight.line_strength_lb = GameState.line_strength_lb()   # worn line breaks sooner
	_fight_y = hooked.position.y
	_mode_left = fight.mode_t   # (its first move is covered by the hookset sound)
	phase = Phase.FIGHT
	_tap(hooked.position, "Fish on!")
	Sfx.play("hookset_01")
	var legend: bool = hooked.has_meta("rec") and hooked.get_meta("rec").has("legend")
	Music.fight_start(legend or hooked.weight_lb >= maxf(3.0, hooked.species.max_weight_lb * 0.75))
	_rumble(1.0, 0.3)
	# the hookset itself sends most of the fish around it off
	for f in fish:
		if f != hooked:
			f.maybe_flee(hooked.position, hooked.lateral_m, 170.0, 0.8)


var _spook_t := 0.0
var _mode_left := 0.0           # fight.mode_t last frame: it jumps up when the fish starts a new move


## A fish thrashing on a line clears the water round it: now and then through the fight
## each free fish near it may bolt, surer the closer and the wilder it is.
func _fight_spooks(dt: float) -> void:
	_spook_t -= dt
	if _spook_t > 0.0 or hooked == null:
		return
	_spook_t = 0.4
	var wild: bool = fight.mode in [FightLogic.Mode.RUN, FightLogic.Mode.SHAKE, FightLogic.Mode.JUMP, FightLogic.Mode.DIVE]
	for f in fish:
		if f != hooked:
			f.maybe_flee(hooked.position, hooked.lateral_m, 110.0 if wild else 70.0, 0.35 if wild else 0.2)


## The hooked fish starts a new move: what that sounds like.
func _move_sound() -> void:
	match fight.mode:
		FightLogic.Mode.JUMP:
			Sfx.play("fight_jump_01")
		FightLogic.Mode.SHAKE:
			Sfx.play("fight_shake_01", 0.8)
		FightLogic.Mode.DIVE:
			Sfx.play("fight_dive_01", 0.8)
		FightLogic.Mode.RUN:
			# a run splashes near the top; deeper down it's only faint
			Sfx.play("fight_run_splash_01", 0.8 if _fight_y < SURF_Y + 30.0 else 0.3)


## L1 / R1, only in this view.
func _drag_buttons() -> void:
	var by := float(Input.is_action_just_pressed("drag_up")) - float(Input.is_action_just_pressed("drag_down"))
	if by != 0.0:
		GameState.set_drag(GameState.drag + 0.1 * by)
		_drag_shown = 2.0


func _fight(dt: float) -> void:
	_drag_buttons()
	fight.drag_frac = GameState.drag
	# The rod is held where the stick points (screen terms -> the fish's terms:
	# x + swept back away from the fish, y + up). The button still bows to a jump.
	var hold := GameInput.rod_hold()
	fight.rod_in = Vector2(-hold.x * dir, hold.y)
	var ev := fight.step(dt, GameInput.reel_strength() * Camp.reel_mult(), Input.is_action_just_pressed("rod"))
	Music.fight_tension(fight.tension_frac(), dt)
	if ev == "" and fight.distance_m >= GameState.spooled_m() - 0.5:
		ev = "snap"   # spooled: the fish took every metre on the reel
	Camp.drain(Camp.DRAIN_FIGHT * dt)
	_fight_rumble(dt)
	_drag_sound()
	if fight.mode_t > _mode_left and not fight.finished:
		_move_sound()
	_mode_left = fight.mode_t
	match ev:
		"jump":
			_tap(hooked.position, "JUMP!")
			_rumble(0.9, 0.25)
		"surge":
			_tap(hooked.position, "SURGE!")
			_rumble(0.8, 0.3)
		"charge":
			_tap(hooked.position, "CHARGE!")
		"bitten":
			GameState.lose_rig(lure.id)
			_end({"result": "snap", "message": "The %s's teeth cut the line. Lost your %s. A %s leader stops that." % [hooked.species.display_name.to_lower(), lure.display_name, "heavy" if hooked.weight_lb >= GameState.BIG_TEETH_LB else "wire"], "species": hooked.species})
			_rumble(0.8, 0.25)
			return
		"snap":
			GameState.lose_rig(lure.id)
			_end({"result": "snap", "message": "Snap! The line broke. Lost your %s." % lure.display_name, "species": hooked.species, "weight": hooked.weight_lb})
			_rumble(1.0, 0.35)   # one last jolt as the line parts
			return
		"thrown":
			Sfx.play("hook_thrown_01")
			_end({"result": "thrown", "message": "The %s threw the hook!" % hooked.species.display_name, "species": hooked.species})
			return
		"torn":
			Sfx.play("hook_tear_01")
			_end({"result": "thrown", "message": "The hook tore free. Crappie have paper mouths: ease off the tension.", "species": hooked.species})
			return
		"landed":
			GameState.wear_line(0.03 + 0.01 * hooked.weight_lb)
			if lure.is_live_bait:
				GameState.consume(lure.id)
			var landed := {"result": "landed", "species": hooked.species, "weight": hooked.weight_lb, "length": hooked.length_in, "lure": lure}
			if hooked.has_meta("rec") and hooked.get_meta("rec").has("legend"):
				landed["legend"] = hooked.get_meta("rec").legend
			_end(landed)
			return
	if ice:
		_fight_under_ice(dt)
		return
	# Place the hooked fish along the line.
	var x := clampf(angler_x + dir * maxf(0.8, fight.distance_m) * hppm, 8.0, world_w - 8.0)
	var bottom := bottom_y(x) - 5.0
	var target_y := _fight_y
	match fight.mode:
		FightLogic.Mode.DIVE:
			target_y = bottom
		FightLogic.Mode.RUN:
			target_y = lerpf(_fight_y, bottom, 0.5)
		FightLogic.Mode.PULL, FightLogic.Mode.CHARGE:
			target_y = lerpf(bottom, SURF_Y + 10.0, 0.5)
	# the way it's swimming takes it up or down a little...
	target_y -= fight.heading.y * 14.0
	# ...and a rod held high pulls it up off the bottom
	if fight.rod.y > 0.0:
		target_y = lerpf(target_y, SURF_Y + 10.0, fight.rod.y * (0.35 + 0.4 * (1.0 - fight.stamina)))
	if fight.distance_m - edge_m < 3.0:
		target_y = lerpf(target_y, SURF_Y + 6.0, 0.7)
	_fight_y = lerpf(_fight_y, clampf(target_y, SURF_Y + 6.0, bottom), clampf(dt * 2.0, 0.0, 1.0))
	var y := _fight_y
	if fight.mode == FightLogic.Mode.JUMP:
		var k := 1.0 - fight.mode_t / 0.9
		y = SURF_Y - sin(clampf(k, 0.0, 1.0) * PI) * 26.0
		if k < 0.1 or k > 0.9:
			_splashes.append({"pos": Vector2(x, SURF_Y), "age": 0.0})
	var shake := sin(_t * 30.0) * 2.0 if fight.mode == FightLogic.Mode.SHAKE else 0.0
	hooked.position = Vector2(x, y + shake)
	hooked.sprite.flip_h = dir > 0.0 if fight.heading.x > 0.0 else dir < 0.0
	hooked.sprite.rotation = -0.6 * dir if fight.mode == FightLogic.Mode.JUMP else 0.0
	lure_pos = hooked.position - Vector2(dir * 8.0, 0)
	bait_pos = lure_pos
	_clip_k = minf(1.0, _clip_k + dt / 0.25)


## The fish on the line under the ice: somewhere below the hole at the end of what line is
## out, swinging off to one side when it runs and straight down when it dives.
func _fight_under_ice(dt: float) -> void:
	var off := 0.3
	match fight.mode:
		FightLogic.Mode.RUN:
			off = 1.15
		FightLogic.Mode.DIVE:
			off = 0.1
		FightLogic.Mode.CHARGE:
			off = 0.5
	off *= 1.0 - 0.6 * maxf(fight.rod.y, 0.0)   # a rod held high keeps it under you
	if fight.mode == FightLogic.Mode.PULL and rng.randf() < dt * 0.25:
		_side = -_side
	_swing = lerpf(_swing, _side * off, clampf(dt * 1.6, 0.0, 1.0))
	var line_m := maxf(0.25, fight.distance_m)
	var down := line_m * cos(_swing)
	var x := clampf(hole_x + sin(_swing) * line_m * hppm, 12.0, world_w - 12.0)
	var deepest := maxf(0.3, depth_at_x(x) - 0.25)
	if down > deepest:   # on the bottom: the rest of the line's out to the side
		down = deepest
		x = clampf(hole_x + signf(_swing) * sqrt(maxf(0.0, line_m * line_m - down * down)) * hppm, 12.0, world_w - 12.0)
	var near := smoothstep(0.6, 1.6, line_m)      # (home up the hole at the end)
	var at := Vector2(x, SURF_Y + maxf(down * vppm, (ICE_UNDER + 6.0) * near))
	at.y += sin(_t * 30.0) * 2.0 if fight.mode == FightLogic.Mode.SHAKE else 0.0
	hooked.position = hooked.position.lerp(at, clampf(dt * 5.0, 0.0, 1.0))
	hooked.sprite.flip_h = _side > 0.0
	_fight_y = hooked.position.y
	lure_pos = hooked.position + (Vector2(hole_x, SURF_Y) - hooked.position).normalized() * 8.0
	bait_pos = lure_pos
	_clip_k = minf(1.0, _clip_k + dt / 0.25)


## Where the line comes from, as a fish at `p` feels it: the rod tip, or the hole.
func pulls_from() -> Vector2:
	return Vector2(hole_x, SURF_Y) if ice else rod_tip()


## The way out from the angler (or, under the ice, the way the fish is off to): +1 right.
func out_dir() -> float:
	return _side if ice else dir


func _end(result: Dictionary) -> void:
	_sync_population(result)
	phase = Phase.DONE
	Sfx.stop_loops()
	if result.get("result", "") == "snap":
		Sfx.play("line_snap_01")
	elif result.get("result", "") == "landed":
		Sfx.play("catch_land_01")
	else:
		Sfx.play("uw_transition_out_01", 0.35)
	_spike = 0.0
	PadFX.end_fight()
	Music.fight_end(result.get("result", "") == "landed")
	set_process(false)
	visible = false
	result["lure"] = result.get("lure", lure)
	finished.emit(result)


func _tap(p: Vector2, text: String) -> void:
	_taps.append({"pos": p, "age": 0.0, "text": text})


func _rumble(strength: float, dur: float) -> void:
	if phase == Phase.FIGHT:
		# During a fight the steady rumble is always running; add a spike on top.
		_spike = maxf(_spike, strength)
		_spike_t = maxf(_spike_t, dur)
		return
	if GameInput.using_pad:
		PadFX.rumble(strength * 0.6, strength, dur)


## The screen follows the lure (or the fish on the line) along the slice; the
## angler comes into view once it is reeled close.
func _follow_camera(dt: float) -> void:
	var focus := bobber_pos if lure.uses_bobber else lure_pos
	if hooked and fight:
		focus = hooked.position
	var target := focus.x - (W * 0.6 if dir > 0.0 else W * 0.4)
	if ice:   # (the hole stays in view)
		target = lerpf(hole_x, focus.x, 0.6) - W * 0.5
	target = clampf(target, 0.0, maxf(0.0, world_w - W))
	cam_x = lerpf(cam_x, target, clampf(dt * (4.5 if phase == Phase.CAST else 2.5), 0.0, 1.0))
	var depth_y := focus.y if hooked and fight else bait_point().y
	var target_y := clampf(depth_y - H * 0.6, 0.0, world_h - H)
	if phase == Phase.CAST:
		target_y = 0.0
	cam_y = lerpf(cam_y, target_y, clampf(dt * 2.5, 0.0, 1.0))
	position = -Vector2(cam_x, cam_y).round()
	overlay.position = Vector2(cam_x, cam_y).round()


## Reel handle sound while winding: slow or fast clicks by how hard you reel.
func _reel_sound() -> void:
	var r := GameInput.reel_strength() if phase in [Phase.RETRIEVE, Phase.BITE, Phase.FIGHT, Phase.SNAGGED] else 0.0
	if r > 0.05 and _bail_open:
		_bail_open = false
		Sfx.play("rod_bail_close_01")
	var fast := r > 0.65
	Sfx.loop("reel_slow_loop", 0.0 if fast or r <= 0.05 else lerpf(0.5, 0.9, r))
	Sfx.loop("reel_fast_loop", lerpf(0.6, 1.0, (r - 0.65) / 0.35) if fast else 0.0)


const BLADES: Array[StringName] = [&"inline_spinner", &"spinnerbait", &"bucktail_spinner"]   # lures with a blade to hear
const RATTLES: Array[StringName] = [&"squarebill_crank", &"jerkbait"]    # and with beads inside
var _bubble_t := 6.0
var _touch_t := 0.0             # seconds before the lure can bump something again
var _touching := ""             # what it was up against last frame
var _spook_sound_t := 0.0


## Under the water: the hush of it, rain on top, a few bubbles now and then, and the lure's
## own blade or rattle as it comes through.
func _water_sound(dt: float) -> void:
	_spook_sound_t -= dt
	if phase == Phase.CAST or phase == Phase.DONE:
		return
	Sfx.loop("uw_bed_loop", 0.25)
	Sfx.loop("uw_rain_loop", 0.25 if String(WorldClock.weather) == "rain" else 0.0)
	var go := clampf(_speed_mps / 1.2, 0.0, 1.0) if phase == Phase.RETRIEVE else 0.0
	Sfx.loop("lure_spinner_loop", go * 0.3 if lure.id in BLADES else 0.0, 0.85 + 0.3 * go)
	Sfx.loop("lure_rattle_loop", go * 0.3 if lure.id in RATTLES else 0.0, 0.85 + 0.3 * go)
	_bubble_t -= dt
	if _bubble_t <= 0.0:
		_bubble_t = randf_range(6.0, 18.0)
		Sfx.play_any("uw_bubbles", randf_range(0.15, 0.35), 0.15)


## The lure coming up against something: the bottom, weeds or wood.
func _touch_sound(dt: float, depth: float, bottom: float) -> void:
	_touch_t -= dt
	var on := ""
	match cover_at_x(lure_pos.x):
		"weeds", "lily":
			on = "uw_weeds" if depth > 0.4 and _speed_mps > 0.05 else ""
		"wood":
			on = "uw_wood_knock" if depth > bottom - 1.0 and _speed_mps > 0.05 else ""
	if on == "" and bottom > 0.5 and depth > bottom - 0.12 and not lure.buoyant:
		on = "uw_bottom_tap"
	if on != "" and on != _touching and _touch_t <= 0.0:
		_touch_t = 1.0
		Sfx.play_any(on, 0.4, 0.1)
	_touching = on


## A fish bolting nearby (one swish for a whole school).
func on_spook(f: FishActor) -> void:
	if _spook_sound_t > 0.0 or phase == Phase.CAST or phase == Phase.DONE or absf(f.position.x - lure_pos.x) > W * 0.5:
		return
	_spook_sound_t = 1.5
	Sfx.play_any("uw_fish_spook", 0.35, 0.12)


## The drag paying out line: a light tick, or a scream when a fish runs hard.
func _drag_sound() -> void:
	var screaming := fight.slipping and (fight.mode == FightLogic.Mode.RUN or fight.tension_frac() > 0.7)
	Sfx.loop("drag_scream_loop", 1.0 if screaming else 0.0)
	Sfx.loop("drag_light_loop", 0.8 if fight.slipping and not screaming else 0.0)
	# the rod creaks as it loads up, and the line sings when it's about to go
	var t := fight.tension_frac()
	Sfx.loop("rod_strain_loop", clampf((t - 0.55) / 0.35, 0.0, 1.0) * 0.35)
	Sfx.loop("line_tension_warn_loop", clampf((t - 0.84) / 0.1, 0.0, 1.0) * 0.4)


## The fish on the line, felt through the controller for the whole fight:
## a steady pull that grows with tension, thumps on runs and head shakes,
## a buzz when the drag slips, and a hard edge in the red.
func _fight_rumble(dt: float) -> void:
	_spike_t = maxf(0.0, _spike_t - dt)
	if _spike_t <= 0.0:
		_spike = 0.0
	if not GameInput.using_pad:
		return
	var t := clampf(fight.tension_frac(), 0.0, 1.2)
	var strong := 0.2 + pow(minf(t, 1.0), 1.4) * 0.55   # never quiet while a fish is on
	var weak := 0.12 + t * 0.45
	match fight.mode:
		FightLogic.Mode.RUN:
			strong += 0.2 + 0.1 * sin(_t * 9.0)
		FightLogic.Mode.SHAKE:
			strong += 0.45 if sin(_t * 18.0) > 0.0 else 0.0
		FightLogic.Mode.DIVE:
			strong += 0.15
		FightLogic.Mode.JUMP:
			strong *= 0.35   # the line goes light while the fish is in the air
			weak *= 0.35
	if fight.slipping:
		weak += 0.35 if sin(_t * 45.0) > 0.0 else 0.1   # drag clicking out
	if t > 0.85:
		strong += 0.3
		weak += 0.25
	strong += _spike
	PadFX.rumble(clampf(weak, 0.0, 1.0), clampf(strong, 0.0, 1.0), 0.12)
	PadFX.fight_feedback(t, fight.slipping, fight.mode == FightLogic.Mode.JUMP)


# ---------------------------------------------------------------- prompts

func prompts() -> Array:
	match phase:
		Phase.RETRIEVE:
			var p := [["reel", "Reel"], ["rod", "Twitch"], ["cancel", "Reel in"]]
			if lure.uses_bobber:
				p = [["reel", "Reel"], ["cancel", "Reel in"]]
			if ice:
				p = [["reel", "Raise"], ["drag_down", "Lower"]]
				if not lure.uses_bobber:
					p.append(["rod", "Jig"])
			return p
		Phase.BITE:
			if lure.hook == "circle":
				return [["reel", "Set hook"]]
			return [["hookset", "Set hook"]]
		Phase.SNAGGED:
			return [["rod", "Pop free"], ["cancel", "Cut line"]]
		Phase.FIGHT:
			return [["reel", "Reel"], ["drag_down", "Drag -"], ["drag_up", "Drag +"], ["rod_hold", "Hold rod"]]
	return []


## Show every prompt, not just the ones you don't know yet?
func prompts_all() -> bool:
	return ice and phase == Phase.RETRIEVE or phase in [Phase.BITE, Phase.SNAGGED]


## Line off the reel: out to the fish while fighting, else out to the lure.
func line_out_m() -> float:
	if phase == Phase.FIGHT and fight:
		return fight.distance_m
	var p := bobber_pos if lure and lure.uses_bobber else lure_pos
	var dx := absf(p.x - angler_x) / hppm
	var dy := maxf(0.0, lure_pos.y - SURF_Y) / vppm
	return sqrt(dx * dx + dy * dy) + 1.5


# ---------------------------------------------------------------- drawing

const C_SKY_TOP := Color("9cc8de")
const C_SKY_LOW := Color("d6e8df")
const C_WATER_TOP := Color("3f8fb5")
const C_WATER_DEEP := Color("12304a")
const C_BOTTOM := Color("6b5a3e")
const C_BOTTOM_EDGE := Color("8c7752")
const C_LAND := Color("4f8a3c")
const C_LAND_DIRT := Color("6b4a30")
const C_WEED := Color("3f7d3a")
const C_WEED2 := Color("5aa04c")
const C_ROCK := Color("7d7d78")
const C_WOOD := Color("5a3a20")
const C_LINE := Color(1, 1, 1, 0.55)


func _draw() -> void:
	if samples.is_empty() or render_3d:
		return
	# sky and far shore
	for i in int(SURF_Y / 6.0) + 1:
		var k := float(i * 6) / SURF_Y
		draw_rect(Rect2(0, i * 6, world_w, 6), C_SKY_TOP.lerp(C_SKY_LOW, k))
	for i in int(world_w / 16.0) + 1:
		var x := i * 16.0
		var h := 10.0 + absf(sin(i * 1.7)) * 8.0
		draw_rect(Rect2(x, SURF_Y - h, 16, h), Color("2f5a2a"))
		draw_circle(Vector2(x + 8, SURF_Y - h), 8.0, Color("2f6b2c"))
	# water column, darker with depth
	for i in int((H - SURF_Y) / 4.0) + 1:
		var y := SURF_Y + i * 4.0
		var k := clampf((y - SURF_Y) / (8.0 * vppm), 0.0, 1.0)
		draw_rect(Rect2(0, y, world_w, 4), map_data.water_shallow.lightened(0.15).lerp(map_data.water_deep.darkened(0.2), k))
	# light shafts
	if WorldClock.daylight() > 0.5:
		for i in 5:
			var x0 := cam_x + fmod(i * 110.0 + _t * 4.0, W + 80.0) - 40.0
			var pts := PackedVector2Array([Vector2(x0, SURF_Y), Vector2(x0 + 14, SURF_Y), Vector2(x0 + 54, H), Vector2(x0 + 30, H)])
			draw_colored_polygon(pts, Color(1, 1, 1, 0.04))
	# surface line
	draw_line(Vector2(0, SURF_Y), Vector2(world_w, SURF_Y), Color(0.85, 0.95, 1.0, 0.8), 1.0)
	# bottom
	var poly := PackedVector2Array()
	var step := 4.0
	var x := 0.0
	while x <= world_w:
		poly.append(Vector2(x, bottom_y(x)))
		x += step
	var edge := poly.duplicate()
	poly.append(Vector2(world_w, H))
	poly.append(Vector2(0, H))
	draw_colored_polygon(poly, C_BOTTOM)
	draw_polyline(edge, C_BOTTOM_EDGE, 2.0)
	# land above the surface where depth is zero (shore side)
	x = 0.0
	while x <= world_w:
		if depth_at_x(x) <= 0.05:
			draw_rect(Rect2(x, SURF_Y - 6, step, H), C_LAND_DIRT)
			draw_rect(Rect2(x, SURF_Y - 8, step, 3), C_LAND)
		x += step
	_draw_cover()
	_draw_angler()


func _draw_cover() -> void:
	_draw_junk()
	var x := 0.0
	var i := 0
	while x <= world_w:
		var cv := cover_at_x(x)
		var by := bottom_y(x)
		var sway := sin(_t * 1.5 + i * 0.7) * 2.0
		match cv:
			"weeds":
				var top := SURF_Y + 6.0 + absf(sin(i * 2.3)) * 10.0
				draw_line(Vector2(x, by), Vector2(x + sway, top), C_WEED if i % 2 else C_WEED2, 2.0)
				draw_line(Vector2(x + 2, by), Vector2(x + 3 + sway * 0.7, lerpf(by, top, 0.6)), C_WEED2, 1.0)
			"lily":
				if i % 3 == 0:
					draw_line(Vector2(x, by), Vector2(x + sway * 0.5, SURF_Y), C_WEED, 1.0)
					draw_rect(Rect2(x - 5, SURF_Y - 1, 10, 2), Color("4c9a3f"))
			"rock":
				if i % 2 == 0:
					var r := 4.0 + absf(sin(i * 3.1)) * 5.0
					draw_circle(Vector2(x, by - r * 0.5), r, C_ROCK)
					draw_circle(Vector2(x - 1, by - r * 0.8), r * 0.4, Color("9a9a94"))
			"wood":
				if i % 5 == 0:
					var top := maxf(SURF_Y + 4.0, by - 1.6 * vppm)
					draw_line(Vector2(x - 10, by), Vector2(x + 14, top), C_WOOD, 3.0)
					draw_line(Vector2(x + 2, lerpf(by, top, 0.5)), Vector2(x - 6, lerpf(by, top, 0.9)), C_WOOD, 1.0)
					draw_line(Vector2(x + 8, lerpf(by, top, 0.7)), Vector2(x + 16, lerpf(by, top, 0.95) + 4), C_WOOD, 1.0)
			"jeep":   # the rusted jeep on the bottom (Bampy's lair): a body on its wheels
				var jh := 0.75 * vppm
				draw_rect(Rect2(x, by - jh, 4.0, jh * (0.75 if i % 9 < 5 else 1.0)), Color("6b3a1f") if i % 3 else Color("4f2c18"))
				if i % 9 == 2:
					draw_circle(Vector2(x, by - 0.18 * vppm), 0.2 * vppm, Color("1c1a18"))
			"dock":
				draw_rect(Rect2(x, SURF_Y - 5, step_or(4.0), 3), Color("a8743f"))
				if i % 6 == 0:
					draw_rect(Rect2(x, SURF_Y - 5, 3, by - SURF_Y + 5), Color("6b4225"))
		x += 4.0
		i += 1


func _draw_junk() -> void:
	for j in junk:
		var x := float(j.x)
		var by := bottom_y(x) if j != snag_junk else lure_pos.y + 4.0
		match String(j.kind):
			"tire":
				draw_arc(Vector2(x, by - 5), 5.0, 0, TAU, 12, Color("1c1c1a"), 3.0)
			"cart":
				draw_rect(Rect2(x - 8, by - 9, 16, 8), Color("7a7a74"), false, 1.5)
			"bucket":
				draw_rect(Rect2(x - 4, by - 7, 8, 7), Color("c8c6be"))
			"boot":
				draw_rect(Rect2(x - 3, by - 7, 3, 7), Color("2a2e24"))
				draw_rect(Rect2(x - 3, by - 3, 7, 3), Color("2a2e24"))
			"board":
				draw_line(Vector2(x - 10, by - 1), Vector2(x + 10, by - 2), Color("6b5a44"), 2.0)
			_:
				draw_rect(Rect2(x - 3, by - 2, 6, 2), Color("4a7040"))


func step_or(v: float) -> float:
	return v


func _draw_angler() -> void:
	var base := Vector2(angler_x, SURF_Y)
	if in_boat:
		var hull := PackedVector2Array([base + Vector2(-26, -4), base + Vector2(26, -4), base + Vector2(20, 4), base + Vector2(-20, 4)])
		draw_colored_polygon(hull, Color("7f8f7a"))
		draw_rect(Rect2(base + Vector2(-26, -5), Vector2(52, 2)), Color("5d6b59"))
		base.y -= 4
	elif on_dock:
		draw_rect(Rect2(base.x - 30, SURF_Y - 6, 60, 4), Color("a8743f"))
		draw_rect(Rect2(base.x - 24, SURF_Y - 6, 3, 40), Color("6b4225"))
		draw_rect(Rect2(base.x + 20, SURF_Y - 6, 3, 40), Color("6b4225"))
		base.y -= 6
	else:
		base.y = SURF_Y - 8
	# little angler figure
	draw_rect(Rect2(base + Vector2(-3, -10), Vector2(6, 8)), Color("3d6b8f"))
	draw_rect(Rect2(base + Vector2(-2, -15), Vector2(5, 5)), Color("e8b98f"))
	draw_rect(Rect2(base + Vector2(-3, -17), Vector2(7, 3)), Color("c94f3a"))
	draw_rect(Rect2(base + Vector2(-3, -2), Vector2(2, 3)), Color("4a4038"))
	draw_rect(Rect2(base + Vector2(1, -2), Vector2(2, 3)), Color("4a4038"))
	var bend := 0.0
	if fight:
		bend = fight.tension_frac() * 10.0
	var tip := rod_tip() + Vector2(dir * -bend * 0.4, bend)
	var hand := base + Vector2(dir * 2.0, -8)
	draw_line(hand, hand.lerp(tip, 0.5) + Vector2(0, bend * 0.3), Color("2a2420"), 1.0)
	draw_line(hand.lerp(tip, 0.5) + Vector2(0, bend * 0.3), tip, Color("2a2420"), 1.0)


## Where the line leaves the rod.
func _line_tip() -> Vector2:
	var tip := rod_tip()
	if render_3d and rod_tip_3d.is_finite():
		return tip   # (the 3D rod bends itself)
	if fight:
		var bend := fight.tension_frac() * 10.0
		tip += Vector2(dir * -bend * 0.4, bend)
	return tip


func _draw_front() -> void:
	if samples.is_empty():
		return
	var tip := _line_tip()
	var tint := WorldClock.tint()
	if render_3d:
		_draw_blank(tint)
	if lure.uses_bobber:
		var b := bobber_draw_pos()
		var axis := bobber_axis()
		_draw_line_out(tip, b + axis * BOBBER_TOP)
		var below := b - axis * BOBBER_BASE
		if ice and phase == Phase.FIGHT:
			_draw_line_out(below, bait_pos)
		elif (bait_pos - below).dot(bait_pos - b) > 0.0:
			front.draw_line(below, bait_pos, C_LINE if phase == Phase.FIGHT else Color(1, 1, 1, 0.35), 1.0)
		if not render_3d:
			_draw_bobber_and_bait(b, tint)
	else:
		_draw_line_out(tip, lure_tie if render_3d and lure_tie.is_finite() else lure_pos)
		if not (fight and hooked) and not render_3d:
			_draw_lure(lure_pos, tint)
	_draw_front_effects()


func _draw_blank(tint: Color) -> void:
	# A rod, not a wedge: a slim taper with a light edge along it, the thread wraps and
	# steel guide rings where the 3D rod has them, and the tip top. (Widths in canvas px,
	# x5 on a 2K screen.)
	var n := rod_line.size()
	if n < 2:
		return
	var col := rod_color * tint
	for i in n - 1:
		var w := lerpf(1.15, 0.5, float(i) / (n - 1))
		front.draw_line(rod_line[i], rod_line[i + 1], Color(0.05, 0.04, 0.03, 0.35), w + 0.5)
	for i in n - 1:
		var w := lerpf(1.15, 0.5, float(i) / (n - 1))
		front.draw_line(rod_line[i], rod_line[i + 1], col, w)
	for i in n - 1:   # the shine along the top of the blank
		var d := (rod_line[i + 1] - rod_line[i]).normalized()
		var up := Vector2(d.y, -d.x) * (0.25 * lerpf(1.0, 0.4, float(i) / (n - 1)))
		if up.y > 0.0:
			up = -up
		front.draw_line(rod_line[i] + up, rod_line[i + 1] + up, col.lightened(0.45), 0.35)
	var steel := Color(0.78, 0.78, 0.76) * tint
	for g in rod_guides:
		front.draw_circle(g, 0.62, Color(0.1, 0.1, 0.1, 0.5) * tint, false, 0.35)
		front.draw_circle(g, 0.55, steel, false, 0.3)
	for wr in rod_wraps:
		var i := _nearest_seg(wr)
		var d := (rod_line[i + 1] - rod_line[i]).normalized()
		front.draw_line(wr - d * 0.6, wr + d * 0.6, rod_wrap * tint, 1.3)
	front.draw_circle(rod_line[n - 1], 0.45, steel, false, 0.3)


func _nearest_seg(p: Vector2) -> int:
	var best := 0
	var bd := INF
	for i in rod_line.size() - 1:
		var q := Geometry2D.get_closest_point_to_segment(p, rod_line[i], rod_line[i + 1])
		var dd := q.distance_squared_to(p)
		if dd < bd:
			bd = dd
			best = i
	return best


## The line from the rod tip: straight, or bellied while it's flying out or settling.
func _draw_line_out(a: Vector2, b: Vector2) -> void:
	if ice and b.y > SURF_Y + 2.0:   # down through the hole, then off to wherever it is
		front.draw_polyline(PackedVector2Array([a, Vector2(hole_x, SURF_Y - 3.0), Vector2(hole_x, minf(b.y, SURF_Y + ICE_UNDER)), b]), C_LINE, 1.0)
		return
	if absf(_line_sag) < 0.4:
		front.draw_line(a, b, C_LINE, 1.0)
		return
	var pts := PackedVector2Array()
	for i in 17:
		var t := i / 16.0
		var p := a.lerp(b, t)
		p.y = minf(p.y - _line_sag * 4.0 * t * (1.0 - t) * lerpf(0.7, 1.3, t), maxf(a.y, b.y))
		pts.append(p)
	front.draw_polyline(pts, C_LINE, 1.0)


func _draw_bobber_and_bait(b: Vector2, tint: Color) -> void:
	var red := Color("d81e14") * tint
	front.draw_set_transform(b, bobber_axis().angle() + PI / 2.0)
	front.draw_rect(Rect2(-1, -5, 2, 2), red)
	front.draw_rect(Rect2(-2, -3, 4, 1), Color("f2f2f2") * tint)
	front.draw_rect(Rect2(-3, -2, 6, 2), Color("f2f2f2") * tint)
	front.draw_rect(Rect2(-3, 0, 6, 2), red)
	front.draw_rect(Rect2(-2, 2, 4, 1), red)
	front.draw_set_transform(Vector2.ZERO)
	if phase != Phase.FIGHT:
		_draw_bait(bait_pos, tint)


func _draw_front_effects() -> void:
	for s in _splashes:
		var k: float = s.age / 0.8
		front.draw_arc(s.pos, 2.0 + k * 10.0, PI, TAU, 10, Color(1, 1, 1, 0.8 * (1.0 - k)), 1.0)
	if WorldClock.weather == &"rain" and not in_shack:
		for i in 50:
			var rx := cam_x + fmod(i * 37.0 + _t * 40.0, W)
			var ry := fmod(i * 53.0 + _t * 220.0, SURF_Y)
			front.draw_line(Vector2(rx, ry), Vector2(rx - 1, ry + 4), Color(0.8, 0.9, 1.0, 0.5), 1.0)


func _draw_lure(p: Vector2, tint: Color) -> void:
	var a := lure.color_a * tint
	var b := lure.color_b * tint
	var face := -dir
	match lure.action:
		"flutter":   # spinnerbait: skirt + blade on an arm
			front.draw_rect(Rect2(p + Vector2(-3, -1), Vector2(6, 3)), a)
			var blade := p + Vector2(face * 2.0, -5.0 + sin(_t * 30.0))
			front.draw_line(p, blade, b, 1.0)
			front.draw_rect(Rect2(blade - Vector2(1, 1), Vector2(3, 2)), b)
		"wobble":    # crankbait with a bill
			front.draw_rect(Rect2(p + Vector2(-4, -2), Vector2(8, 4)), a)
			front.draw_rect(Rect2(p + Vector2(face * 4.0 - 1.0, 0), Vector2(2, 2)), b)
		"drag":      # worm
			var body := PackedVector2Array()
			for k in 12:
				body.append(p + Vector2(dir * k, sin(_t * 6.0 - k * 0.6) * 0.12 * k))
			front.draw_polyline(body, a, 1.6)
		"hop":       # jig
			front.draw_rect(Rect2(p + Vector2(-1, -1), Vector2(3, 3)), b)
			front.draw_rect(Rect2(p + Vector2(dir * 2.0 - 1.0, -1), Vector2(4, 3)), a)
		"walk":      # popper
			front.draw_rect(Rect2(p + Vector2(-4, -3), Vector2(8, 4)), a)
			front.draw_rect(Rect2(p + Vector2(face * 4.0 - 1.0, -3), Vector2(2, 4)), b)
		_:           # inline spinner
			front.draw_rect(Rect2(p + Vector2(-2, -1), Vector2(5, 2)), b)
			front.draw_rect(Rect2(p + Vector2(face * 3.0 - 1.0, -2 + sin(_t * 25.0)), Vector2(2, 3)), a)


func _draw_bait(p: Vector2, tint: Color) -> void:
	var a := lure.color_a * tint
	if lure.prey == "bread":   # a pinched ball of bread
		front.draw_rect(Rect2(p + Vector2(-1.5, -1), Vector2(3, 3)), a)
		return
	if lure.swims:
		var c := a if bait_alive else a.darkened(0.4)
		front.draw_rect(Rect2(p + Vector2(-3, -1), Vector2(6, 3)), c)
		front.draw_rect(Rect2(p + Vector2(3 if sin(_t * 1.6) > 0 else -5, -1), Vector2(2, 3)), lure.color_b * tint)
	else:
		var body := PackedVector2Array()
		for k in 12:
			body.append(p + Vector2(sin(_t * 4.0 - k * 0.6) * 0.2 * k, k * 0.9))
		front.draw_polyline(body, a, 1.6)


func _draw_overlay() -> void:
	var font := UiTheme.hud_font()
	for tp in _taps:
		var k: float = tp.age / 0.9
		var pos: Vector2 = tp.pos + Vector2(-20 - cam_x, -10 - k * 10 - cam_y)
		overlay.draw_string(font, pos + Vector2(1, 1), tp.text, HORIZONTAL_ALIGNMENT_CENTER, 40, 8, Color(0, 0, 0, 1.0 - k))
		overlay.draw_string(font, pos, tp.text, HORIZONTAL_ALIGNMENT_CENTER, 40, 8, Color(1, 0.95, 0.6, 1.0 - k))
	# depth of the lure (on-screen scale is enough without a depth finder)
	# (only when the bottom under the lure is off the bottom of the screen: otherwise you
	# can see the depth for yourself)
	if phase == Phase.RETRIEVE and not lure.uses_bobber and (cam_y > 1.0 or bottom_y(lure_pos.x) > H - 2.0):
		var d := (lure_pos.y - SURF_Y) / vppm
		Gauges.ink(overlay, Vector2(W - 186, H - 6), "Lure %.1f m" % d, 8, Color(Gauges.INK, 0.8), false, HORIZONTAL_ALIGNMENT_RIGHT, 88)
	if lure.uses_bobber and phase == Phase.RETRIEVE:
		var state := "lively" if bait_alive and bait_life > lure.bait_stamina * 0.4 else ("tired" if bait_alive else "dead")
		if not lure.swims:
			state = "on"
		Gauges.ink(overlay, Vector2(W - 234, H - 6), "Bait %s  •  bobber %.1f m" % [state, minf(ice_len, depth_at_x(hole_x)) if ice else GameState.bobber_depth_m], 8, Color(Gauges.INK, 0.8), false, HORIZONTAL_ALIGNMENT_RIGHT, 136)
	# the fight is read off the reel, bottom right: the line left on its spool is the
	# distance, its knob the drag; the ring round it is line tension, the tick is where
	# the drag slips
	var rc := REEL_C
	if phase == Phase.SNAGGED:
		Gauges.tension_ring(overlay, rc, 40.0, snag_tension, 1.0, 1.0)
	if phase == Phase.FIGHT and fight:
		Gauges.tension_ring(overlay, rc, 40.0, fight.tension_frac(), clampf(fight.drag_frac, 0.0, 1.0), 0.85)
	if (phase == Phase.FIGHT and fight) or (phase == Phase.RETRIEVE and _drag_shown > 0.0):
		var dcol := Gauges.INK if GameState.drag <= 1.0 else Color("e07a5a")
		Gauges.ink(overlay, rc + Vector2(-40, 47), "Drag %d%%" % int(round(GameState.drag * 100.0)), 8, dcol, true, HORIZONTAL_ALIGNMENT_CENTER, 80)
	if phase == Phase.FIGHT and fight:
		if fight.slipping:
			Gauges.ink(overlay, rc + Vector2(-110, -36), "zzz drag slipping", 8, Color("e9dfb0"), false, HORIZONTAL_ALIGNMENT_RIGHT, 60)
		_draw_rod_dial(Vector2(W - 128, H - 30))
		if fight.is_jumping() and fight.jump_window > 0.0 and not fight.jump_saved:
			var txt := "LOWER THE ROD!  [%s]" % GameInput.name_of("rod_low")
			Gauges.ink(overlay, Vector2(140, 104), txt, 12, Color("f0d98a"), true, HORIZONTAL_ALIGNMENT_CENTER, 200)
	if phase == Phase.BITE:
		var pulse := 0.6 + 0.4 * sin(_t * 20.0)
		overlay.draw_string(font, bait_point() + Vector2(-20 - cam_x, -16 - cam_y), "!", HORIZONTAL_ALIGNMENT_CENTER, 40, 16, Color(1, 0.9, 0.3, pulse))


## The rod in the fight, read at a glance: the line is the rod (water side is the
## fish's side, straight up is high, past it is swept back), the small blue arrow
## is the way the fish is swimming. The rod glows green while it pulls against
## the fish (tiring it) and amber while it's lowered to ease off.
func _draw_rod_dial(c: Vector2) -> void:
	var r := 20.0
	var font := UiTheme.hud_font()
	# the quarter-and-a-bit it can sweep through: low over the water to back over the shoulder
	var pts := PackedVector2Array()
	for i in 17:
		var a := deg_to_rad(lerpf(-15.0, 125.0, i / 16.0))
		pts.append(c + Vector2(cos(a) * dir, -sin(a)) * r)
	overlay.draw_polyline(pts, Color(0, 0, 0, 0.55), 4.0)
	overlay.draw_polyline(pts, Color(Gauges.INK, 0.35), 1.0)
	overlay.draw_line(c + Vector2(-dir * 4.0, 0), c + Vector2(dir * (r + 4.0), 0), Color(0.55, 0.75, 0.9, 0.35), 1.0)   # the water line
	var ang := rod_dial_angle(fight.rod)
	var tip := c + Vector2(cos(ang) * dir, -sin(ang)) * (r + 3.0)
	var col := Color("e9dfb0")
	if fight.pressure > 0.3:
		col = Color("6fd08c").lerp(Color("b8f5c4"), 0.5 + 0.5 * sin(_t * 10.0))
	elif fight.ease > 0.3:
		col = Color("f2c14e")
	overlay.draw_line(c, tip, Color(0, 0, 0, 0.7), 4.0)
	overlay.draw_line(c, tip, col, 2.0)
	overlay.draw_circle(c, 2.5, Color(0.2, 0.15, 0.1))
	# the fish's heading
	var h := Vector2(fight.heading.x * dir, -fight.heading.y).normalized()
	var a0 := c + h * 6.0
	var a1 := c + h * 15.0
	overlay.draw_line(a0, a1, Color("8fc8ee"), 1.5)
	var side := h.orthogonal() * 3.0
	overlay.draw_colored_polygon(PackedVector2Array([a1 + h * 3.0, a1 + side, a1 - side]), Color("8fc8ee"))
	overlay.draw_string(font, c + Vector2(-20 - dir * 14.0, 16), "Rod", HORIZONTAL_ALIGNMENT_CENTER, 40, 8, Color(Gauges.INK, 0.8))


## The rod's angle up from the water (radians, toward the fish) for a rod held at `rod`
## (FightLogic terms). The angler pose uses the same mapping.
static func rod_dial_angle(rod: Vector2) -> float:
	var deg := 48.0 + rod.y * (34.0 if rod.y > 0.0 else 52.0) + rod.x * (45.0 if rod.x > 0.0 else 34.0)
	return deg_to_rad(clampf(deg, -15.0, 125.0))


func _draw_bar(r: Rect2, frac: float, mark: float, red_from: float, label: String) -> void:
	var font := UiTheme.hud_font()
	overlay.draw_rect(r.grow(1), Color(0, 0, 0, 0.75))
	overlay.draw_rect(Rect2(r.position + Vector2(r.size.x * red_from, 0), Vector2(r.size.x * (1.0 - red_from), r.size.y)), Color(0.5, 0.12, 0.1))
	overlay.draw_rect(Rect2(r.position + Vector2(r.size.x * 0.25, 0), Vector2(r.size.x * (red_from - 0.25), r.size.y)), Color(0.12, 0.3, 0.16))
	var f := clampf(frac, 0.0, 1.0)
	var col := Color("6fd08c") if f < 0.6 else (Color("f2c14e") if f < red_from else Color("e2553f"))
	if f < 0.08:
		col = Color("8aa0b4")   # slack
	overlay.draw_rect(Rect2(r.position, Vector2(r.size.x * f, r.size.y)), col)
	var mx := r.position.x + r.size.x * mark
	overlay.draw_line(Vector2(mx, r.position.y - 2), Vector2(mx, r.end.y + 2), Color(1, 1, 1), 1.0)
	overlay.draw_string(font, Vector2(r.position.x - 44, r.end.y), label, HORIZONTAL_ALIGNMENT_RIGHT, 40, 8, Color(1, 1, 1, 0.8))
