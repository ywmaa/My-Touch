class_name BuiltinCommands

## The app's commands, registered in the Commands autoload. A new feature adds its commands here
## (description, typed parameters, an example), unless the automatic ones cover it: tool
## settings (<tool>.set / .get), tool actions (function settings) and menu items (menu.*).


## Tool buttons that aren't tools (they act when pressed, see ToolsManager.assign_tool).
const BUTTON_TOOLS := ["add_layer", "layer_properties", "toggle_drawer", "layers_panel", "undo", "redo"]

## Layer types layer.add can make, and their scripts.
## Layer properties layer.set accepts besides the inspector ones (shown in the layers tree).
const LAYER_EXTRA_PROPERTIES := {
	"hidden": {"name": "hidden", "type": "bool", "description": "hide the layer"},
	"name": {"name": "name", "type": "string", "description": "rename the layer"},
}

## The kinds layer.add makes: object layers of that type (their ready-made graph), or a class of their own.
const NEW_LAYER_TYPES := {
	"RASTER": base_layer.LAYER_TYPE.RASTER,
	"LIGHT": "res://src/layers/light_layer.gd",
	"BRUSH": base_layer.LAYER_TYPE.BRUSH,
	"GRADIENT": base_layer.LAYER_TYPE.GRADIENT,
	"TEXT": base_layer.LAYER_TYPE.TEXT,
	"POST_PROCESS": "res://src/layers/post_process_layer.gd",
	"SELECTION": "res://src/layers/selection_layer.gd",
	"LIGHT_3D": "res://src/layers/light_3d_layer.gd",
	"OBJECT": base_layer.LAYER_TYPE.OBJECT,
}

