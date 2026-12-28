extends Node
## Registers input actions in code (gamepad first, full keyboard and mouse),
## tracks which device was used last, and builds on-screen prompts for it.

signal device_changed(is_pad: bool)

var using_pad: bool = false
var _rod_stick_was_out := false
var rod_flick_this_frame := false
var _rod_stick_was_up := false
var rod_lift_this_frame := false

# action -> [keys], [mouse buttons], [joy buttons], [joy axis, sign]
## Each thing has one input on the pad. The D-pad is for switching between things in reach
## (and still moves the selection in menus, see nav_dir).
const BINDINGS := {
	"move_left": [[KEY_A, KEY_LEFT], [], [], [JOY_AXIS_LEFT_X, -1.0]],
	"move_right": [[KEY_D, KEY_RIGHT], [], [], [JOY_AXIS_LEFT_X, 1.0]],
	"move_up": [[KEY_W, KEY_UP], [], [], [JOY_AXIS_LEFT_Y, -1.0]],
	"move_down": [[KEY_S, KEY_DOWN], [], [], [JOY_AXIS_LEFT_Y, 1.0]],
	# Hold and release. On a pad it shares R2 with reeling and the throttle: with the rod
	# out it casts, with it stowed it drives (see cast_pressed).
	"cast": [[KEY_SPACE], [MOUSE_BUTTON_LEFT], [], [JOY_AXIS_TRIGGER_RIGHT, 1.0]],
	# Yes / place it / next, outside the menus that use ui_accept.
	"confirm": [[KEY_SPACE], [MOUSE_BUTTON_LEFT], [JOY_BUTTON_A], []],
	"reel": [[KEY_SPACE], [MOUSE_BUTTON_LEFT], [], [JOY_AXIS_TRIGGER_RIGHT, 1.0]],
	# Twitch while retrieving, set the hook on a bite, lower the rod on a jump. On a pad
	# that's the right stick alone (rod_pressed, hook_pressed, rod_hold).
	"rod": [[KEY_SHIFT], [MOUSE_BUTTON_RIGHT], [], []],
	"drag_down": [[KEY_Q], [], [JOY_BUTTON_LEFT_SHOULDER], []],
	"drag_up": [[KEY_E], [], [JOY_BUTTON_RIGHT_SHOULDER], []],
	"interact": [[KEY_F], [], [JOY_BUTTON_X], []],
	"tackle": [[KEY_TAB], [], [JOY_BUTTON_Y], []],
	"pack": [[KEY_I], [], [JOY_BUTTON_B], []],   # what you carry and wear
	"fish_log": [[KEY_L], [], [JOY_BUTTON_LEFT_STICK], []],   # the journal
	# The paper map (Create on a pad). Inside it, the map reads the stick and buttons itself.
	"map": [[KEY_M], [], [JOY_BUTTON_BACK], []],
	"cancel": [[KEY_ESCAPE], [], [JOY_BUTTON_B], []],
	"help": [[KEY_F1, KEY_H], [], [JOY_BUTTON_START], []],
	"map_center": [[KEY_V], [], [JOY_BUTTON_LEFT_STICK], []],   # inside the map: find yourself again
	# Prototype comparison keys: the 3D look, and skipping ahead in time.
	"cycle_look": [[KEY_C], [], [], []],   # (not on the pad: R3 went off by accident mid-fight)
	"time_skip": [[KEY_T], [], [], []],
	# With the rod out and a quiver on: your next rod. (Taking it out and stowing it is Square.)
	"swap_rod": [[KEY_R], [], [], [JOY_AXIS_TRIGGER_LEFT, 1.0]],
	# Boat reverse on L2 (R2 is the throttle, shared with reeling).
	"reverse": [[], [], [], [JOY_AXIS_TRIGGER_LEFT, 1.0]],
	# Camp and bait: make camp, sleep, cook, dig, seine and trap.
	"camp": [[KEY_K], [], [JOY_BUTTON_TOUCHPAD], []],
	# The truck's horn, and the next idle by the fire.
	"horn": [[KEY_G], [], [JOY_BUTTON_RIGHT_STICK], []],
	# Turn the 3D camera (right stick left / right on a pad).
	"cam_left": [[KEY_Z], [], [], []],
	"cam_right": [[KEY_X], [], [], []],
	# Sprint on foot; on a pad that's R2 with the rod stowed (Player._sprinting).
	"jog": [[KEY_SHIFT], [], [], []],
	# Held on foot: moves the heavy things (the canoe, the boat on or off its trailer, the
	# canoe set down again, the cart taken and parked, it and the barrel in or out of the truck).
	"haul": [[KEY_E], [], [JOY_BUTTON_A], []],
	# A tap of the same button: the next bite of what's in your hand (main._bite_button).
	"bite": [[KEY_E], [], [JOY_BUTTON_A], []],
	# Switch between the things in reach (main._cycle).
	"pick_prev": [[KEY_BRACKETLEFT], [], [JOY_BUTTON_DPAD_LEFT], []],
	# The headlamp on and off, once you own one (main._lamp_button). Not at the wheel (the
	# horn), by the fire (the next idle) or with a fish on (R3 gets pressed by accident).
	"lamp": [[KEY_J], [], [JOY_BUTTON_RIGHT_STICK], []],
	"pick_next": [[KEY_BRACKETRIGHT], [], [JOY_BUTTON_DPAD_RIGHT], []],
}

