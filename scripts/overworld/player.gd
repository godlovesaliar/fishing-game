class_name Player
extends Node2D
## The angler in the overworld: walks, boards the boat, aims and casts.

signal cast_landed(origin: Vector2, landing: Vector2, in_boat: bool)
signal toast(text: String)
signal shop_requested

enum State { WALK, BOAT, AIM, FLIGHT, DRIVE }

const JOG_MULT := 2.08          # jogging speed over walking
const JOG_DRAIN := 3.0          # and how many times the energy it burns
const JOG_MIN_ENERGY := 5.0     # too worn out to jog below this
const WALK_SPEED := 26.0   # px/s: a brisk walk at full stick (30 was too quick to look like walking)
const POWER_SPEED := 0.94   # (15% slower than 1.1: easier to stop where you want)
const MIN_CAST := 28.0

var map: LakeMap
var boat: Boat
var state: State = State.WALK
var locked := false
var in_boat := false
var facing := Vector2.DOWN
var aim_dir := Vector2.UP
var power := 0.0
var _power_dir := 1.0
var _anim_t := 0.0
var _flight_t := 0.0
var _flight_from := Vector2.ZERO
var _flight_to := Vector2.ZERO
var sprite: Sprite2D
## Optional: returns the mouse aim point in map pixels (the 3D view sets this).
var aim_target: Callable
## Optional: returns true once the 3D angler's rod has swung through to the release
## point. The lure and line wait for it, so they leave the rod tip on time.
var release_gate: Callable
## Longest the lure waits for the swing (a stuck animation never blocks the cast).
const RELEASE_WAIT_MAX := 1.0
var _release_wait := 0.0
var busy_t := 0.0
## The nearest thing to do in the world on foot (picking up, chopping, dumping junk):
## returns {label, ...} or {}; `world_do` does it. Set by main (HomeBase).
var world_action: Callable
var wave_dir := Vector2.ZERO    # toward the angler you're waving off, while busy_t lasts
## Things to do that come before boarding a boat beside you: loading the barrel into the
## canoe, waving off an angler who's after your spot.
const FIRST_KINDS := ["barrel_canoe", "angler_wave"]
var world_do: Callable
## The same from the boat (marking a rock on Long Pond's chart), ahead of stepping ashore.
var boat_action: Callable
## Walking up to something on your own (to chop a tree, pick a thing up): the spot to
## stop on (map px) and what to do on arrival. Any stick input takes back control.
var _approach := Vector2.INF
var _approach_done: Callable
var _approach_t := 0.0
## Placing something (main.gd's ghost): walk about, but Cross and Square don't cast or interact.
var placing := false
var jogging := false
var _cast_armed := false
var _still_pull := 0.0      # how long R2 has been held standing still with the rod stowed
const PULL_HINT := 0.4
## The frame Circle called off a cast, so the same press doesn't also open the journal.
var cancelled_frame := -1
## The rod slung on the back (Square on foot, with nothing else to do there) or in
## hand. R2 goes by it: with the rod out it casts and reels, stowed it sprints on foot and
## is the throttle in a boat. Square takes it out or stows it, and L2 does on foot whatever
## is nearby. (A mouse or keyboard cast takes it out by itself.) Getting in or out of a
## boat stows it. The 3D angler follows this.
var rod_stowed := true
## Chopping (a tree, the culvert jam) needs Square held: a tap there stows the rod as
## anywhere else, and holding HOLD_TO_CHOP seconds starts the swing. main.gd stops the
## chop if Square is let go before the tree comes down.
const HOLD_TO_CHOP := 0.3
## All the digging is held, on foot as in the boat, and so are getting into a boat (as
## stepping ashore is) and the trailer's hitch.
const HOLD_KINDS := ["ice_drill", "tree", "culvert", "dam_tree", "dam_log", "barrel_dig", "stump", "plant_dig", "shell_dig", "board", "trailer"]
## Carrying something heavy (a portage with the canoe, or pushing the hand cart):
## slow going, no jogging, no casting. Square sets it down (or puts the canoe in the water).
const CARRY_MULT := 0.6
var carrying := ""
## Pushing story mode's hand cart: carrying is "cart" (empty), "barrel", "cart_part" or
## "logs". A tap of Square does what's there (load the barrel, take a log), holding sets
## the load down or parks the cart: main's cart_square(hold). Cross puts it in the truck.
const CART_KINDS := ["cart", "barrel", "cart_part", "logs"]
var cart_square: Callable
var set_down_barrel: Callable   # (old hook, unused now: cart_square does it)
## Moving heavy things is Cross, held, and Square never does it: the canoe up onto your
## shoulders or into the truck, the boat off or onto its trailer, the cart, barrel and
## canoe out of the bed. `haul_action` says what there is to move here ({what, label} or
## {}) and `haul_do` moves it (set by main).
var haul_action: Callable
var haul_do: Callable
const HOLD_TO_HAUL := 0.5
var _haul_t := -1.0
## Story mode's truck, once it runs and is on this lake (set by main), and whether you're
## at the wheel. Square gets out (braking to a stop first if it's rolling).
var truck: Truck
var driving := false
var _getting_out := false
var _hold_t := -1.0
var _hold_target := {}