static func register_all(r):
	# --- api
	r.register("api.describe", "Describes the app for AI models and scripts: how to call commands, every command with its parameters, the tools, the layer types and the open project.",
		[MTCommand.param("format", "enum", "json: everything; mcp: the commands as MCP tools; markdown: API.md", "json", {"options": ["json", "mcp", "markdown"]})],
		func(a): return [r.describe(), r.describe_mcp(), r.describe_markdown()][a.format]) \
		.with_result("the description (a dictionary, a list of tools or Markdown text)") \
		.with_examples(["api.describe", "api.describe format=mcp"])
	r.register("script.run", "Runs command lines like a script file: one command per line or several separated by ;, # comments. Stops at the first error. Handy to do many steps in one call.",
		[MTCommand.param("text", "string", "the command lines"),
		MTCommand.param("one_undo_step", "bool", "undo (and redo) everything the script changed in one step", true)],
		func(a): return await script_run(r, a)) \
		.with_result("{ok, results: [...], error, line}").with_examples(["script.run text=\"layer.add type=RASTER name=sky; selection.all; selection.fill color=#88ccff\""])
	r.register("api.commands", "Lists the names of all commands.", [],
		func(_a): return Array(r.get_command_names())).with_result("list of command names")

	# --- project
	r.register("project.new", "Creates a new project (canvas) and makes it the current one.",
		[MTCommand.param("width", "int", "canvas width in pixels", 1920, {"min": 1, "max": 16384}),
		MTCommand.param("height", "int", "canvas height in pixels", 1080, {"min": 1, "max": 16384}),
		MTCommand.param("name", "string", "project name", "unnamed"),
		MTCommand.param("default_layer", "bool", "add the default image layer", false)],
		func(a): return project_new(a)) \
		.with_result("the project state (as project.info)") \
		.with_examples(["project.new width=800 height=600 name=sketch"])
	r.register("project.info", "The open project: canvas size, layers tree (with each layer's properties), active layer, current tool.", [],
		func(_a): return project_state() if ToolsManager.current_project else MTCommand.fail("No project open (project.new)")) \
		.with_result("project state")
	r.register("project.save", "Saves the current project, to path if given (it then moves there). The undo history is saved with it (up to the \"Undo steps saved with projects\" preference), so it can still be undone after opening it again.",
		[MTCommand.param("path", "path", "where to save (.mt.tres), empty: where it is", "")],
		func(a): return project_save(a)).writing_files().with_result("the saved path") \
		.with_examples(["project.save", "project.save path=/home/me/art/sketch.mt.tres"])
	r.register("project.pack", "Saves the current project and packs it with its data folder (paint layers, images, undo history pictures) into one zip, to move or share it. project.open or File > Open takes the zip back (it's unpacked next to it, or into the projects folder on phones and the web).",
		[MTCommand.param("path", "path", "the zip file to write (.zip)")],
		func(a): return project_pack(a)).writing_files().with_result("the written path") \
		.with_examples(["project.pack path=/home/me/art/sketch.zip"])
	r.register("project.open", "Opens a project file (or a draft) and makes it current.",
		[MTCommand.param("path", "path", "the .mt.tres file (see project.list)")],
		func(a): return project_open(a)).with_examples(["project.open path=\"/home/me/art/sketch.mt.tres\""])
	r.register("project.list", "The drafts the app kept automatically (unsaved projects with enough changes, never overwritten) and the recent projects.",
		[], func(_a): return {"drafts": Array(MTStorage.list_drafts()), "recent": mt_globals.main_window.recent_files.filter(func(p): return !MTStorage.is_draft_path(p))}) \
		.with_result("{drafts: [paths, newest first], recent: [paths]}")
	r.register("project.delete_draft", "Deletes a draft (its file, pictures and thumbnail). Can't be undone.",
		[MTCommand.param("path", "path", "the draft's path (see project.list)")], func(a): return project_delete_draft(a)).writing_files()
	r.register("project.delete", "Deletes a saved project: its file, its data folder and its thumbnail (on desktop they go to the system trash, elsewhere it can't be undone). Drafts: project.delete_draft. Projects opened through Android's file picker can only be forgotten (project.forget).",
		[MTCommand.param("path", "path", "the project's path (see project.list)")], func(a): return project_delete(a)).writing_files()
	r.register("project.forget", "Removes a project from the recent projects list (the file stays).",
		[MTCommand.param("path", "path", "the project's path (see project.list)")], func(a): return project_forget(a))
	r.register("project.export_png", "Saves the whole canvas as a PNG image.",
		[MTCommand.param("path", "path", "the PNG file to write")],
		func(a): return await canvas_snapshot({"path": a.path, "layer": "", "max_size": 0})) \
		.writing_files().with_result("the written path").with_examples(["project.export_png path=/tmp/out.png"])

	# --- built-in examples
	r.register("example.list", "The built-in example projects (each shows a feature): index, title, description.", [],
		func(_a): return BuiltinExamples.list())
	r.register("example.open", "Builds a built-in example project and opens it (see example.list).",
		[MTCommand.param("index", "int", "the example's index")], func(a): return await example_open(a)) \
		.with_examples(["example.open index=0"])

	# --- tutorials
	r.register("tutorial.list", "The built-in tutorials (Help > Tutorials): id, title, description, number of steps.", [],
		func(_a): return Tutorials.list().map(func(t): return {"id": t.id, "title": t.title, "description": t.description, "steps": t.steps.size()}))
	r.register("tutorial.open", "Starts a built-in tutorial: hands-on steps that highlight a part of the app and wait for the user to do a small task (see tutorial.list).",
		[MTCommand.param("id", "string", "the tutorial's id: painting or phone")],
		func(a): return true if mt_globals.main_window.show_tutorial(a.id) else MTCommand.fail("No tutorial \"%s\"" % a.id)) \
		.with_examples(["tutorial.open id=phone"])

	# --- canvas
	r.register("canvas.resize", "Changes the canvas size, growing or shrinking from the anchor side (top_left: the top left corner stays; center: evenly on every side). Everything on the canvas keeps its size; paint layers keep their pixels outside a smaller canvas (hidden, layer.trim drops them). Guides and the selection follow. One undo step.",
		[MTCommand.param("width", "int", "canvas width in pixels (0: keep)", 0, {"min": 0, "max": 16384}),
		MTCommand.param("height", "int", "canvas height in pixels (0: keep)", 0, {"min": 0, "max": 16384}),
		MTCommand.param("anchor", "enum", "the side or corner that stays where it is", "top_left", {"options": ImageTransforms.ANCHOR_NAMES})],
		func(a): return canvas_resize(a)).with_result("the new size [width, height]") \
		.with_examples(["canvas.resize width=1024 height=1024", "canvas.resize height=600", "canvas.resize width=1200 height=1200 anchor=center"])
	r.register("canvas.scale", "Scales the whole image to a new size: paint pixels are resampled (so painting on them stays pixel to pixel), vector strokes scale with their widths and fills, other layers are placed bigger or smaller; guides and the selection follow. Give a percent, or a width and/or height (one alone keeps the proportions). One undo step.",
		[MTCommand.param("width", "int", "new width in pixels (0: from the height, keeping the proportions)", 0, {"min": 0, "max": 16384}),
		MTCommand.param("height", "int", "new height in pixels (0: from the width, keeping the proportions)", 0, {"min": 0, "max": 16384}),
		MTCommand.param("percent", "float", "scale both sides by this percent instead (0: use width / height)", 0.0, {"min": 0.0, "max": 10000.0}),
		MTCommand.param("interpolation", "enum", "how pixels are resampled: nearest keeps hard pixel edges (pixel art), bilinear / cubic / lanczos are smoother (lanczos: sharpest when shrinking)", "bilinear", {"options": ImageTransforms.INTERPOLATION_NAMES})],
		func(a): return await canvas_scale(a)).with_result("the new size [width, height]") \
		.with_examples(["canvas.scale percent=50", "canvas.scale width=1920", "canvas.scale percent=400 interpolation=nearest"])
	r.register("canvas.crop", "Crops the canvas to a rectangle: by default the selection's bounds. The rectangle may reach past the canvas to grow it. Paint layers keep their pixels outside (hidden). One undo step.",
		[MTCommand.param("x", "int", "left edge in canvas pixels", 0),
		MTCommand.param("y", "int", "top edge in canvas pixels", 0),
		MTCommand.param("width", "int", "width (0: the selection's bounds, all four values)", 0, {"min": 0, "max": 16384}),
		MTCommand.param("height", "int", "height (0: the selection's bounds, all four values)", 0, {"min": 0, "max": 16384})],
		func(a): return canvas_crop(a)).with_result("the new size [width, height]") \
		.with_examples(["selection.rect x=100 y=50 width=400 height=300; canvas.crop", "canvas.crop x=-20 y=-20 width=840 height=540"])
	r.register("canvas.flip", "Flips the whole canvas left to right (or top to bottom): every layer, the guides and the selection. Nothing is redrawn, so nothing is lost. One undo step.",
		[MTCommand.param("vertical", "bool", "true: top to bottom", false)],
		func(a): return canvas_flip(a)).with_result("true").with_examples(["canvas.flip", "canvas.flip vertical=true"])
	r.register("canvas.rotate", "Turns the whole canvas by a quarter or half turn (width and height swap for a quarter turn): every layer, the guides and the selection. Nothing is redrawn. One undo step.",
		[MTCommand.param("degrees", "int", "90 (clockwise), -90 or 270 (counterclockwise), or 180", 90)],
		func(a): return canvas_rotate(a)).with_result("the new size [width, height]") \
		.with_examples(["canvas.rotate", "canvas.rotate degrees=-90", "canvas.rotate degrees=180"])
	r.register("view.painting_mode", "Turns painting mode on or off: only the canvas, a short toolbar (Draw, Erase, undo / redo, layers, drawer, colors) and brush size / strength sliders. Same as View > Painting mode; remembered for the next start.",
		[MTCommand.param("on", "bool", "true: painting mode, false: back to the panels", true)],
		func(a): mt_globals.main_window.set_painting_mode(a.on); return ToolsManager.painting_mode) \
		.with_result("whether painting mode is on").with_examples(["view.painting_mode", "view.painting_mode on=false"])
	r.register("layout.list", "The panel layouts: built-in ones (Default, Tablet, Mobile, Photoshop-like, Clip Studio Paint-like, Blender-like; can't be deleted) and saved ones. App-wide, not per project.",
		[], func(_a): return {"builtin": MTLayouts.BUILTIN, "saved": Array(MTLayouts.saved())}) \
		.with_result("{builtin: [names], saved: [names]}")
	r.register("layout.apply", "Switches to a panel layout (ends painting mode). Same as View > Layouts.",
		[MTCommand.param("name", "string", "a layout name from layout.list")],
		func(a): return true if MTLayouts.apply(a.name) else MTCommand.fail("No layout named %s (see layout.list)" % a.name)) \
		.with_examples(["layout.apply name=Tablet", "layout.apply name=Photoshop-like", "layout.apply name=\"My big canvas\""])
	r.register("layout.save", "Saves the current panel layout under a name (replaces a saved layout with that name; built-in names can't be used).",
		[MTCommand.param("name", "string", "the layout's name")],
		func(a): return layout_save(a)) \
		.writing_files().with_result("the saved name").with_examples(["layout.save name=\"Two monitors\""])
	r.register("layout.delete", "Deletes a saved panel layout (built-in ones can't be deleted).",
		[MTCommand.param("name", "string", "a saved layout's name")],
		func(a): return true if MTLayouts.delete(a.name) else MTCommand.fail(("%s is built in, it can't be deleted" if MTLayouts.is_builtin(a.name) else "No saved layout named %s") % a.name)) \
		.writing_files().with_examples(["layout.delete name=\"Two monitors\""])
	r.register("canvas.snapshot","A picture of the canvas (or of one paint layer) so you can see the result. Returned as base64 PNG, or saved to path.",
		[MTCommand.param("path", "path", "save the PNG here instead of returning it", ""),
		MTCommand.param("layer", "layer", "only this paint (RASTER) layer", ""),
		MTCommand.param("max_size", "int", "scale down so the longest side is at most this (0: full size)", 0, {"min": 0})],
		func(a): return await canvas_snapshot(a)) \
		.with_result("{width, height, png_base64} or {width, height, path}") \
		.with_examples(["canvas.snapshot max_size=512", "canvas.snapshot path=/tmp/canvas.png"])

	# --- edit
	r.register("edit.undo", "Undoes the last action.", [], func(_a): return undo(true)).with_result("the undone action's name")
	r.register("edit.redo", "Redoes the last undone action.", [], func(_a): return undo(false)).with_result("the redone action's name")
	r.register("history.list", "The undo history as a tree: the current line of steps (done or redoable) and the branches, steps that were undone and then replaced by a new change. Any of them can be gone back to with history.jump.", [],
		func(_a): return history_list()) \
		.with_result("{current: id of the last step done (0: none), steps: [{id, name, parent, on_line, done, can_jump}]} (parent 0: the first step)") \
		.with_examples(["history.list"])
	r.register("history.jump", "Goes to a step of the undo history (after it's done), also one on a branch that a new change replaced: undoes back to where the lines part, then does the steps of the other one. The steps left behind stay as a branch. Ids come from history.list.",
		[MTCommand.param("id", "int", "the step's id (0: before the first step)", null, {"min": 0})],
		func(a): return history_jump(a)) \
		.with_result("the step's name") \
		.with_examples(["history.jump id=12"])

	# --- layers
	r.register("layer.list", "The layers tree of the current project. plain: the layer's kind node (a paint layer's Paint node...) was removed in its graph: it draws nothing of its own and tools for its kind skip it, until the node is added back.", [],
		func(_a): return project_state().layers if ToolsManager.current_project else MTCommand.fail("No project open"))
	r.register("live_server.status", "The live server (AI agents over MCP): on or off, its address, whether it's in use, connected agents, request count.", [],
		func(_a): return r.mcp_server.get_status()) \
		.with_result("{state: off/online/in_use/working/error, url, listening, requests, seconds_since_last_request, agents, ...}")
	r.register("app.performance", "How fast the app runs right now: frame times measured over a few seconds (or the engine's last-second FPS), memory, GPU memory, draw calls and nodes. For profiling, e.g. after many strokes.",
		[MTCommand.param("seconds", "float", "measure frame times over this long (0: only the counters, no waiting)", 1.0, {"min": 0.0, "max": 5.0})],
		func(a): return await app_performance(a)) \
		.with_result("{fps, frame_ms: {average, worst, best} (when measured), process_ms, memory_mb, video_memory_mb, draw_calls, nodes, objects, platform, gpu}") \
		.with_examples(["app.performance", "app.performance seconds=3"])
	r.register("font.list", "The fonts installed on this computer, by name (for a TEXT layer's font).", [],
		func(_a): return Array(OS.get_system_fonts())).with_result("list of font names") \
		.with_examples(["font.list; layer.set layer=title font=\"Noto Kufi Arabic\" font_weight=700"])
	r.register("layer.add", "Adds a layer on top and makes it the active one.",
		[MTCommand.param("type", "enum", "RASTER: paint (pixels); LIGHT: a light; BRUSH: vector brush strokes; GRADIENT; TEXT; POST_PROCESS: effects (layer.effect_add) on everything below it; SELECTION: a saved selection (the current pixel selection's boundary, else the whole canvas; see selection.to_layer); LIGHT_3D: a 3D light, real shadows from the layers below whose shadow mode is 3D light onto a backdrop and onto layers that receive shadows; OBJECT: a Layer Object, no kind of its own: add nodes (layer.graph_add_node) to make it paint (a paint node: pixels; strokes: vector brush strokes), text, a gradient or an image", "RASTER", {"options": NEW_LAYER_TYPES.keys()}),
		MTCommand.param("name", "string", "layer name (empty: a free one)", "")],
		func(a): return layer_add(a)).with_result("the new layer's name") \
		.with_examples(["layer.add type=RASTER name=sky", "layer add type=GRADIENT", "layer.add type=OBJECT name=thing; layer.graph_add_node layer=thing type=paint"])
	r.register("layer.import_image", "Adds an image file as a new image layer.",
		[MTCommand.param("path", "path", "the image file (png, jpg, webp, svg...)")],
		func(a): return layer_import_image(a))
	r.register("layer.select", "Makes a layer the active one (tools paint on it).",
		[MTCommand.param("layer", "layer", "the layer's name"), MTCommand.param("add", "bool", "keep the others selected", false)],
		func(a): return layer_select(a)).with_examples(["layer.select layer=sky"])
	r.register("layer.delete", "Deletes a layer (undoable).", [MTCommand.param("layer", "layer", "the layer's name")],
		func(a): return layer_delete(a))
	r.register("layer.move", "Moves a layer in the layers tree (undoable): into another layer (as its child: it moves and shows with it, its effects apply to it) or back to the top level, at a position among the layers there (0: drawn first, at the bottom).",
		[MTCommand.param("layer", "layer", "the layer's name"),
		MTCommand.param("into", "string", "the layer to put it in (empty: the top level)", ""),
		MTCommand.param("index", "int", "its position there, 0 drawn first (at the bottom); -1: on top", -1)],
		func(a): return layer_move(a)).with_examples(["layer.move layer=hat into=character", "layer.move layer=hat index=0"])
	r.register("layer.convert_to_raster", "Turns a layer (e.g. a vector brush layer) into a paint (RASTER) layer with the same look, name and place. Undoable.",
		[MTCommand.param("layer", "layer", "the layer's name")], func(a): return await layer_convert(a)) \
		.with_examples(["layer.convert_to_raster layer=sketch"])
	r.register("layer.flip", "Flips a layer (and its children) across the canvas, left to right or top to bottom. The layer is placed mirrored (its scale), nothing is redrawn; vector brush layers flip their strokes. One undo step.",
		[MTCommand.param("layer", "layer", "the layer's name (empty: the active one)", ""),
		MTCommand.param("vertical", "bool", "true: top to bottom", false)],
		func(a): return layer_flip(a)).with_result("the layer's name") \
		.with_examples(["layer.flip layer=tree", "layer.flip vertical=true"])
	r.register("layer.rotate", "Turns a layer (and its children) around the middle of the canvas. Quarter turns stay pixel-exact; vector brush layers turn their strokes. One undo step.",
		[MTCommand.param("layer", "layer", "the layer's name (empty: the active one)", ""),
		MTCommand.param("degrees", "float", "the turn, clockwise (negative: counterclockwise)", 90.0, {"min": -360.0, "max": 360.0})],
		func(a): return layer_rotate(a)).with_result("the layer's name") \
		.with_examples(["layer.rotate layer=tree", "layer.rotate degrees=-90", "layer.rotate degrees=15"])
	r.register("layer.trim", "Shrinks a paint (RASTER) layer's pixels to what's painted. They grow when painted past the edge and otherwise never shrink; never smaller than the canvas. Nothing visible changes.",
		[MTCommand.param("layer", "layer", "the layer's name (empty: the active one)", "")], func(a): return await layer_trim(a)) \
		.with_result("the pixels' area in the layer's own space: [x, y, width, height]") \
		.with_examples(["layer.trim layer=sky"])
	r.register("layer.get", "A layer's properties (as in the inspector) with their values.", [MTCommand.param("layer", "layer", "the layer's name")],
		func(a): return layer_get(a)).with_result("{property: value}")
	var layer_set : MTCommand = r.register("layer.set", "Sets layer properties (any shown by layer.get, e.g. opacity, hidden, position). Undoable.",
		[MTCommand.param("layer", "layer", "the layer's name")], func(a): return layer_set_properties(a))
	layer_set.open_params = true
	layer_set.with_examples(["layer.set layer=sky opacity=0.5", "layer.set layer=sky hidden=true", "layer.set layer=sky name=clouds"])

	# --- layer effects: a node graph per layer (drawn live: the pixels don't change)
	r.register("layer.effect_add", "Adds an effect node at the end of a layer's chain, before its output (undoable): exposure, contrast, saturation, gamma, curves, mix, text (drawn over the picture: value is the text), gradient (drawn over the picture: value is its color ramp), color_ramp (a gradient map: the brightness picks colors from the ramp given as value), invert (a negative), hue (turns the colors: value in degrees), palette (snaps colors to a palette: value is hex codes like \"#1a1c2c #5d275d #ef7d57\"), image (an image file drawn over the picture, centered on the layer's origin: value is the file, a name in the project's folder or a full path), or blur, line_art and outline (they read the layer's picture, so they go at the chain's start). Its settings get exposed (inputs of the graph, shown in the Properties panel): the main one named like the node (\"saturation\", or \"saturation_2\" for a second one), the others <name>_<setting> (\"mix_b\"): change them with layer.set. Switch the node off with layer.graph_set setting=enabled value=false.",
		[MTCommand.param("layer", "layer", "the layer's name"), MTCommand.param("type", "enum", "the effect", "saturation", {"options": EffectGraph.chain_types()}),
		MTCommand.param("value", "string", "its main setting: a number, the text for text, the file for image, the color ramp for gradient and color_ramp (\"0:#000000 1:#ffffff\"), or for curves their text like \"rgb 0,0 0.3,0.2 0.7,0.85 1,1 | b 0,0.05 1,0.95\" (empty: the default)", "")],
		func(a): return layer_effect_add(a)).with_result("the node's name") \
		.with_examples(["layer.effect_add layer=sky type=saturation value=1.5", "layer.effect_add layer=sky type=blur; layer.set layer=sky blur=12", "layer.effect_add layer=sky type=line_art value=0.1", "layer.effect_add layer=sky type=curves value=\"rgb 0,0 0.25,0.18 0.75,0.85 1,1\""])
	r.register("layer.effect_remove", "Removes a node from a layer's effect graph (undoable); what went through it carries on.",
		[MTCommand.param("layer", "layer", "the layer's name"), MTCommand.param("effect", "string", "the node's name (see layer.effect_list)")],
		func(a): return layer_effect_remove(a)).with_examples(["layer.effect_remove layer=sky effect=blur"])
	r.register("layer.effect_list", "A layer's effect nodes: the ones making the picture first, in order (each works on what the ones before made), then the unconnected ones.",
		[MTCommand.param("layer", "layer", "the layer's name")], func(a): return layer_effect_list(a)) \
		.with_result("[{name, type, value, enabled}]")
	r.register("layer.graph_get", "A layer's effect graph: its nodes (with their settings) and the links between their ports. Port names are in api.describe's node types (graph_node_types).",
		[MTCommand.param("layer", "layer", "the layer's name")], func(a): return layer_graph_get(a)) \
		.with_result("{nodes: [{name, type, position, settings, enabled}], links: [{from: \"node.port\", to: \"node.port\"}], inputs: [{name, type, value}] (exposed inputs: input.<name> in links)}")
	r.register("layer.graph_add_node", "Adds a node to a layer's effect graph, unconnected (undoable): connect it with layer.graph_connect, set its settings with layer.set <name>_<setting>=... (its main one: <name>=...).",
		[MTCommand.param("layer", "layer", "the layer's name"), MTCommand.param("type", "enum", "the node type", "math", {"options": addable_node_types()}),
		MTCommand.param("x", "float", "position in the node editor", 0.0), MTCommand.param("y", "float", "position in the node editor", 200.0)],
		func(a): return layer_graph_add_node(a)).with_result("the node's name") \
		.with_examples(["layer.graph_add_node layer=sky type=math; layer.set layer=sky math_operation=Multiply math_b=2", "layer.graph_add_node layer=paper type=text; layer.graph_set layer=paper node=text setting=text value=\"Hello\"; layer.graph_connect layer=paper from=text.color to=output.color; layer.graph_connect layer=paper from=text.alpha to=output.alpha"])
	r.register("layer.graph_connect", "Links a node's output to another node's input in a layer's effect graph (undoable), replacing the input's link. Numbers and colors convert (a color as a number is its brightness). Refused if it would make a loop.",
		[MTCommand.param("layer", "layer", "the layer's name"), MTCommand.param("from", "string", "node.output, e.g. input.color or math.value"),
		MTCommand.param("to", "string", "node.input, e.g. saturation.saturation or output.alpha")],
		func(a): return layer_graph_connect(a)).with_examples(["layer.graph_connect layer=sky from=input.alpha to=mix.factor"])
	r.register("layer.graph_disconnect", "Removes the link into a node's input (undoable): it uses its own value again (or the layer's picture).",
		[MTCommand.param("layer", "layer", "the layer's name"), MTCommand.param("to", "string", "node.input")],
		func(a): return layer_graph_disconnect(a)).with_examples(["layer.graph_disconnect layer=sky to=mix.factor"])

	r.register("layer.graph_set", "Sets a node's own value in a layer's effect graph (undoable), for inputs that aren't linked; setting=enabled switches the node on or off. Exposed inputs are layer settings instead: layer.set.",
		[MTCommand.param("layer", "layer", "the layer's name"), MTCommand.param("node", "string", "the node's name (see layer.graph_get)"),
		MTCommand.param("setting", "string", "the input's name, or enabled"), MTCommand.param("value", "string", "a number, a color (#ff8800), an option's name, true/false, or curves text")],
		func(a): return layer_graph_set(a)).with_examples(["layer.graph_set layer=sky node=math setting=operation value=Multiply", "layer.graph_set layer=sky node=blur setting=enabled value=false"])
	r.register("layer.graph_expose", "Exposes a node's input in a layer's effect graph (undoable), like dragging it onto the Layer Input node's empty socket: it becomes a layer setting (Properties panel, layer.set) starting at its current value. Settings work too (curves, a blend mode).",
		[MTCommand.param("layer", "layer", "the layer's name"), MTCommand.param("to", "string", "node.input, e.g. blur.radius or mix.mode"),
		MTCommand.param("name", "string", "the setting's name (default: the input's; made unique)", "")],
		func(a): return layer_graph_expose(a)).with_result("the setting's name") \
		.with_examples(["layer.graph_expose layer=sky to=blur.radius name=softness; layer.set layer=sky softness=8"])
	r.register("layer.graph_unexpose", "Removes an exposed input of a layer's effect graph (undoable): the inputs it fed keep its value as their own.",
		[MTCommand.param("layer", "layer", "the layer's name"), MTCommand.param("name", "string", "the exposed input's name")],
		func(a): return layer_graph_unexpose(a)).with_examples(["layer.graph_unexpose layer=sky name=softness"])
	r.register("layer.graph_rename_input", "Renames an exposed input of a layer's effect graph (undoable); the name is made a valid, unique setting name.",
		[MTCommand.param("layer", "layer", "the layer's name"), MTCommand.param("name", "string", "the exposed input's name"), MTCommand.param("new_name", "string", "the new name")],
		func(a): return layer_graph_rename_input(a)).with_result("the new name") \
		.with_examples(["layer.graph_rename_input layer=sky name=blur new_name=softness"])
	r.register("layer.graph_duplicate", "Copies nodes of a layer's effect graph (undoable), with the links between them, into the same layer or another one (copy and paste). The input and output nodes aren't copied.",
		[MTCommand.param("layer", "layer", "the layer to copy from"), MTCommand.param("nodes", "string", "node names, comma separated (see layer.graph_get)"),
		MTCommand.param("to_layer", "string", "the layer to paste into (default: the same one)", ""),
		MTCommand.param("x", "float", "how far right of the originals the copies go", 40.0), MTCommand.param("y", "float", "how far below the originals the copies go", 40.0),
		MTCommand.param("keep_inputs", "bool", "also link the copies' inputs to what fed the originals (same layer only)", false)],
		func(a): return layer_graph_duplicate(a)).with_result("the new nodes' names") \
		.with_examples(["layer.graph_duplicate layer=sky nodes=exposure,contrast to_layer=ground"])
	r.register("layer.graph_make_links", "Links nodes left to right, like Blender's Make Links (F): each node's first output goes into the next node's first free input of the same type (undoable).",
		[MTCommand.param("layer", "layer", "the layer's name"), MTCommand.param("nodes", "string", "node names, comma separated")],
		func(a): return layer_graph_make_links(a)).with_examples(["layer.graph_make_links layer=sky nodes=input,exposure,output"])
	r.register("layer.graph_insert", "Puts an unlinked node into a link, like dropping a node on a link in Blender: the link going into `into`'s input `port` now goes through the node's first fitting input and output (undoable).",
		[MTCommand.param("layer", "layer", "the layer's name"), MTCommand.param("node", "string", "the node to put in (it must have no links)"),
			MTCommand.param("into", "string", "the node the link goes into"), MTCommand.param("port", "string", "that node's input the link goes into", "color")],
		func(a): return layer_graph_insert(a)).with_examples(["layer.graph_insert layer=sky node=saturation into=output port=color"])

	# --- pixel selection
	var mode_param := MTCommand.param("mode", "enum", "how it combines with the current selection", "replace", {"options": PixelSelection.MODE_NAMES})
	r.register("selection.rect", "Selects a rectangle of pixels. Painting and fills then only change selected pixels.",
		[MTCommand.param("x", "float", "left"), MTCommand.param("y", "float", "top"), MTCommand.param("width", "float", "width"), MTCommand.param("height", "float", "height"), mode_param],
		func(a): return await selection_op(func(s): await s.select_rect(Rect2(a.x, a.y, a.width, a.height), a.mode))) \
		.with_examples(["selection.rect x=10 y=10 width=200 height=100", "selection.rect x=50 y=50 width=20 height=20 mode=subtract"])
	r.register("selection.ellipse", "Selects an ellipse inside a rectangle.",
		[MTCommand.param("x", "float", "left"), MTCommand.param("y", "float", "top"), MTCommand.param("width", "float", "width"), MTCommand.param("height", "float", "height"), mode_param],
		func(a): return await selection_op(func(s): await s.select_ellipse(Rect2(a.x, a.y, a.width, a.height), a.mode)))
	r.register("selection.polygon", "Selects the inside of a polygon (lasso).",
		[MTCommand.param("points", "points", "the polygon corners, canvas pixels"), mode_param],
		func(a): return await selection_op(func(s): await s.select_polygon(a.points, a.mode, "Lasso Selection"))) \
		.with_examples(["selection.polygon points=\"10,10 200,30 120,180\""])
	r.register("selection.wand", "Selects the color area under a point (magic wand), as the canvas shows it.",
		[MTCommand.param("x", "float", "canvas x"), MTCommand.param("y", "float", "canvas y"),
		MTCommand.param("tolerance", "float", "how different a color can be (0 exact, 1 everything)", 0.1, {"min": 0.0, "max": 1.0}),
		MTCommand.param("contiguous", "bool", "only the connected area", true), mode_param],
		func(a): return await selection_wand(a))
	r.register("selection.all", "Selects every pixel.", [], func(_a): return await selection_op(func(s): s.select_all()))
	r.register("selection.none", "Selects nothing (tools work everywhere again).", [], func(_a): return await selection_op(func(s): s.select_none()))
	r.register("selection.invert", "Selects what isn't selected.", [], func(_a): return await selection_op(func(s): await s.invert()))
	r.register("selection.info", "Whether pixels are selected, and their bounds.", [], func(_a): return await selection_op(func(_s): pass))
	r.register("selection.clear_pixels", "Erases the selected pixels of the active paint layer (or the given one).",
		[MTCommand.param("layer", "layer", "this paint layer instead of the active one", "")], func(a): return await selection_paint(a, false, Color.WHITE))
	r.register("selection.move", "Moves the selected pixels of the active paint layer (or the given one) by dx, dy canvas pixels, the selection with them, as one undo step: as dragging inside the selection with the selection tool. copy=true leaves them where they were too (Ctrl+drag); otherwise they leave transparency or color 2 behind. what=outline moves only the selection.",
		[MTCommand.param("dx", "float", "how far right (negative: left), canvas pixels"), MTCommand.param("dy", "float", "how far down (negative: up)"),
		MTCommand.param("what", "enum", "the selected pixels and the selection, or only the selection", "pixels", {"options": ["pixels", "outline"]}),
		MTCommand.param("copy", "bool", "copy the pixels (they stay where they were too)", false),
		MTCommand.param("leave", "enum", "what moved pixels leave behind: transparency, or the current color 2", "transparency", {"options": ["transparency", "color_2"]}),
		MTCommand.param("layer", "layer", "this paint layer instead of the active one", "")],
		func(a): return await selection_move(a)) \
		.with_examples(["selection.rect x=10 y=10 width=50 height=50; selection.move dx=100 dy=0", "selection.move dx=0 dy=-20 copy=true", "selection.move dx=40 dy=40 what=outline"])
	r.register("selection.fill", "Fills the selection with a color on the active paint layer (or the given one).",
		[MTCommand.param("color", "color", "fill color"), MTCommand.param("layer", "layer", "this paint layer instead of the active one", "")],
		func(a): return await selection_paint(a, true, a.color)).with_examples(["selection.rect x=0 y=0 width=100 height=50; selection.fill color=#ffcc00"])
	r.register("shape.draw", "Paints a shape on the active paint layer (or the given one) as one undo step, as the selection tool does with Shape becomes: filled, bordered (inside the shape), filled and bordered, or erased. Stays inside the current selection, which doesn't change. On a vector brush layer it adds a shape stroke that keeps its corners (stroke_edit.select_points / transform_points move them later; Stroke Edit's Points mode drags them). Returns the layer's name.",
		[MTCommand.param("kind", "enum", "the shape: one fitting the box (x, y, width, height), or polygon (points)", "rectangle", {"options": ["rectangle", "ellipse", "triangle", "diamond", "hexagon", "polygon"]}),
		MTCommand.param("x", "float", "the box's left", 0.0), MTCommand.param("y", "float", "the box's top", 0.0),
		MTCommand.param("width", "float", "the box's width", 0.0), MTCommand.param("height", "float", "the box's height", 0.0),
		MTCommand.param("points", "points", "polygon: its corners, canvas pixels", ""),
		MTCommand.param("paint", "enum", "fill: filled with color; border: a border in color; fill_and_border: filled with color2, bordered with color; erase", "fill", {"options": ["fill", "border", "fill_and_border", "erase"]}),
		MTCommand.param("border_width", "float", "the border's width in pixels, inside the shape", 4.0, {"min": 1.0, "max": 2000.0}),
		MTCommand.param("color", "color", "the fill (fill) or border color", Color.BLACK),
		MTCommand.param("color2", "color", "fill_and_border: the fill color", Color.WHITE),
		MTCommand.param("layer", "layer", "this layer instead of the active one (a paint layer, a vector brush layer, or one with a Paint or Brush Strokes node)", "")],
		func(a): return await shape_draw(a)).with_result("the layer's name") \
		.with_examples(["shape.draw kind=hexagon x=100 y=100 width=200 height=173 color=#3366ff",
			"shape.draw kind=ellipse x=40 y=40 width=120 height=120 paint=fill_and_border border_width=8 color=#000000 color2=#ffcc00",
			"shape.draw kind=polygon points=\"10,10 200,30 120,180\" paint=erase"])
	r.register("selection.to_layer", "Saves the pixel selection as a selection layer above the active layer (one undo step): copy keeps a picture of what the canvas shows inside it (non-destructive: it can't be painted on, selection_layer.to_paint for that), boundary only keeps the boundary (for the Node Editor's Selection Mask node), hole cuts a hole in the layers below. The pixel selection stays. Returns the layer's name.",
		[MTCommand.param("mode", "enum", "copy: a copy of the canvas inside the selection; boundary: only the boundary; hole: the layers below turn transparent inside it", "copy", {"options": ["copy", "boundary", "hole"]}),
		MTCommand.param("name", "string", "the layer's name (empty: a free one)", "")],
		func(a): return await selection_to_layer(a)).with_result("the new layer's name") \
		.with_examples(["selection.ellipse x=50 y=50 width=200 height=120; selection.to_layer mode=copy name=window",
			"selection.rect x=0 y=0 width=200 height=300; selection.to_layer mode=boundary name=left_half"])
	r.register("selection.to_paint_layer", "Makes a paint layer from the pixel selection, above the active layer (one undo step): what the canvas shows inside it (merged), the active layer's pixels inside it (active; cut: also erased from that paint layer), or the selection filled with a color (fill). Returns the layer's name.",
		[MTCommand.param("source", "enum", "merged: everything visible; active: the active layer's pixels; cut: the active paint layer's pixels, erased from it; fill: filled with color", "merged", {"options": ["merged", "active", "cut", "fill"]}),
		MTCommand.param("color", "color", "fill: the color (empty: the current color)", ""),
		MTCommand.param("name", "string", "the layer's name (empty: a free one)", "")],
		func(a): return await selection_to_paint_layer(a)).with_result("the new layer's name") \
		.with_examples(["selection.rect x=10 y=10 width=100 height=100; selection.to_paint_layer source=cut",
			"selection.to_paint_layer source=fill color=#3080ff name=sky"])

	# --- selection layers (saved selections)
	r.register("selection_layer.copy_canvas", "Copies what the canvas shows behind a selection layer (the visible layers below it) inside its boundary, and shows it (mode Copy). One undo step.",
		[MTCommand.param("layer", "layer", "the selection layer (empty: the active one)", "")],
		func(a): return await selection_layer_op(a, func(l): await l.copy_canvas_behind())) \
		.with_examples(["selection_layer.copy_canvas layer=window"])
	r.register("selection_layer.clear", "Drops a selection layer's copied picture; the boundary stays. One undo step.",
		[MTCommand.param("layer", "layer", "the selection layer (empty: the active one)", "")],
		func(a): return await selection_layer_op(a, func(l): l.clear_content()))
	r.register("selection_layer.load", "Makes a selection layer's boundary (where the layer is now) the pixel selection.",
		[MTCommand.param("layer", "layer", "the selection layer (empty: the active one)", "")],
		func(a): return await selection_layer_op(a, func(l): await l.load_as_selection()))
	r.register("selection_layer.to_paint", "Turns a selection layer into a paint layer (its copied picture, or without one what the canvas shows behind it inside the boundary), in its place. One undo step. Returns the paint layer's name.",
		[MTCommand.param("layer", "layer", "the selection layer (empty: the active one)", "")],
		func(a): return await selection_layer_op(a, func(l): await l.convert_to_paint_layer())) \
		.with_examples(["selection_layer.to_paint layer=window; brush.stroke points=\"10,10 90,90\""])

	# --- shading reference layers (drawing references, never part of the picture)
	r.register("reference.place", "Adds the Shading Reference as a reference layer: a drawing reference in the layers list (move, rotate, scale, reorder it like a layer) that is never part of the picture (not exported, not seen by fills or the color picker). Goes under the other layers. Uses an open Shading Reference panel's settings, and follows it. Returns the layer's name.",
		[MTCommand.param("x", "float", "canvas x of its center"), MTCommand.param("y", "float", "canvas y of its center"),
		MTCommand.param("scale", "float", "size (1 = 900 pixels; 0: fit two thirds of the canvas)", 0.0, {"min": 0.0, "max": 10.0}),
		MTCommand.param("opacity", "float", "opacity", 1.0, {"min": 0.0, "max": 1.0})],
		func(a): return reference_place(a)).with_examples(["reference.place x=400 y=300 opacity=0.6"])
	r.register("reference.set", "Changes a reference layer: opacity, scale, position, visible (layer.set works too).",
		[MTCommand.param("layer", "layer", "the reference layer (empty: the active one, else the first)", ""),
		MTCommand.param("opacity", "float", "opacity (-1: keep)", -1.0, {"max": 1.0}), MTCommand.param("scale", "float", "size (0: keep)", 0.0, {"min": 0.0}),
		MTCommand.param("x", "float", "canvas x of its center (-1: keep)", -1.0), MTCommand.param("y", "float", "canvas y of its center (-1: keep)", -1.0),
		MTCommand.param("visible", "string", "true or false (empty: keep)", "")],
		func(a): return reference_set(a)).with_examples(["reference.set opacity=0.5"])
	r.register("reference.remove", "Deletes a reference layer (undoable).",
		[MTCommand.param("layer", "layer", "the reference layer (empty: the active one, else the first)", "")],
		func(a): return reference_remove(a))
	r.register("reference.info", "The project's reference layers: name, position, scale, opacity, visible, settings (empty list when there are none).", [],
		func(_a): return reference_info())

	# --- Reference Panel images (kept with the project, never part of the picture)
	r.register("reference_image.add", "Adds an image file to the Reference Panel's board (copied into the project, undoable), scaled down to 600 board units at most. Returns its index.",
		[MTCommand.param("path", "path", "the image file"),
			MTCommand.param("x", "float", "board point the image is centered on; leave x and y out to place it right of the other images", ""),
			MTCommand.param("y", "float", "board point the image is centered on", "")],
		func(a): return reference_image_add(a)).with_examples(["reference_image.add path=/home/me/refs/hands.jpg",
			"reference_image.add path=/home/me/refs/sky.png x=0 y=-800"])
	r.register("reference_image.list", "The Reference Panel's images: index, file (in the project's data folder), position (top-left corner on the board), scale (board units per image pixel), size (pixels); the board's view (offset: the board point in the middle, zoom); and the colors picked from them.", [],
		func(_a): return reference_image_list())
	r.register("reference_image.set", "Moves and scales an image on the Reference Panel's board (undoable).",
		[MTCommand.param("index", "int", "its index (reference_image.list)"),
			MTCommand.param("x", "float", "left edge on the board; leave out to keep it", ""),
			MTCommand.param("y", "float", "top edge on the board; leave out to keep it", ""),
			MTCommand.param("scale", "float", "board units per image pixel; leave out to keep it", "")],
		func(a): return reference_image_set(a)).with_examples(["reference_image.set index=0 x=0 y=0 scale=0.5"])
	r.register("reference_image.frame", "Fits the Reference Panel's view on one image, or on all of them (like its Fit button or C).",
		[MTCommand.param("index", "int", "the image's index, -1 for all", -1)],
		func(a): return reference_image_frame(a)).with_examples(["reference_image.frame", "reference_image.frame index=2"])
	r.register("reference_image.remove", "Removes an image from the Reference Panel (undoable).",
		[MTCommand.param("index", "int", "its index (reference_image.list)")],
		func(a): return reference_image_remove(a))

	# --- guides (over the canvas, never exported)
	r.register("guide.add", "Adds a guide line over the canvas (selections, brush strokes and moved layers snap to guides).",
		[MTCommand.param("vertical", "bool", "a vertical line (at x), else horizontal (at y)"), MTCommand.param("position", "float", "canvas pixels")],
		func(a): return guide_change(func(g): g.append({"vertical": a.vertical, "position": a.position}), "Add Guide")) \
		.with_examples(["guide.add vertical=true position=400", "guide.add vertical=false position=300"])
	r.register("guide.remove", "Removes a guide by its index (see guide.list).", [MTCommand.param("index", "int", "the guide's index")],
		func(a): return guide_change(func(g): if a.index >= 0 and a.index < g.size(): g.remove_at(a.index), "Remove Guide"))
	r.register("guide.clear", "Removes every guide.", [], func(_a): return guide_change(func(g): g.clear(), "Clear Guides"))
	r.register("guide.list", "The guides: [{vertical, position}].", [],
		func(_a): return ToolsManager.current_project.guides if ToolsManager.current_project else MTCommand.fail("No project open"))

	# --- timelapse
	r.register("timelapse.info", "The current project's timelapse: whether it records (it takes a frame by itself after each change, at most one every half second), how many frames it has and their size on disk.", [],
		func(_a): return timelapse_info()).with_result("{recording, frames, frame_size: [w, h], bytes, folder}")
	r.register("timelapse.record", "Turns the current project's timelapse recording on or off (saved with the project; the frames so far are kept). New projects follow the preference \"Record a timelapse of new projects\".",
		[MTCommand.param("on", "bool", "record", true)], func(a): return timelapse_record(a)) \
		.with_result("timelapse.info").with_examples(["timelapse.record on=false"])
	r.register("timelapse.capture", "Takes a timelapse frame of the current project now (needs the display), even when it doesn't record.", [],
		func(_a): return await timelapse_capture()).with_result("{frame: its number}")
	r.register("timelapse.export", "Makes a video of the current project's timelapse: the recorded frames over a background, fitted to the finished picture's proportions, then a hold on the finished picture. MP4 needs ffmpeg (computers); AVI (MJPEG) works everywhere.",
		[MTCommand.param("path", "path", "the video file to write (.mp4 or .avi)"),
		MTCommand.param("format", "enum", "the file format; auto: MP4 where ffmpeg is installed, else AVI", "auto", {"options": TimelapseExport.FORMATS}),
		MTCommand.param("fps", "int", "frames per second", 30, {"min": 1, "max": 120}),
		MTCommand.param("duration", "float", "seconds the drawing part lasts (frames skipped or held to fit); 0: every recorded frame once", 0.0, {"min": 0.0, "max": 1800.0}),
		MTCommand.param("hold_end", "float", "seconds on the finished picture at the end", 2.0, {"min": 0.0, "max": 60.0}),
		MTCommand.param("finished_first", "float", "seconds of the finished picture before the drawing starts (0: none)", 0.0, {"min": 0.0, "max": 60.0}),
		MTCommand.param("size", "int", "the video's long side in pixels; 0: as recorded (at most 1280)", 0, {"min": 0, "max": 4096}),
		MTCommand.param("background", "color", "behind transparent parts", "#ffffff")],
		func(a): return await timelapse_export(a)).writing_files() \
		.with_result("{path, format, encoder, frames, seconds, width, height}") \
		.with_examples(["timelapse.export path=/home/me/art/sketch.mp4", "timelapse.export path=/home/me/art/sketch.avi format=avi duration=15 hold_end=3 size=720"])
	r.register("timelapse.delete", "Deletes the current project's timelapse frames. Can't be undone.", [],
		func(_a): return timelapse_delete()).writing_files().with_result("timelapse.info")

	# --- palettes
	var scope_param := MTCommand.param("scope", "enum", "which palette: the app's (the same in every project) or the current project's (saved with it, undoable)", "app", {"options": MTPalette.SCOPE_NAMES})
	r.register("palette.list", "The colors of a palette (the Palette panel's swatches), as hex codes.", [scope_param],
		func(a): return palette_list(a)).with_result("[\"#rrggbb\", ...]").with_examples(["palette.list", "palette.list scope=project"])
	r.register("palette.add", "Adds a color at the end of a palette.",
		[MTCommand.param("color", "color", "the color"), scope_param],
		func(a): return palette_change(a, func(): return MTPalette.add(a.scope, a.color))).with_result("the palette's colors") \
		.with_examples(["palette.add color=#ef7d57", "palette.add color=#1a1c2c scope=project"])
	r.register("palette.remove", "Removes a color from a palette by its place (0 is the first).",
		[MTCommand.param("index", "int", "the color's place, from 0"), scope_param],
		func(a): return palette_change(a, func(): return MTPalette.remove(a.scope, a.index))).with_result("the palette's colors")
	r.register("palette.set", "Replaces a palette's colors (empty text empties it).",
		[MTCommand.param("colors", "string", "hex codes separated by spaces or commas: \"#1a1c2c #5d275d #b13e53\"", ""), scope_param],
		func(a): return palette_change(a, func(): return MTPalette.set_colors(a.scope, MTPalette.from_text(a.colors), "Set Palette"))).with_result("the palette's colors") \
		.with_examples(["palette.set colors=\"#1a1c2c #5d275d #b13e53 #ef7d57 #ffcd75\"", "palette.set colors=\"\" scope=project"])
	r.register("palette.use", "Makes a palette color the brush's (current tool's) color 1 or 2, like clicking a swatch.",
		[MTCommand.param("index", "int", "the color's place, from 0"), MTCommand.param("second", "bool", "set color 2 instead of color 1", false), scope_param],
		func(a): return palette_use(a)).with_result("the color").with_examples(["palette.use index=0", "palette.use index=3 second=true"])

	# --- tools
	r.register("tool.select", "Makes a tool the current one in the app.",
		[MTCommand.param("tool", "string", "the tool id (see api.describe tools)")],
		func(a): return tool_select(a)).with_examples(["tool.select tool=brush"])
	r.register("brush.stroke", "Paints a stroke with the brush settings (brush.set) along the points, on the active paint layer (or a new one). Two points make a straight line (as Shift+click or Shift+drag in the app).",
		[MTCommand.param("points", "points", "the path, canvas pixels"),
		MTCommand.param("pressures", "floats", "pen pressure per point, 0 to 1 (empty: full)", ""),
		MTCommand.param("layer", "layer", "paint on this layer instead of the active one", ""),
		MTCommand.param("tilts", "points", "pen tilt per point, x,y from -1 to 1 (right, toward the user); for the normal map brush's Pen tilt mode (empty: upright)", ""),
		MTCommand.param("seconds", "float", "paint it over this long, a part each frame as by hand, and return the frame times (for profiling); 0 paints it at once", 0.0, {"min": 0.0, "max": 30.0})],
		func(a): return await brush_stroke(a)) \
		.with_result("the layer painted on; with seconds: {layer, frame_ms: {average, worst, frames}}") \
		.with_examples(["brush.set brushsize=12 drawing_color1=#202020; brush.stroke points=\"10,10 200,80 300,60\"",
			"brush.stroke points=\"100,300 700,300\"", "brush.stroke points=\"0,0 100,100\" pressures=\"0.2 1\"", "brush.stroke points=\"0,0 800,0 0,0 800,0\" seconds=2"])
	r.register("color.pick", "Picks the color shown at a point into a tool's color (as the Color Picker tool).",
		[MTCommand.param("x", "float", "canvas x"), MTCommand.param("y", "float", "canvas y"),
		MTCommand.param("tool", "string", "tool to set (empty: the last painting tool)", ""),
		MTCommand.param("from_layer", "bool", "only the active paint layer, not everything visible", false),
		MTCommand.param("secondary", "bool", "set the second color instead of the first", false)],
		func(a): return await color_pick(a)).with_result("the picked color").with_examples(["color.pick x=40 y=60"])
	r.register("color.pick_screen", "Picks the color at a screen position (anywhere on the screen, outside the app too) into a tool's color. Only where the system lets apps read the screen (Windows, macOS, Linux X11).",
		[MTCommand.param("x", "int", "screen x"), MTCommand.param("y", "int", "screen y"),
		MTCommand.param("tool", "string", "tool to set (empty: the last painting tool)", ""),
		MTCommand.param("secondary", "bool", "set the second color instead of the first", false)],
		func(a): return color_pick_screen(a))
	r.register("brush.preset_save", "Saves the current brush settings as a preset (replaces one with the same name).",
		[MTCommand.param("name", "string", "preset name")], func(a): return find_tool("brush").save_preset(a.name)) \
		.with_examples(["brush.set brushsize=8 hardness=1; brush.preset_save name=\"fine liner\""])
	r.register("brush.preset_load", "Loads a brush preset.", [MTCommand.param("name", "string", "preset name")],
		func(a): return a.name if find_tool("brush").load_preset(a.name) else MTCommand.fail("No preset \"%s\" (see brush.preset_list)" % a.name))
	r.register("brush.preset_delete", "Deletes a brush preset.", [MTCommand.param("name", "string", "preset name")],
		func(a): return a.name if find_tool("brush").delete_preset(a.name) else MTCommand.fail("No preset \"%s\"" % a.name))
	r.register("brush.preset_list", "The brush presets: the built-in ones (Default, Wet Paint, Pencil), then the saved ones. Shift+B on the canvas while the brush is the tool goes to the next one.", [], func(_a): return Array(find_tool("brush").get_preset_names()))
	r.register("brush.clone_source", "Sets where the clone brush (brush.set brush_type=Clone) copies from, like Ctrl+click.",
		[MTCommand.param("x", "float", "canvas x"), MTCommand.param("y", "float", "canvas y")],
		func(a): find_tool("brush").set_clone_source(Vector2(a.x, a.y)); return true) \
		.with_examples(["brush.set brush_type=Clone; brush.clone_source x=50 y=50; brush.stroke points=\"200,50 260,90\""])
	r.register("stroke_edit.list", "The strokes of the active Vector Brush layer, bottom to top: index, type, mode, points, size, color, bounds, whether Stroke Edit can pick it (not erase strokes or gradients), whether it's selected.", [],
		func(_a): return stroke_list()) \
		.with_result("{layer, strokes: [{index, type, mode, points, size, color, bounds: [x, y, w, h], pickable, selected}]}") \
		.with_examples(["stroke_edit.list"])
	r.register("stroke_edit.select", "Selects strokes of the active Vector Brush layer for the Stroke Edit tool (and makes it the current tool): by index (see stroke_edit.list), the top one at a point, or the ones a box touches. Then stroke_edit.set (color, size, opacity), stroke_edit.transform, stroke_edit.delete or stroke_edit.duplicate change them.",
		[MTCommand.param("indices", "string", "stroke indices, comma separated (empty: none, unless x/y or a box is given)", ""),
		MTCommand.param("x", "float", "pick the top stroke at this canvas point (with y)", -1.0),
		MTCommand.param("y", "float", "canvas y of the point", -1.0),
		MTCommand.param("box", "string", "select the strokes this canvas box touches: \"x,y,w,h\"", ""),
		MTCommand.param("add", "bool", "add to the selection instead of replacing it", false)],
		func(a): return stroke_select(a)) \
		.with_result("the selected indices") \
		.with_examples(["stroke_edit.select indices=0,2", "stroke_edit.select x=120 y=80", "stroke_edit.select box=\"0,0,200,100\""])
	r.register("stroke_edit.transform", "Moves, turns and scales the selected strokes (stroke_edit.select) as one undo step. Turning and scaling go around the middle of the selection's box; widths scale too. Fills only move.",
		[MTCommand.param("dx", "float", "move right by this many canvas pixels", 0.0),
		MTCommand.param("dy", "float", "move down by this many canvas pixels", 0.0),
		MTCommand.param("angle", "float", "turn clockwise by this many degrees", 0.0),
		MTCommand.param("scale", "float", "scale by this factor", 1.0, {"min": 0.01})],
		func(a): return stroke_transform(a)) \
		.with_result("the selection's new box [x, y, w, h]") \
		.with_examples(["stroke_edit.transform dx=40 dy=-10", "stroke_edit.transform angle=90 scale=1.5"])
	r.register("stroke_edit.delete", "Deletes the selected strokes (stroke_edit.select), one undo step.", [],
		func(_a): return stroke_selection_action("delete_selection")).with_result("how many strokes the layer has now")
	r.register("stroke_edit.duplicate", "Copies the selected strokes in place, each just above its original; the copies become the selection (move them with stroke_edit.transform).", [],
		func(_a): return stroke_selection_action("duplicate_selection")).with_result("the copies' indices")
	r.register("stroke_edit.points", "The points of a stroke of the active Vector Brush layer: position, pressure (0..1 of the width) and whether each is selected (Points mode).",
		[MTCommand.param("stroke", "int", "the stroke's index (see stroke_edit.list)")],
		func(a): return stroke_points(a)) \
		.with_result("{points: [[x, y, pressure]], selected: [indices]}") \
		.with_examples(["stroke_edit.points stroke=0"])
	r.register("stroke_edit.select_points", "Selects points of a stroke for reshaping (switches Stroke Edit to Points mode and selects the stroke): by index or range, or the ones in a canvas box. Then stroke_edit.transform_points, stroke_edit.smooth or stroke_edit.delete_points work on them.",
		[MTCommand.param("stroke", "int", "the stroke's index (see stroke_edit.list)"),
		MTCommand.param("indices", "string", "point indices and ranges, comma separated: \"0,4-9\" (see stroke_edit.points)", ""),
		MTCommand.param("box", "string", "the points inside this canvas box: \"x,y,w,h\"", ""),
		MTCommand.param("add", "bool", "add to the selected points instead of replacing them", false)],
		func(a): return stroke_select_points(a)) \
		.with_result("the selected point indices of that stroke") \
		.with_examples(["stroke_edit.select_points stroke=0 indices=10-14", "stroke_edit.select_points stroke=2 box=\"40,40,30,30\""])
	r.register("stroke_edit.transform_points", "Moves, turns and scales the selected points (stroke_edit.select_points) as one undo step; points around them follow less and less over the falloff (0: only the selected ones). Turning and scaling go around the selected points' middle.",
		[MTCommand.param("dx", "float", "move right by this many canvas pixels", 0.0),
		MTCommand.param("dy", "float", "move down by this many canvas pixels", 0.0),
		MTCommand.param("angle", "float", "turn clockwise by this many degrees", 0.0),
		MTCommand.param("scale", "float", "scale by this factor", 1.0, {"min": 0.01}),
		MTCommand.param("falloff", "float", "how far along the stroke (canvas pixels) it reaches, fading out (-1: the falloff setting, 0: only there)", -1.0)],
		func(a): return stroke_transform_points(a)) \
		.with_result("the selected points' new positions [[x, y]]") \
		.with_examples(["stroke_edit.select_points stroke=0 indices=20; stroke_edit.transform_points dy=-30 falloff=60"])
	r.register("stroke_edit.add_point", "Adds a point on the line of a selected stroke, where it's nearest to a canvas position (like Ctrl+click in Points mode); the new point becomes the selected one.",
		[MTCommand.param("x", "float", "canvas x"), MTCommand.param("y", "float", "canvas y")],
		func(a): return stroke_add_point(a)) \
		.with_result("[stroke index, new point index]") \
		.with_examples(["stroke_edit.select indices=0; stroke_edit.add_point x=100 y=50"])
	r.register("stroke_edit.redraw", "Redraws a part of a stroke (like drawing over it in Stroke Edit's Redraw mode), one undo step: the path starts on the stroke and replaces the part up to where it comes back onto it; ending away from the stroke replaces the stroke's end it heads for. Width and color run from one side of the cut to the other.",
		[MTCommand.param("stroke", "int", "the stroke's index (see stroke_edit.list)"),
		MTCommand.param("points", "string", "the path on the canvas: \"x,y x,y ...\", starting on the stroke"),
		MTCommand.param("reach", "float", "how near the stroke (canvas pixels) the path must end to come back onto it (-1: half the width + 10)", -1.0)],
		func(a): return stroke_redraw(a)) \
		.with_result("how many points the stroke has now") \
		.with_examples(["stroke_edit.redraw stroke=0 points=\"100,100 150,60 200,100\""])
	r.register("stroke_edit.width", "Makes a stroke thicker (factor > 1) or thinner around the place nearest a canvas point, fading out over the falloff along the stroke, like dragging in Stroke Edit's Width mode. One undo step.",
		[MTCommand.param("stroke", "int", "the stroke's index (see stroke_edit.list)"),
		MTCommand.param("x", "float", "canvas x of the place"), MTCommand.param("y", "float", "canvas y of the place"),
		MTCommand.param("factor", "float", "width times this there (2: twice as thick, 0.5: half, 0: down to nothing)", 2.0, {"min": 0.0}),
		MTCommand.param("falloff", "float", "how far along the stroke (canvas pixels) it reaches, fading out (-1: the falloff setting, 0: only there)", -1.0)],
		func(a): return stroke_width(a)) \
		.with_result("the stroke's widths along it: [width at each point]") \
		.with_examples(["stroke_edit.width stroke=0 x=200 y=100 factor=3 falloff=50"])
	r.register("stroke_edit.delete_points", "Deletes the selected points (stroke_edit.select_points), one undo step. A stroke left with fewer than two points is deleted.", [],
		func(_a): return stroke_delete_points()).with_result("how many strokes the layer has now")
	r.register("stroke_edit.smooth", "Evens out the selected points (fading out over the falloff), or the whole selected strokes when no point is selected; the ends stay. One undo step.",
		[MTCommand.param("rounds", "int", "rounds of averaging each point with its neighbors (-1: the smooth_strength setting)", -1)],
		func(a): return stroke_smooth(a)) \
		.with_examples(["stroke_edit.select indices=0; stroke_edit.smooth rounds=20"])
	r.register("bucket.fill", "Fills the area under a point (as the canvas shows it) with a color, on the active paint layer. Uses the bucket settings (bucket.set: tolerance, grow, fill_mode).",
		[MTCommand.param("x", "float", "canvas x"), MTCommand.param("y", "float", "canvas y"),
		MTCommand.param("color", "color", "fill color (empty: the bucket's color)", ""),
		MTCommand.param("layer", "layer", "fill on this layer instead of the active one", ""),
		MTCommand.param("animate", "bool", "play the filling animation", false)],
		func(a): return await bucket_fill(a)).with_examples(["bucket.fill x=120 y=80 color=#3366ff"])
	r.register("gradient.draw", "Draws a gradient from one canvas point to another with the gradient tool's settings (gradient.set: shape, color_ramp, opacity, area, area_tolerance): area=New layer makes a gradient layer on top (its ends editable later); Color area / Same color everywhere paints it into the active paint layer inside the color area under the start point, like the bucket (one undo step).",
		[MTCommand.param("x1", "float", "canvas x of the start (the first color)"), MTCommand.param("y1", "float", "canvas y of the start"),
		MTCommand.param("x2", "float", "canvas x of the end (the last color)"), MTCommand.param("y2", "float", "canvas y of the end"),
		MTCommand.param("layer", "layer", "an area gradient: paint on this layer instead of the active one", "")],
		func(a): return await gradient_draw(a)).with_result("the new gradient layer's name, or the painted layer's") \
		.with_examples(["gradient.set shape=Conic area=\"New layer\"; gradient.draw x1=200 y1=150 x2=300 y2=150", "gradient.set area=\"Color area\" area_tolerance=0.1; gradient.draw x1=50 y1=50 x2=150 y2=50"])

