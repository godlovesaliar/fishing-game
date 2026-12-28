class_name Lessons
extends Control
## Teaches the buttons in a new story, one at a time: a small card at the bottom of the
## screen with the button and what it does, up until you've done it. Each lesson waits for
## the moment it's any use (the reel once a line's in the water, camp once there's a camp
## to make). Doing a thing before its card comes up counts too, so nobody's told twice.
## What's been learned is kept with the story (Story.flags "tip_<id>"). Stories started
## before this was built have no "tips" flag and never see it; Options > Button tips
## turns it off.

const GAP := 1.0            # seconds between one card and the next
const DONE_FOR := 0.9       # how long a card stays, ticked, once you've done it
const GIVE_UP := 30.0       # a card you leave alone this long doesn't come back
const MAP_AGAIN := 75.0     # still looking for the shop this long after the map: show it again
const SCALE := 1.2
const NEAR_WATER := 5       # tiles from the water that casting is worth teaching

## Never given up on: you can't get anywhere without these.
const ESSENTIAL := ["walk", "map", "rod", "cast", "reel"]
## In the order they come up; the first one that fits the moment is shown.
const ORDER := ["walk", "sprint", "camera", "map", "fight_reel", "fight_drag", "reel", "twitch", "reel_in",
	"boat", "boat_rod", "pick", "rod", "cast", "journal", "tackle", "stow", "camp", "pack"]

var main: Node          # main.gd, for the player, the views and the menus

var _now := ""          # the card that's up
var _pairs: Array = []
var _head := ""
var _alpha := 0.0
var _gap := 1.5
var _ticked := 0.0      # > 0: just done, showing its tick
var _up := {}           # id -> seconds its card has been up
var _n := {}            # id -> how much of it you've done
var _last_at := Vector2.INF
var _last_yaw := 0.0
var _last_zoom := 0.0
var _since_map := 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


static func on() -> bool:
	return Settings.tips and Story.active() and Story.flag("tips")


static func learned(id: String) -> bool:
	return Story.flags.has("tip_" + id)


func learn(id: String) -> void:
	if learned(id):
		return
	Story.flags["tip_" + id] = true
	if id == _now:
		_ticked = DONE_FOR
		Sfx.play("ui_select_01", 0.25)


## A menu opened (main._open_menu): some of the lessons are just that.
func menu_opened(m: MenuBase) -> void:
	if not on():
		return
	if m == main.map_menu:
		_since_map = 0.0
		learn("map")
	elif m == main.journal:
		learn("journal")
	elif m == main.tackle:
		learn("tackle")
	elif m == main.pack_menu:
		learn("pack")
	elif m == main.camp_menu:
		learn("camp")


func _process(dt: float) -> void:
	if not on() or not is_visible_in_tree():
		_last_at = Vector2.INF
		_alpha = 0.0
		queue_redraw()
		return
	_watch(dt)
	if _ticked > 0.0:
		_ticked -= dt
		if _ticked <= 0.0:
			_now = ""
			_gap = GAP
	else:
		_gap -= dt
		var want := _pick()
		if want != _now:
			if _now == "" and _gap > 0.0 and not want.begins_with("fight"):
				want = ""
			_now = want
			_alpha = 0.0
		if _now != "":
			_pairs = pairs_for(_now)
			_head = _heading(_now)
			_up[_now] = float(_up.get(_now, 0.0)) + dt
			if _up[_now] > GIVE_UP and not _now in ESSENTIAL:
				Story.flags["tip_" + _now] = true
				_now = ""
				_gap = GAP
	_alpha = move_toward(_alpha, 1.0 if _now != "" else 0.0, dt * 4.0)
	queue_redraw()


func _pick() -> String:
	for id in ORDER:
		if (not learned(id) or (id == "map" and _lost())) and _fits(id):
			return id
	return ""


## You've seen the map but you're still wandering about looking for the shop.
func _lost() -> bool:
	return Story.goal_open("bait_shop") and _since_map > MAP_AGAIN


