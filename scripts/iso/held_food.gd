class_name HeldFood
extends Node3D
## Something to eat or drink, as it's held: standing on y 0 in rig metres, the end that goes
## to the mouth up. The models are the ones in the menus (ItemView, CookView), turned up on
## end. Food is bitten away from the top (set_left); a cup, can or bag is tipped up instead.

const TIPPED := [&"coffee", &"canned_stew", &"trail_mix"]
const GROW := 1.22             # (the storybook hands are bigger than life)
## How tall each is held up (metres), and what shows inside a bite.
const TALL := {&"sandwich": 0.115, &"fish_sandwich": 0.125, &"coffee": 0.12, &"canned_stew": 0.105, &"trail_mix": 0.15, &"apples": 0.085}
const INSIDE := {&"sandwich": Color("e9dcb8"), &"fish_sandwich": Color("f2ead6"), &"cooked_fish": Color("f0dfc4"), &"apples": Color("f6eccb")}

## How far up it the hand goes, where that isn't the usual place.
const GRIP := {&"cooked_fish": 0.14, &"apples": -0.06}

var tall := 0.1                # its height
var grip := 0.04               # where the hand goes round it, up from the bottom
var thick := 0.03              # half as thick as it is there, front to back
var tipped := false
var _edges := []               # [material, its uniform for the height left]
static var _shaders := {}      # a food's own shader -> the same with bites out of it
## (as in bitten.gdshader)
const CUT_HEAD := """uniform vec4 food_inside : source_color = vec4(1.0);
uniform mat4 food_to;
uniform float food_edge = 10.0;
uniform float food_bite = 0.03;
varying vec3 food_at;

"""
const CUT := """	float food_k = fract(food_at.x / food_bite + 0.25) - 0.5;
	if (food_at.y > food_edge + food_bite * (0.5 - sqrt(max(0.0, 0.25 - food_k * food_k))) * 0.9) {
		discard;
	}
"""
var _whole: Node3D             # (parts that can't be bitten shrink instead)
var _left := 1.0


static func make(held: Dictionary) -> HeldFood:
	var h := HeldFood.new()
	h._build(held)
	return h


func _build(held: Dictionary) -> void:
	var id := StringName(held.get("id", ""))
	var f: FoodData = DB.food.get(id)
	tipped = id in TIPPED
	var m: Node3D
	var up: float = TALL.get(id, 0.1) * GROW
	match id:
		&"cooked_fish":
			var sp := CookedFish.species(held)
			up = clampf(CookedFish.length(held) * 0.0254, 0.17, 0.32)
			m = CookedFish.whole(sp)
			m.rotation.z = PI / 2.0      # by the tail, nose up
		&"apples":
			m = apple()
		&"coffee" when bool(held.get("mug", false)):
			m = CoffeeKit.mug()
			m.get_node("Coffee").visible = true
			up = 0.071 * GROW
		_:
			m = ItemView.model_for(f)
			for mi in m.find_children("*", "MeshInstance3D", true, false):
				var sm := (mi as MeshInstance3D).material_override as ShaderMaterial
				if sm and sm.shader and sm.shader.resource_path.ends_with("cling_wrap.gdshader"):
					mi.get_parent().remove_child(mi)     # (unwrapped)
					mi.queue_free()
			if id == &"trail_mix":
				m.rotation.y = -PI / 2.0             # (built with its face to the side)
			if id in [&"sandwich", &"fish_sandwich"]:
				var flat := m
				m = Node3D.new()
				m.add_child(flat)
				flat.rotation = Vector3(PI / 2.0, 0, 0)  # stood on its crust, a slice to each side
	_whole = Node3D.new()
	add_child(_whole)
	_whole.add_child(m)
	var b := ItemView._bounds(_whole)
	var k := up / maxf(b.size.y, 0.001)
	m.scale *= k
	m.position = m.position * k - Vector3(b.get_center().x, b.position.y, b.get_center().z) * k
	tall = up
	grip = up * (float(GRIP[id]) if GRIP.has(id) else 0.45 if tipped else 0.2)
	thick = clampf(b.size.z * k * 0.5, 0.012, 0.045)
	if not tipped:
		_make_bitten(INSIDE.get(id, Color("e9dcb8")), clampf(b.size.x * k * 0.42, 0.025, 0.05))