## Commands made from the tools and the editor menu (they exist once the editor is ready).
static func register_automatic(r):
	for tool in ToolsManager.TOOLS:
		var id := tool_id(tool)
		if id in BUTTON_TOOLS:
			continue
		var get_specs := func(): return settings_specs(tool)
		if get_specs.call().is_empty() and !tool.settings_appear_later:
			continue
		var set_command : MTCommand = r.register(id + ".set", "Changes %s settings (the ones in the tool settings panel)." % tool.tool_name,
			[], func(a): return tool_set(tool, a), id)
		set_command.params_provider = get_specs
		set_command.open_params = true # Settings appear as others change (brush_type=Clone shows clone_from)
		r.register(id + ".get", "The %s settings and their values." % tool.tool_name, [],
			func(_a): return values_of(tool), id).with_result("{setting: value}")
		for action in actions_of(tool):
			if r._commands.has(id + "." + action.name): # A written command does it better (e.g. awaits)
				continue
			r.register(id + "." + action.name, "%s: %s." % [tool.tool_name, action.name.capitalize()], [],
				func(_a): await tool.get(action.property).call(); tool.changed.emit(); return true, id) # (await: some take frames, e.g. erasing pixels)
	var editor = mt_globals.main_window
	for item in editor.MENU:
		if !item.has("command"):
			continue
		var command : MTCommand = r.register("menu." + item.command, "Menu %s." % item.menu.replace("/", " > "), [],
			func(_a): return await menu_command(item.command), "menu")
		command.interactive = true