## Is this the moment for a lesson?
func _fits(id: String) -> bool:
	var p: Player = main.overworld.player
	if main.mode == main.Mode.UNDERWATER:
		var uw: UnderwaterView = main.underwater
		match id:
			"fight_reel", "fight_drag":
				return uw.phase == UnderwaterView.Phase.FIGHT
			"reel", "reel_in":
				return uw.phase == UnderwaterView.Phase.RETRIEVE
			"twitch":
				return uw.phase == UnderwaterView.Phase.RETRIEVE and not uw.lure.uses_bobber
		return false
	if main.mode != main.Mode.OVERWORLD or main._placing != "" or p.resting or p.carrying != "" or p.busy_t > 0.0:
		return false
	if id == "pick":   # (more than one thing in reach)
		return main._choices().size() > 1 and learned("walk")
	if id == "cast":
		return p.state == Player.State.AIM or (p.state in [Player.State.WALK, Player.State.BOAT] and p.rod_out() and (p.in_boat or _by_water(p)))
	if p.state == Player.State.BOAT:
		match id:
			"boat": return not p.rod_out()
			"boat_rod": return learned("boat") and GameState.has_rod()
		return false
	if p.state != Player.State.WALK:
		return false
	match id:
		"walk": return true
		"sprint": return learned("walk") and not (GameInput.using_pad and p.rod_out())
		"camera": return learned("walk")
		"map": return learned("walk")
		"rod": return GameState.has_rod() and p.rod_stowed and _square_is_rod()
		"journal": return GameState.has_rod()
		"tackle": return learned("cast")
		"stow": return learned("cast") and p.rod_out() and _square_is_rod()
		"camp": return learned("cast") and Story.goal_open("camp") and not Camp.has_camp()
		"pack": return learned("cast") and learned("camp")
	return false


func _square_is_rod() -> bool:
	return String(main._pick().get("kind", "rod")) == "rod"


## The buttons on a card, and what they do.
func pairs_for(id: String) -> Array:
	match id:
		"walk": return [["move", "Walk"]]
		"sprint": return [["jog", "Sprint"]]
		"camera": return [["cam_left", "Turn, zoom"]]
		"map": return [["map", "Map"]]
		"rod": return [["interact", "Rod out"]]
		"cast":
			if main.overworld.player.state == Player.State.AIM:
				return [["aim", "Aim"], ["cast", "Release"]]
			return [["cast_hold", "Cast"]]
		"reel", "fight_reel": return [["reel", "Reel"]]
		"twitch": return [["rod", "Twitch"]]
		"reel_in": return [["cancel", "Reel in"]]
		"fight_drag": return [["drag_down", "Drag -"], ["drag_up", "Drag +"]]
		"journal": return [["fish_log", "Journal"]]
		"tackle": return [["tackle", "Tackle"]]
		"stow": return [["interact", "Stow rod"]]
		"pick": return [["pick", "Switch"]]
		"camp": return [["camp", "Camp"]]
		"pack": return [["pack", "Pack"]]
		"boat": return [["steer", "Steer"], ["throttle", "Throttle" if main.overworld.boat.motor else "Paddle"]]
		"boat_rod": return [["interact", "Rod out"], ["interact_hold", "Ashore"]]
	return []


## The goal a lesson is for, written over its button.
func _heading(id: String) -> String:
	var goal: String = {"map": "bait_shop", "rod": "first_fish", "cast": "first_fish", "camp": "camp"}.get(id, "")
	return Story.goal_label(goal) if goal != "" and Story.goal_open(goal) else ""


func _by_water(p: Player) -> bool:
	var t := LakeMap.to_tile(p.position)
	for dy in range(-NEAR_WATER, NEAR_WATER + 1):
		for dx in range(-NEAR_WATER, NEAR_WATER + 1):
			if p.map.is_water(t + Vector2i(dx, dy)):
				return true
	return false