## Sitting on the log by the fire (main's "rest"): where the seat is (map tiles) and
## which way it faces. The angler's `position` stays in front of it; IsoWorld sits the
## model down. Energy comes back while you sit (Camp.rest). Walking off or Circle gets up;
## Square cooks at the fire, R3 changes what the hands are doing (main._resting_buttons).
var resting := false
var rest_seat := Vector2.ZERO
var rest_ring := Vector2i(-1, -1)
var rest_t := 0.0        # seconds sat so far

const FLIGHT_TIME := 0.55
## With a side view that shows the lure coming down (cut_to_side), the overhead view only
## follows it this long.
const FLIGHT_CUT := 0.2
var cut_to_side := false


func _ready() -> void:
	sprite = Sprite2D.new()
	sprite.texture = load("res://assets/art/player.png")
	sprite.hframes = 2
	sprite.vframes = 4
	sprite.offset = Vector2(0, -6)
	add_child(sprite)
	z_index = 2


func _physics_process(dt: float) -> void:
	if resting and (busy_t > 0.0 or placing or state != State.WALK or carrying != ""):
		stand_up()   # (sleeping, digging, putting something up...)
	if locked or busy_t > 0.0:
		_cast_armed = false
		_hold_t = -1.0
		_haul_t = -1.0
	elif not Input.is_action_pressed("cast"):
		_cast_armed = true   # a cast needs a fresh press after any menu or chore
	if locked:
		if in_boat:
			boat.coast(dt)
			position = boat.position
		elif driving:
			truck.coast(dt)
			position = truck.position
		return
	if state != State.BOAT and state != State.DRIVE:
		PadFX.boat_feedback(0.0, 0.0, false)
	if busy_t > 0.0:   # busy with a chore (digging, the seine, a trap)
		busy_t -= dt
		if in_boat:   # (waving at someone from the boat: it drifts on)
			boat.coast(dt)
			position = boat.position
		return
	match state:
		State.WALK:
			if _approach != Vector2.INF:
				_walk_to(dt)
				return
			if resting:
				_rest(dt)
				return
			_walk(dt)
			if carrying == "canoe":   # (up on your shoulders: it goes where you go)
				boat.position = position
				boat.heading = facing.angle()
			if _hold_t >= 0.0:
				_hold_tick(dt)
			elif placing:
				_haul_t = -1.0
			elif _haul_t >= 0.0:
				_haul_tick(dt)
			elif Input.is_action_just_pressed("haul") and not haul_target().is_empty():
				_haul_t = 0.0
			elif GameInput.cast_pressed(not rod_out()) and _cast_armed:
				_start_aim()
			elif Input.is_action_just_pressed("interact"):
				_interact()
		State.BOAT:
			if rod_out():   # hands full: the boat drifts to a stop
				boat.coast(dt)
				PadFX.boat_feedback(0.0, 0.0, false)
				if (Input.is_action_just_pressed("reverse") and not can_swap_rod()) or (not GameInput.using_pad \
						and (Input.is_action_just_pressed("move_up") or Input.is_action_just_pressed("move_down"))):
					toast.emit("Stow rod first")
			else:
				var bi := GameInput.boat_input()
				boat.drive_tank(dt, Vector2(bi.x, -bi.y))
				PadFX.boat_feedback(bi.y, absf(boat.speed) / boat.max_speed, boat.motor)
				if bi.length() > 0.2:
					Camp.drain(Camp.DRAIN_BOAT * dt)
				_face(Vector2.from_angle(boat.heading))
			position = boat.position
			if _hold_t >= 0.0:
				_boat_hold_tick(dt)
			elif GameInput.cast_pressed(not rod_out()) and _cast_armed:
				_start_aim()
			elif Input.is_action_just_pressed("interact"):
				if boat_hold_label() == "":
					toggle_rod()
				else:
					_hold_t = 0.0   # a tap is still the rod, holding does what's there
		State.DRIVE:
			_drive_truck(dt)
		State.AIM:
			if in_boat:
				boat.coast(dt)
				position = boat.position
			_aim(dt)
		State.FLIGHT:
			if in_boat:
				boat.coast(dt)
			_flight(dt)
	queue_redraw()