# -----------------------------------------------------------------------
#                                 Helpers
# -----------------------------------------------------------------------

static func tool_id(tool : ToolBase) -> String:
	return tool.tool_name.to_lower().trim_suffix(" tool").replace(" ", "_")

static func find_tool(id : String) -> ToolBase:
	for tool in ToolsManager.TOOLS:
		if tool_id(tool) == id or tool.tool_name.to_lower() == id.to_lower():
			return tool
	return null

## Parameter specs from an object's inspector properties (tools, layers).
static func settings_specs(object : Object) -> Array[Dictionary]:
	var specs : Array[Dictionary] = []
	if object is ToolBase and tool_id(object) in BUTTON_TOOLS:
		return specs
	var view = object.get_inspector_properties()
	if !(view is Array) or view.size() < 2:
		return specs
	for key in view[1].keys():
		var spec := spec_from_inspector(key, object)
		if !spec.is_empty():
			specs.append(spec)
	return specs

## "name", "name:minvalue:0:maxvalue:1:step:0.01", "name,Option A,Option B" (or "name:dropdown,..."),
## "scale:lock_aspect".
static func spec_from_inspector(key : String, object : Object) -> Dictionary:
	if key.contains(","):
		var parts := key.split(",")
		var options := Array(parts.slice(1))
		var property := parts[0].trim_suffix(":dropdown")
		return {"name": property, "type": "enum", "options": options, "description": _description_of(object, property),
			"required": false, "current": options[clampi(int(object.get(property)), 0, options.size() - 1)]}
	var parts := key.split(":")
	var property := parts[0]
	var value = object.get(property)
	var spec := {"name": property, "required": false, "description": _description_of(object, property)}
	match typeof(value):
		TYPE_INT: spec.type = "int"
		TYPE_FLOAT: spec.type = "float"
		TYPE_BOOL: spec.type = "bool"
		TYPE_STRING: spec.type = "path" if property.contains("path") else "string"
		TYPE_COLOR: spec.type = "color"
		TYPE_VECTOR2: spec.type = "vector2"
		TYPE_OBJECT when value is Gradient: spec.type = "gradient"
		TYPE_DICTIONARY when value.has("rgb"): spec.type = "curves"
		_: return {} # Functions are actions, other resources aren't settable from text yet
	for i in range(1, parts.size() - 1):
		match parts[i]:
			"minvalue": spec.min = float(parts[i + 1])
			"maxvalue": spec.max = float(parts[i + 1])
			"step": spec.step = float(parts[i + 1])
	spec.current = MTCommand._json_value(value)
	return spec

