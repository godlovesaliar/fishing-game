class_name Overworld
extends Node2D
## Top-down map: tiles, angler, boat, camera, and ambient "read the water" cues.

signal cast_landed(origin: Vector2, landing: Vector2, in_boat: bool)
signal toast(text: String)
signal shop_requested

var map_data: MapData
var map := LakeMap.new()
var base_layer: TileMapLayer
var cover_layer: TileMapLayer
var player: Player
var boat: Boat
var camera: Camera2D
var cues: Node2D
var tint: CanvasModulate


func setup(data: MapData) -> void:
	map_data = data
	map.load_from(data.layout_path)
	var ts := LakeMap.make_tileset(load("res://assets/art/tiles.png"))
	base_layer = TileMapLayer.new()
	cover_layer = TileMapLayer.new()
	add_child(base_layer)
	add_child(cover_layer)
	map.build_tilemaps(base_layer, cover_layer, ts)

	cues = preload("res://scripts/overworld/water_cues.gd").new()
	cues.map = map
	cues.map_data = data
	add_child(cues)

	boat = Boat.new()
	boat.setup(data.boat_kind)
	boat.map = map
	boat.position = LakeMap.tile_center(map.boat_start)
	add_child(boat)

	player = Player.new()
	player.map = map
	player.boat = boat
	player.position = LakeMap.tile_center(map.player_start)
	add_child(player)
	player.cast_landed.connect(func(o, l, b): cast_landed.emit(o, l, b))
	player.toast.connect(func(t): toast.emit(t))
	player.shop_requested.connect(func(): shop_requested.emit())

	camera = Camera2D.new()
	camera.limit_left = 0
	camera.limit_top = 0
	camera.limit_right = map.width * LakeMap.TILE
	camera.limit_bottom = map.height * LakeMap.TILE
	camera.position_smoothing_enabled = true
	camera.position_smoothing_speed = 6.0
	player.add_child(camera)

	tint = CanvasModulate.new()
	add_child(tint)


func _process(_dt: float) -> void:
	if visible:
		tint.color = WorldClock.tint()


## False when another view (the isometric 3D one) draws the lake instead.
var render_2d := true


func set_active(on: bool) -> void:
	visible = on and render_2d
	tint.visible = on and render_2d
	camera.enabled = on
	if on:
		camera.make_current()
	player.locked = not on


## The hand cart's Square prompt while you push it (set by main: "Take log  ·  hold: park cart").
var cart_hint: Callable


## Loading the barrel into the canoe beside it comes before boarding (Player._story_first).
func _barrel_canoe_label() -> String:
	if not player.world_action.is_valid() or player.in_boat or player.carrying != "":
		return ""
	var t: Dictionary = player.world_action.call()
	return String(t.label) if String(t.get("kind", "")) == "barrel_canoe" else ""


## Context prompts for the HUD.
func prompts() -> Array:
	if player.locked:
		return []
	match player.state:
		Player.State.AIM:
			return [["aim", "Aim"], ["cast", "Release to cast"], ["cancel", "Cancel"]]
		Player.State.FLIGHT:
			return []
		Player.State.DRIVE:
			return [["steer", "Steer"], ["throttle", "Gas / brake"], ["interact", "Get out"], ["horn", "Horn"], ["pack", "Pack"]]
		Player.State.BOAT:
			var out: bool = player.rod_out()
			var p := [["cast", "Cast"]] if out else [["steer", "Steer"], ["throttle", "Throttle" if boat.motor else "Paddle"]]
			var act: String = player.boat_hold_label()
			var rod := "" if not GameState.has_rod() else "Stow rod" if out else "Rod out"
			if act != "":
				p.append(["interact", "Hold: " + act.to_lower() if rod != "" else act])
			if rod != "":
				p.append(["interact", rod])   # (shown only when the usual prompts are)
			p.append(["tackle", "Tackle"])
			p.append(["pack", "Pack"])
			return p
	var p2 := [["move", "Walk"], ["jog_rod" if player.rod_out() else "jog", "Sprint"]]
	if GameState.has_rod() and player.carrying == "":
		p2.append(["cast", "Cast"] if player.rod_out() or not GameInput.using_pad else ["swap_rod", "Rod out"])
	if player.carrying == "canoe":
		p2.append(["interact", "Put in" if player._launch_spot() != Vector2.INF else "Set down"])
	elif player.pushing_cart():
		p2.append(["interact", String(cart_hint.call()) if cart_hint.is_valid() else "Hold: park cart"])
	elif _barrel_canoe_label() != "":
		p2.append(["interact", _barrel_canoe_label()])
	elif player.near_boat() and boat.kind == &"canoe":
		p2.append(["interact", "Board  ·  hold: barrel out" if Story.barrel == "canoe" else "Board  ·  hold: carry"])
	elif player.near_boat():
		var load: bool = player.load_boat.is_valid() and player.load_boat.call(true)
		p2.append(["interact", "Board boat" + ("  ·  hold: onto trailer" if load else "")])
	elif player.near_beached():
		p2.append(["interact", "Barrel out" if Story.barrel == "canoe" else "Carry canoe"])
	elif player.near_shop():
		p2.append(["interact", "Bait shop"])
	else:
		var t: Dictionary = player.world_action.call() if player.world_action.is_valid() else {}
		if Player.HOLD_KINDS.has(String(t.get("kind", ""))):
			p2.append(["interact", "Hold: %s" % String(t.label)])   # (a tap still stows the rod)
		elif not t.is_empty():
			p2.append(["interact", String(t.label)])
		# (Square with nothing near still stows / takes out the rod: no prompt for it, Booker)
	if player.rod_out() and GameState.wearing(&"rod_quiver") and GameState.rod_choices().size() > 1:
		p2.append(["swap_rod", "Swap rod"])
	p2.append(["tackle", "Tackle"])
	p2.append(["pack", "Pack"])
	if not (GameInput.using_pad and player.rod_out()):
		p2.append(["camp", "Camp"])
	return p2
