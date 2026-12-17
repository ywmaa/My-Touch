
# My Touch roadmap

Status: ✅ done · 🚧 in progress · ⬜ planned

Constraints that shape every phase:
- **Targets:** Windows, macOS, Linux, Android and Web. The Web build runs on the
  Compatibility renderer, so **no compute shaders / RenderingDevice** unless a fallback exists.
- **Saved projects** store enums by index (`LAYER_TYPE`, `Stroke.TYPE`): only append new values.
- Prefer GPU work through regular canvas rendering (SubViewports, canvas shaders), which works
  on every renderer.

---

## Phase 0: shipped on `feature/brush-fill-shading`

- ✅ Brush size (F) and strength (Shift+F) adjust, Blender style
- ✅ Brush cursor: size circle plus strength circle
- ✅ Bucket fill tool (K): scanline fill on a worker thread, tolerance, grow, global mode,
  fill animation (Preferences toggle)
- ✅ Shading Reference panel: sphere/cube/cylinder/planar head/glTF, movable light, light,
  shadow, bounce and local colors, halftones, notan, planes, presets

## Phase 1: performance quick wins

- ✅ Strokes rebuild once per frame instead of after every point (adding 1500 points went
  from ~270 ms to ~1.3 ms), and textured strokes no longer copy their material on every update
- ✅ Profile on Android (2026-12-05, a Mali-G610 phone, 1920x1080 canvas, driven through the
  live server with `app.performance`):
  - Vector brush layer: about one draw call per stroke, 94 → 83 FPS from 0 to 200 strokes.
  - Paint layer: draw calls stay flat, ~72-80 FPS at 200 strokes; a stroke command ~80 ms
    (including its undo copy); memory grows ~11 MB per 50 strokes (undo images).
  - Bucket fill: `fill_mask` takes **1.0-1.2 s** for a big region (on a worker thread, so no
    freeze, but a one-second wait); reading the canvas ~10-17 ms, applying the fill ~50 ms.
  - Drafts save 2 s after the last change on the main thread (PNG encoding of the layers): one
    frame of **~350-400 ms** right when the user pauses. Idle frames stay under 25 ms.
    ✅ Fixed: automatic saves encode and write their PNGs on worker threads
    (`src/projects/background_saver.gd`); the worst frame went from ~240 to ~60-80 ms on the
    phone (what's left is reading each paint layer's pixels back from the GPU).
  - Fixed too: the camera-cutout margin was multiplied by the UI scale (a 104 px cutout left a
    156 px band) and didn't follow rotation.
  - Found and fixed: the Android build lacked the INTERNET permission, so the live server's local
    port could never open.
- ✅ **GPU flood fill** (done 2026-12-12; chosen over a C++ GDExtension: no native build per
  platform, works on the Web): `ImageFillTools.fill_mask` (1.0-1.2 s on the phone for a big
  region) done with canvas shaders between SubViewports, no compute shaders. For the bucket
  (paint and vector layers), the brush's fill strokes and the magic wand (its mask goes straight
  into the selection's GPU merge).
  - "Every matching pixel": one pass (color distance within the tolerance, alpha included,
    transparent matches transparent, inside the selection).
  - "Connected": a match pass, then each pixel's run start left/right and up/down (pointer
    jumping, ~11 passes per axis, kept as a 16-bit coordinate in two colour channels), then
    rounds where each run's first pixel walks its run and fills the whole run if any of it
    touches the fill: the round count follows the region's turns, not its size. Done when a
    reduction of "anything added" reads back as empty.
  - One readback of the finished mask stays (vector fill strokes keep a PNG, the wand a CPU
    selection image); paint layers could take the mask without it.
  - The CPU fill stays as the fallback; a test checks both give the same mask.
  - Done as `GpuFill` (`src/tools/gpu_fill.gd`): each pass reads the one before through a
    BackBufferCopy in one canvas-sized viewport (one render target, not one per pass). The
    viewports are kept 30 s after a fill for the next one, and the rounds per frame grow
    2, 4, 8 so small fills end in a couple of frames. 288 generated cases (up to 1920x1080,
    both modes, tolerance, selection walls, a spiral corridor) give exactly the CPU's mask,
    also under the Compatibility renderer.
  - ✅ Measured on the phone (2026-12-12, Mali-G610, 1920x1080, whole command incl. the
    stroke/selection): bucket big area 1.25 s → 0.46 s, wand 1.1 s → 0.40 s, small area
    0.69 s → 0.26 s, "every matching pixel" 0.89 s → 0.24 s. A pass costs ~2.5 ms there; the
    first fill after start pays ~0.25 s more for shader compilation.

## Phase 2: raster paint layers (GPU brush engine)

Goal: real brushes (stamp spacing, hardness, tips, rotation, jitter, flow) and a cost that stays
flat as the painting grows, instead of one Line2D per stroke forever.

Design:
- New layer type `RASTER` (appended to `LAYER_TYPE`). Pixels live in a SubViewport whose
  render target is never cleared, shown through a ViewportTexture. Works on every renderer.
- **Brush engine:** while drawing, place dabs along the path at `spacing × size`. Each dab is a
  textured quad drawn into the layer viewport (hardness falloff in a canvas shader, a tip texture,
  rotation, scatter and jitter). Pen pressure drives size, opacity or flow. Eraser = a dab with
  a subtract/erase blend.
- **Stroke buffer:** the current stroke goes to a separate buffer first and is merged when the
  stroke ends, so opacity doesn't stack up where dabs overlap (a "wet edges" option later).
- **Undo:** before a stroke is merged, save the rect it changed (`Image.get_region`) and put the
  before/after regions in UndoRedo. The GPU→CPU read happens once per stroke, not per dab.
- **Saving:** one PNG per raster layer in the project folder (as `image_layer` already does).
- **Bucket fill** on raster layers: draw the mask straight into the layer, so the fill doesn't
  need its own stroke type there.
- **Compatibility:** vector paint layers stay, so old projects still open. Add a
  "Convert to raster layer" command.
- ✅ 2.1 Raster layer (`src/layers/raster_layer.gd`, "Paint Layer" in the add menu, and the
  default layer brushes and fills create): a never-cleared SubViewport per layer, saved as a
  PNG in the project data folder
- ✅ 2.2 Dab brush engine: round tip (hardness), texture tip, pencil (hard pixels), spacing,
  flow, opacity per stroke through the shared stroke buffer, pressure to size, flow or tint,
  eraser, live preview while painting
- ✅ 2.3 Undo with changed-rect snapshots (one GPU read before and after each stroke)
- ✅ 2.4 Bucket fill on raster layers ✅ (drawn into the pixels, animation then merge); color
  picking ✅ (Color Picker tool, I key, Alt+click while painting, `color.pick`); selection masks ✅
- ✅ 2.5 Brush presets: save/load/delete in the brush settings and `brush.preset_*` commands,
  kept for the user (`user://brush_presets.cfg`), not per project
- ✅ 2.6 "Convert to raster layer": Layer Inspector button on vector brush layers and
  `layer.convert_to_raster` (pixel-identical, keeps name, place, opacity and children, undoable)
- ✅ 2.7 Transform raster layers: position, rotation and scale like other layers (move, rotate,
  scale tools, inspector, `layer.set`). Brushes, fills and the color picker work on transformed
  layers in canvas positions
- ✅ 2.8 Free the pixel viewports of deleted layers when nothing uses them anymore (out of the
  undo history, or the project closed)
- ✅ 2.11 Pixel selections (`src/selection/`): Selection tool (M) with rectangle, ellipse, lasso and
  magic wand, replace/add/subtract/intersect (Shift, Alt, Shift+Alt), select all/none/invert,
  marching ants, undoable. Paint layer strokes are clipped to it (merge and live preview), bucket
  fills stay inside it, `selection.fill` / `selection.clear_pixels` on paint layers.
  `selection.*` commands. Vector brush strokes are clipped too: each stroke keeps the selection it
  was drawn in (saved with it, cropped to the selected area) and its shader shows it only inside,
  for drawing and erasing, so changing the selection later doesn't change old strokes.
- ✅ 2.9 Faster undo snapshots on big canvases: only the changed area is read back (a viewport
  that size copies it), the stroke's "before" in the frame it already waits for its last dabs.
  A small stroke on 4000x3000: 103 ms -> 20 ms; 8000x6000: 440 ms -> 20 ms (this PC). Undoable
  changes of one layer also run one after another now (two fills in a row each undo alone).
- ✅ 2.10 Paint layers grow when painted past their edge (a moved or rotated layer, or a stroke
  off the canvas): `pixel_rect` is the pixels' area in the layer's own space (empty = the canvas,
  as old projects load). A dab outside it grows it with a 256 px margin (16384 px per side at
  most): the pixels and the stroke being painted are copied aside on the GPU, the viewports
  resized and the copies drawn back at their new place, while the stroke keeps going. Grown
  layers grow with the canvas but never shrink. Undo steps place pixels in the layer's own space,
  so they stay right after a growth (saved histories too). Fills on moved layers grow it as well,
  normal map layers line up whatever their areas. "Edit > Trim Paint Layer" / `layer.trim` shrinks the
  pixels back to what's painted (never below the canvas; undo steps outside grow it again).

## Phase 3: brushes

- ✅ **Correct geometry mode** (brush setting, paint and vector brush layers): when the stroke
  ends, Auto snaps it to a straight line, an arc or a circle when close to one (least-squares
  circle fit), else smooths it (Ramer-Douglas-Peucker + Catmull-Rom); Straighten and Smooth
  force one. Tolerance setting, pressure kept along the new path (`src/tools/stroke_geometry.gd`).
  Hold to snap (on by default): holding the pen still for half a second while drawing snaps the
  stroke right away; moving on then turns and resizes the snapped shape around its start (a
  circle around its center) until the pen is lifted, like "quick shape" in other apps.
- ✅ **Clone brush:** brush type "Clone" on paint layers. Ctrl+click (or `brush.clone_source`)
  sets the source, strokes copy from a snapshot of the canvas (or the active layer) taken when
  the stroke starts, aligned or not. The old `brush_clone_tool.gd` (never registered) can go.
- ✅ **Normal map brush:** brush type "Normal map" on paint layers, normals encoded as RGB
  (OpenGL style, or DirectX with "flip green"). Modes: Direction (across the stroke, ridges),
  Fixed angle, Dome (round bumps, per pixel), Flat (reset). Tilt setting. Feeds the lighting
  system (phase 5). Pen tilt mode: the surface leans the way the pen leans (up to the tilt
  setting; mice and upright pens paint flat), `brush.stroke tilts=` for scripts. Not tried with
  a real tilting pen yet.
- ✅ **Height maps:** a layer's normal map can be read as height instead ("Normal map kind:
  Brightness"): paint white for high on any paint layer (or import a height map image), the
  shader turns its slopes into normals (Sobel), "Height strength" sets how steep. Example:
  "Height map: painted bumps".

## Phase 4: editor