## Function settings of a tool (e.g. switch_color_function): actions without parameters.
static func actions_of(tool : ToolBase) -> Array:
	var actions : Array = []
	var view = tool.get_inspector_properties()
	if !(view is Array) or view.size() < 2:
		return actions
	for key in view[1].keys():
		var property : String = key.split(":")[0].split(",")[0]
		if tool.get(property) is Callable and !property.ends_with("_dialog_function"): # Dialogs need someone at the screen
			actions.append({"name": property.trim_suffix("_function"), "property": property})
	return actions

static func values_of(object : Object) -> Dictionary:
	var values := {}
	var view = object.get_inspector_properties()
	if !(view is Array) or view.size() < 2:
		return values
	for key in view[1].keys():
		var property : String = key.split(":")[0].split(",")[0]
		var value = object.get(property)
		if value is Callable or (value is Object and !(value is Gradient)):
			continue
		var spec := spec_from_inspector(key, object)
		values[property] = spec.current if spec.get("type") == "enum" else MTCommand._json_value(value)
	return values

static func tool_set(tool : ToolBase, args : Dictionary):
	# In the given order, checking each against the settings shown at that moment
	for key in args:
		var spec := {}
		for candidate in settings_specs(tool):
			if candidate.name == key:
				spec = candidate
		if spec.is_empty():
			return MTCommand.fail("%s has no setting \"%s\" now (settings: %s)" % [tool.tool_name, key, ", ".join(settings_specs(tool).map(func(s): return s.name))])
		var converted := MTCommand.coerce(args[key], spec)
		if converted[1] != "":
			return MTCommand.fail(converted[1])
		tool.set(key, converted[0])
	tool.changed.emit() # Refreshes the tool settings panel
	return values_of(tool)

static func describe_tools() -> Array:
	var tools : Array = []
	for tool in ToolsManager.TOOLS:
		var id := tool_id(tool)
		if id in BUTTON_TOOLS:
			continue
		var actions : Array = []
		for action in actions_of(tool):
			actions.append(id + "." + action.name)
		tools.append({"id": id, "name": tool.tool_name, "description": tool.tool_desc,
			"settings": settings_specs(tool).map(func(s): return s.name), "actions": actions})
	return tools

static func find_layer(layer_name : String, layers = null) -> base_layer:
	if layers == null:
		if !ToolsManager.current_project:
			return null
		layers = ToolsManager.current_project.layers_container.layers
	for layer in layers:
		if layer.name == layer_name:
			return layer
		var found := find_layer(layer_name, layer.children)
		if found:
			return found
	return null

static func project_state():
	var project : Project = ToolsManager.current_project
	if project == null:
		return null
	var active := project.layers_container.get_active_layer()
	return {
		"path": project.save_path,
		"canvas_size": [project.canvas_size.x, project.canvas_size.y],
		"layers": _layers_state(project.layers_container.layers, project),
		"active_layer": active.name if active else null,
		"current_tool": tool_id(ToolsManager.current_tool) if ToolsManager.current_tool else null,
		"can_undo": project.undo_redo.has_undo() if project.undo_redo else false,
	}

static func _layers_state(layers : Array, project : Project) -> Array:
	var result : Array = []
	for layer in layers:
		result.append({"name": layer.name, "type": base_layer.LAYER_TYPE.keys()[layer.type],
			"plain": !layer.has_template_node(), # (Its kind's node removed: it draws nothing of its own)
			"selected": project.layers_container.selected_layers.has(layer),
			"properties": values_of(layer), "children": _layers_state(layer.children, project)})
	return result

static func _needs_project():
	return null if ToolsManager.current_project else MTCommand.fail("No project open (project.new)")

static func _make_active(layer : base_layer, keep_others := false):
	var selected := ToolsManager.current_project.layers_container.selected_layers
	if !keep_others:
		selected.clear()
	selected.erase(layer)
	selected.insert(0, layer)
	ToolsManager.current_project.layers_container._on_layers_changed()

# -----------------------------------------------------------------------
#                                 Commands
# -----------------------------------------------------------------------

static func project_new(a : Dictionary):
	ProjectsManager.new_project(Vector2(a.width, a.height), a.default_layer, a.name)
	ToolsManager.current_project = ProjectsManager.current_project
	return project_state()

static func project_save(a : Dictionary):
	if _needs_project(): return _needs_project()
	var project := ToolsManager.current_project
	if a.path != "":
		project.save_path = a.path
	return project.save_path if project.save_project() else MTCommand.fail("Couldn't save to " + project.save_path)

static func _effect_layer(a : Dictionary):
	if _needs_project(): return _needs_project()
	var layer := find_layer(a.layer)
	if layer == null:
		return MTCommand.fail("No layer named \"%s\" (see layer.list)" % a.layer)
	if !layer.supports_effects():
		return MTCommand.fail("\"%s\" can't have effects (lights and reference layers draw no picture of their own)" % a.layer)
	return layer

static func layer_effect_add(a : Dictionary):
	var layer = _effect_layer(a)
	if !(layer is base_layer): return layer
	var type : String = EffectGraph.chain_types()[a.type] if a.type is int else str(a.type) # (Enums come as their index)
	var value = null # The default
	if str(a.value) != "":
		var input := EffectGraph.input_def(type, EffectGraph.TYPES[type].main)
		var spec := _effect_input_spec(input)
		spec.name = "value"
		var converted := MTCommand.coerce(a.value, spec)
		if converted[1] != "":
			return MTCommand.fail(converted[1])
		value = converted[0]
	return layer.add_effect(type, value)

static func layer_effect_remove(a : Dictionary):
	var layer = _effect_layer(a)
	if !(layer is base_layer): return layer
	if !layer.remove_effect(a.effect):
		return MTCommand.fail("\"%s\" has no effect node named \"%s\" (see layer.effect_list; the input and output nodes stay)" % [a.layer, a.effect])
	return true

static func layer_effect_list(a : Dictionary):
	var layer = _effect_layer(a)
	if !(layer is base_layer): return layer
	var graph : Dictionary = layer.effect_graph
	var all := EffectGraph.names(graph)
	var result := []
	for id in EffectGraph.display_order(graph):
		var node : Dictionary = EffectGraph.nodes(graph)[id]
		var type : Dictionary = EffectGraph.TYPES.get(node.type, {})
		if node.type in ["input", "output"] or type.is_empty():
			continue
		var value = EffectGraph.value_of(graph, id, type.main) if type.has("main") else null
		result.append({"name": all[id], "type": node.type, "value": MTCommand._json_value(value), "enabled": !node.get("muted", false)})
	return result

## The node types layer.graph_add_node takes (not the input and output nodes).
static func addable_node_types() -> Array:
	return EffectGraph.TYPES.keys().filter(func(t): return EffectGraph.TYPES[t].category != "")

static func layer_graph_get(a : Dictionary):
	var layer = _effect_layer(a)
	if !(layer is base_layer): return layer
	var graph : Dictionary = layer.effect_graph
	var all := EffectGraph.names(graph)
	var nodes := []
	for id in EffectGraph.display_order(graph):
		var node : Dictionary = EffectGraph.nodes(graph)[id]
		var settings := {}
		for input in EffectGraph.TYPES.get(node.type, {}).get("inputs", []):
			var value = EffectGraph.value_of(graph, id, input.name)
			if input.type == EffectGraph.ENUM:
				value = input.options[clampi(int(value), 0, input.options.size() - 1)]
			if !(value is String and EffectGraph.is_port(input)): # (Ports taking the layer's picture)
				settings[input.name] = MTCommand._json_value(value)
		nodes.append({"name": all[id], "type": node.type, "position": MTCommand._json_value(node.get("pos", Vector2.ZERO)),
			"settings": settings, "enabled": !node.get("muted", false)})
	var links := []
	for link in EffectGraph.links(graph):
		if all.has(link[0]) and all.has(link[2]):
			links.append({"from": "%s.%s" % [all[link[0]], link[1]], "to": "%s.%s" % [all[link[2]], link[3]]})
	var inputs := []
	for input in EffectGraph.inputs(graph):
		var value = input.value
		if input.type == EffectGraph.ENUM:
			value = input.options[clampi(int(value), 0, input.options.size() - 1)]
		inputs.append({"name": input.name, "type": input.type, "value": MTCommand._json_value(value)})
	return {"nodes": nodes, "links": links, "inputs": inputs}

static func layer_graph_add_node(a : Dictionary):
	var layer = _effect_layer(a)
	if !(layer is base_layer): return layer
	var type : String = addable_node_types()[a.type] if a.type is int else str(a.type)
	if !addable_node_types().has(type):
		return MTCommand.fail("No node type \"%s\" (types: %s)" % [type, ", ".join(addable_node_types())])
	var added := EffectGraph.add_node(layer.effect_graph, type, Vector2(a.x, a.y))
	layer.set_effect_graph_with_undo(added[0], "Add %s Node" % EffectGraph.TYPES[type].label)
	return EffectGraph.names(added[0])[added[1]]

## "node.port" in a layer's graph: [id, port], or a Failure.
static func _graph_port(layer : base_layer, text : String, output : bool):
	var parts := text.split(".")
	var graph : Dictionary = layer.effect_graph
	if parts.size() != 2:
		return MTCommand.fail("\"%s\" isn't node.port (e.g. saturation.color)" % text)
	if EffectGraph.is_empty(graph):
		graph = EffectGraph.make_empty()
	var id := EffectGraph.id_named(graph, parts[0])
	if id < 0:
		return MTCommand.fail("No node \"%s\" (see layer.graph_get)" % parts[0])
	var type : String = EffectGraph.nodes(graph)[id].type
	if output and EffectGraph.output_type_in(graph, id, parts[1]) == "":
		var outputs : Array = EffectGraph.TYPES[type].outputs.map(func(o): return o[0])
		if type == "input":
			outputs.append_array(EffectGraph.inputs(graph).map(func(i): return i.name))
		return MTCommand.fail("%s has no output \"%s\" (outputs: %s)" % [parts[0], parts[1], ", ".join(outputs)])
	if !output and EffectGraph.input_def(type, parts[1]).is_empty():
		return MTCommand.fail("%s has no input \"%s\" (inputs: %s)" % [parts[0], parts[1], ", ".join(EffectGraph.TYPES[type].inputs.map(func(i): return i.name))])
	return [id, parts[1]]

static func layer_graph_connect(a : Dictionary):
	var layer = _effect_layer(a)
	if !(layer is base_layer): return layer
	var from = _graph_port(layer, a.from, true)
	if from is MTCommand.Failure: return from
	var to = _graph_port(layer, a.to, false)
	if to is MTCommand.Failure: return to
	var graph : Dictionary = layer.effect_graph if !EffectGraph.is_empty(layer.effect_graph) else EffectGraph.make_empty()
	if EffectGraph.would_loop(graph, from[0], to[0]):
		return MTCommand.fail("Linking %s to %s would make a loop" % [a.from, a.to])
	var linked := EffectGraph.connect_ports(graph, from[0], from[1], to[0], to[1])
	if linked == graph:
		return MTCommand.fail("%s can't go into %s (settings only take an exposed input of their kind)" % [a.from, a.to])
	layer.set_effect_graph_with_undo(linked, "Connect Nodes")
	return true

## The spec MTCommand.coerce checks a node input's value with.
static func _effect_input_spec(input : Dictionary) -> Dictionary:
	match input.type:
		EffectGraph.FLOAT: return {"name": input.name, "type": "float", "min": input.get("min", -INF), "max": input.get("max", INF)}
		EffectGraph.ENUM: return {"name": input.name, "type": "enum", "options": input.get("options", [])}
		EffectGraph.CURVES: return {"name": input.name, "type": "curves"}
		EffectGraph.LAYER_REF: return {"name": input.name, "type": "string"}
		EffectGraph.STRING: return {"name": input.name, "type": "string"}
		EffectGraph.GRADIENT: return {"name": input.name, "type": "gradient"}
		EffectGraph.VEC2: return {"name": input.name, "type": "vector2"}
	return {"name": input.name, "type": "color"}

static func layer_graph_set(a : Dictionary):
	var layer = _effect_layer(a)
	if !(layer is base_layer): return layer
	var graph : Dictionary = layer.effect_graph
	var id := EffectGraph.id_named(graph, a.node)
	if id < 0 or EffectGraph.nodes(graph)[id].type in ["input", "output"]:
		return MTCommand.fail("No effect node \"%s\" (see layer.graph_get)" % a.node)
	if a.setting == "enabled":
		var on := MTCommand.coerce(a.value, {"name": "value", "type": "bool"})
		if on[1] != "": return MTCommand.fail(on[1])
		layer.set_effect_graph_with_undo(EffectGraph.set_muted(graph, id, !on[0]), "Enable Node" if on[0] else "Disable Node")
		return true
	var input := EffectGraph.input_def(EffectGraph.nodes(graph)[id].type, a.setting)
	if input.is_empty():
		return MTCommand.fail("%s has no input \"%s\"" % [a.node, a.setting])
	if !EffectGraph.link_into(graph, id, a.setting).is_empty():
		return MTCommand.fail("%s.%s is linked: set what feeds it (an exposed input: layer.set)" % [a.node, a.setting])
	var converted := MTCommand.coerce(a.value, _effect_input_spec(input))
	if converted[1] != "": return MTCommand.fail(converted[1])
	layer.set_effect_graph_with_undo(EffectGraph.set_value(graph, id, a.setting, base_layer._effect_value(input, converted[0])), "Set " + a.setting.capitalize())
	return true

static func layer_graph_expose(a : Dictionary):
	var layer = _effect_layer(a)
	if !(layer is base_layer): return layer
	var to = _graph_port(layer, a.to, false)
	if to is MTCommand.Failure: return to
	var graph : Dictionary = layer.effect_graph if !EffectGraph.is_empty(layer.effect_graph) else EffectGraph.make_empty()
	var exposed := EffectGraph.expose(graph, to[0], to[1], a.name, layer.effect_names_taken())
	layer.set_effect_graph_with_undo(exposed[0], "Expose " + to[1].capitalize())
	return exposed[1]

static func layer_graph_unexpose(a : Dictionary):
	var layer = _effect_layer(a)
	if !(layer is base_layer): return layer
	if EffectGraph.exposed(layer.effect_graph, a.name).is_empty():
		return MTCommand.fail("\"%s\" has no exposed input \"%s\" (see layer.graph_get)" % [a.layer, a.name])
	layer.set_effect_graph_with_undo(EffectGraph.unexpose(layer.effect_graph, a.name), "Remove Input " + a.name)
	return true