# PlayStation names. Godot reads buttons by position, so Cross is JOY_BUTTON_A,
# Circle is B, Square is X, Triangle is Y, Create is BACK and Options is START.
const PAD_NAMES := {
	"cast": "R2", "confirm": "Cross", "reel": "R2", "rod": "R-Stick", "rod_hold": "R-Stick", "drag_down": "L1", "drag_up": "R1",
	"interact": "Square", "interact_hold": "Square", "cast_hold": "R2", "tackle": "Triangle", "pack": "Circle", "swap_rod": "L2", "fish_log": "L3", "map": "Create", "cancel": "Circle", "help": "Options",
	"move": "L-Stick", "aim": "L-Stick", "hookset": "R-Stick up", "rod_low": "R-Stick down", "pick": "D-Pad", "lamp": "R3", "accept": "Cross",
	"horn": "R3", "cycle_look": "C", "time_skip": "T", "camp": "Touchpad", "throttle": "R2", "reverse": "L2", "steer": "L-Stick", "jog": "R2", "haul": "Cross", "bite": "Cross", "cam_left": "R-Stick",
}
const KBM_NAMES := {
	"cast": "LMB", "confirm": "LMB", "reel": "LMB", "rod": "RMB", "rod_hold": "Arrows", "drag_down": "Q", "drag_up": "E",
	"interact": "F", "interact_hold": "F", "cast_hold": "LMB", "pick": "[ ]", "lamp": "J", "tackle": "Tab", "pack": "I", "swap_rod": "R", "fish_log": "L", "map": "M", "cancel": "Esc", "help": "F1",
	"move": "WASD", "aim": "Mouse", "hookset": "RMB", "rod_low": "RMB", "accept": "Enter",
	"horn": "G", "cycle_look": "C", "time_skip": "T", "camp": "K", "throttle": "W / S", "reverse": "S", "steer": "A / D", "jog": "Shift", "haul": "E", "bite": "E", "cam_left": "Wheel, Z / X",
}

## Prompts for something you hold: their button is drawn filled in (Gauges.glyph).
const HELD := ["interact_hold", "cast_hold", "haul"]


func _enter_tree() -> void:
	for action in BINDINGS:
		if InputMap.has_action(action):
			InputMap.erase_action(action)
		InputMap.add_action(action, 0.25)
		var b: Array = BINDINGS[action]
		for k in b[0]:
			var e := InputEventKey.new()
			e.physical_keycode = k
			InputMap.action_add_event(action, e)
		for m in b[1]:
			var e := InputEventMouseButton.new()
			e.button_index = m
			InputMap.action_add_event(action, e)
		for j in b[2]:
			var e := InputEventJoypadButton.new()
			e.button_index = j
			InputMap.action_add_event(action, e)
		if b[3].size() == 2:
			var e := InputEventJoypadMotion.new()
			e.axis = b[3][0]
			e.axis_value = b[3][1]
			InputMap.action_add_event(action, e)
	_add_pad_ui_events()


