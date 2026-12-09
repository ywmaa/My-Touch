class_name BuiltinExamples

## Example projects the user can open (File > Examples, File > Projects, example.open). Each one
## is a command script (see the Commands autoload) that builds the project, so examples keep
## working as the app changes, and show how to use the commands. "# title:" and "# description:"
## lines name them. To add one: write the script here and list it in EXAMPLES.

const NORMAL_MAP_SPHERE := """
# title: Normal map: circle to sphere
# description: Two flat gray circles under the same light. The right one uses a normal map painted with the normal map brush (Dome mode) on a hidden layer, so the light shades it like a sphere. Select "color" and look at Lighting > Normal map in the Properties panel.
project.new width=800 height=500 name="Example - Normal map sphere"

# The normal map: one big Dome dab over the right circle (hidden, it's only data)
layer.add type=RASTER name="normal map (hidden)"
brush.set brush_type="Normal map" normal_mode=Dome normal_tilt=60 brushsize=300 hardness=1 opacity=1 flow=1 spacing=1 brush_shape=Circle correct_geometry=Off
brush.stroke points="560,250 561,250"
layer.set layer="normal map (hidden)" hidden=true

# Two identical flat circles
layer.add type=RASTER name=color
selection.ellipse x=90 y=100 width=300 height=300
selection.ellipse x=410 y=100 width=300 height=300 mode=add
selection.fill color=#b0aca4
selection.none

# A warm light on the left, low over the canvas, and a dark ambient
layer.add type=LIGHT name=lamp
layer.set layer=lamp position=40,120 light_range=1100 energy=1.1 light_height=60 cast_shadows=false ambient_color=#2a2a32

# Only the right circle gets the normal map (it's painted only there)
layer.set layer=color normal_map=1
layer.select layer=color
"""

const HEIGHT_MAP := """
# title: Height map: painted bumps
# description: A flat gray panel shaded by a height map: soft white strokes on a hidden paint layer are read as height (Lighting > Normal map kind: Brightness), so the light rakes across a raised wave and two domes. Paint more white on "height (hidden)" (show it first, or paint blind) to add relief, black or the eraser to lower it.
project.new width=800 height=500 name="Example - Height map"

# The height: white is high, transparent is the lowest (hidden, it's only data)
layer.add type=RASTER name="height (hidden)"
brush.set brush_type=Draw brush_shape=Circle brushsize=40 hardness=0 drawing_color1=#ffffff opacity=1 flow=1 spacing=0.1 correct_geometry=Off
brush.stroke points="150,250 250,170 350,250 450,330 550,250 650,170"
brush.set brushsize=140
brush.stroke points="200,390 200.5,390"
brush.stroke points="600,390 600.5,390"
layer.set layer="height (hidden)" hidden=true

# The flat panel
layer.add type=RASTER name=color
selection.rect x=60 y=60 width=680 height=380
selection.fill color=#b0aca4
selection.none

# A light low on the top left, and a dark ambient
layer.add type=LIGHT name=lamp
layer.set layer=lamp position=60,60 light_range=1400 energy=1.2 light_height=80 cast_shadows=false ambient_color=#2a2a32

layer.set layer=color normal_map="height (hidden)" normal_map_kind="Brightness (height map)" height_strength=10
layer.select layer=color
"""

