class_name WeatherFog
extends CanvasLayer
## Drifting mist and low cloud over the 3D world, drawn as soft wisps pinned to the
## ground (so they stay put when the camera pans, and slide past on the wind), in
## three layers at different heights for depth. It sits under the painterly filter,
## so the wisps get brushed like everything else.
## Replaces the old flat distance fog, which under the orthographic camera was one
## even veil over the whole screen.

var world: Node3D   # IsoWorld
var rect: ColorRect
var mat: ShaderMaterial
## 0..1: mist that hugs the water (dawn steam fog off the pond)
var mist := 0.0
## 0..1: low cloud and drizzle haze over everything
var cloud := 0.0
var color := Color(0.9, 0.92, 0.95)
var shade := Color(0.6, 0.65, 0.72)
var wind := Vector2(0.35, 0.12)   # ground units per second


func setup(w: Node3D, map: LakeMap) -> void:
	world = w
	layer = -1   # over the 3D view, under the painterly pass and the HUD
	rect = ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mat = ShaderMaterial.new()
	mat.shader = load("res://assets/shaders/weather_fog.gdshader")
	rect.material = mat
	add_child(rect)
	# where the water is, blurred, so morning mist gathers over the pond and thins over land
	var img := Image.create(map.width, map.height, false, Image.FORMAT_L8)
	for y in map.height:
		for x in map.width:
			img.set_pixel(x, y, Color.WHITE if map.is_water(Vector2i(x, y)) else Color.BLACK)
	img.resize(maxi(1, map.width / 6), maxi(1, map.height / 6), Image.INTERPOLATE_BILINEAR)
	mat.set_shader_parameter("water_mask", ImageTexture.create_from_image(img))
	mat.set_shader_parameter("map_size", Vector2(map.width, map.height))


func update_view(camera: Camera3D, target: Vector3) -> void:
	var on: bool = world.visible and camera.current and (mist + cloud) > 0.005
	visible = on
	if not on:
		return
	# the screen <-> ground mapping, measured around the camera target
	var vs := camera.get_viewport().get_visible_rect().size
	var a := Vector3(roundf(target.x), 0.0, roundf(target.z))
	var o := camera.unproject_position(a) / vs
	mat.set_shader_parameter("anchor", Vector2(a.x, a.z))
	mat.set_shader_parameter("o", o)
	mat.set_shader_parameter("ex", camera.unproject_position(a + Vector3.RIGHT) / vs - o)
	mat.set_shader_parameter("ez", camera.unproject_position(a + Vector3.BACK) / vs - o)
	mat.set_shader_parameter("ey", camera.unproject_position(a + Vector3.UP) / vs - o)
	mat.set_shader_parameter("mist", mist)
	mat.set_shader_parameter("cloud", cloud)
	mat.set_shader_parameter("fog_color", Vector3(color.r, color.g, color.b))
	mat.set_shader_parameter("fog_shade", Vector3(shade.r, shade.g, shade.b))
	mat.set_shader_parameter("wind", wind)