- ✅ **Shading reference as a canvas background:** drag the Shading Reference view onto the main
  canvas to show it behind the painting as a drawing reference. It keeps the panel's settings
  (model, light, colors, rotation, presets) and follows changes made in the panel. It is never
  part of the picture: not exported, not seen by the bucket fill or the color picker, not saved
  as a layer. Done: "Drag onto the canvas" handle in the panel (tap places it in the middle),
  opacity, size, remove, saved with the project (settings only), `reference.*` commands
  (`ShadingBackground`). Now a reference layer (phase 8): moved with the layer tools.
- ✅ **Multi-selection inspector, Blender behavior:** only the properties every selected layer
  has, the active layer's values, "≈" before properties whose values differ. A plain edit
  changes the active layer, Alt (or the "Apply to all selected" toggle, for touch) changes every
  selected layer, buttons run on each. Inspector edits are undoable now (a slider drag is one
  step).
- ✅ **Depth (Z) for layers + "Use depth" toggle** (done: Layer Inspector "Depth" group,
  `layer.set use_depth=true depth=5`, `base_layer.get_height()` for phase 5): one `depth` value per layer that
  is a **real 3D height**, used by both the drawing order and the 3D effects.
  - Depth off: layers draw in tree order, and the 3D effects treat the layer as lying on the
    ground (height 0).
  - Depth on: `z_index` comes from depth (higher draws on top), and the 3D shadows and lights
    (phase 5) place the layer at that height above the ground plane.
  - Shown in the inspector's Transform group next to position. Moving it updates the cast
    shadow live.
- ✅ **Canvas rulers** (`UI/panels/graph/canvas_ruler.gd`): top and left, in canvas pixels,
  following zoom and pan (1/2/5 steps, minor ticks), mouse position marked. View > Show rulers
  (Ctrl+Shift+R, remembered). Fitting the view leaves room for them. The old
  `UI/panels/graph/Rulers/` scripts are Godot 3 code from another app and unused.
- ✅ **Guides dragged out of the rulers:** drag from the top ruler for a horizontal guide, from
  the left one for a vertical guide; drag a guide to move it, back onto its ruler to delete it.
  Guides show over the canvas (never exported), snap brush strokes, selections, fills and
  transforms when near (a "Snap to guides" toggle), can be locked, hidden (View menu) and
  cleared, and are saved with the project. Commands: `guide.add`, `guide.remove`, `guide.list`.
  Done: drag out, move, drop on a ruler to delete, undoable, View menu (show, lock, snap, clear),
  saved with the project, `guide.*` commands, the Selection tool snaps. Brush strokes (vector and
  paint) snap point by point, so a stroke along a guide comes out straight; the Move tool snaps
  the moved layers' edges or center (the drag is kept unsnapped, so pulling past a guide lets
  go smoothly). Bucket setting "Guides as walls" (off by default): fills stop at the shown
  guides. Not done: scale and rotate.
- ✅ **Reparent from the inspector:** "Parent" row at the top of the Layer Inspector, a popup
  with the layers tree (the layer itself and its children can't be picked, "(none)" is the top
  level), undoable, Alt/the toggle moves all selected layers.
- ✅ **Quick actions, as Blender's context menus**: a right click on the canvas
  while the tool isn't busy (and isn't using right clicks itself), Ctrl+A anywhere, or a right
  click (a long press on touch screens) on a tool's toolbar button opens the tool's menu: its
  presets (picking one from the toolbar also switches to that tool), then its actions. Actions are
  the buttons of its settings by default (Select All / None / Invert / Erase...); the Selection
  tool lists Convert to Selection Layer and Convert to Paint Layer with each kind in a submenu.
  Tools add their own with `get_quick_actions()`. Long presses on the canvas still pick colors.
- ✅ **Built-in brush presets**: **Default** (every preset setting back to how a
  new brush starts) and **Wet Paint** (pigment mixing on, wetness 0.8; only those change). Listed first in the brush tools' presets (not in the eraser's), can't
  be deleted; a saved preset with the same name replaces it.

## Phase 5: shadows and lighting

Every layer gets an **Effect type**: 2D or 3D.
- ✅ **Cast shadows** (per layer)
  - *Real:* lit by light layers (below), the layer's alpha as the occluder. ✅ Done for paint
    and image layers: shadow mode "From lights" builds light occluders from the opaque pixels
    (one-sided, so the shape itself stays lit), rebuilt when the pixels change.
  - *Fake* (no light needed, turns off real casting): a copy of the layer's silhouette, tinted,
    skewed/scaled/offset by a **shadow transform** and blurred with distance, drawn behind the
    layer, like the godotshaders.com "2D cast shadow" shader. Options: color, opacity,
    blur/softness, fade along the length, transform (angle, length, skew, offset).
    ✅ Done for paint and image layers (Layer Inspector "Shadow" group, `layer.set
    cast_shadow=true shadow_direction=300 ...`): color and opacity, direction, length, offset,
    softness, fade; laid on the ground from the shape's base line (found automatically, updated
    when the pixels change). ✅ Vector brush, gradient and text layers too (fake and from
    lights): a copy of their nodes is drawn into a viewport of their own when their shape changes
    (`src/layers/shape_snapshot.gd`, checked 4 times a second while they cast a shadow).
- ✅ **Ground plane, 2D and 3D shadow effect** (per layer, Shadow > Effect):
  - *2D:* the shadow shaped directly (direction, length), the fake shadow above.
  - *3D:* the layer stands upright on the ground and a light (azimuth, elevation) casts its
    shadow there; the ground's tilt sets how it's seen. A flat upright layer's ground shadow is
    exactly an affine projection of its shape, so it's computed directly (no 3D render, works on
    every renderer): physically placed, sharp where it touches the ground and softer away
    (contact hardening), detached when the layer is lifted (its depth height).
  - ✅ Shadows falling onto other upright layers (2026-12-05): a layer with **Receive shadows**
    (Shadow group, `layer.set receive_shadows=true`) catches the 3D shadows of the layers in front
    of it. No 3D scene needed: between two upright layers the shadow is the caster's silhouette
    shifted by a fixed amount (from their ground lines and the light), shown where the receiver
    has pixels and above its ground line; the caster's ground shadow stops where the receiver
    blocks it, carries on above a short receiver, and is hidden behind the receiver's pixels.
    Live (moving layers, lights, depth), every renderer, any layer kind (paint, image, vector,
    text, gradient). `src/layers/received_shadows.gd`, example "Shadows on walls". Limits: a
    caster's ground shadow knows 4 receivers at most, and one receiver doesn't hide another from a
    caster (a shadow can land on both).
- ✅ **Light layers** (`src/layers/light_layer.gd`, "Light Layer" in the add menu,
  `layer.add type=LIGHT`): point or directional (from the layer's rotation), color, energy,
  range, height, cast shadows (color, smoothing), ambient darkening (the topmost visible light
  layer's). Point light shapes: Soft, Hard (an even disc, rim softness setting), Spot (a cone
  pointing where the layer is rotated, angle and side softness settings) or From a layer (a cookie: another paint or image layer's pixels, live, so
  a light can be painted). Blend: Add, Subtract (a dark light), Mix. Links to other layers (normal
  maps, light textures) follow when those layers are renamed.
  Fixed (2026-12-04): "From lights" shadows vanished after any layer change (the canvas
  stripped every node inside the layers when re-adding them, occluders included; now it only
  takes off the layer nodes); paint layers were lit as if tilted (their shader's unset normal
  map decoded to a slanted surface: off-center light with a hard dark edge); directional lights
  put the shapes in their own shadow (they need the other side culled: each shape has an occluder
  set for each light kind; point lights must use the default mask bit 1, other bits cast nothing) and ignored height (now "Elevation" in degrees, for normal maps).
- ✅ **Occluders:** generated from each casting layer's alpha (`BitMap.opaque_to_polygons` →
  LightOccluder2D), rebuilt when the layer changes.
- ✅ **Normal maps:** a paint layer picks another paint layer as its normal map (Layer Inspector
  "Lighting", `layer.set normal_map=1`), painted with the normal map brush and usually hidden:
  light layers shade it, unpainted parts are flat. Image layers too, and the normal map can be an
  image layer: import a normal map image, hide it, pick it. The map is placed where its layer is
  on the canvas (moved, rotated, scaled, grown paint layers line up), followed every frame.
