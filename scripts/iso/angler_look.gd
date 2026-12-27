class_name AnglerLook
extends RefCounted
## What your angler looks like: body, build, skin, hair, facial hair and clothes.
## Picked on the Create an Angler screen (scripts/ui/angler_editor.gd), worn by the
## angler model (scripts/iso/angler_model.gd), and kept as angler.json with the save file
## it belongs to (GameState.use_file), so every story has its own angler.
##
## A look is a plain Dictionary, e.g.
##   {"body": "m", "build": "normal", "skin": "Fair", "hair": "Short", "hair_color": "Brown",
##    "beard": "Stubble", "hat": "Cap", "hat_color": "Red", "top": "Flannel", "top_color": "Red",
##    "vest": "", "vest_color": "Khaki", "jacket": "", "jacket_color": "Green",
##    "bottom": "Pants", "bottom_color": "Jeans"}
## Styles are the model's mesh variants (Hat_CapBack -> "CapBack"), "" for none.

## (tests use their own file so they never touch the player's angler)
const TEST_PATH := "user://test_angler.json"

## The editor's rows, top to bottom. "options" are [value, label]; "color" names the
## look key the row's colour is kept in (Square / the swatch cycles it).
const ROWS := [
	{"key": "body", "label": "Body", "options": [["m", "Male"], ["f", "Female"]]},
	{"key": "build", "label": "Build", "options": [["thin", "Thin"], ["normal", "Normal"], ["heavy", "Heavy"]]},
	{"key": "skin", "label": "Skin", "options": [["Light", "Light"], ["Fair", "Fair"], ["Tan", "Tan"], ["Brown", "Brown"], ["Dark", "Dark"]]},
	{"key": "eyes", "label": "Eyes", "options": [["Brown", "Brown"], ["Hazel", "Hazel"], ["Green", "Green"], ["Blue", "Blue"], ["Gray", "Gray"]]},
	{"key": "hair", "label": "Hair", "color": "hair_color", "options": [["", "Bald"], ["Buzz", "Buzz cut"], ["Short", "Short"], ["Medium", "Medium"], ["Long", "Long"], ["Ponytail", "Ponytail"], ["Bun", "Bun"]]},
	{"key": "beard", "label": "Facial hair", "color": "hair_color", "options": [["", "None"], ["Stubble", "Stubble"], ["Moustache", "Moustache"], ["Horseshoe", "Horseshoe"], ["Goatee", "Goatee"], ["Full", "Full beard"]]},
	{"key": "hat", "label": "Hat", "color": "hat_color", "options": [["", "None"], ["Cap", "Ball cap"], ["CapBack", "Backward cap"], ["CapSide", "Sideways cap"], ["Trucker", "Trucker cap"], ["TruckerBack", "Backward trucker"], ["TruckerSide", "Sideways trucker"], ["Bucket", "Fisherman's"], ["Beanie", "Beanie"]]},
	{"key": "top", "label": "Shirt", "color": "top_color", "options": [["Tank", "Tank top"], ["Tee", "T-shirt"], ["Flannel", "Flannel"], ["LongSleeve", "Long sleeve"]]},
	{"key": "vest", "label": "Vest", "color": "vest_color", "options": [["", "None"], ["Fishing", "Fishing vest"]]},
	{"key": "bottom", "label": "Bottoms", "color": "bottom_color", "options": [["Pants", "Pants"], ["Shorts", "Shorts"], ["Overalls", "Overalls"]]},
]
## Waders and the rain jacket are gear, bought and put on in play, not picked here: the
## model takes them as `worn` (AnglerModel.apply, Angler.restyle), laid over the look.
const GEAR := {"bottom": ["Waders"], "jacket": ["Rain"]}

## Colours multiply the model's light neutral textures (1, 1, 1 leaves a texture as painted).
const SKIN := {"Light": Color(1.0, 0.93, 0.90), "Fair": Color(0.93, 0.86, 0.81), "Tan": Color(0.88, 0.76, 0.66),
	"Brown": Color(0.66, 0.52, 0.42), "Dark": Color(0.44, 0.34, 0.28)}