func _drive_truck(dt: float) -> void:
	var bi := GameInput.boat_input()
	if _getting_out:
		truck.brake(dt)
		if absf(truck.speed) < 2.0:
			if get_out():
				Sfx.play("truck_door_01", 0.6)
				return   # (out the door: don't put you back in the seat below)
	else:
		truck.drive(dt, bi.y, bi.x)
		if Input.is_action_just_pressed("interact"):
			_getting_out = true
	PadFX.boat_feedback(bi.y if not _getting_out else 0.0, absf(truck.speed) / Truck.MAX_SPEED, true)
	position = truck.position
	_face(Vector2.from_angle(truck.heading))


## Down on the log at `seat` (map tiles), facing `face`, by the fire ring on tile `ring`.
func sit_down(seat: Vector2, face: Vector2, ring: Vector2i) -> void:
	resting = true
	rest_t = 0.0
	rest_seat = seat
	rest_ring = ring
	facing = face
	rod_stowed = true
	_hold_t = -1.0


func stand_up() -> void:
	resting = false
	_cast_armed = false


func _rest(dt: float) -> void:
	Camp.rest(dt, HomeBase.fire_lit() and HomeBase.fire_tile == rest_ring)
	rest_t += dt
	if GameInput.move_vector().length() > 0.5:
		stand_up()


## Into the driver's seat (main checks you're beside the truck and on foot).
func get_in() -> void:
	if truck == null:
		return
	driving = true
	_getting_out = false
	state = State.DRIVE
	rod_stowed = true
	position = truck.position
	truck.steer = 0.0


## Out the driver's door, the truck parked where it stopped.
## `force`: out whatever (the truck's going away): beside it even with no clear ground.
func get_out(force := false) -> bool:
	if truck == null or not driving:
		return false
	var door := truck.door_spot()
	if door == Vector2.INF and force:
		door = truck.position + Vector2.from_angle(truck.heading).orthogonal() * (Truck.HALF_W + 8.0)
	if door == Vector2.INF:
		_getting_out = false
		toast.emit("No room to get out here")
		return false
	truck.speed = 0.0
	driving = false
	_getting_out = false
	_cast_armed = false   # (still on the gas: that's not a cast)
	state = State.WALK
	position = door
	_face(position - truck.position)   # (away from the truck)
	return true


## Sprint: Shift any time, or R2 while the rod is stowed.
func _sprinting() -> bool:
	return Input.is_action_pressed("jog") or (not rod_out() and GameInput.trigger_held())


## Pulling R2 on the spot with the rod stowed looks like trying to cast: say how to get it out.
func _pull_hint(dt: float, still: bool) -> void:
	if not still or rod_out() or not GameInput.trigger_held() or carrying != "" or placing or not GameState.has_rod():
		_still_pull = 0.0
		return
	var before := _still_pull
	_still_pull += dt
	if before < PULL_HINT and _still_pull >= PULL_HINT:
		toast.emit(GameInput.prompt([["swap_rod", "Rod out"]]))


func _walk(dt: float) -> void:
	var v := GameInput.move_vector()
	_pull_hint(dt, v.length() <= 0.1)
	if v.length() > 0.1:
		_face(v)
		var wm := ground_mult()
		if carrying != "":
			wm *= CARRY_MULT
		jogging = carrying == "" and wade_depth() < WADE_JOG and _sprinting() and (Camp.energy > JOG_MIN_ENERGY or not Camp.enabled)
		var step := v.limit_length(1.0) * WALK_SPEED * wm * dt * (JOG_MULT if jogging else 1.0)
		Camp.drain(Camp.DRAIN_WALK * dt / wm * (JOG_DRAIN if jogging else 1.0))   # rough ground is harder going
		if _feet_ok(position + Vector2(step.x, 0)):
			position.x += step.x
		if _feet_ok(position + Vector2(0, step.y)):
			position.y += step.y
		_anim_t += dt * 8.0
	sprite.frame = _dir_row() * 2 + (int(_anim_t) % 2 if v.length() > 0.1 else 0)