func _add_pad_ui_events() -> void:
	# Godot's built-in menu actions have no gamepad confirm/back buttons.
	var pairs := {"ui_accept": JOY_BUTTON_A, "ui_cancel": JOY_BUTTON_B}
	for action in pairs:
		var e := InputEventJoypadButton.new()
		e.button_index = pairs[action]
		if not InputMap.action_has_event(action, e):
			InputMap.action_add_event(action, e)


# ------------------------------------------------------------ moving through menus

const STICK_ON := 0.55       # how far the stick goes over to count as a press
const STICK_OFF := 0.35      # and how far back it comes before it can press again
var _stick := Vector2.ZERO
var _stick_dir := Vector2i.ZERO      # the way it's pressed now
var _stick_seen := []                # the last stick event worked out, and its answer
var _stick_step := Vector2i.ZERO


## Which way an input event moves the selection in a menu: one step for each press of the
## D-pad, an arrow key or WASD (and as they repeat), or push of the left stick. The stick
## sends a stream of events as it travels; reading those as presses (is_action_pressed
## does) jumps once for each, so menus should ask here instead.
func nav_dir(event: InputEvent) -> Vector2i:
	if event is InputEventJoypadMotion:
		return _stick_nav(event)
	for d in [["up", Vector2i.UP], ["down", Vector2i.DOWN], ["left", Vector2i.LEFT], ["right", Vector2i.RIGHT]]:
		if event.is_action_pressed("ui_" + d[0], true) or event.is_action_pressed("move_" + d[0], true):
			return d[1]
	return Vector2i.ZERO


## Is this the left stick moving sideways (whether or not it counts as a step)?
func is_stick_x(event: InputEvent) -> bool:
	return event is InputEventJoypadMotion and event.axis == JOY_AXIS_LEFT_X


func _stick_nav(e: InputEventJoypadMotion) -> Vector2i:
	if e.axis != JOY_AXIS_LEFT_X and e.axis != JOY_AXIS_LEFT_Y:
		return Vector2i.ZERO
	# (several things may ask about the same event: they all get the same answer)
	var id := [e.device, e.axis, e.axis_value, Engine.get_process_frames()]
	if id == _stick_seen:
		return _stick_step
	_stick_seen = id
	_stick_step = Vector2i.ZERO
	if e.axis == JOY_AXIS_LEFT_X:
		_stick.x = e.axis_value
	else:
		_stick.y = e.axis_value
	var a := _stick.abs()
	var held := a.x if _stick_dir.x != 0 else a.y
	if _stick_dir != Vector2i.ZERO and held < STICK_OFF:
		_stick_dir = Vector2i.ZERO
	var way := Vector2i(int(signf(_stick.x)), 0) if a.x > a.y else Vector2i(0, int(signf(_stick.y)))
	var far := maxf(a.x, a.y)
	# a fresh push, or one rolled clearly round to another direction (not just a wobble)
	if far > STICK_ON and way != _stick_dir and (_stick_dir == Vector2i.ZERO or far > minf(a.x, a.y) * 1.6):
		_stick_dir = way
		_stick_step = way
	return _stick_step


func _input(event: InputEvent) -> void:
	if event is InputEventJoypadMotion:
		_stick_nav(event)      # (keeps up even when no menu is asking)
	var pad: bool = event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf(event.axis_value) > 0.4)
	var kbm: bool = event is InputEventKey or event is InputEventMouseButton or (event is InputEventMouseMotion and event.relative.length() > 2.0)
	if pad and not using_pad:
		using_pad = true
		device_changed.emit(true)
	elif kbm and using_pad:
		using_pad = false
		device_changed.emit(false)


