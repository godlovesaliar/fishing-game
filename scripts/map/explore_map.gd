class_name ExploreMap
extends RefCounted
## The paper map's memory: which parts of the pond you've seen, the pins you've stuck
## in it and the pencil marks you've made. The whole sheet is readable from the start
## (shoreline, roads, buildings, printed in ink); walking or boating somewhere paints
## the real ground in around you, and only painted-in ground takes pins and pencil.
##
## Everything is in tile units (one tile = LakeMap.TILE overworld pixels), so the map
## works the same at any zoom. Saved on its own, next to the main save, one file per map.

signal changed

## How far you take in around you, in tiles: on foot the woods close in, out on the
## water you can see a long way.
const REVEAL_FOOT := 9.0
const REVEAL_BOAT := 14.0
## Width of the soft edge where painted ground fades back into the printed sheet.
const REVEAL_SOFT := 3.0
## A pin or pencil mark needs at least this much paint under it.
const MARKABLE := 0.5
## Pin kinds, in the order the picker shows them. The names players see live in MapText.
const PIN_KINDS: Array[StringName] = [&"fish", &"bait", &"spot", &"snag", &"camp", &"note"]
const AUTOSAVE_SECS := 20.0

var map_id: StringName
var width := 0
var height := 0
## One byte per tile: 0 = still just the printed sheet, 255 = fully painted in.
var mask: Image
var texture: ImageTexture
## {kind: StringName, pos: Vector2 (tiles), note: String, day: int}
var pins: Array[Dictionary] = []
## Pencil lines, each a PackedVector2Array in tiles.
var strokes: Array[PackedVector2Array] = []

var _last_reveal := Vector2(-1e9, -1e9)
var _dirty_tex := false
var _dirty_save := false
var _since_save := 0.0


func setup(id: StringName, map: LakeMap) -> void:
	map_id = id
	width = map.width
	height = map.height
	reset()


## A fresh, unexplored sheet with nothing written on it.
func reset() -> void:
	mask = Image.create(width, height, false, Image.FORMAT_L8)
	mask.fill(Color(0, 0, 0))
	pins.clear()
	strokes.clear()
	_last_reveal = Vector2(-1e9, -1e9)
	if texture == null:
		texture = ImageTexture.create_from_image(mask)
	else:
		texture.update(mask)
	_dirty_save = true
	changed.emit()


## Called every frame with the angler's overworld position. Paints in what's around
## them once they've moved half a tile, and saves now and then.
func update(player_px: Vector2, in_boat: bool, dt: float = 0.0) -> void:
	var at := player_px / float(LakeMap.TILE)
	if at.distance_to(_last_reveal) >= 0.5:
		_last_reveal = at
		reveal(at, REVEAL_BOAT if in_boat else REVEAL_FOOT)
	if _dirty_tex:
		_dirty_tex = false
		texture.update(mask)
		changed.emit()
	_since_save += dt
	if _dirty_save and _since_save >= AUTOSAVE_SECS:
		save_state()


## Paints in a soft disc around `center` (tiles).
func reveal(center: Vector2, radius: float) -> void:
	var x0 := maxi(0, floori(center.x - radius))
	var x1 := mini(width - 1, ceili(center.x + radius))
	var y0 := maxi(0, floori(center.y - radius))
	var y1 := mini(height - 1, ceili(center.y + radius))
	var inner := maxf(0.0, radius - REVEAL_SOFT)
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var d := center.distance_to(Vector2(x + 0.5, y + 0.5))
			if d > radius:
				continue
			var v := 1.0 if d <= inner else 1.0 - (d - inner) / REVEAL_SOFT
			var old := mask.get_pixel(x, y).r
			if v > old + 0.01:
				mask.set_pixel(x, y, Color(v, v, v))
				_dirty_tex = true
				_dirty_save = true


## 0..1 how painted-in the sheet is at a point (tiles).
func explored_at(pos: Vector2) -> float:
	var t := Vector2i(floori(pos.x), floori(pos.y))
	if t.x < 0 or t.y < 0 or t.x >= width or t.y >= height:
		return 0.0
	return mask.get_pixel(t.x, t.y).r


func can_mark(pos: Vector2) -> bool:
	return explored_at(pos) >= MARKABLE


## Share of the sheet painted in (counting a tile once it's markable).
func explored_fraction() -> float:
	var n := 0
	var data := mask.get_data()
	for b in data:
		if b >= int(MARKABLE * 255.0):
			n += 1
	return float(n) / float(maxi(1, data.size()))


# ------------------------------------------------------------ pins

## Sticks a pin in the map. Returns its index, or -1 if that ground isn't painted in.
func add_pin(kind: StringName, pos: Vector2, note := "") -> int:
	if not can_mark(pos) or not kind in PIN_KINDS:
		return -1
	pins.append({"kind": kind, "pos": pos, "note": note, "day": WorldClock.day})
	_touched()
	return pins.size() - 1


## A pin someone else told you about: goes on even where you haven't been yet.
func add_hint_pin(pos: Vector2, note: String) -> void:
	for p in pins:
		if String(p.note) == note:
			return
	pins.append({"kind": &"note", "pos": pos, "note": note, "day": WorldClock.day})
	_touched()