## A foot came down (the 3D angler calls this in time with the walk).
func footstep() -> void:
	if state != State.WALK or in_boat or driving:
		return
	Sfx.play_any("step_" + ground_kind(), 0.4 if jogging else 0.25, 0.08)


## What's underfoot, as the step_ sounds name it.
func ground_kind() -> String:
	if wade_depth() > 0.02:
		return "wade"
	var c := map.char_at(LakeMap.to_tile(position))
	var path := map.path_at(position / LakeMap.TILE)
	if c in ["D", "F"] and path != LakeMap.ON_ROAD:
		return "dock"
	if WorldClock.season == 3:
		return "snow"
	if path == LakeMap.ON_ROAD:
		return "road"
	if path >= 0:
		var kind := String(map.lines[path].kind)
		return "gravel" if kind == "gravel" else "road" if kind == "lot" else "grass"
	match c:
		"=", "Z", "U":
			return "road"
		"R":
			return "gravel"
		"s", "K", "@":
			return "sand"
		"M", "C", "m":
			return "mud"
		"T":
			return "leaves"
	return "grass"


## Walks to `to` (map px) and then calls `done`; at once if already there or the way is blocked.
func approach(to: Vector2, done: Callable) -> void:
	if position.distance_to(to) < 1.5 or not _feet_ok(to):
		done.call()
		return
	_approach = to
	_approach_done = done
	_approach_t = 0.0


func cancel_approach() -> void:
	_approach = Vector2.INF


func _walk_to(dt: float) -> void:
	_approach_t += dt
	if GameInput.move_vector().length() > 0.3 or _approach_t > 3.0:
		_approach = Vector2.INF   # the player took over (or it's taking too long): never mind
		return
	var d := _approach - position
	var step := WALK_SPEED * ground_mult() * dt
	if d.length() <= step:
		if _feet_ok(_approach):
			position = _approach
		_approach = Vector2.INF
		_approach_done.call()
		return
	_face(d)
	var p := position + d.normalized() * step
	if not _feet_ok(p):
		_approach = Vector2.INF
		_approach_done.call()
		return
	position = p


func _feet_ok(p: Vector2) -> bool:
	if truck and not driving and truck.blocks(p + Vector2(0, 2), 3.0) and not truck.blocks(position + Vector2(0, 2), 3.0):
		return false   # (the truck's solid; if you're somehow inside it, you can always walk out)
	var limit := CART_WADE if pushing_cart() else Wear.wade_depth()
	for off in FEET:
		if not map.is_walkable_at(p + off) and not _can_wade(p + off, limit):
			# in over your limit already (a save, the waders just off)? You can always head for shallower water
			return map.is_water(LakeMap.to_tile(p)) and map.water_over(position) > 0.0 \
					and _deepest(position) > limit and _deepest(p) < _deepest(position)
	return true


const FEET := [Vector2(-4, 0), Vector2(4, 0), Vector2(-4, 4), Vector2(4, 4)]
const CART_WADE := 0.05      # the hand cart only goes through a puddle
const WADE_JOG := 0.06       # deeper than this and you can't jog

## Shallow enough to wade at `p` (map px)? Anyone can go in past the ankles; waders go
## further (Wear.wade_depth). It goes by the water as drawn, so a bank that looks dry is.
func _can_wade(p: Vector2, limit: float) -> bool:
	return map.is_water(LakeMap.to_tile(p)) and map.water_over(p) <= limit


func _deepest(p: Vector2) -> float:
	var d := 0.0
	for off in FEET:
		d = maxf(d, map.water_over(p + off))
	return d


## Standing out in the water (the fishing view puts your feet on the bottom).
func wading() -> bool:
	return not in_boat and not map.is_walkable_at(position)


## How deep the water is round your legs (tiles of height, as drawn).
func wade_depth() -> float:
	return 0.0 if in_boat else map.water_over(position)