func _process(_delta: float) -> void:
	# The right stick "flick" counts as a rod action (twitch / hookset / lower rod).
	var rs := right_stick()
	var out := rs.length() > 0.65
	rod_flick_this_frame = out and not _rod_stick_was_out
	_rod_stick_was_out = rs.length() > 0.35 if _rod_stick_was_out else out
	# pulled up, whichever way it was held before (the hookset)
	var up := rs.y < (-0.35 if _rod_stick_was_up else -0.6)
	rod_lift_this_frame = up and not _rod_stick_was_up
	_rod_stick_was_up = up


func right_stick() -> Vector2:
	return Vector2(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X), Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y))


## Rotation applied to stick/WASD input so "up" means up the screen.
## The isometric camera sets this to -45 degrees.
var move_rotation := 0.0


## Stick / WASD as pressed, ignoring the camera (the boat's tank controls use this).
func raw_move_vector() -> Vector2:
	return Input.get_vector("move_left", "move_right", "move_up", "move_down")


## Boat controls as (turn, throttle), each -1..1. On a gamepad: left stick turns,
## R2 throttles (analog), L2 reverses. On keyboard: A / D turn, W / S throttle.
func boat_input() -> Vector2:
	var raw := raw_move_vector()
	if using_pad:
		return Vector2(raw.x, Input.get_action_strength("reel") - Input.get_action_strength("reverse"))
	return Vector2(raw.x, -raw.y)


## R2 pulled at all (well before it counts as a press).
func trigger_down() -> bool:
	return Input.get_joy_axis(0, JOY_AXIS_TRIGGER_RIGHT) > 0.1


## R2 pulled far enough to count as held.
func trigger_held() -> bool:
	return Input.get_joy_axis(0, JOY_AXIS_TRIGGER_RIGHT) > 0.25


## A cast begins this frame. With the rod stowed R2 sprints or drives instead, so only
## the keyboard and mouse can start one (and take the rod out as they do).
func cast_pressed(stowed := false) -> bool:
	return Input.is_action_just_pressed("cast") and not (stowed and trigger_down())


## The cast is let go this frame.
func cast_released() -> bool:
	return Input.is_action_just_released("cast")


func move_vector() -> Vector2:
	return Input.get_vector("move_left", "move_right", "move_up", "move_down").rotated(move_rotation)


## True on the frame the player twitches the rod.
func rod_pressed() -> bool:
	return Input.is_action_just_pressed("rod") or rod_flick_this_frame


## True on the frame the player pulls up on the rod to set the hook.
func hook_pressed() -> bool:
	return Input.is_action_just_pressed("rod") or rod_lift_this_frame


## Where the player holds the rod in a fight, in screen terms (x + right, y + up),
## each -1..1: the right stick on a pad, the arrow keys on a keyboard.
func rod_hold() -> Vector2:
	var rs := right_stick()
	if rs.length() > 0.2:
		return Vector2(rs.x, -rs.y).limit_length(1.0)
	var k := Vector2(
		float(Input.is_physical_key_pressed(KEY_RIGHT)) - float(Input.is_physical_key_pressed(KEY_LEFT)),
		float(Input.is_physical_key_pressed(KEY_UP)) - float(Input.is_physical_key_pressed(KEY_DOWN)))
	return k.limit_length(1.0)


## Reel strength 0..1 (analog on the trigger).
func reel_strength() -> float:
	return Input.get_action_strength("reel")


func name_of(action: String) -> String:
	return (PAD_NAMES if using_pad else KBM_NAMES).get(action, action)


## The button in words, for text with no glyphs ("hold Square").
func words_for(action: String) -> String:
	return ("hold " if action in HELD else "") + name_of(action)


## Builds a prompt line like "[A] Cast   [Y] Tackle".
func prompt(pairs: Array) -> String:
	var parts: PackedStringArray = []
	for p in pairs:
		parts.append("[%s] %s" % [words_for(p[0]), p[1]])
	return "   ".join(parts)
