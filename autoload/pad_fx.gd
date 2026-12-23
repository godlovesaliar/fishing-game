extends Node
## Controller feedback: rumble everywhere, plus PS5 DualSense extras when the
## DualSenseFX extension (addons/dualsense_fx) finds one: R2 resistance that
## rises with line tension, a drag-slip buzz in the trigger, and a light bar
## that shows the fight. Any other controller (PS4 included) just gets rumble
## through Godot.

const RETRY_SECS := 2.0
const SEND_INTERVAL := 1.0 / 60.0
const C_LAKE := Color(0.08, 0.22, 0.28)   # resting light bar: dark lake water

var ds: RefCounted = null        # DualSenseFX when a DualSense is open
var _retry := 0.0
var _send_t := 0.0
var _dirty := true
var _rumble_weak := 0.0
var _rumble_strong := 0.0
var _rumble_t := 0.0
var _fight := false
var _boat_on := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Input.joy_connection_changed.connect(func(_d, _c): _retry = 0.0)


func has_dualsense() -> bool:
	return ds != null and ds.is_open()


## Rumble on whatever pad is in use. weak = small fast motor, strong = big slow one.
func rumble(weak: float, strong: float, duration: float) -> void:
	if not Settings.rumble:   # switched off in Options
		return
	if has_dualsense():
		_rumble_weak = weak
		_rumble_strong = strong
		_rumble_t = duration
		ds.set_rumble(weak, strong)
		_dirty = true
	else:
		Input.start_joy_vibration(0, weak, strong, duration)


func stop_rumble() -> void:
	_rumble_t = 0.0
	if has_dualsense():
		ds.set_rumble(0.0, 0.0)
		_dirty = true
	else:
		Input.stop_joy_vibration(0)


## Called every frame of a fight. tension 0..1+ (1 = line strength).
func fight_feedback(tension: float, slipping: bool, jumping: bool) -> void:
	if not has_dualsense():
		return
	_fight = true
	var t := clampf(tension, 0.0, 1.0)
	if slipping:
		# the drag paying out line: the trigger clicks like a spool
		ds.set_trigger_vibration(true, 1, 3 + int(t * 3.0), 28)
	elif jumping:
		ds.set_trigger_feedback(true, 2, 1)   # line goes light while the fish is in the air
	elif tension > 0.85:
		ds.set_trigger_vibration(true, 1, 7, 55)   # about to snap: the trigger shudders
	else:
		# reeling against the fish: resistance from early in the pull, harder with tension
		ds.set_trigger_feedback(true, 2, clampi(1 + int(round(t * 7.0)), 1, 8))
	var col := Color(0.2, 0.75, 0.35).lerp(Color(0.95, 0.75, 0.15), clampf(t / 0.6, 0.0, 1.0))
	if t > 0.6:
		col = col.lerp(Color(0.95, 0.15, 0.1), clampf((t - 0.6) / 0.3, 0.0, 1.0))
	ds.set_lightbar(col)
	_dirty = true


## A fish is biting: a little tick in R2 and a pulse of the light bar.
func bite_feedback(on: bool) -> void:
	if not has_dualsense():
		return
	if on:
		ds.set_trigger_weapon(true, 2, 4, 3)
		ds.set_lightbar(Color(0.95, 0.85, 0.3))
	else:
		ds.set_trigger_off(true)
		ds.set_lightbar(C_LAKE)
	_dirty = true


## Driving the boat: a low motor rumble that builds with speed (any pad); on a
## DualSense, R2 pushes back like a throttle and buzzes with the outboard, L2 is
## light for reverse. Call with on = false once you're out of the boat.
func boat_feedback(throttle: float, speed_frac: float, on := true) -> void:
	if not on:
		if _boat_on:
			_boat_on = false
			if has_dualsense() and not _fight:
				ds.set_trigger_off(true)
				ds.set_trigger_off(false)
				_dirty = true
		return
	_boat_on = true
	if not GameInput.using_pad:
		return
	var s := clampf(speed_frac, 0.0, 1.0)
	rumble(0.04 + 0.12 * s, 0.03 + 0.1 * s * s, 0.12)
	if has_dualsense():
		var t := clampf(throttle, 0.0, 1.0)
		if t > 0.15:
			# the outboard through the throttle: frequency climbs with the revs
			ds.set_trigger_vibration(true, 1, 1 + int(round(2.0 * t)), 25 + int(35.0 * s))
		else:
			ds.set_trigger_feedback(true, 1, 2)   # resting resistance, like a twist grip
		ds.set_trigger_feedback(false, 1, 1)
		_dirty = true