static func layer_graph_rename_input(a : Dictionary):
	var layer = _effect_layer(a)
	if !(layer is base_layer): return layer
	if EffectGraph.exposed(layer.effect_graph, a.name).is_empty():
		return MTCommand.fail("\"%s\" has no exposed input \"%s\" (see layer.graph_get)" % [a.layer, a.name])
	var renamed := EffectGraph.rename_input(layer.effect_graph, a.name, a.new_name, layer.effect_names_taken())
	layer.set_effect_graph_with_undo(renamed[0], "Rename Input")
	return renamed[1]

static func layer_graph_disconnect(a : Dictionary):
	var layer = _effect_layer(a)
	if !(layer is base_layer): return layer
	var to = _graph_port(layer, a.to, false)
	if to is MTCommand.Failure: return to
	layer.set_effect_graph_with_undo(EffectGraph.disconnect_input(layer.effect_graph, to[0], to[1]), "Disconnect Nodes")
	return true

## Node names (comma separated) in a layer's graph: their ids, or a Failure.
static func _graph_ids(graph : Dictionary, text : String):
	var ids : Array = []
	for node_name in text.split(",", false):
		var id := EffectGraph.id_named(graph, node_name.strip_edges())
		if id < 0:
			return MTCommand.fail("No node \"%s\" (see layer.graph_get)" % node_name.strip_edges())
		ids.append(id)
	return ids

static func layer_graph_duplicate(a : Dictionary):
	var layer = _effect_layer(a)
	if !(layer is base_layer): return layer
	var target = layer
	if str(a.to_layer) != "":
		target = _effect_layer({"layer": a.to_layer})
		if !(target is base_layer): return target
	var ids = _graph_ids(layer.effect_graph, a.nodes)
	if ids is MTCommand.Failure: return ids
	var copied := EffectGraph.copy_nodes(layer.effect_graph, ids)
	if copied.nodes.is_empty():
		return MTCommand.fail("Nothing to copy: the input and output nodes can't be copied")
	var pasted := EffectGraph.paste_nodes(target.effect_graph, copied, Vector2(a.x, a.y), a.keep_inputs and target == layer)
	target.set_effect_graph_with_undo(pasted[0], "Duplicate Nodes")
	var all := EffectGraph.names(pasted[0])
	return pasted[1].map(func(id): return all[id])

static func layer_graph_make_links(a : Dictionary):
	var layer = _effect_layer(a)
	if !(layer is base_layer): return layer
	var graph : Dictionary = layer.effect_graph if !EffectGraph.is_empty(layer.effect_graph) else EffectGraph.make_empty()
	var ids = _graph_ids(graph, a.nodes)
	if ids is MTCommand.Failure: return ids
	layer.set_effect_graph_with_undo(EffectGraph.link_in_order(graph, ids), "Make Links")
	return true

static func layer_graph_insert(a : Dictionary):
	var layer = _effect_layer(a)
	if !(layer is base_layer): return layer
	var graph : Dictionary = layer.effect_graph
	var ids = _graph_ids(graph, "%s,%s" % [a.node, a.into])
	if ids is MTCommand.Failure: return ids
	var linked := EffectGraph.insert_on_link(graph, ids[0], ids[1], a.port)
	if linked == graph:
		return MTCommand.fail("Can't put %s there: it needs no links of its own, a link into %s's %s, and an input and output that fit it" % [a.node, a.into, a.port])
	layer.set_effect_graph_with_undo(linked, "Insert Node")
	return true

static func project_pack(a : Dictionary):
	if _needs_project(): return _needs_project()
	var path : String = a.path
	if !path.to_lower().ends_with(".zip") and !MTStorage.is_saf(path):
		path += ".zip"
	return path if ToolsManager.current_project.pack(path) else MTCommand.fail("Couldn't pack the project into " + path)

static func canvas_snapshot(a : Dictionary):
	if _needs_project(): return _needs_project()
	await RenderingServer.frame_post_draw # The latest changes rendered
	var image : Image
	if a.layer != "":
		var layer := find_layer(a.layer)
		if layer == null or !layer.has_pixels():
			return MTCommand.fail("\"%s\" has no pixels (no Paint node), snapshot the whole canvas instead" % a.layer)
		image = layer.get_image()
	else:
		image = await mt_globals.main_window.get_canvas_image() # Straight colors, as PNGs store them
	if a.max_size > 0 and maxi(image.get_width(), image.get_height()) > a.max_size:
		var factor := float(a.max_size) / maxi(image.get_width(), image.get_height())
		image.resize(maxi(1, int(image.get_width() * factor)), maxi(1, int(image.get_height() * factor)), Image.INTERPOLATE_LANCZOS)
	if a.path != "":
		var error := image.save_png(a.path)
		return {"width": image.get_width(), "height": image.get_height(), "path": a.path} if error == OK \
			else MTCommand.fail("Couldn't write %s (error %d)" % [a.path, error])
	return {"width": image.get_width(), "height": image.get_height(),
		"png_base64": Marshalls.raw_to_base64(image.save_png_to_buffer())}

static func history_list():
	if _needs_project(): return _needs_project()
	var history : ProjectHistory = ToolsManager.current_project.history
	var current_id := history.get_current_id()
	var done := {}
	for step in history.path_to(current_id):
		done[step.id] = true
	var on_line := {}
	for step in history.steps:
		on_line[step.id] = true
	var result : Array = []
	var stack : Array = [ProjectHistory.ROOT_ID]
	while !stack.is_empty(): # Parents before children
		var node := history.get_step(stack.pop_back())
		for i in range(node.children.size() - 1, -1, -1):
			stack.push_back(node.children[i])
		if node.id == ProjectHistory.ROOT_ID:
			continue
		result.append({"id": node.id, "name": node.name, "parent": node.parent, "on_line": on_line.has(node.id),
			"done": done.has(node.id), "can_jump": history.can_jump_to(node.id) == ""})
	return {"current": current_id, "steps": result}

static func history_jump(a : Dictionary):
	if _needs_project(): return _needs_project()
	var history : ProjectHistory = ToolsManager.current_project.history
	var problem := history.jump_to(a.id)
	if problem != "":
		return MTCommand.fail(problem)
	return history.get_step(a.id).get("name", "")

## The Stroke Edit tool, on the active Vector Brush layer (or an error).
static func _stroke_edit_tool():
	if _needs_project(): return _needs_project()
	var active = ToolsManager.current_project.layers_container.get_active_layer()
	if active == null or !active.has_strokes():
		return MTCommand.fail("The active layer has no vector strokes (a Vector Brush layer, or a layer with a Brush Strokes node)")
	var tool = find_tool("stroke_edit")
	if tool.layer != active:
		tool.layer = active
		tool._set_selection([])
	return tool

static func stroke_list():
	var tool = _stroke_edit_tool()
	if tool is Dictionary: return tool
	var strokes : Array = []
	for i in tool.layer.strokes.size():
		var stroke : Stroke = tool.layer.strokes[i]
		var bounds : Rect2 = tool.stroke_bounds(stroke)
		strokes.append({"index": i, "type": Stroke.TYPE.keys()[stroke.type], "mode": Stroke.MODE.keys()[stroke.mode],
			"points": stroke.points.size(), "size": stroke.size,
			"color": "#" + stroke.color[0].to_html() if !stroke.color.is_empty() else "",
			"bounds": [bounds.position.x, bounds.position.y, bounds.size.x, bounds.size.y],
			"pickable": tool.is_pickable(stroke), "selected": tool.selected.has(stroke)})
	return {"layer": tool.layer.name, "strokes": strokes}

static func _selected_indices(tool) -> Array:
	return tool.selected.map(func(stroke): return tool.layer.strokes.find(stroke))

static func stroke_select(a : Dictionary):
	var tool = _stroke_edit_tool()
	if tool is Dictionary: return tool
	ToolsManager.assign_tool(tool.tool_name, ToolsManager.TOOLS.find(tool))
	var picked : Array = []
	for part in str(a.indices).split(",", false):
		if !part.strip_edges().is_valid_int():
			return MTCommand.fail("\"%s\" isn't a stroke index" % part)
		var index := part.strip_edges().to_int()
		if index < 0 or index >= tool.layer.strokes.size():
			return MTCommand.fail("No stroke %d (the layer has %d)" % [index, tool.layer.strokes.size()])
		picked.append(tool.layer.strokes[index])
	if a.x >= 0.0 and a.y >= 0.0:
		var at = tool.stroke_at(Vector2(a.x, a.y))
		if at: picked.append(at)
	if a.box != "":
		var v := str(a.box).split_floats(",")
		if v.size() != 4:
			return MTCommand.fail("box is \"x,y,w,h\"")
		picked.append_array(tool.strokes_in(Rect2(v[0], v[1], v[2], v[3]).abs()))
	var selection : Array = tool.selected.duplicate() if a.add else []
	for stroke in picked:
		if !selection.has(stroke):
			selection.append(stroke)
	tool._set_selection(selection)
	return _selected_indices(tool)

static func stroke_selection_action(method : String):
	var tool = _stroke_edit_tool()
	if tool is Dictionary: return tool
	if tool.selected.is_empty():
		return MTCommand.fail("No strokes selected (stroke_edit.select)")
	tool.call(method)
	return tool.layer.strokes.size() if method == "delete_selection" else _selected_indices(tool)

static func stroke_transform(a : Dictionary):
	var tool = _stroke_edit_tool()
	if tool is Dictionary: return tool
	if tool.selected.is_empty():
		return MTCommand.fail("No strokes selected (stroke_edit.select)")
	var pivot : Vector2 = tool.selection_bounds().get_center()
	var transform := Transform2D(0.0, Vector2(a.dx, a.dy)) * Transform2D(0.0, pivot) \
		* Transform2D(deg_to_rad(a.angle), Vector2(a.scale, a.scale), 0.0, Vector2.ZERO) * Transform2D(0.0, -pivot)
	var before := {}
	for stroke in tool.selected:
		before[stroke] = stroke.get_edit_state()
		stroke.set_edit_state(tool.transformed_state(stroke, before[stroke], transform))
	tool._record("Transform Strokes", before)
	var bounds : Rect2 = tool.selection_bounds()
	return [bounds.position.x, bounds.position.y, bounds.size.x, bounds.size.y]

static func _stroke_by_index(tool, index : int):
	if index < 0 or index >= tool.layer.strokes.size():
		return MTCommand.fail("No stroke %d (the layer has %d)" % [index, tool.layer.strokes.size()])
	var stroke : Stroke = tool.layer.strokes[index]
	if !tool.has_editable_points(stroke):
		return MTCommand.fail("Stroke %d has no points to edit (a fill)" % index)
	return stroke

static func stroke_points(a : Dictionary):
	var tool = _stroke_edit_tool()
	if tool is Dictionary: return tool
	var stroke = _stroke_by_index(tool, a.stroke)
	if stroke is Dictionary: return stroke
	var points : Array = []
	for i in stroke.points.size():
		points.append([stroke.points[i].x, stroke.points[i].y, stroke.size_pressure[i] if i < stroke.size_pressure.size() else 1.0])
	return {"points": points, "selected": Array(tool.selected_points.get(stroke, PackedInt32Array()))}

static func stroke_select_points(a : Dictionary):
	var tool = _stroke_edit_tool()
	if tool is Dictionary: return tool
	var stroke = _stroke_by_index(tool, a.stroke)
	if stroke is Dictionary: return stroke
	ToolsManager.assign_tool(tool.tool_name, ToolsManager.TOOLS.find(tool))
	var indices := PackedInt32Array()
	for part in str(a.indices).split(",", false):
		var ends := part.strip_edges().split("-", false)
		if ends.is_empty() or ends.size() > 2 or !ends[0].is_valid_int() or (ends.size() == 2 and !ends[1].is_valid_int()):
			return MTCommand.fail("\"%s\" isn't a point index or range" % part)
		for i in range(ends[0].to_int(), (ends[-1].to_int()) + 1):
			if i >= stroke.points.size():
				return MTCommand.fail("No point %d (the stroke has %d)" % [i, stroke.points.size()])
			indices.append(i)
	if a.box != "":
		var v := str(a.box).split_floats(",")
		if v.size() != 4:
			return MTCommand.fail("box is \"x,y,w,h\"")
		var box := Rect2(v[0], v[1], v[2], v[3]).abs()
		for i in stroke.points.size():
			if box.has_point(stroke.points[i]):
				indices.append(i)
	tool.select_points(stroke, indices, a.add)
	return Array(tool.selected_points.get(stroke, PackedInt32Array()))

static func stroke_transform_points(a : Dictionary):
	var tool = _stroke_edit_tool()
	if tool is Dictionary: return tool
	if tool.selected_points.is_empty():
		return MTCommand.fail("No points selected (stroke_edit.select_points)")
	var setting : float = tool.falloff
	if a.falloff >= 0.0: tool.falloff = a.falloff
	tool.transform_points(func(pivot : Vector2) -> Transform2D:
		return Transform2D(0.0, Vector2(a.dx, a.dy)) * Transform2D(0.0, pivot) \
			* Transform2D(deg_to_rad(a.angle), Vector2(a.scale, a.scale), 0.0, Vector2.ZERO) * Transform2D(0.0, -pivot))
	tool.falloff = setting
	var result : Array = []
	for stroke in tool.selected_points:
		for i in tool.selected_points[stroke]:
			result.append([stroke.points[i].x, stroke.points[i].y])
	return result

static func stroke_add_point(a : Dictionary):
	var tool = _stroke_edit_tool()
	if tool is Dictionary: return tool
	var pos := Vector2(a.x, a.y)
	var best : Stroke = null
	var best_distance := INF
	for stroke in tool.selected:
		if tool.has_editable_points(stroke) and stroke.points.size() >= 2:
			var distance : float = pos.distance_to(tool.closest_on_stroke(stroke, pos).point)
			if distance < best_distance:
				best_distance = distance
				best = stroke
	if best == null:
		return MTCommand.fail("No selected stroke with a line (stroke_edit.select)")
	tool.edit_mode = tool.EDIT_MODE.POINTS
	var index : int = tool.insert_point(best, pos)
	return [tool.layer.strokes.find(best), index]

static func stroke_redraw(a : Dictionary):
	var tool = _stroke_edit_tool()
	if tool is Dictionary: return tool
	var stroke = _stroke_by_index(tool, a.stroke)
	if stroke is Dictionary: return stroke
	var path := PackedVector2Array()
	for pair in str(a.points).split(" ", false):
		var v := pair.split_floats(",")
		if v.size() != 2:
			return MTCommand.fail("points is \"x,y x,y ...\"")
		path.append(Vector2(v[0], v[1]))
	if path.size() < 2:
		return MTCommand.fail("The path needs two points or more")
	if !tool._hits(stroke, path[0], maxf(a.reach, 10.0)):
		return MTCommand.fail("The path doesn't start on stroke %d" % a.stroke)
	var reach : float = a.reach if a.reach >= 0.0 else stroke.size * 0.5 + 10.0
	if !tool.redraw(stroke, path, reach):
		return MTCommand.fail("Nothing to redraw (the stroke has no line or the path is too short)")
	return stroke.points.size()

static func stroke_width(a : Dictionary):
	var tool = _stroke_edit_tool()
	if tool is Dictionary: return tool
	var stroke = _stroke_by_index(tool, a.stroke)
	if stroke is Dictionary: return stroke
	var setting : float = tool.falloff
	if a.falloff >= 0.0: tool.falloff = a.falloff
	tool.change_width(stroke, Vector2(a.x, a.y), a.factor)
	tool.falloff = setting
	var widths : Array = []
	for p in stroke.size_pressure:
		widths.append(snappedf(p * stroke.size, 0.01))
	return widths

static func stroke_delete_points():
	var tool = _stroke_edit_tool()
	if tool is Dictionary: return tool
	if tool.selected_points.is_empty():
		return MTCommand.fail("No points selected (stroke_edit.select_points)")
	tool.delete_points()
	return tool.layer.strokes.size()

static func stroke_smooth(a : Dictionary):
	var tool = _stroke_edit_tool()
	if tool is Dictionary: return tool
	if tool.selected.is_empty():
		return MTCommand.fail("No strokes selected (stroke_edit.select)")
	tool.smooth_selection(a.rounds)
	return true

