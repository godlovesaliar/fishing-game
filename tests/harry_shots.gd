extends SceneTree
## Harry's shop at the 'Gwam (boathouse interior): godot -s tests/harry_shots.gd

func _initialize() -> void:
	_run.call_deferred()


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://tests/screenshots/harry_" + n + ".png"))


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/screenshots"))
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.0)
	if main.help.visible:
		main.help.close()
	var gs = root.get_node("GameState")
	gs.map_id = &"agawam_mill_pond"
	root.get_node("Story").talks = false
	main._open_menu(main.shop)
	await _wait(1.6)
	await _shot("wall")
	main.shop.go_to(0)
	main.shop.view.bay = -1
	await _wait(1.4)
	await _shot("left_end")
	main.shop.view.bay = 0
	main.shop.to_register()
	await _wait(1.4)
	await _shot("register")
	var k = main.shop.view.keep
	var sk = k.skeleton
	var bd = load("res://scripts/ui/shop_packs.gd").part("SH_Board")
	for i in bd.mesh.get_surface_count():
		print("board surf ", i, " ", bd.mesh.surface_get_material(i), " ", bd.mesh.surface_get_material(i).resource_name if bd.mesh.surface_get_material(i) else "")
	print("sk scale ", sk.global_transform.basis.get_scale())
	for bn in ["mixamorig_Head", "mixamorig_LeftEye", "mixamorig_RightEye", "mixamorig_HeadTop_End"]:
		var bi = sk.find_bone(bn)
		print(bn, " ", bi, " ", sk.get_bone_global_pose(bi).origin if bi >= 0 else "")
	var cam := Camera3D.new()
	k.get_parent().add_child(cam)
	var hp: Vector3 = (sk.global_transform * sk.get_bone_global_pose(sk.find_bone("mixamorig_Head"))).origin
	cam.fov = 30
	cam.look_at_from_position(hp + Vector3(0.35, 0.05, 0.9), hp + Vector3(0, 0.05, 0), Vector3.UP)
	cam.current = true
	await _wait(0.5)
	await _shot("face")
	cam.look_at_from_position(hp + Vector3(0.0, 0.08, 0.7), hp + Vector3(0, 0.08, 0), Vector3.UP)
	await _wait(0.3)
	await _shot("front")
	quit()


static func dbg(view) -> void:
	pass