const HAIR := [["Brown", Color(0.47, 0.32, 0.21)], ["Black", Color(0.17, 0.14, 0.13)], ["Blonde", Color(1.0, 0.86, 0.58)],
	["Red", Color(0.80, 0.38, 0.20)], ["Gray", Color(0.84, 0.83, 0.82)]]
const EYES := {"Brown": Color(0.36, 0.21, 0.12), "Hazel": Color(0.52, 0.40, 0.20), "Green": Color(0.36, 0.47, 0.28),
	"Blue": Color(0.31, 0.42, 0.52), "Gray": Color(0.42, 0.46, 0.48)}
## Colour names that are a pattern, not a tint (the cloth shader draws it).
const CAMO := "Camo"
const _BRIGHT := [["White", Color(1.0, 1.0, 1.0)], ["Gray", Color(0.55, 0.56, 0.57)], ["Navy", Color(0.20, 0.25, 0.42)],
	["Red", Color(0.80, 0.20, 0.17)], ["Green", Color(0.27, 0.45, 0.28)], ["Tan", Color(0.80, 0.70, 0.52)], ["Black", Color(0.18, 0.18, 0.19)],
	["Camo", Color(1.0, 1.0, 1.0)]]   # (Camo: AnglerModel paints the pattern; see CAMO)
## style -> [colour name, colour]; the first is the default
const CLOTH := {
	"Cap": [["Red", Color(0.82, 0.21, 0.17)], ["Navy", Color(0.20, 0.25, 0.42)], ["Green", Color(0.27, 0.45, 0.28)],
		["Khaki", Color(0.80, 0.72, 0.54)], ["Blaze", Color(1.0, 0.42, 0.10)], ["Black", Color(0.18, 0.18, 0.19)],
		["Gray", Color(0.60, 0.61, 0.62)], ["Faded", Color(0.50, 0.60, 0.72)], ["Camo", Color(1.0, 1.0, 1.0)]],
	"Trucker": [["Navy", Color(0.20, 0.27, 0.46)], ["Red", Color(0.76, 0.20, 0.17)], ["Green", Color(0.25, 0.43, 0.29)],
		["Brown", Color(0.45, 0.32, 0.22)], ["Black", Color(0.18, 0.18, 0.19)], ["Gold", Color(0.90, 0.66, 0.22)]],
	"Bucket": [["Khaki", Color(0.82, 0.75, 0.58)], ["Olive", Color(0.50, 0.53, 0.36)], ["Tan", Color(0.70, 0.58, 0.42)], ["Navy", Color(0.22, 0.27, 0.42)]],
	"Beanie": [["Blaze", Color(1.0, 0.42, 0.10)], ["Gray", Color(0.55, 0.56, 0.57)], ["Red", Color(0.78, 0.18, 0.16)],
		["Navy", Color(0.20, 0.25, 0.42)], ["Green", Color(0.27, 0.45, 0.28)]],
	"Tank": _BRIGHT, "Tee": _BRIGHT, "LongSleeve": _BRIGHT,
	"Flannel": [["Red", Color(0.86, 0.22, 0.18)], ["Green", Color(0.33, 0.52, 0.33)], ["Blue", Color(0.30, 0.42, 0.70)],
		["Brown", Color(0.62, 0.42, 0.26)], ["Gray", Color(0.60, 0.61, 0.62)], ["Gold", Color(0.90, 0.70, 0.30)]],
	"Fishing": [["Khaki", Color(0.82, 0.75, 0.58)], ["Olive", Color(0.50, 0.53, 0.36)], ["Tan", Color(0.70, 0.58, 0.42)], ["Blaze", Color(1.0, 0.42, 0.10)]],
	"Rain": [["Green", Color(0.28, 0.45, 0.30)], ["Navy", Color(0.20, 0.26, 0.44)], ["Yellow", Color(0.98, 0.80, 0.22)],
		["Red", Color(0.78, 0.18, 0.16)], ["Gray", Color(0.50, 0.51, 0.52)]],
	"Pants": [["Jeans", Color(0.36, 0.45, 0.62)], ["Khaki", Color(0.80, 0.72, 0.54)], ["Olive", Color(0.48, 0.51, 0.35)],
		["Brown", Color(0.50, 0.38, 0.27)], ["Black", Color(0.22, 0.22, 0.23)]],
	"Shorts": [["Khaki", Color(0.80, 0.72, 0.54)], ["Jeans", Color(0.36, 0.45, 0.62)], ["Olive", Color(0.48, 0.51, 0.35)], ["Navy", Color(0.22, 0.27, 0.42)]],
	"Waders": [["Olive", Color(0.46, 0.49, 0.33)], ["Tan", Color(0.66, 0.58, 0.44)], ["Brown", Color(0.45, 0.36, 0.26)], ["Gray", Color(0.47, 0.48, 0.47)]],
	"Overalls": [["Denim", Color(0.38, 0.48, 0.66)], ["Dark", Color(0.22, 0.28, 0.42)], ["Duck", Color(0.70, 0.52, 0.32)]],
}