static func undo(is_undo : bool):
	if _needs_project(): return _needs_project()
	var undo_redo := ToolsManager.current_project.undo_redo
	if is_undo:
		if !undo_redo.has_undo(): return MTCommand.fail("Nothing to undo")
		var action_name := undo_redo.get_current_action_name()
		undo_redo.undo()
		return action_name
	if !undo_redo.has_redo(): return MTCommand.fail("Nothing to redo")
	undo_redo.redo()
	return undo_redo.get_current_action_name()

static func layer_add(a : Dictionary):
	if _needs_project(): return _needs_project()
	var project := ToolsManager.current_project
	var type_name : String = NEW_LAYER_TYPES.keys()[a.type]
	var layer_name : String = a.name if a.name != "" else project.layers_container.get_unused_layer_name()
	if find_layer(layer_name):
		return MTCommand.fail("A layer is already called \"%s\"" % layer_name)
	var kind = NEW_LAYER_TYPES[type_name]
	var layer = load(kind).new() if kind is String else object_layer.new(kind)
	if type_name == "SELECTION": # The current selection's boundary, else the whole canvas
		var cropped := selection_layer.mask_from_selection(project.selection)
		layer.init(layer_name, project, null, cropped[0] if !cropped.is_empty() else null, cropped[1] if !cropped.is_empty() else Rect2i())
	else:
		layer.init(layer_name, project)
	project.layers_container.record_added_layer(layer)
	_make_active(layer)
	return layer_name

static func layer_import_image(a : Dictionary):
	if _needs_project(): return _needs_project()
	if !FileAccess.file_exists(a.path):
		return MTCommand.fail("No file at " + a.path)
	var before := ToolsManager.current_project.layers_container.layers.size()
	ProjectsManager.on_import_image_file(a.path)
	var layers := ToolsManager.current_project.layers_container.layers
	return layers[-1].name if layers.size() > before else MTCommand.fail("Couldn't import " + a.path)

static func layer_select(a : Dictionary):
	var layer := find_layer(a.layer)
	if layer == null: return MTCommand.fail("No layer called \"%s\"" % a.layer)
	_make_active(layer, a.add)
	return layer.name

static func layer_delete(a : Dictionary):
	var layer := find_layer(a.layer)
	if layer == null: return MTCommand.fail("No layer called \"%s\"" % a.layer)
	ToolsManager.current_project.layers_container.delete_layer_with_undo(layer)
	return layer.name

static func layer_move(a : Dictionary):
	var layer := find_layer(a.layer)
	if layer == null: return MTCommand.fail("No layer called \"%s\"" % a.layer)
	var into : base_layer = null
	if a.into != "":
		into = find_layer(a.into)
		if into == null: return MTCommand.fail("No layer called \"%s\"" % a.into)
		if into == layer or ToolsManager.current_project.layers_container.is_ancestor_of(layer, into):
			return MTCommand.fail("\"%s\" can't go inside itself or its own child" % layer.name)
		if !into.accepts_children():
			return MTCommand.fail("\"%s\" can't hold other layers" % into.name)
	ToolsManager.current_project.layers_container.move_layer_into(layer, into, a.index)
	return {"layer": layer.name, "into": into.name if into else "", "index": (into.children if into else ToolsManager.current_project.layers_container.layers).find(layer)}

static func layer_get(a : Dictionary):
	var layer := find_layer(a.layer)
	if layer == null: return MTCommand.fail("No layer called \"%s\"" % a.layer)
	return values_of(layer)

static func layer_set_properties(a : Dictionary):
	var layer := find_layer(a.layer)
	if layer == null: return MTCommand.fail("No layer called \"%s\"" % a.layer)
	# In the given order, each checked against the properties shown at that moment (use_depth=true
	# shows depth), applied right away, then one undo step for all of them
	var changes := {}
	var before := {}
	for given in a.keys():
		if given == "layer":
			continue
		var key : String = layer.setting_alias(given)
		var spec := {}
		for candidate in settings_specs(layer):
			if candidate.name == key:
				spec = candidate
		if spec.is_empty():
			spec = LAYER_EXTRA_PROPERTIES.get(key, {}) # Set elsewhere in the app (layers tree)
		if spec.is_empty():
			for property in before: # Put back what was already changed
				layer.set(property, before[property])
			return MTCommand.fail("\"%s\" has no property \"%s\" now (see layer.get)" % [a.layer, key])
		var converted := MTCommand.coerce(a[given], spec)
		if converted[1] != "":
			for property in before:
				layer.set(property, before[property])
			return MTCommand.fail(converted[1])
		if !before.has(key):
			before[key] = layer.get(key)
		layer.set(key, converted[0])
		changes[key] = converted[0]
	var history := ToolsManager.current_project.history
	history.create_action("Set Layer Properties")
	for key in changes:
		history.add_do_property(layer, key, changes[key])
		history.add_undo_property(layer, key, before[key])
	history.commit_action(false) # Already applied
	ProjectsManager.send_changed_signal()
	return values_of(layer)

static func tool_select(a : Dictionary):
	var tool := find_tool(a.tool)
	if tool == null or tool_id(tool) in BUTTON_TOOLS:
		return MTCommand.fail("No tool \"%s\" (see api.describe tools)" % a.tool)
	ToolsManager.assign_tool(tool.tool_name, ToolsManager.TOOLS.find(tool))
	return tool_id(tool)

static func brush_stroke(a : Dictionary):
	if _needs_project(): return _needs_project()
	if a.layer != "":
		var layer := find_layer(a.layer)
		if layer == null: return MTCommand.fail("No layer called \"%s\"" % a.layer)
		if !ToolsManager.is_paintable(layer): return MTCommand.fail("\"%s\" can't be painted on" % a.layer)
		_make_active(layer)
	var points : PackedVector2Array = a.points
	if points.is_empty():
		return MTCommand.fail("points is empty")
	var pressures : PackedFloat32Array = a.pressures if a.pressures is PackedFloat32Array else PackedFloat32Array()
	var brush = find_tool("brush")
	await RenderingServer.frame_post_draw # The canvas shows the latest changes (clone copies it)
	var tilts : PackedVector2Array = a.tilts if a.tilts is PackedVector2Array else PackedVector2Array()
	await brush.paint_stroke(points, pressures, tilts, a.seconds)
	if a.seconds > 0.0:
		return {"layer": ToolsManager.get_paint_layer().name, "frame_ms": brush.last_stroke_frame_ms}
	return ToolsManager.get_paint_layer().name

static func bucket_fill(a : Dictionary):
	if _needs_project(): return _needs_project()
	if a.layer != "":
		var layer := find_layer(a.layer)
		if layer == null: return MTCommand.fail("No layer called \"%s\"" % a.layer)
		if !ToolsManager.is_paintable(layer): return MTCommand.fail("\"%s\" can't be painted on" % a.layer)
		_make_active(layer)
	var bucket = find_tool("bucket")
	var color : Color = a.color if a.color is Color else bucket.drawing_color1
	await RenderingServer.frame_post_draw # Fill what the canvas shows now
	if !bucket.fill_with_color(Vector2(a.x, a.y), color, a.animate):
		return MTCommand.fail("Nothing to fill at %d,%d (outside the canvas, or a fill is running)" % [a.x, a.y])
	var ok : bool = await bucket.fill_done
	return ToolsManager.get_paint_layer().name if ok else MTCommand.fail("Nothing was filled")

static func gradient_draw(a : Dictionary):
	if _needs_project(): return _needs_project()
	var tool = find_tool("gradient")
	if a.layer != "":
		var layer := find_layer(a.layer)
		if layer == null: return MTCommand.fail("No layer called \"%s\"" % a.layer)
		if !ToolsManager.is_paintable(layer): return MTCommand.fail("\"%s\" can't be painted on" % a.layer)
		_make_active(layer)
	if Vector2(a.x1, a.y1) == Vector2(a.x2, a.y2):
		return MTCommand.fail("The start and the end are the same point")
	await RenderingServer.frame_post_draw # The color area as the canvas shows it now
	var made : String = await tool.draw_between(Vector2(a.x1, a.y1), Vector2(a.x2, a.y2))
	return made if made != "" else MTCommand.fail("Nothing was drawn (the start is outside the canvas or the selection)")

static func layout_save(a : Dictionary):
	var saved_name := MTLayouts.save(a.name)
	return saved_name if saved_name != "" else MTCommand.fail("Give it a name that isn't a built-in layout's")

static func menu_command(command : String):
	var editor = mt_globals.main_window
	if !editor.has_method(command):
		return MTCommand.fail("The editor has no command " + command)
	await editor.call(command)
	return true

## Objects can explain their settings for the API with get_property_descriptions() -> {name: text}.
static func _description_of(object : Object, property : String) -> String:
	if object.has_method("get_property_descriptions"):
		var descriptions : Dictionary = object.get_property_descriptions()
		if descriptions.has(property):
			return descriptions[property]
	if object is base_layer:
		var effect_descriptions : Dictionary = object._effect_descriptions()
		if effect_descriptions.has(property):
			return effect_descriptions[property]
	return property.capitalize()

static func color_pick(a : Dictionary):
	if _needs_project(): return _needs_project()
	var tool : ToolBase = find_tool(a.tool) if a.tool != "" else ToolsManager.last_color_tool
	if tool == null:
		tool = find_tool("brush")
	if !("drawing_color1" in tool):
		return MTCommand.fail("%s has no colors" % tool.tool_name)
	await RenderingServer.frame_post_draw # Pick what the canvas shows now
	var color := ToolsManager.pick_color(Vector2(a.x, a.y), tool, a.from_layer, "drawing_color2" if a.secondary else "drawing_color1")
	return color if color.a > 0.0 else MTCommand.fail("Nothing at %d,%d to pick" % [a.x, a.y])

## Frame times over `seconds`, and the engine's counters.
static func app_performance(a : Dictionary) -> Dictionary:
	var result := {}
	var seconds : float = clampf(float(a.get("seconds", 1.0)), 0.0, 5.0)
	if seconds > 0.0:
		var tree := Engine.get_main_loop() as SceneTree
		var times : Array[float] = []
		var started := Time.get_ticks_usec()
		var last := started
		while Time.get_ticks_usec() - started < int(seconds * 1000000.0):
			await tree.process_frame
			var now := Time.get_ticks_usec()
			times.append((now - last) / 1000.0)
			last = now
		var total := 0.0
		for time in times:
			total += time
		var average := total / maxf(times.size(), 1)
		result.frame_ms = {"average": snappedf(average, 0.01), "worst": snappedf(times.max(), 0.01), "best": snappedf(times.min(), 0.01), "frames": times.size()}
		result.fps = snappedf(1000.0 / maxf(average, 0.001), 0.1)
	else:
		result.fps = Performance.get_monitor(Performance.TIME_FPS)
	result.process_ms = snappedf(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, 0.01)
	result.memory_mb = snappedf(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, 0.1)
	result.video_memory_mb = snappedf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, 0.1)
	result.draw_calls = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	result.nodes = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	result.objects = int(Performance.get_monitor(Performance.OBJECT_COUNT))
	result.platform = OS.get_name()
	result.gpu = RenderingServer.get_video_adapter_name()
	return result

static func layer_trim(a : Dictionary):
	var layer : base_layer = find_layer(a.layer) if a.layer != "" else (ToolsManager.current_project.layers_container.get_active_layer() if ToolsManager.current_project else null)
	if layer == null: return MTCommand.fail("No layer called \"%s\"" % a.layer if a.layer != "" else "No active layer")
	if !layer.has_pixels(): return MTCommand.fail("\"%s\" has no pixels (no Paint node)" % layer.name)
	var area : Rect2i = await layer.trim_to_content()
	return [area.position.x, area.position.y, area.size.x, area.size.y]

static func layer_convert(a : Dictionary):
	var layer := find_layer(a.layer)
	if layer == null: return MTCommand.fail("No layer called \"%s\"" % a.layer)
	if layer.type == base_layer.LAYER_TYPE.RASTER: return MTCommand.fail("\"%s\" is already a paint layer" % a.layer)
	var converted : object_layer = await object_layer.convert_to_paint(layer)
	return converted.name

static func _selection_state(selection : PixelSelection) -> Dictionary:
	if !selection.has_selection():
		return {"selected": false}
	var bounds := selection.get_bounds()
	return {"selected": true, "bounds": [bounds.position.x, bounds.position.y, bounds.size.x, bounds.size.y]}

## Runs a change on the project's selection (may await), returns the selection state.
static func selection_op(change : Callable):
	if _needs_project(): return _needs_project()
	var selection := ToolsManager.current_project.selection
	await change.call(selection)
	return _selection_state(selection)

static func selection_wand(a : Dictionary):
	if _needs_project(): return _needs_project()
	var tool = find_tool("selection")
	tool.tolerance = a.tolerance
	tool.contiguous = a.contiguous
	await RenderingServer.frame_post_draw # Sample what the canvas shows now
	if !await tool.magic_wand(Vector2(a.x, a.y), a.mode):
		return MTCommand.fail("Nothing to select at %d,%d" % [a.x, a.y])
	return _selection_state(ToolsManager.current_project.selection)

static func _palette_needs(a : Dictionary):
	if a.scope == MTPalette.SCOPE.PROJECT and _needs_project(): return _needs_project()
	return null

static func timelapse_info():
	var project : Project = ToolsManager.current_project
	if project == null:
		return MTCommand.fail("No project open (project.new)")
	var size := Timelapse.frame_size(project.canvas_size)
	return {"recording": project.record_timelapse, "frames": Timelapse.frame_count(project),
		"frame_size": [size.x, size.y], "bytes": Timelapse.size_on_disk(project), "folder": Timelapse.folder_of(project)}

static func timelapse_record(a : Dictionary):
	var project : Project = ToolsManager.current_project
	if project == null:
		return MTCommand.fail("No project open (project.new)")
	if project.record_timelapse != a.on:
		project.record_timelapse = a.on
		project.need_save = true
	return timelapse_info()

static func timelapse_capture():
	var project : Project = ToolsManager.current_project
	if project == null:
		return MTCommand.fail("No project open (project.new)")
	if mt_globals.main_window == null or mt_globals.main_window.timelapse == null or DisplayServer.get_name() == "headless":
		return MTCommand.fail("Needs the app's window (not --headless)")
	var frame : int = await mt_globals.main_window.timelapse.capture(project)
	if frame == 0:
		return MTCommand.fail("No frame taken (the project isn't on the canvas)")
	return {"frame": frame}

static func timelapse_export(a : Dictionary):
	var project : Project = ToolsManager.current_project
	if project == null:
		return MTCommand.fail("No project open (project.new)")
	var options := a.duplicate()
	options.format = TimelapseExport.FORMATS[a.format] # (An index)
	if options.format == TimelapseExport.FORMAT_AUTO: # From the file's extension when it names one
		var extension := str(a.path).get_extension().to_lower()
		if extension in [TimelapseExport.FORMAT_MP4, TimelapseExport.FORMAT_AVI]:
			options.format = extension
	var result : Dictionary = await TimelapseExport.new(project, options).run()
	if !result.ok:
		return MTCommand.fail(result.error)
	result.erase("ok")
	return result

static func timelapse_delete():
	var project : Project = ToolsManager.current_project
	if project == null:
		return MTCommand.fail("No project open (project.new)")
	Timelapse.delete_frames(project)
	return timelapse_info()

static func palette_list(a : Dictionary):
	if _palette_needs(a): return _palette_needs(a)
	return Array(MTPalette.to_text(MTPalette.colors(a.scope)).split(" ", false))

static func palette_change(a : Dictionary, change : Callable):
	if _palette_needs(a): return _palette_needs(a)
	if !change.call():
		return MTCommand.fail("No color at %d (see palette.list)" % a.get("index", -1))
	return palette_list(a)

static func palette_use(a : Dictionary):
	if _palette_needs(a): return _palette_needs(a)
	var colors := MTPalette.colors(a.scope)
	if a.index < 0 or a.index >= colors.size():
		return MTCommand.fail("No color at %d: the palette has %d (see palette.list)" % [a.index, colors.size()])
	var tool : ToolBase = ToolsManager.current_tool if ToolsManager.current_tool and "drawing_color1" in ToolsManager.current_tool else ToolsManager.last_color_tool
	if tool == null:
		return MTCommand.fail("No tool with colors yet (tool.select tool=brush)")
	tool.set("drawing_color2" if a.second else "drawing_color1", colors[a.index])
	tool.changed.emit()
	return "#" + colors[a.index].to_html(colors[a.index].a < 1.0)