# ------------------------------------------------------------ noticing what you've done

## Adds to how much of a lesson you've done; it's learned at `need`.
func _count(id: String, amount: float, need: float) -> void:
	if learned(id):
		return
	_n[id] = float(_n.get(id, 0.0)) + amount
	if _n[id] >= need:
		learn(id)


func _watch(dt: float) -> void:
	_since_map += dt
	if main.mode == main.Mode.UNDERWATER:
		var uw: UnderwaterView = main.underwater
		learn("cast")
		var reeling := GameInput.reel_strength() > 0.2
		if uw.phase == UnderwaterView.Phase.RETRIEVE:
			if reeling:
				_count("reel", dt, 1.5)
			if uw.twitched_recently():
				learn("twitch")
			if Input.is_action_just_pressed("cancel"):
				learn("reel_in")
		elif uw.phase == UnderwaterView.Phase.FIGHT:
			if reeling:
				_count("fight_reel", dt, 2.0)
			if Input.is_action_just_pressed("drag_up") or Input.is_action_just_pressed("drag_down"):
				learn("fight_drag")
		_last_at = Vector2.INF
		return
	if main.mode != main.Mode.OVERWORLD:
		_last_at = Vector2.INF
		return
	var p: Player = main.overworld.player
	if _last_at != Vector2.INF:
		var moved := minf(p.position.distance_to(_last_at), 8.0) / LakeMap.TILE   # (a jump across the map isn't walking)
		if p.state == Player.State.WALK:
			_count("walk", moved, 2.5)
			if p.jogging and moved > 0.0:
				_count("sprint", dt, 1.0)
		elif p.state == Player.State.BOAT and not p.rod_out():
			_count("boat", moved, 4.0)
		if main.iso:
			_count("camera", absf(angle_difference(_last_yaw, main.iso.yaw)) + absf(main.iso.zoom - _last_zoom) * 0.2, 0.5)
	_last_at = p.position
	if main.iso:
		_last_yaw = main.iso.yaw
		_last_zoom = main.iso.zoom
	if p.rod_out():
		learn("rod")
		if p.in_boat:
			learn("boat_rod")
		_n["was_out"] = 1.0
	elif _n.has("was_out") and not p.in_boat:
		learn("stow")


# ------------------------------------------------------------ the card

func _draw() -> void:
	if _now == "" or _alpha <= 0.01 or _pairs.is_empty():
		return
	var w := Gauges.prompt_row_width(_pairs)
	var head_w := UiTheme.hud_font(true).get_string_size(_head, HORIZONTAL_ALIGNMENT_LEFT, -1, 7).x if _head != "" else 0.0
	var tick_w := 11.0 if _ticked > 0.0 else 0.0
	var box := Vector2(maxf(w + tick_w, head_w) + 14.0, 26.0 if _head != "" else 16.0)
	var at := Vector2(240.0 - box.x * SCALE * 0.5, 248.0 - box.y * SCALE)
	draw_set_transform(at, 0.0, Vector2.ONE * SCALE)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.13, 0.12, 0.1, 0.72 * _alpha)
	sb.border_color = Color(Gauges.INK, 0.35 * _alpha)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	draw_style_box(sb, Rect2(Vector2.ZERO, box))
	if _head != "":
		Gauges.ink(self, Vector2((box.x - head_w) * 0.5, 9.5), _head, 7, Color(Gauges.INK_DIM, _alpha), true)
	var row := Vector2((box.x - w - tick_w) * 0.5, box.y - 8.0)
	Gauges.prompt_row(self, row, _pairs, _alpha)
	if _ticked > 0.0:
		var c := row + Vector2(w + 8.0, 0.0)
		draw_polyline(PackedVector2Array([c + Vector2(-3, 0), c + Vector2(-0.8, 2.4), c + Vector2(3.4, -3)]), Color("c9d6a8", _alpha), 1.3, true)
	draw_set_transform(Vector2.ZERO)