const FAKE_SHADOWS := """
# title: Fake shadows
# description: Shapes casting shadows on the ground without any light layer: each layer's silhouette is laid on the ground from where it touches it. The pillar and the ball use the 2D effect (direction and length), the figure the 3D effect (a light's direction, sharp at the feet, softer far away). Select a shape layer and open Shadow in the Properties panel.
project.new width=800 height=500 name="Example - Fake shadows"

layer.add type=RASTER name=ground
selection.all
selection.fill color=#e9e1cf
selection.none

# A pillar: long shadow behind, to the right
layer.add type=RASTER name=pillar
selection.rect x=130 y=120 width=60 height=260
selection.fill color=#6c7a89
selection.none
layer.set layer=pillar cast_shadow=true shadow_direction=300 shadow_length=0.7 shadow_softness=6 shadow_fade=0.6

# A figure (body and head): 3D effect, a low light from the front-left
layer.add type=RASTER name=figure
selection.ellipse x=360 y=210 width=80 height=170
selection.ellipse x=375 y=150 width=50 height=50 mode=add
selection.fill color=#c8553d
selection.none
layer.set layer=figure cast_shadow=true shadow_effect="3D (light)" shadow_light_azimuth=330 shadow_light_elevation=35 shadow_ground_tilt=0.5 shadow_softness=8 shadow_fade=0.3

# A ball: a colored shadow straight toward the viewer
layer.add type=RASTER name=ball
selection.ellipse x=580 y=300 width=90 height=80
selection.fill color=#3d8bc8
selection.none
layer.set layer=ball cast_shadow=true shadow_direction=90 shadow_length=0.25 shadow_softness=8 shadow_fade=0.2 shadow_color=#1d3557aa
layer.select layer=figure
"""

const SHADOWS_ON_WALLS := """
# title: Shadows on walls
# description: 3D shadows falling onto other upright layers: the posts cast the 3D effect and the wall and the sign have "Receive shadows" on, so the shadows climb them where they stand in the way and carry on along the ground above a short wall. Move a post or the wall with the move tool, or change a post's light in Shadow in the Properties panel.
project.new width=800 height=500 name="Example - Shadows on walls"
layer.add type=RASTER name=ground
bucket.fill x=10 y=10 color=#e9e1cf

# A long low wall, and a sign standing farther back: both receive shadows
layer.add type=TEXT name=sign
layer.set layer=sign text="[font_size=90][color=#2a9d8f]WALL[/color]" position=330,90 receive_shadows=true
layer.add type=RASTER name=wall
selection.rect x=100 y=250 width=600 height=70
selection.fill color=#7a9cc6
selection.none
layer.set layer=wall receive_shadows=true

# Two posts in front, lit low from the front-left
layer.add type=RASTER name=post
selection.rect x=170 y=160 width=80 height=240
selection.fill color=#c8553d
selection.none
layer.set layer=post cast_shadow=true shadow_effect="3D (light)" shadow_light_azimuth=330 shadow_light_elevation=15 shadow_ground_tilt=0.5 shadow_softness=3 shadow_fade=0 shadow_color=#000000aa
layer.add type=RASTER name=small_post
selection.rect x=480 y=270 width=40 height=160
selection.fill color=#c8553d
selection.none
layer.set layer=small_post cast_shadow=true shadow_effect="3D (light)" shadow_light_azimuth=330 shadow_light_elevation=25 shadow_ground_tilt=0.5 shadow_softness=3 shadow_fade=0 shadow_color=#000000aa
layer.select layer=post
"""

const LIGHTS_AND_SHADOWS := """
# title: Lights and shadows
# description: A light layer lights the canvas and the shapes block it ("From lights" shadows). Move the "lamp" layer with the move tool to see the shadows follow, or change its color, range and ambient in the Properties panel.
project.new width=800 height=500 name="Example - Lights and shadows"

layer.add type=RASTER name=floor
selection.all
selection.fill color=#d9d4c7
selection.none

layer.add type=RASTER name=column
selection.rect x=330 y=170 width=50 height=160
selection.fill color=#8d6e63
selection.none
layer.set layer=column cast_shadow=true shadow_mode="From lights"

layer.add type=RASTER name=vase
selection.ellipse x=500 y=250 width=70 height=90
selection.rect x=520 y=225 width=30 height=30 mode=add
selection.fill color=#5c8a6e
selection.none
layer.set layer=vase cast_shadow=true shadow_mode="From lights"

layer.add type=LIGHT name=lamp
layer.set layer=lamp position=200,240 light_range=650 energy=1.3 light_color=#ffd9a0 shadow_smoothing=3 ambient_color=#3a3f52
layer.select layer=lamp
"""