## Too deep to be here without the waders (so they stay on).
func needs_waders() -> bool:
	return not in_boat and _deepest(position) > Wear.WADE_BARE


func ground_mult() -> float:
	var dry := map.walk_mult_at(position)
	return minf(dry, lerpf(1.0, Wear.WADE_MULT, clampf(wade_depth() / Wear.KNEE, 0.0, 1.0)))


func _face(v: Vector2) -> void:
	if v.length() > 0.1:
		facing = v.normalized()


func _dir_row() -> int:
	if absf(facing.x) > absf(facing.y):
		return 1 if facing.x < 0 else 2
	return 3 if facing.y < 0 else 0


func _start_aim() -> void:
	if carrying != "":
		_cast_armed = false
		return
	if not GameState.has_rod():
		toast.emit("No rod")
		_cast_armed = false
		return
	if GameState.lure_count(GameState.equipped_lure) <= 0:
		toast.emit("Your tackle box is empty for that. Open it to pick another lure.")
		return
	if not in_boat and map.on_ice(position):
		_drop_line()
		return
	state = State.AIM
	rod_stowed = false   # casting takes the rod back out
	if in_boat and boat.kind == &"jon":
		Sfx.play("boat_creak_01", 0.35)   # (up off the seat)
	Sfx.play("rod_bail_open_01")
	power = 0.0
	_power_dir = 1.0
	aim_dir = facing


## Out on the ice there's no casting: the line goes straight down the hole you're standing at.
func _drop_line() -> void:
	_cast_armed = false
	var hole := Story.hole_near(position / LakeMap.TILE)
	if hole == Vector2.INF:
		toast.emit("No hole" if GameState.has_gear(&"ice_auger") else "Need an auger")
		return
	rod_stowed = false
	var at := hole * LakeMap.TILE
	_face(at - position)
	Sfx.play("rod_bail_open_01")
	cast_landed.emit(at, at + (Vector2(6, 0) if facing.x >= 0.0 else Vector2(-6, 0)), false)


func _aim(dt: float) -> void:
	var stick := GameInput.move_vector()
	if GameInput.using_pad:
		if stick.length() > 0.3:
			aim_dir = stick.normalized()
	else:
		var mouse: Vector2 = aim_target.call() if aim_target.is_valid() else get_global_mouse_position()
		var m := mouse - position
		if m.length() > 4.0:
			aim_dir = m.normalized()
	_face(aim_dir)
	sprite.frame = _dir_row() * 2
	power += _power_dir * POWER_SPEED * dt
	if power >= 1.0:
		power = 1.0
		_power_dir = -1.0
		PadFX.cast_top()
	elif power <= 0.0:
		power = 0.0
		_power_dir = 1.0
	PadFX.cast_hold(power)
	if GameInput.cast_released():
		_release_cast()
	elif Input.is_action_just_pressed("cancel"):
		cancelled_frame = Engine.get_process_frames()
		PadFX.cast_off()
		state = State.BOAT if in_boat else State.WALK


func cast_distance(p: float) -> float:
	var rod := GameState.rod()
	var lure := GameState.lure()
	return maxf(MIN_CAST, p * rod.cast_distance_px * rod.cast_factor(lure.weight_oz) * Camp.cast_mult())


func _release_cast() -> void:
	_flight_from = position + Vector2(0, -8)
	_flight_to = position + aim_dir * cast_distance(power)
	_flight_t = 0.0
	PadFX.cast_let_go()
	_release_wait = RELEASE_WAIT_MAX if release_gate.is_valid() else 0.0
	state = State.FLIGHT
	Camp.drain(Camp.DRAIN_CAST)
	var heavy := power > 0.65 or GameState.lure().weight_oz >= 0.4
	Sfx.play("cast_swish_heavy_01" if heavy else "cast_swish_light_01")
	Sfx.play("cast_line_out_01", 0.8)


## True while the rod is still swinging forward and the lure hasn't left yet.
func flight_waiting() -> bool:
	return state == State.FLIGHT and _release_wait > 0.0


