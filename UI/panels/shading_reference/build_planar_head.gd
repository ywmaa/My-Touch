extends SceneTree

## Rebuilds the saved study head mesh. Run from the project folder:
##   godot --headless --path . --script res://UI/panels/shading_reference/build_planar_head.gd

func _initialize():
	var start := Time.get_ticks_msec()
	var mesh := PlanarHeadBuilder.build()
	var error := ResourceSaver.save(mesh, PlanarHeadBuilder.HEAD_MESH_PATH, ResourceSaver.FLAG_COMPRESS)
	print("Built the head in %d ms, saved to %s (error %d)" % [Time.get_ticks_msec() - start, PlanarHeadBuilder.HEAD_MESH_PATH, error])
	quit()