const LIGHT_3D_SHADOWS := """
# title: 3D light: paper cutouts
# description: A 3D light layer ("sun") turns the layers below it into flat cards standing in front of a backdrop, like a paper diorama: their shadows fall on the backdrop, and on the cards behind them that receive shadows (the hill). The shapes' Depth stands them farther from the backdrop (longer shadows). Move "sun" with the move tool, or switch it to Directional in the Properties panel.
project.new width=800 height=500 name="Example - 3D light"

layer.add type=GRADIENT name=sky
layer.set layer=sky color_ramp="0:#a8d0e6 1:#f3e9d2" start_point=400,0 end_point=400,500

layer.add type=RASTER name=hill
selection.ellipse x=-150 y=330 width=1100 height=400
selection.fill color=#7fa36b
selection.none
layer.set layer=hill cast_shadow=true shadow_mode="3D light" receive_shadows=true

layer.add type=RASTER name=tree
selection.rect x=250 y=230 width=24 height=130
selection.ellipse x=200 y=140 width=124 height=120 mode=add
selection.fill color=#3d6b45
selection.none
layer.set layer=tree cast_shadow=true shadow_mode="3D light" use_depth=true depth=50

layer.add type=RASTER name=house
selection.rect x=480 y=250 width=130 height=110
selection.polygon points="470,255 545,190 620,255" mode=add
selection.fill color=#c8553d
selection.none
layer.set layer=house cast_shadow=true shadow_mode="3D light" receive_shadows=true use_depth=true depth=20

layer.add type=LIGHT_3D name=sun
layer.set layer=sun position=120,60 light_height=700 softness=0.4 backdrop_distance=80
layer.select layer=sun
"""

const SCRIPT_SPIRAL := """
# title: Script loops: a sunflower spiral
# description: Built by a script with a loop and math instead of one command per dot: each dot turns by the golden angle and moves out a little, its size and color changing along the way. Read it with File > Examples (or example.list) to learn the script language: set, for, {expressions}.
project.new width=800 height=800 name="Example - Script spiral"
layer.add type=GRADIENT name=background
layer.set layer=background shape=Radial color_ramp="0:#1d3557 1:#0b1320" start_point=400,400 end_point=400,1000
layer.add type=RASTER name=dots

set count = 160
set golden_angle = 2.39996
for i in range(count)
    set t = float(i) / count
    set radius = 26 * sqrt(i)
    set size = 8 + 18 * t
    set x = 400 + radius * cos(i * golden_angle) - size / 2
    set y = 400 + radius * sin(i * golden_angle) - size / 2
    selection.ellipse x={x} y={y} width={size} height={size}
    selection.fill color={Color("#8fd8e8").lerp(Color("#f2c14e"), t)} layer=dots
end
selection.none
"""

