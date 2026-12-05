# Sprite Painter: code kept for reference

Parts of the Sprite Painter addon (Godot editor image painter by Don Tnowe, MIT license, see
`LICENSE.md`) that My Touch doesn't have yet. The addon itself was removed: it was never loaded
by the app, and the tools it had in common with ours (brush, pencil, clone, normal map brush,
bucket, magic wand) were ported long ago.

Godot ignores this folder (`.gdignore`): the scripts here don't run and won't parse as they are
(they extend the addon's `EditingTool` and work on `Image` pixels on the CPU). Read them for the
ideas and the math; build the features the My Touch way (tools extend `ToolBase`, paint layers
are raster/vector layers, undo goes through `project.history`). See ROADMAP.md, Phase 10.

| File | What it's good for |
|---|---|
| `tools/tool_shape.gd`, `shaders/shape.tres`, `icons/` | Shape tool: rectangle, ellipse, triangle, diamond, hexagon; fill with color 1, color 2 or none; border width; erase mode; anti-aliasing; Shift for even sides. The shader draws them with signed distance fields. |
| `tools/tool_line.gd`, `shaders/line.tres` | Line tool: width, anti-aliasing, Shift snaps to 45°. SDF line shader. |
| `tools/tool_gradient.gd`, `shaders/gradient.tres` | Gradient types we lack: conic and bounding box; a gradient limited to a color area (contiguous or global, with tolerance). |
| `tools/tool_brush_shading.gd` | Shading brush: paints only inside the color area where the stroke started (contiguous or global, tolerance). Our `BRUSH_SHADING` type is still unused. |
| `tools/tool_select.gd` | Moving selected pixels: drag inside a selection to move them (leave transparency or color 2 behind), Ctrl copies, or move the selection outline only. XOR selection mode. |
| `image_scripts/` | Image adjustments run on a selection: Adjust HSV, Channel Curves (R, G, B, A), Constrain to Palette, Outline (width, color, sample patterns, outline only), Silhouette Normal Map (bevel from the shape's edge). `image_script.gd` is their base: a parameter list that builds the UI. |
| `ui/image_transform_menu.gd` | Image menu: rotate 90° either way, flip horizontally or vertically, crop to the selection, expand the canvas with a 9-way anchor, resize with interpolation and percent mode. |
| `ui/tool_switcher.gd` | Tools sharing one shortcut: pressing it again cycles through them. |
| `ui/color_picker.gd` | A palette of swatches next to the two colors. |
| `tools/editing_tool_base.gd` | The addon's tool base class, for reading the others (property helpers, crosshair, rect from drag). |