func _flight(dt: float) -> void:
	if _release_wait > 0.0:
		_release_wait -= dt
		if _release_wait > 0.0 and not release_gate.call():
			return
		_release_wait = 0.0
	if _flight_t == 0.0:
		PadFX.cast_whip(power)   # (the lure leaves the rod tip)
	_flight_t += dt
	if _flight_t >= (FLIGHT_CUT if cut_to_side and not map.frozen and map.is_water(LakeMap.to_tile(_flight_to)) else FLIGHT_TIME):
		state = State.BOAT if in_boat else State.WALK
		var tile := LakeMap.to_tile(_flight_to)
		if map.is_water(tile) and not map.frozen:
			cast_landed.emit(position, _flight_to, in_boat)
			return
		PadFX.cast_landing(GameState.lure().weight_oz, false)
		if map.is_water(tile):
			toast.emit("Frozen")
		elif map.char_at(tile) == "T":
			toast.emit("Snagged a tree branch... it popped free. Try again!")
		elif map.char_at(tile) == "D":
			toast.emit("Clunk. That landed on the dock.")
		else:
			toast.emit("That landed on dry land. Aim for the water.")


func flight_point() -> Vector2:
	var t := clampf(_flight_t / FLIGHT_TIME, 0.0, 1.0)
	var p := _flight_from.lerp(_flight_to, t)
	p.y -= sin(t * PI) * (12.0 + _flight_from.distance_to(_flight_to) * 0.18)
	return p


func _interact() -> void:
	if carrying == "canoe":
		_put_down_canoe()
	elif pushing_cart():
		_hold_t = 0.0   # a tap does what's there, holding sets the load down or parks it (_hold_tick)
		_hold_target = {"kind": "cart"}
	elif _story_first():
		pass   # (the barrel into the canoe floating alongside, before boarding it)
	elif near_boat():
		_hold_t = 0.0   # held to get in, as it is to get out: a tap is the rod (_hold_tick)
		_hold_target = {"kind": "board"}
	elif near_shop():
		shop_requested.emit()
	else:
		var t: Dictionary = world_action.call() if world_action.is_valid() else {}
		if HOLD_KINDS.has(String(t.get("kind", ""))) or String(t.get("kind", "")) == "truck":
			_hold_t = 0.0   # tap or hold? (_hold_tick)
			_hold_target = t
		elif not t.is_empty():
			world_do.call(t)
		else:
			toggle_rod()


func pushing_cart() -> bool:
	return carrying in CART_KINDS


## Things that come before boarding the boat beside them (FIRST_KINDS).
func _story_first() -> bool:
	if not world_action.is_valid():
		return false
	var t: Dictionary = world_action.call()
	if String(t.get("kind", "")) in FIRST_KINDS:
		world_do.call(t)
		return true
	return false


## The rod is in hand (with no rod at all, your hands are free).
func rod_out() -> bool:
	return not rod_stowed and GameState.has_rod()


## Rod in hand, another in the quiver on your back: L2 swaps them, on foot or in a boat.
func can_swap_rod() -> bool:
	return rod_out() and GameState.wearing(&"rod_quiver") and GameState.rod_choices().size() > 1


## What holding Square does in the boat (a tap is always the rod), or "" when there's
## nothing here to do.
func boat_hold_label() -> String:
	var bt: Dictionary = boat_action.call() if boat_action.is_valid() else {}
	if not bt.is_empty():
		return String(bt.label)
	return "Step ashore" if near_shore_from_boat() else ""


func _boat_act() -> void:
	var bt: Dictionary = boat_action.call() if boat_action.is_valid() else {}
	if bt.is_empty():
		_leave_boat()
	else:
		world_do.call(bt)


## Square went down in the boat by the shore (or something to do): tap or hold?
func _boat_hold_tick(dt: float) -> void:
	if not Input.is_action_pressed("interact"):
		_hold_t = -1.0
		toggle_rod()
		return
	_hold_t += dt
	if _hold_t >= HOLD_TO_CHOP:
		_hold_t = -1.0
		_boat_act()   # (still held as you step off: boarding or lifting the canoe needs a fresh press)


## Square with nothing else to do: rod on the back, or back in hand.
func toggle_rod() -> void:
	if not GameState.has_rod():
		return
	rod_stowed = not rod_stowed
	_cast_armed = false   # (R2 may still be down from driving: a cast needs a fresh pull)
	Sfx.play("ui_equip_rod_01", 0.5)