const LAYER_EFFECTS := """
# title: Layer effects: curves, saturation, blur
# description: The same little picture four times, each on its own paint layer with different effects: none, Curves (more contrast, cooler shadows), Saturation and Curves together (an old photo), and Blur. Effects change how a layer looks, not its pixels. Above them, a hidden post-process layer: show it and its effects change all four pictures at once (but not the labels above it). Select a layer and open its Effect groups at the bottom of the Properties panel: drag the curve's points, switch an effect off, or use Add Effect.
project.new width=800 height=520 name="Example - Layer effects"

# Four copies of one picture: sky, sun, hill, a white cloud
layer.add type=RASTER name=original
layer.add type=RASTER name=curves
layer.add type=RASTER name="old photo"
layer.add type=RASTER name=blur
set tiles = [["original", 20, 20], ["curves", 410, 20], ["old photo", 20, 270], ["blur", 410, 270]]
for tile in tiles
    set x = tile[1]
    set y = tile[2]
    selection.rect x={x} y={y} width=370 height=230
    selection.fill color=#4a7fb5 layer={tile[0]}
    selection.ellipse x={x + 230} y={y + 30} width=90 height=90
    selection.fill color=#f2b84b layer={tile[0]}
    # The hill: an ellipse cut to the tile
    selection.ellipse x={x - 60} y={y + 140} width=330 height=200
    selection.rect x={x} y={y} width=370 height=230 mode=intersect
    selection.fill color=#4f9a4a layer={tile[0]}
    selection.ellipse x={x + 40} y={y + 40} width=120 height=45
    selection.fill color=#f4f4f0 layer={tile[0]}
end
selection.none

# The effects (each one's setting is a layer setting: layer.set layer=blur blur=20)
layer.effect_add layer=curves type=curves value="rgb 0,0 0.25,0.17 0.75,0.85 1,1 | b 0,0.08 1,0.95"
layer.effect_add layer="old photo" type=saturation value=0
layer.effect_add layer="old photo" type=curves value="rgb 0,0 0.3,0.2 0.7,0.85 1,1 | r 0,0.06 1,1 | g 0,0.03 1,0.94 | b 0,0 1,0.78"
layer.effect_add layer=blur type=blur value=6

# A post-process layer: effects on everything below it (the four pictures, not the labels above).
# Hidden: show it to warm up the whole picture
layer.add type=POST_PROCESS name="warm everything (show me)"
layer.effect_add layer="warm everything (show me)" type=curves value="r 0,0.04 0.5,0.56 1,1 | b 0,0 0.5,0.42 1,0.9"
layer.effect_add layer="warm everything (show me)" type=saturation value=1.15
layer.set layer="warm everything (show me)" hidden=true

# Labels
layer.add type=TEXT name=labels
layer.set layer=labels text="Original" position=30,222 color=#ffffff font_size=18
layer.add type=TEXT name=label2
layer.set layer=label2 text="Curves" position=420,222 color=#ffffff font_size=18
layer.add type=TEXT name=label3
layer.set layer=label3 text="Saturation + Curves" position=30,472 color=#ffffff font_size=18
layer.add type=TEXT name=label4
layer.set layer=label4 text="Blur" position=420,472 color=#ffffff font_size=18
layer.select layer=curves
"""

const TEXT_NODES := """
# title: Text nodes: a text layer, a stencil and a caption
# description: Text comes from Text nodes (Node Editor > Input > Text). A text layer ("title") is a template: a Text node whose settings are exposed on the Layer Input node, so they show in the Properties panel under Text Properties; "glow" is one with a Blur after its Text node. On "stencil", the Text node's mask (the letters) is the layer's alpha: the gradient shows only inside them. On "card", a Text node draws a caption over the paint layer. Select a layer and open the Node Editor to see how; the font settings list the installed fonts (the ▾ button).
project.new width=800 height=500 name="Example - Text nodes"

# The stencil: a colorful gradient, kept only where the letters are
layer.add type=GRADIENT name=stencil
layer.set layer=stencil color_ramp="0:#ff5f6d 0.5:#ffc371 1:#47cacc" start_point=0,0 end_point=800,250
layer.graph_add_node layer=stencil type=text x=0 y=200
layer.graph_set layer=stencil node=text setting=text value="[b]STENCIL[/b]"
layer.graph_set layer=stencil node=text setting=font_size value=150
layer.graph_set layer=stencil node=text setting=offset_x value=60
layer.graph_set layer=stencil node=text setting=offset_y value=60
layer.graph_connect layer=stencil from=text.mask to=output.alpha

# The card: a paint layer, a caption drawn over it
layer.add type=RASTER name=card
selection.rect x=60 y=300 width=680 height=170
selection.fill color=#24364f layer=card
selection.none
layer.graph_add_node layer=card type=text x=200 y=0
layer.graph_set layer=card node=text setting=text value="A caption drawn by a node"
layer.graph_set layer=card node=text setting=font_size value=44
layer.graph_set layer=card node=text setting=text_color value=#f2d16b
layer.graph_set layer=card node=text setting=offset_x value=100
layer.graph_set layer=card node=text setting=offset_y value=355
layer.graph_connect layer=card from=text.color to=output.color
layer.graph_connect layer=card from=text.alpha to=output.alpha

# Text layers: their settings are their Text node's, exposed. A blur after the text makes a glow
layer.add type=TEXT name=glow
layer.set layer=glow text="A text layer" position=270,10 font_size=40 color=#ffb347
layer.effect_add layer=glow type=blur value=6
layer.add type=TEXT name=title
layer.set layer=title text="A text layer" position=270,10 font_size=40 color=#ffffff
layer.select layer=title
"""