# ------------------------------------------------------------ casting
# (the rumble half follows Options > Rumble; the trigger half needs a DualSense)

const TOP_TICK := 0.07       # seconds the knock at full power lasts
var _top_until := 0


## Each frame R2 is held back for a cast: the trigger stiffens as the rod loads up
## (power 0..1), with a faint tremble near the top.
func cast_hold(power: float) -> void:
	if not GameInput.using_pad:
		return
	var p := clampf(power, 0.0, 1.0)
	if Time.get_ticks_msec() < _top_until:
		rumble(0.55, 0.25, 0.08)
	else:
		rumble(0.03 + 0.14 * p * p, 0.05 * p, 0.08)
	if has_dualsense():
		ds.set_trigger_feedback(true, 1, 1 + int(round(p * 5.0)))
		_dirty = true


## The power bar just touched full: a knock, so you can feel the best moment to let go.
func cast_top() -> void:
	_top_until = Time.get_ticks_msec() + int(TOP_TICK * 1000.0)


## R2 let go: the trigger goes slack at once.
func cast_let_go() -> void:
	if has_dualsense():
		ds.set_trigger_off(true)
		_dirty = true


## The rod whips through and the lure leaves the tip: a kick, bigger for a bigger cast.
func cast_whip(power: float) -> void:
	if GameInput.using_pad:
		var p := clampf(power, 0.0, 1.0)
		rumble(0.35 + 0.4 * p, 0.15 + 0.45 * p, 0.11)


## Each frame the lure is in the air: line peeling off the spool, fading as it slows.
func cast_line_out(speed: float) -> void:
	if GameInput.using_pad:
		rumble(0.04 + 0.16 * clampf(speed, 0.0, 1.0), 0.0, 0.06)


## The lure comes down: a soft plop for a light one, a thump for a heavy one. On dry
## land, a dull knock.
func cast_landing(weight_oz: float, water: bool) -> void:
	if not GameInput.using_pad:
		return
	var w := clampf(weight_oz / 0.75, 0.0, 1.0)
	if water:
		rumble(0.2 + 0.2 * w, 0.2 + 0.5 * w, 0.1 + 0.08 * w)
	else:
		rumble(0.5, 0.1, 0.07)


## The cast was called off.
func cast_off() -> void:
	cast_let_go()
	if GameInput.using_pad:
		stop_rumble()


func end_fight() -> void:
	_fight = false
	stop_rumble()
	if has_dualsense():
		ds.set_trigger_off(true)
		ds.set_trigger_off(false)
		ds.set_lightbar(C_LAKE)
		_dirty = true


func _process(dt: float) -> void:
	if not has_dualsense():
		_retry -= dt
		if _retry <= 0.0:
			_retry = RETRY_SECS
			_try_open()
		return
	if _rumble_t > 0.0:
		_rumble_t -= dt
		if _rumble_t <= 0.0:
			ds.set_rumble(0.0, 0.0)
			_dirty = true
	_send_t -= dt
	if _dirty and _send_t <= 0.0:
		_send_t = SEND_INTERVAL
		_dirty = false
		if not ds.send():
			print("DualSense: ", ds.get_last_error())
			ds = null


func _try_open() -> void:
	if not ClassDB.class_exists(&"DualSenseFX"):
		return
	# Only look for one when Godot sees a PlayStation 5 pad, so a PS4 pad never pays for the scan.
	var any_ps5 := false
	for id in Input.get_connected_joypads():
		var n := Input.get_joy_name(id).to_lower()
		if n.contains("ps5") or n.contains("dualsense"):
			any_ps5 = true
	if not any_ps5:
		return
	var d: RefCounted = ClassDB.instantiate(&"DualSenseFX")
	if d.open():
		ds = d
		ds.set_lightbar(C_LAKE)
		ds.set_player_leds(0b00100)
		_dirty = true
		print("DualSense connected over %s: adaptive triggers on" % ("Bluetooth" if ds.is_bluetooth() else "USB"))
	else:
		print("DualSense: ", d.get_last_error())


func _exit_tree() -> void:
	if has_dualsense():
		ds.close()
		ds = null
