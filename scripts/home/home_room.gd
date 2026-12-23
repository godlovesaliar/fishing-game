class_name HomeRoom
extends RefCounted
## What's inside your home (HomeBase.room): the furniture and where it stands, what's
## been put away, and what's in the chest, on the rod pegs and on the shelves. Only the
## rules and the save: HomeInterior draws it and lets you walk about and move things.
##
## The floor is a grid of CELL-metre squares, column 0 at the left wall and row 0 at the
## back. Wall pieces hang on spots CELL wide that run up the left wall (from the front),
## along the back, and down the right wall. A bigger home is another entry in ROOMS; the
## furniture isn't tied to the map, so it comes along if a home is ever moved.

const CELL := 0.3
## By HomeBase.home_level: floor size in cells, wall height in metres, the window's wall
## spots (nothing hangs there) and the door's columns in the front (kept clear).
const SHACK := {"cols": 12, "rows": 10, "height": 2.25, "window": [11, 14], "door": [5, 7]}
const ROOMS := {2: SHACK, 3: SHACK}   # (the cabin borrows the shack's room until it has its own)

## The furniture. "size": cells across and deep, facing the front. "wall": hangs, that many
## spots wide. "rug": lies flat, so you walk on it and things stand on it. "cost": built
## from your pack and woodpile. "gear": bought instead (GearData id). "max": how many.
const PIECES := {
	"cot": {"name": "Cot", "size": [3, 7], "max": 1, "use": "sleep"},
	"lantern": {"name": "Lantern", "wall": 1, "max": 1, "use": "light"},
	"stool": {"name": "Stump Stool", "size": [1, 1], "max": 3, "use": "sit", "cost": {"logs": 1}},
	"chair": {"name": "Chair", "size": [2, 2], "max": 3, "use": "sit", "cost": {"logs": 2, "sticks": 3}},
	"table": {"name": "Table", "size": [4, 2], "max": 2, "use": "", "cost": {"logs": 3, "sticks": 2}},
	"chest": {"name": "Storage Chest", "size": [3, 2], "max": 1, "use": "store", "cost": {"logs": 3, "sticks": 2}},
	"pegs": {"name": "Rod Pegs", "wall": 7, "max": 2, "use": "rods", "cost": {"logs": 1, "sticks": 4}},
	"shelf": {"name": "Shelf", "wall": 3, "max": 3, "use": "shelf", "cost": {"logs": 1, "sticks": 2}},
	"rug": {"name": "Braided Rug", "size": [5, 4], "max": 1, "use": "", "rug": true, "gear": "rug"},
}
## What a new home has in it.
const START := [{"kind": "cot", "x": 0, "y": 0, "rot": 0}, {"kind": "lantern", "slot": 14}]
const RODS_PER_PEGS := 3
const SHELF_HOLDS := 3
const CHEST_MEALS := 24
const BUILD_MIN := 30.0      # game minutes to knock a piece together

var pieces: Array = []       # {kind, x, y, rot} on the floor, {kind, slot} on a wall; a shelf has "show"
var stored := {}             # kind -> how many are put away
var chest := {"food": {}, "tackle": {}, "cooked": []}
var hung: Array = []         # rod ids on the pegs
var light := true            # the lantern
var furnished := false       # START has been set out


static func room_for(level: int) -> Dictionary:
	return ROOMS.get(level, SHACK)


## Sets out what a home comes with, the first time.
func furnish() -> void:
	if furnished:
		return
	furnished = true
	pieces = START.duplicate(true)


# ------------------------------------------------------------ the grid

static func is_wall(kind: String) -> bool:
	return PIECES[kind].has("wall")


static func is_rug(kind: String) -> bool:
	return bool(PIECES[kind].get("rug", false))


## Cells across and deep as it stands (turned a quarter, they swap).
static func footprint(kind: String, rot: int) -> Vector2i:
	var s: Array = PIECES[kind].size
	return Vector2i(s[1], s[0]) if rot % 2 else Vector2i(s[0], s[1])


static func rect_of(p: Dictionary) -> Rect2i:
	return Rect2i(Vector2i(p.x, p.y), footprint(p.kind, p.rot))


## How many wall spots there are: the left wall's, the back's and the right's.
static func wall_spots(room: Dictionary) -> int:
	return int(room.rows) * 2 + int(room.cols)