## Square went down by a tree (or a boat): let go quickly and it's a tap (the rod); keep
## holding and the chop starts, or you climb in.
## By the truck: a tap gets in, always; holding works the trailer's hitch.
func _hold_tick(dt: float) -> void:
	var kind: String = _hold_target.get("kind", "")
	var slow: bool = kind in ["truck", "trailer", "cart"]
	if not Input.is_action_pressed("interact"):
		_hold_t = -1.0
		if kind == "cart":
			if cart_square.is_valid():
				cart_square.call(false)
		elif kind == "truck":
			world_do.call(_hold_target)
		else:
			toggle_rod()
		return
	_hold_t += dt
	if _hold_t >= HOLD_TO_CHOP * (2.0 if slow else 1.0):
		_hold_t = -1.0
		if kind == "cart":
			if cart_square.is_valid():
				cart_square.call(true)
		elif kind == "board":
			_board()
		elif kind == "truck" or kind == "trailer":
			var t := _hold_target.duplicate()
			t["hold"] = true
			world_do.call(t)
		else:
			world_do.call(_hold_target)


## What holding Cross would move here: {what, label}, or {}.
func haul_target() -> Dictionary:
	if in_boat or driving or placing or not haul_action.is_valid():
		return {}
	return haul_action.call()


## Cross went down by something heavy: it moves once it's been held a moment.
func _haul_tick(dt: float) -> void:
	if not Input.is_action_pressed("haul"):
		_haul_t = -1.0
		return
	_haul_t += dt
	if _haul_t >= HOLD_TO_HAUL:
		_haul_t = -1.0   # (still held after: the next thing needs a fresh press)
		var t := haul_target()
		if not t.is_empty():
			haul_do.call(String(t.what))


func _board() -> void:
	_step_aboard_sound()
	in_boat = true
	rod_stowed = true
	_cast_armed = false
	state = State.BOAT
	position = boat.position
	toast.emit("Aboard the %s. Steer with %s." % [boat.display_name, GameInput.name_of("move")])


## A foot on the hull: ringing aluminum on the jon boat, a duller thump on the others.
func _step_aboard_sound() -> void:
	Sfx.play("boat_board_01" if boat.kind == &"jon" else "canoe_board_01", 0.6)


## The canoe up on your shoulders (from the bank where it lies, or out of the water
## alongside): carry it overland to other water.
func _lift_canoe() -> void:
	if Story.barrel == "canoe":
		toast.emit("Not with the barrel in it")
		return
	# out of the water it drains; off the ground it only knocks
	Sfx.play("canoe_board_01" if boat.ashore else "canoe_portage_01", 0.4 if boat.ashore else 0.6)
	boat.carried = true
	boat.ashore = false
	boat.speed = 0.0
	carrying = "canoe"
	rod_stowed = true
	toast.emit("Canoe up")


## Square while carrying the canoe: into the water if you're by some, else down on the ground.
func _put_down_canoe() -> void:
	var water := _launch_spot()
	Sfx.play("canoe_board_01", 0.5)
	boat.carried = false
	carrying = ""
	if water != Vector2.INF:
		boat.ashore = false
		boat.position = water
		boat.heading = (water - position).angle()
		toast.emit("Canoe in")
	else:
		boat.ashore = true
		boat.position = position + facing * 10.0
		boat.heading = facing.angle() + PI / 2.0
		toast.emit("Canoe down")


## Open water within a couple of tiles ahead (deep enough to float the canoe), map px.
func _launch_spot() -> Vector2:
	if map.frozen:
		return Vector2.INF
	var best := Vector2.INF
	var best_d := INF
	var me := LakeMap.to_tile(position)
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var t := me + Vector2i(dx, dy)
			if not map.is_water(t) or map.depth_at_tile(t) < boat.draft_m:
				continue
			var c := LakeMap.tile_center(t)
			var d := c.distance_to(position + facing * 12.0)
			if d < best_d and c.distance_to(position) < 40.0:
				best_d = d
				best = c
	return best


func near_beached() -> bool:
	return not in_boat and carrying == "" and boat.ashore and not boat.carried and boat_gap() <= minf(BOARD_GAP, truck_gap())


## Is Square still held? (main.gd asks, to stop a chop let go of part way.)
func holding_interact() -> bool:
	return Input.is_action_pressed("interact")