- ✅ **Real 3D shadows on a backdrop** (done 2026-12-09): a third option next
  to the 2D light shadows and the fake 2D / 3D shadow effects. A **3D Light layer** (Add Layer menu,
  `layer.add type=LIGHT_3D`) lights the layers below it as flat cards standing in front of a
  **backdrop** that covers the canvas (a paper diorama). A layer is a card when its shadow mode
  is **3D light** (Shadow: Cast shadow) or it **receives shadows**. Cards cast shadows on the
  backdrop and on the cards behind them that receive. Distance from the backdrop: the light's
  *Backdrop distance* plus the layer's *Depth*.
  - Point light (moved with the move tool, plus a height) or directional (angle, elevation);
    shadow tint, softness, backdrop on/off, opacity. Example: "3D light: paper cutouts".
  - How: a small 3D scene of its own in a SubViewport (one quad per card with the layer's
    picture, alpha cut at half; an orthographic camera from the front). It renders how lit each
    pixel is, and the layer draws that as tinted shadows. It renders only when something changes:
    light settings, a card moved, repainted or reshaped (2–4 frames after a change, 0 while idle).
  - A flat card can't shadow itself: in the shadow pass the cards stand 3 px farther back
    (`IN_SHADOW_PASS`), else the coarse shadow map draws rings on cards that cast and receive.
  - Works in Compatibility (the Web) too; soft point-light shadows are hard-edged there.
  - ✅ Normal and height maps: a card with one (Lighting: Normal map) is
    shaded by the 3D light as 2D lights shade it: slopes turned away darken, those facing the
    light brighten (the light's Highlight color); flat parts stay as they are.
  - Limits: shadows only (no 3D shading of the cards); cards are the layers' flat pictures, so
    lifted layers (Depth) don't tilt; the 3D render is at most 2048 px on its longest side.
  - ✅ Checked on the phone (2026-12-11, Mali-G610, Mobile renderer): a render after a change costs
    ~3-4 ms once (worst frame ~20 ms vs ~17 ms); average frame times don't change, and painting
    isn't slowed (it renders again only when a stroke is merged).

- ✅ **Light gizmos on the canvas**, as in game engines and Blender: every
  visible light layer shows a symbol (a bulb, a sun for directional lights, a cone for spots,
  "3D" for the 3D light); drag it to move the light, a click selects it. The selected lights show
  handles: a point light's range ring and height pole, a spot's direction and length and its
  cone's width, and for directional lights (2D and 3D) a gimbal: the handle is where the light
  comes from, nearer the middle the higher it stands. The value shows by the handle. Each drag
  is one undo step. Preferences: "Show the lights' symbols and handles on the canvas". Drawn
  over the view, never exported; lights no longer show their big bounds outline.

## Phase 6: app features

- ✅ **Paste file paths:** text in the clipboard with paths or `file://` URIs (one per line, quotes
  allowed, Android `content://` too) of importable files opens them like dropped files (images
  become image layers, projects open). Pasting with nothing copied no longer crashes.
- ✅ **Save every change automatically:** Preferences option, projects saved somewhere save
  themselves 2 s after a change (drafts always do).
  Note: `ProjectsManager.auto_save()` exists (the `AutoSaveTimer` in `editor.tscn` calls it),
  build on it.

- ✅ **Pick colors from the desktop:** the color picker can take a color from anywhere on the
  screen, not only the canvas. Design: a "Pick from screen" button (and Shift+I) captures the
  screen (`DisplayServer.screen_get_image`), shows it in a full-screen overlay with a loupe, and
  a click picks the pixel there. Works where the system allows screen capture (Windows, macOS
  with the screen recording permission, Linux X11); Wayland, Android and Web don't let apps
  read the screen, so the button says so there.
  Done: "Pick from screen" button in the Color Picker tool, Shift+I, the full-screen capture with
  a loupe (`UI/windows/screen_color_picker/`), `color.pick_screen x= y=`, and the message where
  it's not allowed.
  Wayland: the compositor's own picker runs instead, when installed: `niri msg --json
  pick-color`, `hyprpicker`, or `slurp` + `grim` (wlroots), in a background thread. The desktop
  portal's PickColor answers on the caller's own D-Bus connection, which a shell command can't
  hold open, so it isn't used. Output parsing tested; the niri picker itself not tried yet.
- ✅ **Built-in examples** (`src/examples/builtin_examples.gd`): example projects built by command
  scripts (so they keep working and show how the commands are used): normal map circle to
  sphere, fake shadows, lights and shadows. File > Examples, the Projects window, `example.list`,
  `example.open`. The user's tool settings are kept, the history starts empty. Add more as
  features land.
- ✅ **Drafts:** an unsaved project with 5+ changes moves to `user://drafts/` with a unique name
  ("Draft 2026-12-04 14.32 k7q2"), saves itself 2 s after changes and when the app pauses or
  closes (Android), is never overwritten or deleted on close, shows in recents and in
  File > Projects (thumbnails, open, save as, delete). Preference "Keep unsaved projects as
  drafts". Commands: `project.open`, `project.list`, `project.delete_draft`.
- ✅ **Drag colors anywhere:** drag from any color picker. While dragging, the cursor shows a
  Dropped on another picker it mixes the two colors half and half (Shift+drop replaces).
  Hovering a picker (or the toolbar colors), Ctrl+C copies its color as "#rrggbb" and Ctrl+V
  pastes a color, Blender style.
  swatch of the dragged color (`set_drag_preview`).
  - Drop on the canvas: fills there exactly like the bucket fill (same tolerance and grow
    settings, same undo). The graph `Preview` gets `_can_drop_data`/`_drop_data` for
    `TYPE_COLOR` and calls a `BucketTool.fill_with_color(position, color)` that takes the color
    as an argument.
  - Drop on another color picker: copies the color. Godot's ColorPickerButton may already
    support this; check it, and add a small shared drag/drop helper to the inspector's color
    widget and the shading panel's pickers so every picker behaves the same.
- ✅ **Current colors in the toolbar:** two overlapping circles (primary in front, secondary
  behind) showing the current tool's `drawing_color1` / `drawing_color2`, updated on
  `tool_changed` and the tool's `changed` signal. Click to open the tool settings, click the
  small swap arrow to call the tool's `switch_color`. Each circle is also a drag source/drop
  target for the color dragging above. Hidden for tools without colors.

- ✅ **Text layer settings**: **Color**, **Font** and **Font size** are
  ordinary inspector settings (and `layer.set color=... font_size=...`). BBCode in the text
  (`[color=...]`, `[font_size=...]`) still changes parts of it. Older projects keep their look
  (white, 16 px).

## Phase 7: terminal commands and AI support (MCP-like)

Goal: everything the app can do (tools, menu commands, export, render) is also a command that
can be run from a terminal, chained in one call, written in a script file the app runs step by
step, or called live by an AI agent (an MCP-style server) without starting and closing the app
each time. Commands can also return a picture of the canvas.

Foundation:
- ✅ **Command registry** (`src/commands/`, the `Commands` autoload): one list of every command: name, description, typed parameters,
  result. The GUI, the CLI, script files and the live server all call the same entries, so
  nothing is exposed in one place and missing from another. Tools register their actions
  (e.g. `brush.stroke`, `bucket.fill`), menus register theirs (`project.export_png`).
- ✅ **Planned layer types and addons register commands too** (a standing rule, 2026-12-13):
  whatever adds features registers its commands in the same registry, so agents and scripts can
  use them as soon as they exist. The node graph does (`layer.graph_*`); every layer kind gets its
  settings commands from its inspector properties. Addons and the custom shader layer (e.g. set a
  shader uniform, compile a shader layer) follow it when they're built.
- ✅ **Undo:** every command goes through UndoRedo like a GUI action. A chained call or script
  can be one undo step.
  - ✅ Scripts (`script.run`, `--run`, `--run-file`, chained calls) are one undo step per project
    ("Script (N steps)"), also when they stop at an error; `one_undo_step=false` keeps every
    step. Each project records into a temporary history while the script runs, then the whole
    of it becomes one action (Godot's nested actions only apply at the outer commit, which
    breaks commands building on the previous one). The steps still count as work for drafts.
  - ✅ `edit.undo` / `edit.redo` inside a script undo the script's own steps first, then reach the
    real history (the steps so far become one first); `history.jump` always does (fixed
    2026-12-09: before, they only saw the script's empty temporary history: "Nothing to undo").
  - ✅ Adding a layer (Add menu and `layer.add`) is an undo step; undoing a delete puts the layer
    back where it was.
  - ✅ Importing or pasting an image is an undo step (`layer.convert_to_raster` already was).
  - ✅ Canvas size (Project Settings panel and the new `canvas.resize`): an undo step, quick changes
    in a row merge, and undo puts back the paint pixels a smaller canvas cut off. Guides already
    had undo. Not undone on purpose: anti-aliasing (a view setting, not saved), brush texture
    resources (assets, not picture content), tool settings.
- ✅ Front ends:
  - ✅ **CLI:** `my-touch -- --run "<command>; <command>"` and `--run-file script.txt` (run, then
    quit unless `--keep-open`; exit code 1 on errors). Simple lines and the full script form (variables, loops) both work ✅
  - ✅ **Script files:** a readable text format, run step by step (stops at the first error, with
    the line number)
  - ✅ **Live server** (`src/commands/mcp_server.gd`): MCP over stdio (`--no-header -- --mcp`, the
    app's own prints silenced so stdout stays clean) and MCP HTTP on 127.0.0.1 (Preferences >
    Live server, port 7464 by default). Messages are handled one at a time in order; snapshots
    come back as images. ✅ Web (postMessage): the page hosting the Web version (iframe parent or
    opener) posts the same JSON-RPC messages and gets the answers back; the app posts
    `mytouch/ready` when it can take them. Same-site pages always can, other sites only with
    Live server on and the user allowing the site for the session. Android uses the local port.
    (Was: MCP over stdio and a local port.) The app stays open (with or without a
    window), the agent lists the commands from the registry and calls them, and the user can
    watch the canvas change.
  - ✅ **Canvas output:** a `canvas.snapshot` command returning a PNG (whole canvas, a region or
    a layer), for agents to see what they did.
  - ✅ **Live server status:** a light in the top bar (off / online / in use / working / can't
    start; click for details) and a "Live Server" panel: address, copy the MCP client config,
    settings, connections and recent calls (`live_server.status` for scripts). The core app
    stays agent-neutral: no agent or vendor names in its UI; agent-specific features belong
    in addons.

Decisions:
- **Transport: both.** MCP over stdio (the agent starts the app) *and* a local port for
  connecting to an app that's already open. The port number can be changed in Preferences.
- **Scripts: both formats.**
  - Simple lines for people: `bucket.fill x=200 y=150 color=#ff0000`, one command per line.
  - ✅ A full scripting form for agents and power users (`src/commands/mt_script.gd`): `set`,
    `get name = command` (results as values), `for` / `while` / `if` / `elif` / `else` / `end`,
    `break`, `continue`, `echo`, and `{expression}` in any command value. Plain lines are the same
    language, so both forms run the same way. Expressions use Godot's `Expression`, sandboxed: a
    name must be a script variable or an allowed math/text function (no engine, files or system);
    loops stop after 100000 rounds. Documented in `api.describe` (scripts) and API.md; the
    "Script loops: a sunflower spiral" example shows it.
- **Command names:** dotted (`layer.add`, `brush.stroke`). The CLI and simple lines also accept
  the space form (`layer add`, `brush stroke`) and turn it into the dotted name.
- **Permissions, all chosen in Preferences:** ask before saving, ask before overwriting files,
  or approve once per session. A setting for each, so the user picks how much to trust.
  ✅ Done: "Ask before an agent saves or overwrites files" and "Ask only once per session"
  (commands flagged writes_files ask in the app with Allow / Deny).
- **Platforms: all.** Desktop (stdio + port), Android (local port), Web (postMessage from the
  page hosting the app). The registry and scripts are the same everywhere, only the transport
  changes.

- ✅ **Self-describing API for AI models** (`api.describe`, `--describe`, `API.md`). The app can describe itself in one read: every
  command with its description, parameters (types, ranges, defaults, enum values), result,
  and examples, plus the layer types and their properties, the tools and the current project
  state (layers tree, canvas size, selection).
  - Generated from the registry itself, so it's always up to date: tools and functions register
    their commands, and the inspector property lists (`get_inspector_properties()`) already
    give names, ranges and enum values to reuse.
  - Each new feature adds a short description and example for its commands when it registers
    them (part of finishing a feature, like tests).
  - Available as `api.describe` (JSON, MCP `tools/list` compatible), `my-touch --describe`
    on the command line, and a generated `API.md` for people and for agents that read files.

Backlog:
- ⬜ **Much later, with the addon system: a built-in "Claude direct chat" addon.** A chat panel
  inside the app that uses Claude Code directly with the user's own API key (entered in the
  addon's settings, stored locally), so people can ask for changes without setting up an
  external agent. It drives the app through the same command registry and permissions as the
  live server, and sees the canvas through `canvas.snapshot`. It ships as an addon (not in the
  core) so the core stays agent-neutral and other agents can get their own addons.
- ⬜ **Sticky floating windows:** two floating panel windows dragged next to each other snap
  together and then move as a group (dragging one moves the others; pulling one away hard
  separates it). Later: hard to try on tiling window managers like niri, which place windows
  themselves, so it needs a desktop where the app can move its own windows.
- ⬜ Headless runs without a GPU (CI/servers): brushes and fills render on the GPU, so this needs
  a software fallback or a limited command set. Not planned now. Meanwhile a command that waits
  for a drawn frame fails after 10 s in --headless runs ("needs the GPU, run with a display")
  instead of hanging forever; commands that don't draw (project, layers, settings, api) work.

- ✅ **Render and pack commands**:
  - ✅ Render the image: `project.export_png path=...` already saves the whole canvas as a PNG.
    To add if needed: a scale or size option.
  - ✅ **Pack the project into a zip**: saves it, then puts the project file and its data folder
    (paint layers, images, reference images, history pictures) in one zip, to move or share it:
    `project.pack path=...zip` and File > Pack Project as ZIP... (the web downloads it). Opening the
    zip (File > Open, `project.open`) unpacks it next to it (into the projects folder on phones
    and the web). Projects in folders shared through the Android picker, which can't be listed,
    are packed from the files they use.

## Phase 8: painting mode, touch, layouts and projects

Goal: a calm, touch-first way to paint, layouts people arrange themselves, and projects that
keep their whole history.

Projects and history:
- ✅ **Undo history saved in the project file:** a loaded project can still undo and redo what was
  done before it was saved, from where it was. Every change goes through `ProjectHistory`
  (`project.history`, UndoRedo's calls), which runs it through UndoRedo as before and also writes
  each step down as data: methods called and properties set on the project's Resources (layers,
  stroke lists, the project), with their values. Saved in the project file (`saved_history`);
  images in steps (paint regions, selection masks, pixels before a canvas resize) as
  `history N.png` in the data folder. Preferences: "Undo steps saved with projects" (100, 0 =
  none). A step that can't be written down (a lambda) still undoes; the saved history stops at it.
  Also fixed on the way: opening a project (or any tab change) saved the open projects ("Save
  the inactive project" ran when the tabs set the same project again), and a canvas resize in
  the same frame as paint undo/redo lost those pixels.
- ✅ **History panel and undo branches** (2026-12-08): the History panel lists the current line
  of steps (the current one selected, undone ones dimmed); click one to go there. A change made
  after undoing no longer throws the undone steps away: `ProjectHistory` keeps every step in a
  tree, the replaced ones show as a ⑂ branch under the step they came after, and clicking one
  undoes back to where the lines part and does that branch's steps again (the steps left behind
  become a branch in turn). Branches are saved with the project (`saved_history.branches`; older
  app versions ignore it), up to the same "Undo steps saved" count; up to 300 branch steps are
  kept in memory. Projects saved before this have no branches (they were never written down).
  Commands: `history.list`, `history.jump id=`.
- ✅ **File > Auto Save** (2026-12-08): toggles the "Save every change automatically" preference.
- ✅ **The canvas starting far away (phones)** (2026-12-08): the view fitted the canvas only once,
  on the first frame, before the layout had its size, and never for a project opened afterwards
  (a draft picked in the start window kept the startup canvas's view). Now each project is fitted
  when it's first shown, once the view has a real size, again if the size settles before anyone
  moved the view, and switching back to a project brings back its view.
- ✅ **Pigment mixing** (2026-12-08), step 1 of 3: a brush setting (Tool Settings > Color, the P
  key, `brush.set pigment_mixing=true`) for Paint (raster) layers: the stroke mixes with the paint
  under it as real paints do (Kubelka-Munk over 38 wavelengths, `spectral_mix.gdshaderinc`, tables
  from spectral.js, MIT; Mixbox is CC BY-NC, so not usable here). Half-opacity blue over yellow
  gives green, not grey; full opacity is the picked color exactly. Can be switched mid-stroke: the
  preview follows, the merge uses the setting at the end. The merge reads the pixels under the
  stroke from the area undo reads just before it draws (the screen texture loses alpha). Same
  results in the Mobile and Compatibility renderers. Also fixed: a stroke started and ended while
  the previous one was still merging (quick taps) was lost.
  - ✅ **Step 2, Smudge** (2026-12-08): brush type Smudge on Paint layers (Smudge strength; Pigment
    mixing mixes what it drags as paints). Dabs draw straight into the pixels, each laying down the
    paint the brush carries: what the dab before left there, and so on. The dabs of a frame all
    read one copy of the pixels made every frame, so the shader replays that chain from it (up to
    16 dabs). Two draws per dab (blend_mul then blend_add) blend all four channels: smudging into
    empty space spreads the paint, empty space smudged over paint thins it. Undo reads back only
    the touched area from a copy made when the stroke starts. Built with a paint load (the brush's
    own paint mixed into what it carries), zero for now.
  - ✅ **Shading brush** (2026-12-08, from the reference Sprite Painter's): brush type Shading paints
    only on the color the stroke starts on (as the canvas shows it; Contiguous or Global,
    Tolerance, inside the selection). Worked out off the main thread while painting starts; Paint
    layers show and merge the stroke through it, vector strokes get it as their clip.
  - ✅ **Step 3, the wet brush** (2026-12-08): Draw on Paint layers gets Wetness. Above 0 the stroke
    takes the smudge path with the brush's color loaded in: each dab mixes with the paint it lands
    on, the brush picks some of it up and carries it on, and is loaded with its own color again
    (less the wetter). Pigment mixing mixes them as paints (blue through yellow turns green).
    Also for Smudge with Pigment mixing: dabs now blend with the two draws like plain smudge, aimed
    at the pigment mix of the pixels as the frame's earlier dabs left them (a BackBufferCopy per
    dab: the screen texture loses transparency on the Mobile renderer, so it comes from the copy).
    Before, each dab replaced the pixels from the frame's copy, so its soft edge showed as rings.
  - ✅ **Smear transparency** (2026-12-08, as Krita's Smear alpha): Smudge and wet paint get a switch for
    whether transparency mixes as a color does. On (Smudge's default) smudging drags empty canvas into
    paint and paint into empty space, and wet paint thins over empty canvas; off (wet paint's default)
    only paint mixes: smudge keeps each pixel's coverage, wet paint stays solid. Also: wet paint with
    Pigment mixing drifted over empty canvas (rings, a brighter color): the pigment mix doesn't give
    a color back exactly when mixing it with itself (now corrected in the mix), and the color under a
    dab was guessed from the screen copy whose transparency Mobile loses (now only over paint).
    Wetness 1 is a blender (the brush barely reloads its own color and takes up all it passes over);
    Wetness works on a curve: up to the middle the brush keeps most of its own color (new colors layer
    over others), around 0.8 it mixes evenly, near 1 it blends.
    nearly transparent paint no longer mixes as pigment (specks).
  - ✅ **Big brushes, first pass** (2026-12-08, measured on the desktop; no phone at hand): each painting
    shader is drawn once when the first Paint layer is made (the first stroke of each brush type
    stalled ~30 ms on a desktop while it compiled); smudge and wet strokes copy only the area the
    frame's dabs changed, in frames with dabs (was the whole layer every frame); the pigment mix gets
    each paint's luminance from two dot products (was a 38-step loop, same result); pigment smudge
    mixes the frame's replayed dabs as light. Fewer wavelengths in
    the pigment mix was tried and dropped (up to 24/255 off on vivid colors).
  - ✅ **Big brushes on the phone** (2026-12-08, Mali-G610, 1024 px brush, 2048x2048 canvas,
    `brush.stroke seconds=2` through the live server): Draw ~10 ms a frame, Draw + Pigment ~18 ms,
    wet ~10 ms, smudge ~10 ms, smudge + Pigment ~13 ms. Wet + Pigment was 227 ms: laying the paint
    down and covering the pixels are now one pigment mix per dab, ~20-25 ms. With drafts off, the
    worst frame after a stroke ends is ~17-25 ms for every brush. The ~150-300 ms frames first
    seen there were mostly the draft saving itself (below). Also done there, without a separate
    measurement: the undo read-back doesn't wait for the GPU (`texture_get_data_async`;
    Compatibility still waits), the Pigment merge reads the pixels under it from the copy on the
    GPU (they were sent back up as an image, up to 16 MB), and smudge / wet strokes keep their two
    whole-canvas copies for the next stroke instead of making new ones.
  - Still to do on the phone:
    - A draft saving itself (2 s after a change) still costs ~150-300 ms with a big canvas: it
      reads the paint layers and the thumbnail back from the GPU, waiting for it.
    - Rare frames of 1.5-7 s while painting big strokes, a few times a minute in the test run,
      never when idle. The CPU time of those frames is normal, so the wait is in the GPU or the
      driver, and the old blocking read-back has them too. Cause not found yet.
- ✅ **Turning the view on desktop, Krita-like** (2026-12-08): Shift+Space + left drag turns it
  freely (Ctrl: 15° steps), 4 / 6 turn it 15° left / right, 5 straightens it, around the middle of
  the view. Space no longer opens the drawer while Shift is held.
- ✅ **Brush tip rotation** (2026-12-08): texture tips on Paint layers get Tip rotation (Fixed,
  Follow stroke, Pen tilt) and Tip angle in the brush's Texture settings. Angles are on the canvas
  (the view's turn doesn't change the marks). Vector layers already lay textures along the stroke.
- ✅ **Line Art effect** (2026-12-08): a Line Art node (Filter) in the Node Editor and in Add effect:
  lines where neighboring colors differ, Strength (detail), Width, line color, Lines only / over the
  picture. After "Line art" by Ayano on godotshaders.com (CC0). Effects on Vector Brush layers
  drew a white box: fixed (the shader goes on the layer's own CanvasGroup).
- ✅ **Delete projects from the Projects window** (2026-12-08): right-click / long press a saved project
  for Remove from list or Delete project... (confirmed; on desktop the file and its data folder go
  to the system trash). Drafts already had Delete draft. A hint under the list says so. Commands:
  `project.delete`, `project.forget`. Files reached through Android's picker can only be forgotten.
- ✅ **Editing vector strokes** (all four parts done 2026-12-08):
  - ✅ Part 1, select and change (2026-12-08): the Stroke Edit tool (N). Click a stroke (Shift:
    add/remove), box over empty space, A / Alt+A all / none. Drag to move; the box's corners
    scale, its knob turns (Ctrl snaps); G / R / S with the pointer as with layers (X / Y lock).
    Delete, Ctrl+D (Edit > Duplicate) in place. Tool Settings: color, size, opacity of the
    selection. Each change is one undo step, saved with the project (`Stroke.set_edit_state`).
    Commands: `stroke_edit.list / select / transform / set / delete / duplicate`. Erase strokes
    and gradients aren't picked; fills and selection clips only move (their masks keep their shape).
    G / R / S and Delete go to the tool while strokes are selected (`ToolBase.owns_edit_keys`).
  - ✅ Part 2, edit points (2026-12-08): Points mode in Stroke Edit (N again, or Tool Settings >
    Mode). Drag a selected stroke to reshape it, neighbors fading out over Falloff (canvas pixels
    along the stroke); click / Shift+click / box for points, G / R / S move them with the same
    falloff; Ctrl+click adds a point, Delete removes points, Smooth evens out the selected points
    (or whole strokes). Commands: `stroke_edit.points / select_points / transform_points /
    add_point / delete_points / smooth`. `ToolBase.shortcut_repeated` for "the shortcut again".
  - ✅ Part 3, redraw (2026-12-08): Redraw mode in Stroke Edit (N a third time). Draw starting on
    a stroke: the part up to where the drawing comes back onto it is replaced; ending away
    replaces the end it heads for. Width and color run across the cut. `stroke_edit.redraw`.
  - ✅ Part 4, width (2026-12-08): Width mode in Stroke Edit (N a fourth time). Drag up / down on a
    stroke to thicken / thin it there, fading out over Falloff (80 screen pixels double or halve).
    Past the stroke's widest the size grows and the pressures rescale. `stroke_edit.width`.
- ✅ **Start with the projects view:** when the app finds drafts or known project paths, it opens
  with only a projects view (no top bar, no panels); the editor appears once a project is
  chosen. With no drafts and no known projects it opens an empty canvas as today, and when it's
  started with a project to open, it opens that project directly. It's the File > Projects browser
  (drafts, recent projects with thumbnails, examples) over the whole window, with New canvas and
  Open file; it goes away as soon as any project is open. Runs for scripts and agents
  (`--run-file`, `--live-server`, `--mcp`) still start with a canvas.
- ✅ **A start window like Blender's** (2026-12-06, replaces the projects view above and the
  separate File > Projects window and welcome card): the app opens with a new canvas and, over
  it, a window with the artwork on top (icon, name, version, the artist's credit) and below it
  New canvas / Open file, the drafts and recent projects (a click opens one; right-click or a long
  press: Open, Save as, Delete draft) and the examples when there's room. File > Projects...
  opens it too. Always centered and as big as fits (up to 900 x 780), following the window when
  it's resized or turned; narrow screens get one column without the examples. It closes on a
  click outside or once a project is opened in any way.
- ✅ **Thumbnails for saved projects** too: every save writes one (kept in the app data under
  `thumbnails/`, named by the project's path, so the user's folders get no extra files), and the
  Recent projects list in File > Projects shows them like the drafts.

Painting mode (View menu):
- ✅ **Painting mode** (View > Painting mode or Tab, `view.painting_mode`): only the canvas (the other
  panels, project tabs and rulers hide; the layout comes back as it was), and a toolbar with
  Draw, Erase, undo / redo, the layers panel button, the drawer toggle and the color circles.
  Remembered for the next start. Picking a layout from the View menu ends it.
- ✅ In painting mode, **draw and erase are two tools** of their own: the same brush tool code
  underneath, each holding its own preset (draw on Draw, erase on Erase by default).
- ✅ In painting mode, **two vertical sliders on the left:** brush size (along a curve, so small
  sizes get room) and strength / opacity (like F and Shift+F), following the current tool.
- ✅ **The layers panel gets a + button:** adds a layer above the selected one, of the same type
  (layers that need a source, like images, get a paint layer). One undo step.
- ✅ **The color circles open the color picker directly** (a picker next to the circles; the tool
  color follows it live, the tool settings refresh when it closes).

Touch:
- ✅ **Gestures** (on the canvas view): two-finger tap = undo, three-finger tap = redo; holding one finger still picks
  the color under it (shown while picking, and it becomes the current color; drag to pick
  elsewhere); one finger that starts moving before the hold paints as usual; a quick pinch
  outwards fits the whole canvas in view and resets the rotation, while normal pinching zooms
  as today. The picked color shows in a circle above the finger. A long press is also Android's
  right click (project setting): on the canvas that only cancels the stroke, so they agree.

Layouts and panels:
- ✅ **Layouts as files** (app-wide, not per project): View > Layouts lists Default, Tablet,
  Mobile, Photoshop-like (canvas left, one column on the right: tool/project settings, layer
  properties, layers) and Clip Studio Paint-like (tool settings in a tall left column, layer
  properties above the layers on the right), all built in, can't be deleted or replaced, and the saved layouts (`layouts/<name>.tres` in
  the app data), with "Save current layout as..." and "Delete a saved layout"; commands
  `layout.list / apply / save / delete`. Replaces the fixed layout items and "User Layout" (the
  layout in use at closing still comes back at the next start).
- ✅ **Drag and drop panels anywhere,** including sides that have no panel yet (e.g. no left
  dock), with a preview of where the panel will land before dropping: dragging a panel's tab
  over a panel splits it (as before), near the outer edge of the window it docks along that whole
  side (a quarter of the room).
- ✅ **Bigger layer rows** in the layers tree: roomy rows with a live thumbnail (paint and image
  layers; others show their type icon in a box of the same size), like other photo apps.
  The list now shows the top layer first (it showed the bottom one first); Up / Down and
  drag & drop follow. Only the display changed, saved projects are the same.

Canvas:
- ✅ **Mouse wheel scrolling feels 1:1** with the content: wheel up zooms in, toward the point
  under the cursor (it stays there, also when rotated), at once (no lag), the same ratio per
  notch (smooth wheels by their amount). Pinch zoom keeps the point between the fingers exactly
  too, and touchpad two-finger panning on desktop follows the fingers 1:1 (it moved 2x).
- ✅ **Dragging guides is hard:** clicks were checked against the wrong place (the canvas view's
  position counted twice), so no guide could be grabbed or pulled out of a ruler. Fixed; guides
  now grab within 8 px (16 on touch screens, the nearest wins), the one under the pointer is
  highlighted with a resize cursor, and pulling one out of a ruler turns hidden guides back on.
- ✅ **The shading reference as a temporary layer:** dropping it on the canvas adds a "Shading
  reference" layer (REFERENCE type) under the others, moved, rotated, scaled, hidden and reordered
  like layers (its place decides what it shows above), with opacity in the inspector. It draws on
  its own render layer, which the canvas render skips, so exports, thumbnails, fills and the color
  picker never see it; the view shows a second render of the same scene only while there is one.
  It can't hold other layers. Old projects' backgrounds turn into reference layers on load.
- ✅ **Reference Panel fixed and reworked:** images are kept with the project (copied into its
  data folder, with each one's zoom and position) and added with the + button, by dropping
  image files on the panel or pasting with Ctrl+V. Wheel zooms at the pointer (same direction as
  the canvas), middle or Shift drag pans, double-click fits. Click or drag on the image to pick a
  color for the current tool (read from the image itself, so it works in floating windows too);
  picked colors line up under it, click one to use it again or drag it onto the canvas or a
  picker. Commands `reference_image.add / list / remove`. Replaced the broken Godot 3 color slots.
  With "Gradient" on, dragging across the image samples a color ramp along the drag (up to 10
  stops), shown in a strip: click it to use it with the Gradient tool (and the active gradient
  layer), or drag it onto any color ramp.
- ✅ **Color ramps for gradients, like Blender's:** gradient layers and the Gradient tool take any
  number of color stops (`color_ramp`), Linear, Constant or Smooth between them. The ramp editor
  (inspector and tool settings): drag the markers, click the bar to add a stop, right-click (or
  −) to remove one, + adds one in the widest gap, ⇄ flips; the selected stop's color and
  position below; colors and ramps can be dropped on it. The toolbar's two colors are the first
  and last stops. Commands take ramps as text: `color_ramp="smooth 0:#000000 0.5:#ff0000
  1:#ffffff"` (`layer.set`, `gradient.set`). Projects with two-color gradients still load.
- ✅ **Each project remembers its layout:** switching project tabs, closing, saving or quitting
  keeps the project's panel layout in the app data (`project_layouts/`, by the project's path),
  without the project having to be saved; opening it again brings that layout back. A project
  that never had one keeps the layout in use. New projects nobody saved are remembered only while
  open (their `unnamed` paths get reused). Also fixed: layouts loaded from files kept the name
  "Layout" instead of theirs (so Tablet didn't adapt to the window after a restart).
- ✅ **Panels close from their tab** (2026-12-06): right-click a tab (long press on touch) or its ⋮
  menu > Close; the last canvas can't close. Layouts now bring exactly their panels: the ones they
  name are opened if closed, the others close. **Blender-like layout** (View > Layouts): canvas with
  the Node Editor under it, Layers top right, Properties / Tool Settings / Project Settings below.
  Fixed: a layout split's `get_names()` added names to its first leaf.
- ✅ **Small fixes** (2026-12-06): no "canvas" tooltip over the canvas; File > New Canvas is New
  Project; Create Custom Brush from Canvas has its own group above Save; File > Open File Location
  shows the project file (drafts and unsaved projects too, they're in the app data); Preferences
  can hide the X / Y axis lines shown while moving or scaling a layer (shown by default).
- ✅ **Space opens and closes the bottom drawer** (2026-12-06, input action `toggle_drawer`), from
  anywhere but text fields; it no longer presses the last clicked button.
- ✅ **Fixed: starting in painting mode showed panels beside the canvas** (2026-12-06): the
  remembered painting mode hid the panels right after the saved layout loaded, before the layout
  could look the names up, so the hiding was dropped.
- ✅ **The Reference Panel is an endless board** (2026-12-06), like the Node Editor's space:
  images sit where they're put (dropped and pasted ones under the pointer, + adds them right of
  the others, scaled down to 600 units at most). Wheel zooms, dragging empty space (or middle /
  Shift drag) pans, pinch and two-finger pan on touchpads; double-click frames an image, empty
  space (or C, or Fit) frames them all. Clicking an image still picks colors, Gradient still
  samples ramps (across images too). "Move" (or Ctrl / right drag) moves images, the selected
  one's corner handle resizes it, Delete removes it; moves are undo steps, the view is saved
  but not undone. Older projects' images get laid out side by side. Commands
  `reference_image.set` (move, scale) and `reference_image.frame`; `reference_image.add x y`.
- ✅ **Quick effects tutorial** (2026-12-06, Help > Tutorials): paint, Add Effect on that layer and
  change its setting, then a post-process layer with its own effect, its opacity and its eye to
  compare. No nodes. Tutorial steps can now point at a docked panel (`panel:`) or a button by its
  text (`button:`), and bring a panel's tab to the front (`show`). Also: File > New Layer selects
  the new layer (as the Layers panel's + does), and adding a post-process layer is an undo step.
- ✅ **Slow work shows it's still going** (2026-12-06): a spinner with "Filling…" / "Selecting…"
  by the pointer while a bucket fill or magic wand selection takes longer than 0.15 s
  (`BusyIndicator.begin/end`, for any other slow work too).
- ✅ **Where things are kept** (2026-12-06): the brushes are the app's, in `user://brushes`
  (built-in ones installed there, imported and canvas brushes in `custom/`), no longer copied
  into every project. A project's data folder keeps reference images in `references/` and the
  undo history pictures in `history/`. Older projects still open (their brush copies and
  top-level files are found), their history moves into `history/` on the next save, and
  packages keep the subfolders.
- ✅ **The Layer Inspector is now the Properties panel** (2026-12-05): its name was easy to mix up
  with the Layers Panel. Layouts saved with the old name (saved layouts, project layouts, the
  last layout) still find it.

## Phase 9: post-processing and nodes

- ✅ **Post-processing: color correction per layer or for the whole canvas.**
  - ✅ **Effects on a layer** (2026-12-06): Exposure, Contrast, Saturation, Gamma and Blur, added
    from the Properties panel ("Add Effect": one group per effect with its setting, on/off and
    Remove, after the layer's own settings) or `layer.effect_add / effect_remove / effect_list`;
    each effect's setting is a layer setting (`layer.set layer=sky saturation=1.5 blur=8`).
    Drawn live (the pixels don't change), with the layer's children, saved with the project,
    undoable. The layer's node goes in a CanvasGroup drawing it through one generated shader.
    Godot ignores the shader of a CanvasGroup inside another one, so: all blurs add up into one,
    applied before the color effects (a 7 x 7 Gaussian read from the group's mipmaps, one pass);
    and a layer inside a layer that has effects loses its own effects (fixed 2026-12-09, see below).
    Lights and reference layers take no effects. Also fixed on the way: exported images (PNG,
    JPEG, `project.export_png`) saved the canvas's premultiplied pixels, so half-transparent
    parts came out too dark.
  - ✅ **Curves** (2026-12-06): a curve per channel (RGB, then R, G, B on their own), edited in
    the Properties panel (pick the channel, click to add a point, drag it, double click or drag
    it off to remove it, Reset) or as text (`layer.effect_add layer=sky type=curves value="rgb
    0,0 0.25,0.2 0.75,0.85 1,1 | b 0,0.05 1,0.95"`). Smooth curves that don't overshoot their
    points (monotone cubic), drawn through a 256 x 1 lookup texture. Example: "Layer effects".
  - ✅ **Post-process layer** (2026-12-06): Add layer > Post-process Layer (or `layer.add
    type=POST_PROCESS`), then its effects as on any layer; they change everything drawn below it,
    not the layers above. Opacity is how strongly they apply. Lights still light the layers below
    and those keep their own effects; several post-process layers chain. How: the layers below draw
    into its own viewport (the canvas's World2D shared, chosen by visibility bits), shown through
    its effect group. Back buffer copies were simpler but lose the alpha on the Mobile renderer
    (transparent canvas turned black). Limits: 17 at most; a new one shows the layers unprocessed for its first
    frame. In the "Layer effects" example.
  - ✅ **The node graph** (2026-12-06): every layer's effects are a node graph, like Blender's
    shader nodes (`effect_graph`, saved with the project; projects with the old effect lists
    open as a simple chain). New **Node Editor** panel (pick it from a dock's menu) showing the
    active layer's graph, from a Layer Input node to a Layer Output node:
    - right click or Add Node adds a node; drag from an output to an input links them (a color
      into a number input gives its brightness, a number into a color input gives gray); drag a
      link's end off an input unlinks it; Delete or a node's x removes it; the checkbox in its
      title switches it off; unlinked inputs are edited on the node. Each change is one undo step.
    - Nodes: Exposure, Contrast, Saturation, Gamma, Curves, Blur, Mix (9 blend modes), Math (10
      operations), Value, Color, Separate RGB, Combine RGB.
    - "Add Effect" in the Properties panel still puts a node at the end of the chain.
      Commands: `layer.graph_get`, `layer.graph_add_node`, `layer.graph_connect`,
      `layer.graph_disconnect`; `api.describe` lists the node types.
    - The whole graph becomes one canvas shader. Limit: no node groups yet. (Blur first read only
      the layer's picture; it blurs other nodes' results too since, by running them at each sample.)
  - ✅ **Exposed inputs, like a Blender node group's** (2026-12-06): the Properties panel shows
    only the graph's exposed inputs, not the nodes' own values. Drag a node's input onto the Layer
    Input node's empty socket to expose it (settings too: a curve, a blend mode); it becomes a
    layer setting, renamed or removed on the Layer Input node. "Add Effect" exposes the new node's
    settings right away (`blur`, `mix_b`... the names layer settings had before), and removing the
    node takes them along. Projects saved before open with their settings exposed under the same
    names. Commands: `layer.graph_expose`, `layer.graph_unexpose`, `layer.graph_rename_input`,
    `layer.graph_set` (a node's own value, or `setting=enabled`).
  - ✅ **Blender's shortcuts in the Node Editor** (2026-12-06), wherever the mouse is over it: G move
    (X / Y lock, Ctrl snaps, click or Enter places, right click or Esc cancels), Shift+A add (the
    node follows the mouse), X / Delete remove, Shift+D duplicate (Ctrl+Shift+D keeps the inputs'
    links), Ctrl+C / Ctrl+V copy and paste (into any layer, at the mouse), A / Alt+A / Ctrl+I
    select, Shift+click toggle, M mute, F make links, Ctrl + right drag cuts links, Home or C
    frames the nodes, numpad . the selection, the wheel zooms. The add menu (Shift+A, right
    click, Add Node) starts with a search field: type to filter, arrows and Enter to pick.
    Commands: `layer.graph_duplicate`, `layer.graph_make_links`.
  - ✅ **Drop a node on a link to put it in between** (2026-12-06), as in Blender: while one node
    without links is moved (mouse drag, G, or a node just added), the link under the pointer lights
    up; dropping it there runs that link through the node's first fitting input and output. One
    undo step with the move. Command `layer.graph_insert`.
  - ✅ **Two fingers pan and zoom the Node Editor and the Reference Panel** on touch screens
    (2026-12-06), as on the canvas (the system's gestures are off on Android). The second finger
    cancels what the first one started (a pick, a move).
  - ✅ **Node timings** (2026-12-06): each node shows its GPU time over the whole canvas, and the
    panel title the whole graph's (Preferences: "Show how long each effect node takes"). Measured
    in a hidden viewport by drawing the graph cut after each node; exact for chains, close for
    branches. The Compatibility renderer may not time the GPU: then nothing shows.
- ✅ **Selection layers** (2026-12-09, `src/layers/selection_layer.gd`, replacing the old unused
  shape "Selection Layer"): a saved selection, non-destructive, kept with the project (its
  boundary, and a picture when it has one, are PNGs in the data folder; packed with the project).
  Modes: **Copy of the canvas** (a picture of what was behind it, copied once: it can't be painted
  on), **Boundary only** (shows nothing; for other things to use) and **Cut a hole** (the layers
  below turn transparent inside it; opacity is how much). Buttons: Copy Canvas (copies what the
  visible layers below show, again), Clear (drops the picture, the boundary stays), Load
  Selection (the boundary back as the pixel selection, where the layer is now), Convert To
  Paint (a paint layer with the picture, in its place). It moves, turns and scales like any layer,
  boundary and picture with it. Each action is one undo step.
  - The Selection tool's new **Convert** group: Convert To Selection Layer (as a copy, a boundary
    or a hole) and Convert To Paint Layer (copy merged canvas, copy active layer, cut from the
    active paint layer, or fill with the current color), each one undo step, the new layer just
    above the active one. Add Layer > Selection Layer takes the current selection (else the
    whole canvas).
  - **Selection Mask node** (Node Editor, Input): a selection layer's boundary as a number per
    pixel (1 inside, 0 outside, soft edges; or the other way around), following the layer when
    it moves and when it's renamed. Into a Mix node's factor it limits effects to the selection,
    on a post-process layer (everything below) or on a layer's own effects.
  - Commands: `selection.to_layer`, `selection.to_paint_layer`, `selection_layer.copy_canvas`,
    `selection_layer.clear`, `selection_layer.load`, `selection_layer.to_paint`, `layer.add
    type=SELECTION`; the node is `selection_mask` (`layer.graph_set ... setting=layer
    value=area`). Example: "Selection layers: saved selections".
  - Limits: a hole inside a layer group with effects only cuts within that group; the Selection
    Mask node reads canvas positions from where the layer's effect group stands, so on a layer
    inside another layer it's off by the parent's transform.
- 🚧 **Nodes behind every layer** (incremental, chosen 2026-12-09). In the end each layer kind
  is a node set up by default, its properties connected to the layer's input node, so the
  inspector looks the same as today (a paint layer an image node with its transform as inputs, a
  text layer a Text node...). Growing the graph around today's layers first:
  - ✅ **Layer node** (2026-12-09, Node Editor > Input > Layer, `layer_picture`): another layer's
    picture (color and alpha) at each pixel, where that layer is now (it follows moves, turns,
    scales and renames). Without that layer's own effects. It can be hidden: then it shows only
    through the node. Works for every layer with a picture: paint, image, selection copies,
    and layers drawn by nodes (vector, text, gradient: through the same drawing their shadows use,
    kept while a node reads it, redrawn a few times a second when they change). `layer.graph_set
    ... setting=layer value=<name>`.
  - ✅ **Blur anywhere in a chain** (2026-12-09): Blur has color and alpha inputs. Unlinked it blurs
    the layer's picture as before (fast, from mipmaps); linked, the nodes before it run again at
    each of its 49 samples, so it blurs their result (e.g. a Layer node's picture, or colors already
    corrected). Slower the more nodes come before it. A blur inside those nodes reads the picture
    as it is (no blur of a blur). "Add Effect" still starts the chain with a blur.
  - ✅ **Layers inside a layer with effects keep their own effects** (2026-12-09): such a layer draws
    through its effects in a canvas-sized viewport of its own, shown in its parent by a sprite
    (the parent's effects then apply on top). Follows the parent's moves; given back when the layer
    leaves, is deleted or the parent drops its effects. Limits: 2D light layers don't light it
    (its own World2D), and each such layer costs a canvas-sized render every frame.
    New command `layer.move layer=... into=... index=...` (into another layer or back to the top).
  - ✅ **Post-process layers inside other layers** (2026-12-09): inside a layer, a post-process layer
    changes the layers below it in that layer (not the ones outside, nor the parent's own pixels).
    Those draw into a render of their own (as nested effects do), shown through its effects;
    several chain. Hide, opacity, moving the parent and moving it in or out all follow. Limit: 2D
    light layers don't light the layers it takes.
  - ✅ **Text node; the text layer becomes a template** (2026-12-09), the trial before the other
    kinds. Layers become templates: a graph set up by default, nothing of their own.
    - **Text node** (Node Editor > Input > Text, `text`): text drawn over its color and alpha
      (the layer's picture unless linked), or under them ("draw"). Outputs: color and alpha (the
      result) and mask (the letters alone: into the output's alpha it's a stencil). Settings:
      text (BBCode), text color, size, font, weight, an offset from the layer's origin; it follows
      the layer's moves. Drawn into a viewport of its own sized to the text, redrawn only when a
      setting changes. Also from Add Effect (`layer.effect_add type=text value="Hi"`). Nodes get
      text settings (`layer.graph_set ... setting=text value="Hi"`).
    - **A text layer is a template:** its graph starts as Layer Input -> Text -> Layer Output,
      the Text node's settings exposed as the layer's settings, grouped under "Text Properties"
      in the Properties panel (exposed inputs can have a group now). The layer only marks the
      text's area (an invisible rectangle the graph draws over). Everything else is the graph's:
      effects added after the text work on it (a Blur goes after the Text node), the text can be
      unexposed, renamed, relinked or removed like on any layer. "Under the input": its children
      and received shadows draw on the text, as before. Shadows come from the text's picture.
      `color` is now `text_color` ("color" names the Layer Input's picture); `layer.set ...
      color=` still works on text layers.
    - Projects from before open with their text layers turned into the template, settings and
      effects kept (effects that read the layer's picture now read the Text node's).
    - Font settings (the Text node's, exposed or not) list the installed fonts beside the field
      (▾); the field still takes any name or a font file.
    - Example: "Text nodes: a text layer, a stencil and a caption".
    - **Drawn directly while it's only the template** (no other nodes, no children, no received
      shadows): a sprite of the text, no effect group. Measured on the canvas render with 60
      text layers (RTX 3070): 0.06 ms a frame directly, 0.04 ms with the old labels, 2.5 ms
      through effect groups (a buffer and a copy per layer every frame). Adding an effect, a child
      or received shadows switches to the group, removing them back.
    - Also fixed: removing a node reconnected its color but not its alpha (removing a Blur from a
      text layer hid the text).
    - Limits: a Text node shows only where its layer draws (a paint layer covers the canvas; a
      text layer, its text). Next kinds the same way: gradient and image (done,
      below), then paint (below).
  - ✅ **Gradient node; the gradient layer becomes a template** (2026-12-09), the same way.
    - **Gradient node** (Node Editor > Input > Gradient, `gradient`): a gradient drawn over its
      color and alpha, or under them ("draw"). Settings: the color ramp (any stops, Linear,
      Constant or Smooth; edited with the ramp editor on the node), start and end points in the
      layer's own pixels (they follow its moves), shape (Linear, Radial, Reflected). Outputs:
      color and alpha (the result), mask (the gradient's own alpha) and factor (where each pixel
      is along it, 0 to 1: into a Mix node's factor). Nodes got two setting types for it: color
      ramps (kept as their text) and points (x, y editors).
    - **A gradient layer is a template:** Layer Input -> Gradient -> Layer Output, the ramp
      (`color_ramp`), points and shape exposed under "Gradient" in the Properties panel. The
      Gradient tool and `layer.set` work as before; Mode (Draw / Erase) stays the layer's own.
      Drawn directly while it's only the template (as before, no effect group), else the graph
      draws it (computed in the group's shader).
    - Projects from before open converted, settings and effects kept (checked pixel for pixel,
      and all built-in examples render the same).
    - Also fixed: a switched-off node passed on the layer's alpha instead of its own alpha input
      (switching off a Blur after a template's node hid the picture).
    - **Color Ramp node** (Convert > Color Ramp, `color_ramp`), like Blender's: a number (fac) to a
      color and alpha from a ramp. Added as an effect it's a gradient map (the picture's brightness
      picks the colors): `layer.effect_add type=color_ramp value="0:#1d3557 1:#f1faee"`.
    - **Invert node** (Color > Invert, `invert`): a negative of the colors, alpha kept; its amount
      0 to 1 (`layer.effect_add type=invert`).
    - (Erase and shadows work through effects too since the paint layer's change below.)

  - ✅ **Image node; the image layer becomes a template** (2026-12-09).
    - **Image node** (Node Editor > Input > Image, `image`): an image file drawn over its color and
      alpha, or under them, its center at the layer's origin plus an offset (it follows the
      layer's moves). The file is a name in the project's folder (where imported images go; the
      ▾ button lists them) or a full path. Outputs color, alpha, mask. Files Image nodes use are
      kept with the project (packing, cleaning the data folder).
    - **An image layer is a template:** Layer Input -> Image -> Layer Output, `image_path` exposed
      under "Image". Its sprite still shows the file, so shadows, normal maps, thumbnails and
      Layer nodes reading it work as before; drawn directly while it's only the template.
    - Projects from before open converted (checked against the previous version, examples too).
    - (The normal map works through effects too since the paint layer's change below.)

  - ✅ **Paint node; the paint layer becomes a template** (2026-12-09).
    - **Paint node** (Node Editor > Input > Paint, `paint`): the layer's own pixels (on other
      layers, their own picture) over or under its input; outputs color, alpha, mask. A paint
      layer is Layer Input -> Paint -> Layer Output (nothing exposed). Switch the node off and the
      painting hides, the children stay.
    - **Templates draw their own picture while wired as made** (all four kinds): while the
      template node is fed by the Layer Input and draws under it, the layer draws its picture
      itself, also through effects (inside the effect group, before its children and received
      shadows), and the node passes its input on. So painting shows the stroke live, and 2D
      lights, normal maps, a gradient's Erase and shadows work as before. Fixed with it: text,
      gradient and image layers with effects weren't lit by light layers (the group's own drawing
      is unlit). Only a rewired template node draws its picture in the shader (unlit; a Paint node
      then shows the pixels without the stroke being painted); its mask is read from its picture.
    - Projects from before open converted (checked pixel for pixel: an old paint project with
      effects and a child, the old gradient and image projects, all built-in examples).
    - Glow from a Blur after a text layer's Text node is a bit softer now: the Blur reads the
      group's picture, as on other layers, as text layers did before they were templates.

  - ✅ **A layer is what its nodes make it** (2026-12-09, stage 1). Removing a template's node
    (a paint layer's Paint node, a gradient layer's Gradient node...) in the Node Editor sticks,
    also when only Input and Output are left: the layer becomes a plain layer that draws nothing
    of its own (its children and received shadows still show), and the tools for that kind skip
    it (brushes, fills and selection fill/clear pick or make another paint layer; the Gradient
    tool makes a new gradient). Adding the node back (Add > Input > Paint) makes it that kind
    again, its pixels or settings kept. `layer.list` marks such layers `plain`.
  - ✅ **Layer Object: any node on any layer** (stage 2, done 2026-12-11). Layers become one
    kind of object whose abilities come from their nodes: a Paint node added to any layer brings
    pixels with it (paintable), a Text node makes it a text layer, with nothing left it's a plain
    "Layer Object"; the layer kinds in Add Layer become ready-made graphs. Needs the kinds' data
    and drawing moved out of their layer classes into what the nodes own (raster_layer's pixel
    viewport and painting, the text and image sprites, the gradient polygon), saved projects still
    loading as they are. Vector brush and selection layers go through the template step first.
    - ✅ Step 1: the drawing nodes' pictures are parts the layer owns (`src/layers/drawings/`:
      GradientDrawing, TextDrawing, ImageDrawing, PaintDrawing), made per node on any layer
      that can draw them; the kind classes only expose settings.
    - ✅ Step 2: pixels on any layer with a Paint node (`LayerPixels`, kept with the layer so
      removing the node and undoing finds them). Tools and commands ask `has_pixels()` instead of
      the class; the layer saves `pixels_file` and `pixel_rect` (paint layers' old `image_path` still
      loads). Paint a text, gradient or image layer by adding a Paint node.
    - ✅ Step 3a: the Layer Object kind (Add Layer > Layer Object, `layer.add type=OBJECT`): Layer
      Input -> Layer Output, its nodes make it what it is. The Gradient tool edits any layer with a
      Gradient node (`node_setting` / `set_node_setting`). Example: "Layer Objects".
    - ✅ Step 3b: the vector brush layer is a template: a Brush Strokes node brings the layer's
      vector strokes (`strokes` on any layer, `has_strokes()`); the Brush and Stroke Edit work on
      any layer with one. (A rewired one shows a drawing of
      its strokes, see Closing.)
    - ✅ Step 3c: the selection layer is a template: a Saved Selection node shows its copied
      picture and cuts its hole (only selection layers have one; Cut a hole stays the layer's
      mode). Without the node it shows nothing, its boundary still works.
    - ✅ Closing (2026-12-11): a layer drawing several of its nodes (paint with text over it)
      casts its shadow from a drawing of them together; a rewired Brush Strokes node shows a
      drawing of its strokes (ShapeSnapshot, updated a few times a second while they change).
    - ✅ One layer class (2026-12-13): paint, vector brush, gradient, text and image layers are all
      `object_layer` with a kind (`object_layer.KINDS`: the ready-made node, its group name, its
      settings and the old property names), made by `object_layer.create(kind, ...)`. The old
      class files stay as three-line shims, so projects saved before load as before (checked
      pixel for pixel); new saves name only `object_layer.gd`. Image file helpers moved to
      `ImageFiles`. Light, 3D light, post-process and selection layers keep their own classes.

## Phase 10: ideas from the Sprite Painter addon

The addon was removed; what we didn't have is kept in `reference/sprite_painter/` (MIT, read it
for the ideas and math, see its README). Build each the My Touch way: a `ToolBase` tool or a layer
setting, GPU drawing where it can be, undo through `project.history`, commands registered.

- ✅ **Shapes** (done 2026-12-11): not a tool of their own, the selection
  tool draws them. Shapes: rectangle, ellipse, triangle, diamond, hexagon, lasso. "Shape becomes":
  a selection, or paint right away on the paint layer: filled (color 1), a border inside the
  shape (color 1, border width), filled with color 2 and bordered with color 1, or erased. One
  undo step, soft edges, inside the current selection. Vector brush layers get fill strokes (an
  erasing one for Erase). Ctrl keeps the sides even (square, circle, regular triangle and
  hexagon); Shift too when painting. Command: `shape.draw`.
  - ✅ Editable vector shapes (2026-12-13): on vector brush layers a shape is a shape stroke
    keeping its corners (fill, border inside it, fill and border, or erase; clipped to the
    selection it was drawn in), not a filled mask. Stroke Edit's Points mode (N) moves its
    corners, drags a side (its two corners), adds a corner on a side (Ctrl+click), deletes
    corners (fewer than three: the shape goes) and smooths them; it moves, turns and scales like
    other strokes and follows flips and turns of the canvas. Saved as before (a new stroke type).
- ✅ **Straight lines** (done 2026-12-11): in the brush, not a tool of their own, so lines have everything the brush has (texture, pressure, eraser, pigment mixing,
  vector or paint layers). Shift+click: a line from where the last stroke ended (on the same
  layer); Shift+drag: a line from the press, painted on release. Ctrl snaps the angle to
  steps (Line angle step, 15°); a preview shows it while Shift is held. Shift pressed during a
  stroke still smooths it. Command: `brush.stroke` with two points.
- ✅ **Shading brush** (done 2026-12-08, see Phase 8 / brushes): paints only inside the color area where the stroke started (connected or
  every matching pixel, with a tolerance): shade inside a flat color without a selection.
- ✅ **More gradient types** (2026-12-13): Conic (once around the start, from the drag's
  direction) and Box (squares around the start, turned with the drag; its outline shows while
  editing), on the Gradient node, gradient layers and the tool. Limited to a color area: the
  gradient tool's Area setting (New layer / Color area / Same color everywhere, with a tolerance)
  paints the gradient into the active paint layer inside the color under the start, like the
  bucket (pixels, or a vector fill stroke keeping its ramp and ends, which follow flips and
  turns); shown inside the area while dragging; one undo step. Command: `gradient.draw x1 y1 x2 y2`
  (with `gradient.set shape= area=`).
- ✅ **Move selected pixels** (2026-12-13): with the selection tool, dragging inside the selection
  moves what's in it on the active paint layer (shown under the pointer while dragging), leaving
  transparency or color 2 behind ("Leave behind"); Ctrl+drag copies; "Drag inside the selection:
  Move outline" moves only the selection. The selection moves with the pixels, one undo step
  (saved with the history); moved or turned layers too, and pixels dragged past the canvas edge
  are kept (the pixels grow). Command: `selection.move dx= dy= copy= leave= what=`. XOR is a
  selection mode now (the overlap becomes unselected, `mode=xor`).
  - Later: the original pixels stay visible under the drag until it ends.
- ✅ **Image adjustments** (2026-12-13): effect nodes, not one-shot commands (live, editable, on any
  layer; Add effect or the Node Editor). Already there and kept: Saturation, Exposure (value),
  Curves (rgb, r, g, b; no alpha curve). New: **Hue** (turns colors around the wheel, degrees),
  **Palette** (constrains colors to a palette: hex codes, up to 64, with an amount), **Outline**
  (width, color, outline and picture or outline only; reads the picture, so it starts the chain).
  Fixed on the way: Add effect on a paint layer (Line Art, Outline) left the output's alpha on the
  Paint node, so "only the lines / outline" modes showed the shape.
- ✅ **Normal map from the silhouette** (2026-12-13): a third normal map kind, "Bevel from the
  shape" (Lighting > Normal map), a bevel from the edge of the layer's own picture (or the
  Normal map layer's): width (1-64 px) and shape (round, square, diamond). A starting normal map
  for lighting without painting it; it follows repainting. Two GPU passes: the distance to the
  edge (searched in rings, refined between pixels), then the slopes of the heights.
  Settings: `layer.set normal_map_kind=bevel bevel_width= bevel_shape=`.
- ✅ **Image transforms** (2026-12-12): an Image menu and commands. Flip or turn the canvas
  (90° either way, 180°; `canvas.flip`, `canvas.rotate`) or one layer (around the canvas middle,
  any angle by command; `layer.flip`, `layer.rotate`); crop to the selection (`canvas.crop`);
  the canvas size grows or shrinks from any of 9 sides ("Grow from" beside the size fields,
  `canvas.resize anchor=`). Nothing is redrawn: layers are placed flipped / turned (pixel-exact,
  sharp), vector brush layers turn their strokes (fill and clip masks too), gradient-only layers
  their gradient's ends (so they still fill the canvas); guides and the selection follow. Paint
  layers keep their pixels outside a smaller canvas now (hidden; undo had to read every layer
  back before). Every step saves with the undo history.
  - ✅ Scale Image (2026-12-12, Image > Scale Image..., `canvas.scale`): a width / height or a
    percent (proportions kept unless unticked) and the resampling (nearest for pixel art,
    bilinear, cubic, lanczos). Paint pixels are resampled to the new size (painting on them stays
    pixel to pixel; grown pixels outside the canvas scale too), vector strokes scale their
    points, widths and fill / clip masks, other layers are placed bigger or smaller, guides and
    the selection follow. Layers with pixels, strokes or children keep their own scale and scale
    their content and children inside (exact for the same factor both ways). One undo step,
    saved with the history.
  - ✅ Lights and shadows turn with the picture (2026-12-13): a flip or turn of the canvas or a
    layer looks like the picture flipped or turned. 3D light layers turn their directional angle;
    vector brush layers (their strokes turn, not their node) keep the turn their fake shadow is
    laid in (`shadow_frame`, saved), its fade too; shapes mirrored by a flip keep themselves lit
    by 2D directional lights (their occluders' culling swaps, also under a flipped group). Checked
    for fake 2D / 3D shadows on raster and vector layers, 2D directional and spot lights, 3D
    directional and point lights, each flipped and turned, and undone.
- ✅ **Palette** (2026-12-13): a Palette panel (Window menu; a tab beside Tool Settings in the
  Photoshop-like and Clip Studio Paint-like layouts) rather than squeezed into the toolbar beside
  the two colors. The app's palette (kept with the settings) or the project's own (saved with it,
  undoable). Click a swatch for color 1; right-click / hold for color 2, move, remove; + adds color
  1; drop any color on the panel to add it; swatches drag like any color; hover + Ctrl+C / Delete.
  "Effect" adds a Palette node with these colors to the active layer. Commands: `palette.list`,
  `palette.add`, `palette.remove`, `palette.set`, `palette.use` (scope=app|project).
- ✅ **Tools sharing a shortcut** (2026-12-13): a tool's shortcut pressed again (mouse over the
  canvas) goes to its next kind, named in a message over the canvas: M the selection shapes
  (rectangle ... lasso, magic wand), Shift+B the brush presets (Default, Wet Paint, a new built-in
  Pencil, then the saved ones; built-in presets keep the two colors now), Shift+D the gradient
  shapes, N the Stroke Edit modes (as before).

Not taken: the addon's SpriteFrames and TileSet modes (Godot editor resources) and its CPU
per-pixel drawing (our brushes run on the GPU).

---

## Phase 11: timelapse, animation, new tools and input mapping

### Timelapse
- ✅ **Timelapse recording** (2026-12-17, `Timelapse` in `src/projects/timelapse.gd`): every project
  records its own timelapse with nothing to start or stop: working on it is enough.
  - A frame is taken when the picture changes (the project's undo version moves: a change, an
    undo, a redo), not on a clock, so idle time adds nothing. Quick changes in a row give at most
    one frame per half second, the last one always gets its frame; nothing while a tool is still
    drawing (an open action). Rebuilding a loaded project's saved history and the temporary
    history of scripts aren't changes.
  - A frame is the flattened picture as exported (no UI, zoom, guides, selection or reference
    layers), drawn at most 1280 px on its long side in a viewport of its own, read back once
    rendered; WebP encoding and writing run on a worker thread (`BackgroundSaver.save_webp`).
  - Frames are numbered files without gaps in the data folder's `timelapse/` ("1.webp"...), so
    folders that can't be listed (Android's system picker) can still be counted, moved and packed
    (`MTStorage.known_data_files`). They move with Save As and drafts, and go into
    `File > Pack Project as ZIP`.
  - Undo shows in the timelapse as it happened, so the undo step limit doesn't limit it.
  - Only the current project records (only it is on the canvas). File > Record Timelapse (per
    project, saved with it), File > Delete Timelapse... (frames and size shown, asks first),
    Preferences: "Record a timelapse of new projects".
  - Commands: `timelapse.info`, `timelapse.record on=`, `timelapse.capture`, `timelapse.delete`.
  - Later: measure the readback on phones; a mipmapped downscale for very big canvases (the frame
    is scaled in one bilinear step).
- 🚧 **Export timelapse video** (`TimelapseExport`, File > Export Timelapse Video...,
  `timelapse.export`):
  - ✅ (2026-12-17) Options: length (every frame once, or 10 / 15 / 30 / 60 s, or custom seconds: frames skipped or
    held evenly to fit), frame rate (24 / 30 / 60), size (as recorded or a smaller long side),
    background color (behind transparent parts), a hold on the finished picture at the end,
    optionally the finished picture first. Frames of a canvas resized since are fitted into the
    finished picture's proportions (bars in the background color). Runs on a thread with a
    progress bar and Cancel (a frame per app frame where there are no threads); the dialog keeps
    the last choices.
    A preview at the top of the dialog plays the video as it will be (same frames, rate, holds,
    background), with play / pause and a scrubber; it follows the options as they change.
  - ✅ (2026-12-17) MP4 (H.264, yuv420p, faststart) on computers through ffmpeg when installed:
    raw frames piped in (`libx264`, else `libopenh264` / `h264_mf` / `mpeg4`), even sides.
  - ✅ (2026-12-17) MJPEG AVI written in GDScript (RIFF with an idx1 index), everywhere: the
    fallback without ffmpeg, downloaded on the Web.
  - ✅ (2026-12-18) MP4 on Android through MediaCodec: the My Touch Android plugin
    (`android/mytouch_plugin`, Java, Godot Android plugin v2; its AAR in `addons/mytouch_android/bin`,
    added to Android exports by the addon). RGB to YUV 4:2:0 in Java into the encoder's own image
    layout, held frames queued again without converting. Android exports use Gradle builds
    (Godot 4.8's build template, installed in CI with `--install-android-build-template`).
  - ✅ (2026-12-18) MP4 in browsers through WebCodecs (`WebVideo`): the frames' WebP files go to
    the browser as they are, drawn over the background and fitted on a canvas, encoded as H.264
    (Baseline first: no B-frames), written by a small MP4 writer in JS (index first, like
    faststart). Checked in Chromium (Brave, headless): the file decodes cleanly in ffmpeg. Not run
    inside a Web build of the app yet.
  - ⬜ A GIF / animated WebP option.
- ✅ **Share the timelapse** (2026-12-18, `MTShare`, the share dialog after an export):
  - Android: the video is made in the app's folder (no file picker), copied into the gallery
    (Movies/My Touch, Android 10+), and Share... opens the system share sheet (the plugin's own
    FileProvider).
  - Web: downloaded, and Share... uses `navigator.share` with the file where the browser has it.
  - Computers: Show in folder, Open, and links to the sites' upload pages (YouTube, TikTok,
    Instagram, X, Facebook, Reddit, Bluesky).
  - Later: try the share sheet on the phone (built and checked in the APK, not run yet).

### Animation
- ⬜ **Animation system:** any property can be keyframed, like Blender or Godot: layer settings,
  node settings, tool-independent project settings.
  - **Timeline panel** (registered in `WindowsManager`): frames, keyframes per property, play,
    loop, frame rate, current frame; keyframes move, copy and delete; interpolation per key.
  - **I over a field** inserts a keyframe for that field at the current frame (the field shows it
    is animated / keyed); Alt+I removes it.
  - **Animate from scripts:** commands to add, list and remove keyframes and to set the frame
    (`anim.key`, `anim.frame`, ...), so the command system and AI can animate too.
  - **Drawn frames:** a paint or vector layer can hold a picture per frame (frame-by-frame
    animation), with onion skin (frames before and after, tinted, how many and how faint), frames
    added, duplicated, held (one drawing over several frames) and reordered on the timeline.
    Paint layers keep one SubViewport per drawn frame (or pixels swapped in when the frame
    changes, to keep memory in check); saved in the data folder like other paint pixels.
  - Keyframes and frames saved with the project, changes undoable through `project.history`;
    export as an image sequence, GIF and video (shares the timelapse's encoders).

### Tools
- ⬜ **Liquify tool:** push, pull, twirl, pinch and bloat with a brush (size, strength). Works on
  any layer: the warp is a displacement map (painted on the GPU) held by a Liquify node effect, so
  it stays live and editable on image, text, gradient and other layers; on paint layers it can be
  applied to the pixels, and on vector brush layers it can move the stroke points instead. One
  undo step per stroke.
- ⬜ **Perspective transform tool:** drag the four corners of a layer (or the selected pixels) to
  any quad; the picture is mapped with a projective transform (a canvas shader), with a preview
  while dragging. Works on any layer: kept as a Perspective node effect (live, its corners
  editable later), applied to the pixels on paint layers when wanted, and to the stroke points on
  vector brush layers. One undo step.

### Preferences
- ⬜ **Input mapping window:** every action in `project.godot` `[input]` listed by group with its
  keys / buttons; change, add, remove, reset one or all; conflicts shown; saved with the user's
  settings and applied at start. Command: `input.list`, `input.set`.

---

## Order

1. Phase 1 (profiling), then Phase 2: the brush engine everything else builds on
2. Phase 6: small, useful right away (the color dragging and toolbar colors first)
3. Phase 4: editor
4. Phase 3: needs Phase 2
5. Phase 5: needs depth (Phase 4) and normal maps (Phase 3)
6. Phase 7: start the command registry and `api.describe` early (even before
   the front ends), so new features register their commands as they are built
7. Phase 8: small ones first (color circles, layer rows,
   + button, wheel scrolling, saved thumbnails), then painting mode, touch gestures, the
   projects view, layouts, and the saved history last (the biggest change)
8. Phase 9: the post-processing nodes first (the six effects, the
   input node and the inspector), nodes behind every layer later. The text layer settings
   and the pack command are small: they can come before it
9. Phase 10: ideas, no order yet. The image transforms and the
   adjustments are small; the shape and line tools next
10. Phase 11: the timelapse recording first (frames are only there from the day it lands), then
    its export and sharing; the input mapping window is small and can come any time