## A wall piece's spots all on one wall: which (0 left, 1 back, 2 right), or -1.
static func wall_of(slot: int, wide: int, room: Dictionary) -> int:
	var starts := [0, int(room.rows), int(room.rows) + int(room.cols), wall_spots(room)]
	for w in 3:
		if slot >= starts[w] and slot + wide <= starts[w + 1]:
			return w
	return -1


## Can `p` go there? `skip` is a piece to leave out (the one being moved).
func fits(p: Dictionary, room: Dictionary, skip := {}) -> bool:
	if is_wall(p.kind):
		var wide: int = PIECES[p.kind].wall
		if wall_of(p.slot, wide, room) < 0:
			return false
		if p.slot < room.window[1] and p.slot + wide > room.window[0]:
			return false
		for q in pieces:
			if is_same(q, skip) or not is_wall(q.kind):
				continue
			if p.slot < q.slot + int(PIECES[q.kind].wall) and p.slot + wide > q.slot:
				return false
		return true
	var r := rect_of(p)
	if not Rect2i(0, 0, room.cols, room.rows).encloses(r):
		return false
	if is_rug(p.kind):
		return true
	if r.intersects(door_rect(room)):
		return false
	for q in pieces:
		if is_same(q, skip) or is_wall(q.kind) or is_rug(q.kind):
			continue
		if r.intersects(rect_of(q)):
			return false
	return true


## The floor just inside the door: nothing stands there.
static func door_rect(room: Dictionary) -> Rect2i:
	return Rect2i(room.door[0], int(room.rows) - 2, int(room.door[1]) - int(room.door[0]), 2)


## The first place a new piece fits, from the back ({} when there's no room).
func free_place(kind: String, room: Dictionary) -> Dictionary:
	if is_wall(kind):
		var n := wall_spots(room)
		for i in n:   # (the back wall first, where you see it best)
			var p := {"kind": kind, "slot": (i + int(room.rows)) % n}
			if fits(p, room):
				return p
		return {}
	for y in int(room.rows):
		for x in int(room.cols):
			for rot in 2:
				var p := {"kind": kind, "x": x, "y": y, "rot": rot}
				if fits(p, room):
					return p
	return {}


# ------------------------------------------------------------ having and building

func placed(kind: String) -> int:
	return pieces.filter(func(p): return p.kind == kind).size()


## Ready to set out: put away before, or bought and not out yet.
func spare(kind: String) -> int:
	if PIECES[kind].has("gear"):
		return maxi(0, GameState.gear_count(StringName(PIECES[kind].gear)) - placed(kind))
	return int(stored.get(kind, 0))


func can_make(kind: String, at: Vector2i) -> bool:
	var d: Dictionary = PIECES[kind]
	if not d.has("cost") or placed(kind) + spare(kind) >= int(d.max):
		return false
	for k in d.cost:
		if HomeBase.have(k, at) < int(d.cost[k]):
			return false
	return true


## Sets `p` down: from what's put away, else built then and there. False if it can't be.
func add(p: Dictionary, room: Dictionary, at: Vector2i) -> bool:
	if not fits(p, room):
		return false
	if spare(p.kind) > 0:
		if not PIECES[p.kind].has("gear"):
			stored[p.kind] = int(stored[p.kind]) - 1
	elif can_make(p.kind, at):
		var cost: Dictionary = PIECES[p.kind].cost
		for k in cost:
			HomeBase.use(k, int(cost[k]), at)
		WorldClock.advance(BUILD_MIN)
		Camp.drain(2.0)
	else:
		return false
	pieces.append(p)
	return true


## Takes a piece up and puts it away. What was on it comes back to you.
func put_away(p: Dictionary) -> void:
	for i in pieces.size():
		if is_same(pieces[i], p):
			pieces.remove_at(i)
			break
	if not PIECES[p.kind].has("gear"):
		stored[p.kind] = int(stored.get(p.kind, 0)) + 1
	if p.kind == "pegs":
		hung.resize(mini(hung.size(), peg_room()))
		GameState.equipment_changed.emit()


# ------------------------------------------------------------ rods, chest, shelves

func peg_room() -> int:
	return placed("pegs") * RODS_PER_PEGS


func is_hung(id: StringName) -> bool:
	return String(id) in hung


