extends SceneTree
## The bait shop's driveway and dirt lot (Booker, 2026-12-17).
##   godot -s tests/shop_lot_shots.gd   (tests/screenshots/shop_lot_*.png)

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(1.0).timeout
	if main.help.visible:
		main.help.close()
	main.overworld.player.position = Vector2(71.0, 148.5) * 16.0
	for z in [[12.0, 0.0, "near"], [18.0, 0.8, "turned"]]:
		main.iso.zoom = z[0]
		main.iso.yaw = z[1]
		await create_timer(2.0).timeout
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://tests/screenshots/shop_lot_%s.png" % z[2]))
	quit()