## The badge on the front of a cap goes with its colour: [tile in tex/badges.png, thread
## colour]. A clear thread colour keeps the badge's own paint.
const BADGES := {
	"Cap": {"Red": [0, Color(0.96, 0.94, 0.88)], "Navy": [3, Color(0.93, 0.90, 0.82)], "Green": [2, Color(0.95, 0.90, 0.74)],
		"Khaki": [4, Color(0, 0, 0, 0)], "Blaze": [1, Color(0.16, 0.15, 0.15)], "Black": [5, Color(0, 0, 0, 0)],
		"Gray": [0, Color(0.16, 0.20, 0.32)], "Faded": [6, Color(0, 0, 0, 0)], "Camo": [1, Color(1.0, 0.50, 0.14)]},
	"Trucker": {"Navy": [0, Color(0.17, 0.23, 0.42)], "Red": [5, Color(0, 0, 0, 0)], "Green": [2, Color(0.18, 0.34, 0.22)],
		"Brown": [4, Color(0, 0, 0, 0)], "Black": [7, Color(0.15, 0.15, 0.16)], "Gold": [1, Color(0.30, 0.20, 0.10)]},
}
## Faces of their own, one glb each (assets/models/angler/face_<name>.glb): the bait shop
## owners. Set by whoever dresses them, never offered on the Create an Angler screen.
const FACES := ["bruce", "harry", "ralph"]

const DEFAULT := {"body": "m", "build": "normal", "skin": "Fair", "eyes": "Brown", "hair": "Short", "hair_color": "Brown",
	"beard": "Stubble", "hat": "Cap", "hat_color": "Red", "top": "Flannel", "top_color": "Red",
	"vest": "", "vest_color": "Khaki", "jacket": "", "jacket_color": "Green",
	"bottom": "Pants", "bottom_color": "Jeans"}

static var _current := {}
static var _path := TEST_PATH


## Reads and keeps the angler in this file from now on (another save file was picked).
static func use(path: String) -> void:
	_path = path
	_current = {}


## The angler as saved (or the default one).
static func current() -> Dictionary:
	if _current.is_empty():
		_current = complete(_read())
	return _current.duplicate()


static func _read() -> Dictionary:
	if not FileAccess.file_exists(_path):
		return {}
	var f := FileAccess.open(_path, FileAccess.READ)
	var d = JSON.parse_string(f.get_as_text()) if f else null
	return d if d is Dictionary else {}


static func save(look: Dictionary) -> void:
	_current = complete(look)
	var f := FileAccess.open(_path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(_current, "\t"))