## Hangs a rod up. The last one stays with you.
func hang(id: StringName) -> bool:
	var with_you := GameState.rod_choices()
	if is_hung(id) or not id in GameState.owned_rods or hung.size() >= peg_room() or with_you.size() < 2:
		return false
	hung.append(String(id))
	if GameState.equipped_rod == id:
		GameState.equipped_rod = GameState.rod_choices()[0]
	GameState.equipment_changed.emit()
	return true


func take_down(id: StringName) -> void:
	hung.erase(String(id))
	GameState.equipment_changed.emit()


func meals() -> int:
	var n := 0
	for k in chest.food:
		n += int(chest.food[k])
	return n


func in_chest(what: String, id: StringName) -> int:
	return int(chest[what].get(String(id), 0))


## One meal from your pack into the chest, or back out. A cooked fish keeps its size.
func store_food(id: StringName, put_in: bool) -> bool:
	var key := String(id)
	if put_in:
		if int(Camp.food.get(id, 0)) <= 0 or meals() >= CHEST_MEALS:
			return false
		if id == &"cooked_fish":
			Camp._sync_cooked()
			chest.cooked.append(Camp.cooked.pop_back())
		Camp.food[id] = int(Camp.food[id]) - 1
		if Camp.food[id] <= 0:
			Camp.food.erase(id)
		chest.food[key] = in_chest("food", id) + 1
	else:
		if in_chest("food", id) <= 0 or Camp.food_count() >= Camp.food_capacity():
			return false
		_less("food", key, 1)
		Camp.food[id] = int(Camp.food.get(id, 0)) + 1
		if id == &"cooked_fish":
			Camp.cooked.append(chest.cooked.pop_back() if not chest.cooked.is_empty() else {"species": "", "weight": 0.6})
	Camp.changed.emit()
	return true


## All of a lure or bait into the chest, or back out. One of what's tied on stays with you.
func store_tackle(id: StringName, put_in: bool) -> bool:
	var key := String(id)
	if put_in:
		var n := GameState.lure_count(id) - (1 if GameState.equipped_lure == id else 0)
		if n <= 0:
			return false
		chest.tackle[key] = in_chest("tackle", id) + n
		GameState.tackle[id] = GameState.lure_count(id) - n
		if GameState.tackle[id] <= 0:
			GameState.tackle.erase(id)
		GameState.tackle_changed.emit()
		return true
	var out := in_chest("tackle", id)
	if out <= 0:
		return false
	_less("tackle", key, out)
	GameState.add_tackle(id, out)
	return true


func _less(what: String, key: String, n: int) -> void:
	chest[what][key] = int(chest[what][key]) - n
	if chest[what][key] <= 0:
		chest[what].erase(key)


## Something you own set out on a shelf to look at, or taken off it (it's still yours to use).
func show_on(shelf: Dictionary, id: String) -> bool:
	var on: Array = shelf.get_or_add("show", [])
	if id in on:
		on.erase(id)
		return true
	if on.size() >= SHELF_HOLDS:
		return false
	for p in pieces:   # (off any other shelf)
		if p.has("show"):
			p.show.erase(id)
	on.append(id)
	return true


# ------------------------------------------------------------ save

func to_dict() -> Dictionary:
	return {"pieces": pieces.duplicate(true), "stored": stored.duplicate(), "chest": chest.duplicate(true),
		"hung": hung.duplicate(), "light": light, "furnished": furnished}


func from_dict(d: Dictionary) -> void:
	pieces.clear()
	for p in d.get("pieces", []):
		if not PIECES.has(p.get("kind", "")):
			continue
		var q := {"kind": String(p.kind)}
		for k in ["x", "y", "rot", "slot"]:
			if p.has(k):
				q[k] = int(p[k])
		if p.has("show"):
			q["show"] = Array(p.show)
		pieces.append(q)
	stored.clear()
	var st: Dictionary = d.get("stored", {})
	for k in st:
		stored[k] = int(st[k])
	var c: Dictionary = d.get("chest", {})
	chest = {"food": {}, "tackle": {}, "cooked": Array(c.get("cooked", [])).duplicate(true)}
	for what in ["food", "tackle"]:
		var from: Dictionary = c.get(what, {})
		for k in from:
			chest[what][String(k)] = int(from[k])
	hung = Array(d.get("hung", [])).duplicate()
	light = bool(d.get("light", true))
	furnished = bool(d.get("furnished", false))