## How far from the middle of the boat you can step ashore (map px), and how close to its
## hull you have to be to get back in (about a tile). Where the shallows keep you further
## off than that, the spot you'd step ashore onto counts too (landing_spot), so wherever
## you got off you can climb back in.
const STEP_OFF := 34.0
const BOARD_GAP := 16.0
const LANDING_REACH := 40.0    # (a little past STEP_OFF: a boat launched off its trailer lies further out)
const LANDING_NEAR := 12.0     # how close to the landing spot you have to stand

## From you to the side of the boat (map px).
func boat_gap() -> float:
	return Truck.box_gap(position, boat.position, boat.heading, boat.half_len, boat.half_beam)


## From you to the side of the truck, INF with no truck here or at the wheel.
func truck_gap() -> float:
	if truck == null or driving:
		return INF
	return Truck.box_gap(position, truck.position, truck.heading, Truck.HALF_LEN, Truck.HALF_W)


## The nearest ground to a boat at `at` (map px) that you could stand on, within `reach`
## of its middle, or Vector2.INF.
func landing_spot(at: Vector2, reach: float) -> Vector2:
	var bt := LakeMap.to_tile(at)
	var best := Vector2.INF
	var best_d := reach
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var t := bt + Vector2i(dx, dy)
			var c := LakeMap.tile_center(t) + Vector2(0, -2)
			if map.is_walkable(t) and _feet_ok(c):
				var d := c.distance_to(at)
				if d < best_d:
					best_d = d
					best = c
	return best


func _leave_boat() -> void:
	var best := landing_spot(boat.position, STEP_OFF)
	if best == Vector2.INF:
		toast.emit("Get closer to shore or a dock to step off.")
		return
	boat.speed = 0.0
	if map.char_at(LakeMap.to_tile(best)) == "D":
		_step_aboard_sound()
	else:
		Sfx.play("boat_disembark_01", 0.6)
	in_boat = false
	rod_stowed = true
	_cast_armed = false   # (still on the throttle: that's not a cast)
	state = State.WALK
	position = best


## Close enough to climb in, and not nearer the truck (that's "Get in").
func near_boat() -> bool:
	if in_boat or carrying != "" or boat.ashore or boat.carried or map.frozen:
		return false   # (or frozen in)
	var gap := boat_gap()
	if gap <= BOARD_GAP:
		return gap <= truck_gap()
	if gap > LANDING_REACH or truck_gap() <= Truck.REACH:
		return false
	return position.distance_to(landing_spot(boat.position, LANDING_REACH)) <= LANDING_NEAR


func near_shop() -> bool:
	return not in_boat and position.distance_to(LakeMap.tile_center(map.shop_door) + Vector2(0, 12)) < 18.0


func near_shore_from_boat() -> bool:
	if not in_boat:
		return false
	var bt := LakeMap.to_tile(boat.position)
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var t := bt + Vector2i(dx, dy)
			if map.is_walkable(t) and LakeMap.tile_center(t).distance_to(boat.position) < 34.0:
				return true
	return false


func _draw() -> void:
	if state == State.AIM:
		var dist := cast_distance(power)
		var max_d := cast_distance(1.0)
		var land := aim_dir * dist
		# dotted aim line out to max range, solid marker at the landing point
		var steps := int(max_d / 8.0)
		for i in steps:
			var p := aim_dir * (i * 8.0 + 4.0)
			var col := Color(1, 1, 1, 0.8) if i * 8.0 < dist else Color(1, 1, 1, 0.25)
			draw_rect(Rect2(p - Vector2(1, 1), Vector2(2, 2)), col)
		var water := map.is_water(LakeMap.to_tile(position + land))
		var mc := Color(0.6, 1.0, 0.7) if water else Color(1.0, 0.5, 0.4)
		draw_arc(land, 4.0, 0, TAU, 12, mc, 1.0)
		# power meter above the angler
		var bar := Rect2(Vector2(-12, -26), Vector2(24, 4))
		draw_rect(bar, Color(0, 0, 0, 0.7))
		draw_rect(Rect2(bar.position + Vector2(1, 1), Vector2(22 * power, 2)), Color(1.0, 0.85, 0.3).lerp(Color(1, 0.4, 0.3), power))
	elif state == State.FLIGHT and not flight_waiting():
		var p := to_local(flight_point())
		var tip := Vector2(0, -8)
		draw_line(tip, p, Color(1, 1, 1, 0.5), 1.0)
		draw_rect(Rect2(p - Vector2(1, 1), Vector2(3, 3)), GameState.lure().color_a)
