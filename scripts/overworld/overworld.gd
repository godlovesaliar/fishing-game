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
	map.load_from(data.layout_path, Story.lake_state(data.id), Story.lake_ice(data.id))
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


## How many things the D-pad can switch between here (set by main).
var choice_count: Callable
## How high off the ground a thing's prompt sits (tiles).
const PROMPT_UP := {"tent": 1.0, "home_door": 1.5, "truck": 1.1, "shop": 1.4, "bus": 1.6, "yard": 1.4, "tree": 1.0, "dam_tree": 1.0,
	"angler": 1.35, "angler_wave": 1.35, "route_hitchhiker": 1.35}


func _switch() -> bool:
	return choice_count.is_valid() and int(choice_count.call()) > 1


## Context prompts for the HUD.
func prompts() -> Array:
	if player.locked:
		return []
	match player.state:
		Player.State.AIM:
			return [["aim", "Aim"], ["cast", "Release"], ["cancel", "Cancel"]]
		Player.State.FLIGHT:
			return []
		Player.State.DRIVE:
			return [["steer", "Steer"], ["throttle", "Gas / brake"], ["interact", "Get out"], ["horn", "Horn", {"quiet": true}], ["tackle", "Tackle"], ["pack", "Pack"]]
		Player.State.BOAT:
			var out: bool = player.rod_out()
			var p := [["cast", "Cast"]] if out else [["steer", "Steer"], ["throttle", "Throttle" if boat.motor else "Paddle"]]
			var act: String = player.boat_hold_label()
			var rod := "" if not GameState.has_rod() else "Stow rod" if out else "Rod out"
			if act != "":
				p.append(["interact_hold", act, {"switch": _switch()}])
			if rod != "":
				p.append(["interact", rod, {"quiet": true}])   # (shown only when the usual prompts are)
			if player.can_swap_rod():
				p.append(["swap_rod", "Swap rod"])
			p.append(["tackle", "Tackle"])
			p.append(["pack", "Pack"])
			return p
	if player.resting:
		return Camp.bite_prompt() + [["interact", "Fire"], ["pick", "Idle"], ["tackle", "Tackle"], ["pack", "Pack"], ["camp", "Camp"]]
	var p2 := [["move", "Walk"]]
	if not (GameInput.using_pad and player.rod_out()):   # (R2 casts with the rod out)
		p2.append(["jog", "Sprint"])
	if GameState.has_rod() and player.carrying == "" and (player.rod_out() or not GameInput.using_pad):
		p2.append(["cast", "Cast"])
	var t: Dictionary = player.world_action.call() if player.world_action.is_valid() and player.carrying != "canoe" else {}
	var kind := String(t.get("kind", ""))
	if kind == "" or kind == "rod":   # (shown only when the D-pad chose it, or with the usual prompts)
		if GameState.has_rod() and player.carrying == "":
			p2.append(["interact", "Stow rod" if player.rod_out() else "Rod out", {"quiet": kind == "", "switch": kind == "rod"}])
	else:
		var o := {"at": [t.pos, PROMPT_UP.get(kind, 0.55)], "switch": _switch()}
		if kind in Player.HOLD_KINDS:
			p2.append(["interact_hold", String(t.label), o])
		else:
			p2.append(["interact", String(t.label), o])
			if kind == "truck" and String(t.get("trailer", "")) != "":
				p2.append(["interact_hold", String(t.trailer).capitalize(), o])
	var haul: Dictionary = player.haul_target()
	if not haul.is_empty():
		var same: bool = haul.has("pos") and t.has("pos") and (haul.pos as Vector2).distance_to(t.pos) < 0.3
		p2.append(["haul", String(haul.label)] + ([{"at": p2[-1][2].at if same else [haul.pos, 0.55]}] if haul.has("pos") else []))
	else:
		p2.append_array(Camp.bite_prompt())
	if player.can_swap_rod():
		p2.append(["swap_rod", "Swap rod"])
	p2.append(["tackle", "Tackle"])
	p2.append(["pack", "Pack"])
	p2.append(["camp", "Camp"])
	return p2