func remove_pin(i: int) -> void:
	if i >= 0 and i < pins.size():
		pins.remove_at(i)
		_touched()


func set_pin_kind(i: int, kind: StringName) -> void:
	if i >= 0 and i < pins.size() and kind in PIN_KINDS:
		pins[i].kind = kind
		_touched()


func set_pin_note(i: int, note: String) -> void:
	if i >= 0 and i < pins.size():
		pins[i].note = note.strip_edges()
		_touched()


## The pin nearest `pos` within `radius` tiles, or -1.
func pin_at(pos: Vector2, radius: float) -> int:
	var best := -1
	var best_d := radius
	for i in pins.size():
		var d: float = Vector2(pins[i].pos).distance_to(pos)
		if d <= best_d:
			best_d = d
			best = i
	return best


# ------------------------------------------------------------ pencil

## Starts a pencil line at `pos`. Returns false (and draws nothing) off the painted ground.
func begin_stroke(pos: Vector2) -> bool:
	if not can_mark(pos):
		return false
	strokes.append(PackedVector2Array([pos]))
	_touched()
	return true


## Carries the current pencil line on to `pos`. Running off the painted ground lifts
## the pencil; coming back onto it starts a new line.
func extend_stroke(pos: Vector2, min_step := 0.25) -> void:
	if not can_mark(pos):
		if not strokes.is_empty() and strokes[-1].size() > 0:
			strokes.append(PackedVector2Array())   # pencil lifted
		return
	if strokes.is_empty():
		strokes.append(PackedVector2Array())
	var s := strokes[-1]
	if s.size() > 0 and s[-1].distance_to(pos) < min_step:
		return
	s.append(pos)
	strokes[-1] = s
	_touched()


## Tidies up after a line is finished: drops empty or single-point leftovers.
func end_stroke() -> void:
	strokes = strokes.filter(func(s): return s.size() >= 2)
	_touched()


## Rubs out pencil within `radius` tiles of `pos`, splitting lines where it passes.
func erase_at(pos: Vector2, radius: float) -> bool:
	var out: Array[PackedVector2Array] = []
	var hit := false
	for s in strokes:
		var cur := PackedVector2Array()
		for p in s:
			if p.distance_to(pos) <= radius:
				hit = true
				if cur.size() >= 2:
					out.append(cur)
				cur = PackedVector2Array()
			else:
				cur.append(p)
		if cur.size() >= 2:
			out.append(cur)
	if hit:
		strokes = out
		_touched()
	return hit


func _touched() -> void:
	_dirty_save = true
	changed.emit()


# ------------------------------------------------------------ save

## Tests write their own file, like GameState does, so they never touch the player's map.
func save_path() -> String:
	var test := GameState.save_path != GameState.SAVE_PATH
	return "user://%smap_%s.json" % ["test_" if test else "", map_id]


func to_dict() -> Dictionary:
	var ps: Array = []
	for p in pins:
		ps.append({"kind": String(p.kind), "x": p.pos.x, "y": p.pos.y, "note": p.note, "day": p.day})
	var ss: Array = []
	for s in strokes:
		var flat: Array = []
		for p in s:
			flat.append(snappedf(p.x, 0.01))
			flat.append(snappedf(p.y, 0.01))
		ss.append(flat)
	return {
		"version": 1,
		"size": [width, height],
		"mask": Marshalls.raw_to_base64(mask.save_png_to_buffer()),
		"pins": ps,
		"strokes": ss,
	}


func from_dict(d: Dictionary) -> void:
	reset()
	var sz: Array = d.get("size", [0, 0])
	if int(sz[0]) == width and int(sz[1]) == height and d.has("mask"):
		var img := Image.new()
		if img.load_png_from_buffer(Marshalls.base64_to_raw(String(d.mask))) == OK:
			img.convert(Image.FORMAT_L8)
			if img.get_width() == width and img.get_height() == height:
				mask = img
	# (a map whose layout changed size starts unexplored, but keeps its pins and pencil)
	for p in d.get("pins", []):
		var kind := StringName(p.get("kind", "note"))
		pins.append({"kind": kind if kind in PIN_KINDS else &"note", "pos": Vector2(float(p.x), float(p.y)),
			"note": String(p.get("note", "")), "day": int(p.get("day", 1))})
	for flat in d.get("strokes", []):
		var s := PackedVector2Array()
		for i in range(0, flat.size() - 1, 2):
			s.append(Vector2(float(flat[i]), float(flat[i + 1])))
		if s.size() >= 2:
			strokes.append(s)
	texture.update(mask)
	_dirty_save = false
	changed.emit()


func save_state() -> void:
	_since_save = 0.0
	_dirty_save = false
	var f := FileAccess.open(save_path(), FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(to_dict()))


## Loads this map's sheet. Returns false (leaving a fresh sheet) if there's no save.
func load_state() -> bool:
	var path := save_path()
	if not FileAccess.file_exists(path):
		reset()
		return false
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY:
		reset()
		return false
	from_dict(data)
	return true