const SELECTION_LAYERS := """
# title: Selection layers: saved selections
# description: A little landscape with three selection layers, saved selections that stay with the project. "window" keeps a copy of what was behind it (moved down onto the hill: a copy, not a live view; it can't be painted on, Convert to Paint for that). "gray area" is only a boundary: the post-process layer on top turns everything inside it gray through the Node Editor's Selection Mask node (select "gray inside the area" and open the Node Editor; move "gray area" and the effect follows). "hole" cuts a hole through the layers below. Make your own with the Selection tool: select, then Convert to Selection Layer.
project.new width=800 height=500 name="Example - Selection layers"

# The picture: sky, sun, hill
layer.add type=RASTER name=picture
selection.all
selection.fill color=#4a7fb5
selection.ellipse x=520 y=60 width=140 height=140
selection.fill color=#f2b84b
selection.ellipse x=-100 y=280 width=1000 height=420
selection.fill color=#4f9a4a

# A copy of the sun, moved down onto the hill (the position moves the layer from where it was made)
selection.rect x=500 y=40 width=180 height=180
selection.to_layer mode=copy name=window
layer.set layer=window position=-120,250

# Only a boundary: the post-process layer reads it
selection.ellipse x=60 y=80 width=300 height=260
selection.to_layer mode=boundary name="gray area"

# A hole through everything below it
selection.rect x=660 y=380 width=110 height=90
selection.to_layer mode=hole name=hole
selection.none

# Effects only inside "gray area": the picture and its grayed copy, mixed by the mask
layer.add type=POST_PROCESS name="gray inside the area"
layer.graph_add_node layer="gray inside the area" type=saturation x=240 y=120
layer.graph_add_node layer="gray inside the area" type=selection_mask x=240 y=-60
layer.graph_add_node layer="gray inside the area" type=mix x=480 y=0
layer.graph_set layer="gray inside the area" node=saturation setting=saturation value=0
layer.graph_set layer="gray inside the area" node=selection_mask setting=layer value="gray area"
layer.graph_connect layer="gray inside the area" from=input.color to=saturation.color
layer.graph_connect layer="gray inside the area" from=input.color to=mix.a
layer.graph_connect layer="gray inside the area" from=saturation.color to=mix.b
layer.graph_connect layer="gray inside the area" from=selection_mask.mask to=mix.factor
layer.graph_connect layer="gray inside the area" from=mix.color to=output.color
"""

