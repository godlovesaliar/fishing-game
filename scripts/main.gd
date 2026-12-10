extends Node
## Wires the two views together: overworld -> cast -> underwater -> result.

enum Mode { OVERWORLD, UNDERWATER, MENU }

var mode: Mode = Mode.OVERWORLD
var map_data: MapData
var overworld: Overworld
var underwater: UnderwaterView
var hud: Hud
var ui_root: Control
var shop: ShopMenu
var tackle: TackleMenu
var fish_log: FishLogMenu
var catch_popup: CatchPopup
var help: HelpMenu
var _menu_return: Mode = Mode.OVERWORLD
var _grace := 0.0


func _ready() -> void:
	map_data = DB.maps[GameState.map_id]
	WorldClock.weather_table = map_data.weather_table
	WorldClock.base_water_temp = map_data.base_water_temp_f
	var loaded := GameState.load_game()

	overworld = Overworld.new()
	add_child(overworld)
	overworld.setup(map_data)
	overworld.cast_landed.connect(_on_cast_landed)
	overworld.toast.connect(func(t): hud.toast(t))
	overworld.shop_requested.connect(func(): _open_menu(shop))

	var uw_layer := CanvasLayer.new()
	uw_layer.layer = 1
	add_child(uw_layer)
	underwater = UnderwaterView.new()
	uw_layer.add_child(underwater)
	underwater.finished.connect(_on_underwater_finished)

	var ui_layer := CanvasLayer.new()
	ui_layer.layer = 10
	add_child(ui_layer)
	ui_root = Control.new()
	ui_root.theme = UiTheme.make()
	ui_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_layer.add_child(ui_root)
	hud = Hud.new()
	ui_root.add_child(hud)
	shop = ShopMenu.new()
	tackle = TackleMenu.new()
	fish_log = FishLogMenu.new()
	fish_log.map_data = map_data
	catch_popup = CatchPopup.new()
	help = HelpMenu.new()
	for m in [shop, tackle, fish_log, catch_popup, help]:
		ui_root.add_child(m)
		m.closed.connect(_on_menu_closed.bind(m))

	overworld.set_active(true)
	WorldClock.day_changed.connect(func(_d): GameState.save_game())
	if loaded:
		hud.toast("Welcome back to %s." % map_data.display_name)
	else:
		_open_menu(help)


func _process(dt: float) -> void:
	_grace = maxf(0.0, _grace - dt)
	match mode:
		Mode.OVERWORLD:
			hud.set_prompts(overworld.prompts())
			var idle := overworld.player.state in [Player.State.WALK, Player.State.BOAT]
			if idle and _grace <= 0.0:
				if Input.is_action_just_pressed("tackle"):
					_open_menu(tackle)
				elif Input.is_action_just_pressed("fish_log"):
					_open_menu(fish_log)
				elif Input.is_action_just_pressed("help"):
					_open_menu(help)
				elif Input.is_action_just_pressed("drag_up"):
					GameState.set_drag(GameState.drag + 0.1)
				elif Input.is_action_just_pressed("drag_down"):
					GameState.set_drag(GameState.drag - 0.1)
			overworld.player.locked = _grace > 0.0
		Mode.UNDERWATER:
			hud.set_prompts(underwater.prompts())
		Mode.MENU:
			hud.set_prompts([])


func _open_menu(m: MenuBase) -> void:
	if mode == Mode.MENU:
		return
	_menu_return = mode
	mode = Mode.MENU
	overworld.player.locked = true
	WorldClock.paused = true
	m.open()


func _on_menu_closed(m: MenuBase) -> void:
	mode = _menu_return
	WorldClock.paused = false
	_grace = 0.2   # don't let the button that closed the menu also cast
	if m == shop or m == catch_popup:
		GameState.save_game()


func _on_cast_landed(origin: Vector2, landing: Vector2, in_boat: bool) -> void:
	mode = Mode.UNDERWATER
	overworld.set_active(false)
	underwater.start(overworld.map, map_data, origin, landing, in_boat)


func _on_underwater_finished(r: Dictionary) -> void:
	overworld.set_active(true)
	mode = Mode.OVERWORLD
	_grace = 0.25
	if r.result == "landed":
		var sp: FishSpecies = r.species
		var lure: LureData = r.lure
		var pb := FishLog.record_catch(sp.id, float(r.weight), float(r.length), lure.display_name)
		catch_popup.species = sp
		catch_popup.weight = float(r.weight)
		catch_popup.length = float(r.length)
		catch_popup.lure_name = lure.display_name
		catch_popup.personal_best = pb and FishLog.caught_count(sp.id) > 1
		_open_menu(catch_popup)
	elif r.has("message"):
		hud.toast(String(r.message))


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		GameState.save_game()