## Fills in anything missing and drops anything the model doesn't have.
static func complete(look: Dictionary) -> Dictionary:
	var out := DEFAULT.duplicate()
	for row in ROWS:
		var k: String = row.key
		if look.has(k) and _values(row).has(String(look[k])):
			out[k] = String(look[k])
	if FACES.has(String(look.get("face", ""))):
		out.face = String(look.face)
	for k in ["hair_color", "hat_color", "top_color", "vest_color", "jacket_color", "bottom_color"]:
		if look.has(k):
			out[k] = String(look[k])
	for row in ROWS:
		if row.has("color"):
			var names := color_names(row.color, out)
			if not names.is_empty() and not names.has(out[row.color]):
				out[row.color] = names[0]
	return out


## The look with gear put on over it: `worn` is e.g. {"bottom": "Waders", "jacket": "Rain"},
## with "bottom_color" / "jacket_color" if the gear has a colour of its own.
static func dressed(look: Dictionary, worn: Dictionary) -> Dictionary:
	var out := complete(look)
	for k in GEAR:
		if GEAR[k].has(String(worn.get(k, ""))):
			out[k] = String(worn[k])
			var names := color_names(k + "_color", out)
			var c := String(worn.get(k + "_color", ""))
			out[k + "_color"] = c if names.has(c) else names[0]
	return out


static func _values(row: Dictionary) -> Array:
	return row.options.map(func(o): return String(o[0]))


static func row(key: String) -> Dictionary:
	for r in ROWS:
		if r.key == key:
			return r
	return {}


## The palette a colour key offers for the style worn now: [[name, Color], ...].
static func palette(color_key: String, look: Dictionary) -> Array:
	if color_key == "hair_color":
		return HAIR
	var style: String = look.get(color_key.trim_suffix("_color"), "")
	return CLOTH.get(cap_kind(style), [])


## A cap is the same cap whichever way round it is worn: "TruckerBack" -> "Trucker".
static func cap_kind(style: String) -> String:
	return style.trim_suffix("Back").trim_suffix("Side") if style.begins_with("Cap") or style.begins_with("Trucker") else style


## The badge for the cap worn: [tile, thread colour], or [] for none.
static func badge(look: Dictionary) -> Array:
	return (BADGES.get(cap_kind(String(look.get("hat", ""))), {}) as Dictionary).get(look.get("hat_color", ""), [])


static func color_names(color_key: String, look: Dictionary) -> Array:
	return palette(color_key, look).map(func(p): return String(p[0]))


static func color_of(color_key: String, look: Dictionary) -> Color:
	var pal := palette(color_key, look)
	for p in pal:
		if p[0] == look.get(color_key, ""):
			return p[1]
	return pal[0][1] if not pal.is_empty() else Color.WHITE


static func skin_color(look: Dictionary) -> Color:
	return SKIN.get(look.get("skin", "Fair"), Color.WHITE)


static func eye_color(look: Dictionary) -> Color:
	return EYES.get(look.get("eyes", "Brown"), EYES.Brown)


## Moves `key` (a row's style, or a colour key) `dir` steps through its choices, wrapping.
static func step(look: Dictionary, key: String, dir: int) -> Dictionary:
	var out := look.duplicate()
	var r := row(key)
	var vals: Array = _values(r) if not r.is_empty() else color_names(key, look)
	if vals.is_empty():
		return out
	var i := vals.find(String(out.get(key, vals[0])))
	out[key] = vals[(i + dir + vals.size()) % vals.size()]
	if key == "body" and out.body == "f" and look.body == "m":
		out.beard = ""          # (switching to a female body starts clean-shaven; facial hair is still on offer)
	return complete(out)


## A random angler (Triangle on the editor).
static func random(rng: RandomNumberGenerator) -> Dictionary:
	var out := {}
	for r in ROWS:
		out[r.key] = r.options[rng.randi() % r.options.size()][0]
	if out.body == "f" and rng.randf() < 0.9:
		out.beard = ""
	if rng.randf() < 0.5:
		out.vest = ""
	out = complete(out)
	for r in ROWS:
		if r.has("color"):
			var names := color_names(r.color, out)
			if not names.is_empty():
				out[r.color] = names[rng.randi() % names.size()]
	return out