const LAYER_OBJECTS := """
# title: Layer Objects: a layer is what its nodes make it
# description: "badge" and "beam" are Layer Objects (Add Layer > Layer Object): layers with no kind of their own, made into what they are by the nodes in their graph. "badge" has a Paint node, so brushes, fills and the eraser work on it, and a Text node drawn over its paint. "beam" has only a Gradient node: select it and the Gradient tool drags its ends. Select one and open the Node Editor: remove the Paint node and "badge" can't be painted any more (undo brings its paint back); add a Paint node to any layer to paint on it.
project.new width=800 height=500 name="Example - Layer Objects"
layer.add type=GRADIENT name=sky
layer.set layer=sky color_ramp="0:#1d2b53 1:#7e5a9b" start_point=400,0 end_point=400,500

# A Layer Object with a Gradient node: input -> gradient -> output
layer.add type=OBJECT name=beam
layer.graph_add_node layer=beam type=gradient x=200 y=0
layer.graph_set layer=beam node=gradient setting=ramp value="0:#ffffff00 0.5:#ffe9a855 1:#ffffff00"
layer.graph_set layer=beam node=gradient setting=start_point value=0,0
layer.graph_set layer=beam node=gradient setting=end_point value=800,500
layer.graph_set layer=beam node=gradient setting=shape value=Reflected
layer.graph_connect layer=beam from=input.color to=gradient.color
layer.graph_connect layer=beam from=input.alpha to=gradient.alpha
layer.graph_connect layer=beam from=gradient.color to=output.color
layer.graph_connect layer=beam from=gradient.alpha to=output.alpha

# A Layer Object with a Paint node (its pixels, under what comes in) and a Text node over them
layer.add type=OBJECT name=badge
layer.graph_add_node layer=badge type=paint x=160 y=0
layer.graph_set layer=badge node=paint setting=draw value="Under the input"
layer.graph_connect layer=badge from=input.color to=paint.color
layer.graph_connect layer=badge from=input.alpha to=paint.alpha
layer.graph_add_node layer=badge type=text x=320 y=0
layer.graph_set layer=badge node=text setting=text value="[b]PAINT + TEXT[/b]"
layer.graph_set layer=badge node=text setting=font_size value=48
layer.graph_set layer=badge node=text setting=text_color value=#264653
layer.graph_set layer=badge node=text setting=offset_x value=245
layer.graph_set layer=badge node=text setting=offset_y value=220
layer.graph_connect layer=badge from=paint.color to=text.color
layer.graph_connect layer=badge from=paint.alpha to=text.alpha
layer.graph_connect layer=badge from=text.color to=output.color
layer.graph_connect layer=badge from=text.alpha to=output.alpha
selection.ellipse x=200 y=120 width=400 height=260
selection.fill color=#e9c46a layer=badge
selection.none
layer.select layer=badge
"""

const EXAMPLES := [NORMAL_MAP_SPHERE, HEIGHT_MAP, FAKE_SHADOWS, SHADOWS_ON_WALLS, LIGHTS_AND_SHADOWS, LAYER_EFFECTS, SELECTION_LAYERS, LIGHT_3D_SHADOWS, TEXT_NODES, LAYER_OBJECTS, SCRIPT_SPIRAL]

static func title_of(script : String) -> String:
	return _header(script, "title")

static func description_of(script : String) -> String:
	return _header(script, "description")

static func _header(script : String, key : String) -> String:
	for line in script.split("\n"):
		if line.strip_edges().begins_with("# %s:" % key):
			return line.strip_edges().trim_prefix("# %s:" % key).strip_edges()
	return ""

static func list() -> Array:
	var examples : Array = []
	for i in EXAMPLES.size():
		examples.append({"index": i, "title": title_of(EXAMPLES[i]), "description": description_of(EXAMPLES[i])})
	return examples

## Builds an example project. The user's tool settings are put back afterwards (the script
## changes them to paint), and the history starts empty: the example isn't the user's work yet.
static func open(index : int) -> Dictionary:
	if index < 0 or index >= EXAMPLES.size():
		return {"ok": false, "error": "No example %d (see example.list)" % index}
	var tool_settings := {}
	for tool in ToolsManager.TOOLS:
		if BuiltinCommands.tool_id(tool) in BuiltinCommands.BUTTON_TOOLS:
			continue # Toolbar buttons, not tools
		var values := BuiltinCommands.values_of(tool)
		if !values.is_empty():
			tool_settings[tool] = values
	var was_paused : bool = ProjectsManager.drafts_paused # e.g. --no-drafts
	ProjectsManager.drafts_paused = true # Building it isn't the user's work: no draft
	var result : Dictionary = await Commands.run_script(EXAMPLES[index])
	ProjectsManager.drafts_paused = was_paused
	for tool in tool_settings:
		BuiltinCommands.tool_set(tool, tool_settings[tool])
	var project := ProjectsManager.current_project
	if project and result.ok:
		project.history.clear()
		project.grouped_changes = 0 # The script's steps aren't the user's work either
		project.need_save = false
	return result