## Every plain material swapped for the same thing with bites out of it.
func _make_bitten(inside: Color, bite: float) -> void:
	for n in _whole.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		var to := ItemView._rel(self, mi)
		var set_on := []
		for s in mi.mesh.get_surface_count():
			var was := mi.material_override if mi.material_override else mi.get_active_material(s)
			var std := was as BaseMaterial3D
			if was is ShaderMaterial:
				var own := _bitten_copy(was)
				if own:
					own.set_shader_parameter("food_inside", Color(inside, 0.0 if float(was.get_shader_parameter("fins") if was.get_shader_parameter("fins") != null else 0.0) > 0.5 else 1.0))   # (a fin has no inside)
					own.set_shader_parameter("food_to", to)
					own.set_shader_parameter("food_bite", bite)
					set_on.append([s, own])
					_edges.append([own, "food_edge"])
				continue
			if std == null:
				continue
			if std.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA and std.albedo_color.a < 0.95:
				mi.visible = false     # (a mark or a film laid over it: it would hang in the air)
				continue
			var sm := ShaderMaterial.new()
			sm.shader = preload("res://assets/shaders/bitten.gdshader")
			if std.albedo_texture:
				sm.set_shader_parameter("tex", std.albedo_texture)
			var tint := std.albedo_color
			var over := mi.material_overlay as BaseMaterial3D
			if over:                   # (browned: mixed in here, the overlay can't be bitten)
				tint = tint.lerp(over.albedo_color, over.albedo_color.a)
			tint.a = 1.0
			sm.set_shader_parameter("tint", tint)
			sm.set_shader_parameter("inside", inside)
			sm.set_shader_parameter("rough", std.roughness)
			sm.set_shader_parameter("vertex_colors", std.vertex_color_use_as_albedo)
			sm.set_shader_parameter("to_food", to)
			sm.set_shader_parameter("bite", bite)
			sm.set_shader_parameter("vertex_srgb", std.vertex_color_is_srgb)
			set_on.append([s, sm])
			_edges.append([sm, "edge"])
		if not set_on.is_empty():
			mi.material_override = null
			mi.material_overlay = null
			for pair in set_on:
				mi.set_surface_override_material(pair[0], pair[1])


## A food with a shader of its own (the cooked skin, the fillet): the same material, its
## shader rewritten to stop at the bite line and show `food_inside` behind it. Null if the
## shader isn't laid out in a way this can add to.
static func _bitten_copy(was: ShaderMaterial) -> ShaderMaterial:
	var code := was.shader.code
	if not _shaders.has(was.shader):
		var cut: Shader = null
		if code.contains("void vertex() {") and code.contains("void fragment() {") and code.strip_edges().ends_with("}"):
			code = code.replace("void vertex() {", CUT_HEAD + "void vertex() {\n\tfood_at = (food_to * vec4(VERTEX, 1.0)).xyz;")
			code = code.replace("void fragment() {", "void fragment() {\n" + CUT)
			code = code.strip_edges()
			code = code.left(code.length() - 1) + "\tif (!FRONT_FACING && food_inside.a > 0.5) {\n\t\tALBEDO = food_inside.rgb;\n\t}\n}\n"
			cut = Shader.new()
			cut.code = code
		_shaders[was.shader] = cut
	if _shaders[was.shader] == null:
		return null
	var m := was.duplicate() as ShaderMaterial
	m.shader = _shaders[was.shader]
	for u in was.shader.get_shader_uniform_list():
		var v = was.get_shader_parameter(u.name)
		if v != null:
			m.set_shader_parameter(u.name, v)
	return m


## How much of it there is still to eat, 1 to 0.
func set_left(k: float) -> void:
	_left = clampf(k, 0.0, 1.0)
	if tipped:
		return
	if _edges.is_empty():
		_whole.scale = Vector3.ONE * lerpf(0.45, 1.0, _left)
		return
	for e in _edges:
		(e[0] as ShaderMaterial).set_shader_parameter(e[1], top() if _left < 1.0 else 10.0)


## The height of what's left: where the mouth goes.
func top() -> float:
	if tipped:
		return tall
	if _edges.is_empty():
		return tall * lerpf(0.45, 1.0, _left)
	return lerpf(grip + 0.02, tall, _left)


## An apple off the old trees, its stem up.
static func apple() -> Node3D:
	var n := Node3D.new()
	var skin := Color("a8291f")
	ItemView._add(n, ItemView._sph(0.038), Vector3(0, 0.036, 0), skin, Vector3(1.06, 0.95, 1.06))
	ItemView._add(n, ItemView._cyl(0.0016, 0.0012, 0.018), Vector3(0.002, 0.078, 0), Color("4a3420"), Vector3.ONE, Vector3(0, 0, -0.25))
	return n