static func selection_move(a : Dictionary):
	if _needs_project(): return _needs_project()
	var selection := ToolsManager.current_project.selection
	if !selection.has_selection():
		return MTCommand.fail("Nothing is selected (selection.rect, selection.wand...)")
	var offset := Vector2(a.dx, a.dy).round()
	if a.what == 1:
		selection.move(Vector2i(offset))
		return _selection_state(selection)
	var layer : base_layer = find_layer(a.layer) if a.layer != "" else ToolsManager.current_project.layers_container.get_active_layer()
	if layer == null or !layer.has_pixels():
		return MTCommand.fail("Needs a layer with pixels: a paint (RASTER) layer or one with a Paint node (layer.add type=RASTER, or layer.select); what=outline moves only the selection")
	await layer.move_selected(offset, a.copy, ToolsManager.current_color2 if a.leave == 1 else Color(0, 0, 0, 0))
	return _selection_state(selection)

static func selection_paint(a : Dictionary, fill : bool, color : Color):
	if _needs_project(): return _needs_project()
	var layer : base_layer = find_layer(a.layer) if a.layer != "" else ToolsManager.current_project.layers_container.get_active_layer()
	if layer == null or !layer.has_pixels():
		return MTCommand.fail("Needs a layer with pixels: a paint (RASTER) layer or one with a Paint node (layer.add type=RASTER, or layer.select)")
	var done : bool
	if fill:
		done = await layer.fill_selected(color)
	else:
		done = await layer.clear_selected()
	return layer.name if done else MTCommand.fail("Nothing is selected (selection.rect, selection.wand...)")

static func shape_draw(a : Dictionary):
	if _needs_project(): return _needs_project()
	var layer : base_layer = find_layer(a.layer) if a.layer != "" else ToolsManager.current_project.layers_container.get_active_layer()
	if layer == null or !(layer.has_pixels() or layer.has_strokes()):
		return MTCommand.fail("Needs a layer to paint on: a paint (RASTER) or vector brush (BRUSH) layer, or one with a Paint or Brush Strokes node (layer.add type=RASTER, or layer.select)")
	var tool = find_tool("selection")
	var points : PackedVector2Array
	if a.kind == 5:
		points = a.points
		if points.size() < 3:
			return MTCommand.fail("A polygon needs at least 3 points")
	else:
		if a.width <= 0.0 or a.height <= 0.0:
			return MTCommand.fail("The box needs a width and a height")
		points = tool.shape_points(a.kind, Rect2(a.x, a.y, a.width, a.height))
	if !await tool.paint_shape(layer, points, a.paint + 1, a.color, a.color2, a.border_width):
		return MTCommand.fail("Nothing to paint: the shape is outside the canvas or the selection")
	return layer.name

static func selection_to_layer(a : Dictionary):
	if _needs_project(): return _needs_project()
	var project := ToolsManager.current_project
	if a.name != "" and find_layer(a.name):
		return MTCommand.fail("A layer is already called \"%s\"" % a.name)
	var layer := await selection_layer.from_selection(project, [selection_layer.E_MODE.COPY, selection_layer.E_MODE.BOUNDARY, selection_layer.E_MODE.HOLE][a.mode], a.name)
	return layer.name if layer else MTCommand.fail("Nothing is selected (selection.rect, selection.wand...)")

static func selection_to_paint_layer(a : Dictionary):
	if _needs_project(): return _needs_project()
	var project := ToolsManager.current_project
	if a.name != "" and find_layer(a.name):
		return MTCommand.fail("A layer is already called \"%s\"" % a.name)
	if !project.selection.has_selection():
		return MTCommand.fail("Nothing is selected (selection.rect, selection.wand...)")
	var active := project.layers_container.get_active_layer()
	if a.source == 2 and (active == null or !active.has_pixels()):
		return MTCommand.fail("cut needs the active layer to have pixels (a paint layer, or a Paint node)")
	if a.source == 1 and active == null:
		return MTCommand.fail("No active layer to copy from (layer.select)")
	var color : Color = a.color if a.color is Color else ToolsManager.current_color1
	var layer := await selection_layer.paint_layer_from_selection(project, a.source, color, a.name)
	return layer.name if layer else MTCommand.fail("Couldn't make the paint layer")

## Runs an action on a selection layer (the named one or the active one); returns its name, or the
## paint layer's for to_paint.
static func selection_layer_op(a : Dictionary, action : Callable):
	if _needs_project(): return _needs_project()
	var layer : base_layer = find_layer(a.layer) if a.layer != "" else ToolsManager.current_project.layers_container.get_active_layer()
	if !(layer is selection_layer):
		return MTCommand.fail("Needs a selection layer (selection.to_layer, layer.add type=SELECTION)")
	var result = await action.call(layer)
	return result.name if result is base_layer else layer.name

static func project_open(a : Dictionary):
	if !MTStorage.is_saf(a.path) and !FileAccess.file_exists(a.path):
		return MTCommand.fail("No project at " + a.path)
	if !mt_globals.main_window.do_load_project(a.path):
		return MTCommand.fail("Couldn't open " + a.path)
	ToolsManager.current_project = ProjectsManager.current_project
	return project_state()

static func project_delete_draft(a : Dictionary):
	if !MTStorage.is_draft_path(a.path):
		return MTCommand.fail("%s isn't a draft (see project.list)" % a.path)
	if ProjectsManager.projects.any(func(p): return p.save_path == a.path):
		return MTCommand.fail("Close the draft first")
	if !MTStorage.delete_draft(a.path):
		return MTCommand.fail("Couldn't delete " + a.path)
	mt_globals.main_window.remove_recent(a.path)
	return a.path

static func project_delete(a : Dictionary):
	if MTStorage.is_draft_path(a.path):
		return MTCommand.fail("%s is a draft: project.delete_draft" % a.path)
	if ProjectsManager.projects.any(func(p): return p.save_path == a.path):
		return MTCommand.fail("Close the project first")
	if !MTStorage.can_delete_project(a.path):
		return MTCommand.fail("Can't delete %s (not found, or reached through the file picker: project.forget)" % a.path)
	if !MTStorage.delete_project(a.path):
		return MTCommand.fail("Couldn't delete " + a.path)
	mt_globals.main_window.remove_recent(a.path)
	return a.path

static func project_forget(a : Dictionary):
	if !mt_globals.main_window.recent_files.has(a.path):
		return MTCommand.fail("%s isn't in the recent projects (see project.list)" % a.path)
	mt_globals.main_window.remove_recent(a.path)
	return a.path

## The first open Shading Reference panel (not the hidden background renderers).
static func _shading_panel():
	for node in mt_globals.main_window.find_children("*", "VBoxContainer", true, false):
		if node.get_script() and node.get_script().resource_path.ends_with("shading_reference.gd") and !node.background_mode:
			return node
	return null

static func reference_place(a : Dictionary):
	if _needs_project(): return _needs_project()
	var layer := ShadingBackground.place(ToolsManager.current_project, _shading_panel(), Vector2(a.x, a.y))
	if a.scale > 0.0:
		layer.scale = Vector2(a.scale, a.scale)
	layer.opacity = a.opacity
	return layer.name

## The reference layer a command means: by name, else the active one, else the first.
static func _reference_layer(layer_name : String):
	var project := ToolsManager.current_project
	if layer_name != "":
		var named := find_layer(layer_name)
		return named if named is reference_layer else null
	var active = project.layers_container.get_active_layer()
	if active is reference_layer:
		return active
	var all := ShadingBackground.reference_layers(project)
	return all[0] if !all.is_empty() else null

static func reference_set(a : Dictionary):
	if _needs_project(): return _needs_project()
	var layer = _reference_layer(a.layer)
	if layer == null:
		return MTCommand.fail("No reference layer%s (reference.place)" % ((" called \"%s\"" % a.layer) if a.layer != "" else ""))
	if a.opacity >= 0.0: layer.opacity = a.opacity
	if a.scale > 0.0: layer.scale = Vector2(a.scale, a.scale)
	if a.x >= 0.0 or a.y >= 0.0:
		layer.position = Vector2(a.x if a.x >= 0.0 else layer.position.x, a.y if a.y >= 0.0 else layer.position.y)
	if a.visible != "": layer.hidden = !(a.visible.to_lower() in ["true", "1", "yes", "on"])
	ToolsManager.current_project.need_save = true
	return _reference_info(layer)

static func reference_remove(a : Dictionary):
	if _needs_project(): return _needs_project()
	var layer = _reference_layer(a.layer)
	if layer == null:
		return MTCommand.fail("No reference layer to remove")
	ToolsManager.current_project.layers_container.delete_layer_with_undo(layer)
	return layer.name

static func reference_image_add(a : Dictionary):
	if _needs_project(): return _needs_project()
	var at := Vector2(a.x, a.y) if !(a.x is String) and !(a.y is String) else Vector2.INF # ("" = not given)
	var index := ReferenceImages.add_file(ToolsManager.current_project, a.path, at)
	return index if index >= 0 else MTCommand.fail("Can't read an image at " + a.path)

static func reference_image_list():
	if _needs_project(): return _needs_project()
	var project := ToolsManager.current_project
	ReferenceImages.ensure_layout(project)
	var images : Array = []
	for i in project.reference_images.size():
		var entry : Dictionary = project.reference_images[i]
		images.append({"index": i, "file": entry.file, "position": entry.position, "scale": entry.scale, "size": entry.size})
	return {"images": images, "view": {"offset": project.reference_view.get("offset", Vector2.ZERO), "zoom": project.reference_view.get("zoom", 1.0)},
		"colors": project.reference_colors.map(func(c): return "#" + c.to_html(c.a < 1.0))}

static func reference_image_set(a : Dictionary):
	if _needs_project(): return _needs_project()
	var project := ToolsManager.current_project
	if a.index < 0 or a.index >= project.reference_images.size():
		return MTCommand.fail("No reference image %d" % a.index)
	var entry : Dictionary = project.reference_images[a.index]
	ReferenceImages.ensure_layout(project)
	# ("" = not given: kept)
	var corner := Vector2(entry.position.x if a.x is String else a.x, entry.position.y if a.y is String else a.y)
	if !ReferenceImages.place(project, a.index, corner, entry.scale if a.scale is String else a.scale):
		return MTCommand.fail("The scale must be more than 0")
	return true

static func reference_image_frame(a : Dictionary):
	if _needs_project(): return _needs_project()
	var project := ToolsManager.current_project
	if a.index >= project.reference_images.size() or a.index < -1:
		return MTCommand.fail("No reference image %d" % a.index)
	if ReferencePanel.shown.is_empty():
		return MTCommand.fail("The Reference Panel isn't open")
	ReferencePanel.shown[0].frame(a.index)
	return project.reference_view

static func reference_image_remove(a : Dictionary):
	if _needs_project(): return _needs_project()
	return true if ReferenceImages.remove(ToolsManager.current_project, a.index) else MTCommand.fail("No reference image %d" % a.index)

static func reference_info():
	if _needs_project(): return _needs_project()
	return ShadingBackground.reference_layers(ToolsManager.current_project).map(_reference_info)

static func _reference_info(layer) -> Dictionary:
	return {"name": layer.name, "position": layer.position, "scale": layer.scale.x, "opacity": layer.opacity,
		"visible": !layer.hidden, "settings": layer.settings}

static func color_pick_screen(a : Dictionary):
	if !ScreenColorPicker.is_supported():
		return MTCommand.fail("This system doesn't let apps read the screen (Wayland, Android, web)")
	var tool : ToolBase = find_tool(a.tool) if a.tool != "" else ToolsManager.last_color_tool
	if tool == null:
		tool = find_tool("brush")
	if !("drawing_color1" in tool):
		return MTCommand.fail("%s has no colors" % tool.tool_name)
	var color := DisplayServer.screen_get_pixel(Vector2i(a.x, a.y))
	color.a = 1.0
	tool.set("drawing_color2" if a.secondary else "drawing_color1", color)
	tool.changed.emit()
	return color

static func guide_change(change : Callable, action_name : String):
	if _needs_project(): return _needs_project()
	var project := ToolsManager.current_project
	var guides : Array = project.guides.duplicate(true)
	change.call(guides)
	project.history.create_action(action_name)
	project.history.add_do_property(project, "guides", guides)
	project.history.add_undo_property(project, "guides", project.guides.duplicate(true))
	project.history.commit_action()
	project.need_save = true
	return guides

static func example_open(a : Dictionary):
	var result : Dictionary = await BuiltinExamples.open(a.index)
	if !result.ok:
		return MTCommand.fail(result.get("error", "The example failed"))
	return project_state()

static func script_run(r, a : Dictionary):
	var result : Dictionary = await r.run_script(a.text, a.one_undo_step)
	return result if result.ok else MTCommand.fail("Line %d: %s" % [result.get("line", 0), result.get("error", "")])

## width or height 0: keep it.
static func canvas_resize(a : Dictionary):
	if _needs_project(): return _needs_project()
	var project := ToolsManager.current_project
	var size := Vector2(a.width if a.width > 0 else project.canvas_size.x, a.height if a.height > 0 else project.canvas_size.y)
	project.set_canvas_size_with_undo(size, a.anchor)
	return [project.canvas_size.x, project.canvas_size.y]

static func canvas_scale(a : Dictionary):
	if _needs_project(): return _needs_project()
	var project := ToolsManager.current_project
	var old := project.canvas_size
	var size : Vector2
	if a.percent > 0.0:
		size = old * a.percent / 100.0
	elif a.width > 0 and a.height > 0:
		size = Vector2(a.width, a.height)
	elif a.width > 0:
		size = Vector2(a.width, a.width * old.y / old.x)
	elif a.height > 0:
		size = Vector2(a.height * old.x / old.y, a.height)
	else:
		return MTCommand.fail("Give a percent, or a width and/or height")
	size = size.round()
	if size.x < 1 or size.y < 1 or size.x > 16384 or size.y > 16384:
		return MTCommand.fail("The new size %dx%d is out of range (1 to 16384 per side)" % [size.x, size.y])
	await ImageTransforms.scale_image(project, size, ImageTransforms.INTERPOLATIONS[a.interpolation])
	return [project.canvas_size.x, project.canvas_size.y]

static func canvas_crop(a : Dictionary):
	if _needs_project(): return _needs_project()
	var project := ToolsManager.current_project
	var rect := Rect2i(a.x, a.y, a.width, a.height)
	if a.width == 0 or a.height == 0:
		rect = project.selection.get_bounds()
		if !rect.has_area():
			return MTCommand.fail("Nothing selected: select an area first, or give x, y, width and height")
	ImageTransforms.crop_canvas(project, rect)
	return [project.canvas_size.x, project.canvas_size.y]

static func canvas_flip(a : Dictionary):
	if _needs_project(): return _needs_project()
	ImageTransforms.flip_canvas(ToolsManager.current_project, a.vertical)
	return true

static func canvas_rotate(a : Dictionary):
	if _needs_project(): return _needs_project()
	var degrees : int = posmod(a.degrees, 360)
	if !(degrees in [90, 180, 270]):
		return MTCommand.fail("degrees must be 90, -90 (270) or 180")
	var project := ToolsManager.current_project
	ImageTransforms.rotate_canvas(project, -90 if degrees == 270 else degrees)
	return [project.canvas_size.x, project.canvas_size.y]

## The layer named in a["layer"], or the active one; a failure when there's none.
static func _layer_or_active(a : Dictionary):
	if _needs_project(): return _needs_project()
	var layer : base_layer = find_layer(a.layer) if a.layer != "" else ToolsManager.current_project.layers_container.get_active_layer()
	if layer == null: return MTCommand.fail("No layer called \"%s\"" % a.layer if a.layer != "" else "No active layer")
	return layer

static func layer_flip(a : Dictionary):
	var layer = _layer_or_active(a)
	if !(layer is base_layer): return layer
	ImageTransforms.flip_layer(ToolsManager.current_project, layer, a.vertical)
	return layer.name

static func layer_rotate(a : Dictionary):
	var layer = _layer_or_active(a)
	if !(layer is base_layer): return layer
	ImageTransforms.rotate_layer(ToolsManager.current_project, layer, a.degrees)
	return layer.name
