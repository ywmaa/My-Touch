class_name Tutorials
extends RefCounted

## The built-in tutorials (Help > Tutorials): short pages of text, each with an optional icon,
## shown by TutorialWindow. Keep them in step with the tools and shortcuts they describe.
## A page: {title, text (BBCode), icon (a res:// path, or "")}.

const PAINTING := {
	id = "painting",
	title = "Painting",
	description = "The painting tools, their colors and shortcuts.",
	pages = [
		{ title = "Painting in My Touch", icon = "res://UI/graphics/tools/brush.png", text =
			"This tutorial shows the tools you paint with, and the shortcuts that make them quick.\n\n" +
			"Paint goes on a [b]paint layer[/b]. You don't need to make one first: painting on a canvas " +
			"without one adds it. For more layers, use [b]File > New Layer[/b] ([b]Shift+A[/b]) > Paint Layer.\n\n" +
			"Undo with [b]Ctrl+Z[/b] and redo with [b]Ctrl+Shift+Z[/b], or with the arrows in the toolbar." },
		{ title = "Brush", icon = "res://UI/graphics/tools/brush.png", text =
			"The [b]Brush Tool[/b] paints or erases on the active paint layer. Its settings (tip, size, " +
			"hardness, opacity, flow, spacing, pen pressure) are in the Tool Settings panel.\n\n" +
			"[b]F[/b]: change the size by moving the mouse, click or press F again to keep it.\n" +
			"[b]Shift+F[/b]: the same for the strength (opacity).\n" +
			"Right click or [b]Esc[/b] cancels the change.\n" +
			"[b]B[/b]: start a stroke from the cursor, whatever tool is current. Press B again or click to end it.\n\n" +
			"[b]Clean shapes:[/b] with Correct geometry on, hold the pen still for half a second at the end " +
			"of a stroke: it turns into a straight line, a circle or another shape. Keep moving to turn and " +
			"resize it, then let go." },
		{ title = "Painting mode", icon = "res://UI/graphics/tools/eraser.png", text =
			"Press [b]Tab[/b] (or [b]View > Painting mode[/b]) for a calm view with only what you paint with: " +
			"[b]Draw[/b], [b]Erase[/b], undo, redo and the layers.\n\n" +
			"Draw and Erase each keep their own size, strength and tip, so switching between them " +
			"doesn't change your brush. Press Tab again to get every tool and panel back." },
		{ title = "Bucket fill", icon = "res://UI/graphics/tools/bucket.png", text =
			"The [b]Bucket Tool[/b] ([b]K[/b]) fills the area you click, as you see it on the canvas, into the " +
			"active paint layer.\n\n" +
			"Hold [b]Shift[/b] while clicking to fill every matching pixel instead of only the connected area.\n" +
			"Fills stop at the guides you've placed, as if they were lines. They also reach under the soft " +
			"edges of your lines, so no light halo is left." },
		{ title = "Gradient", icon = "res://UI/graphics/tools/gradient.png", text =
			"The [b]Gradient Tool[/b]: drag on the canvas to make a gradient layer from where you pressed to " +
			"where you let go. Drag its two ends later to change it.\n\n" +
			"It goes from the first color to the second; the Tool Settings panel can add more colors along it." },
		{ title = "Picking colors", icon = "res://UI/graphics/tools/colorpicker.png", text =
			"The [b]Color Picker Tool[/b] ([b]I[/b]): click the canvas to take a color for the last painting tool.\n\n" +
			"[b]Alt+click[/b]: pick without leaving the brush, bucket or gradient.\n" +
			"[b]Shift+I[/b]: pick from anywhere on the screen, outside the app too (where the system allows it)." },
		{ title = "The color circles", icon = "", text =
			"The two circles in the toolbar are the current tool's colors.\n\n" +
			"[b]Tap or click[/b] a circle: its color picker opens.\n" +
			"[b]Hold[/b] it: copies its color and starts dragging it. Dragging it right away works too.\n" +
			"[b]Double tap[/b] it: pastes a copied color (\"#ff8800\", \"ff8800\" or \"red\" all work).\n" +
			"[b]Ctrl+C / Ctrl+V[/b] while the mouse is over a circle copies or pastes, no click needed.\n" +
			"The [b]arrow[/b] between them swaps the two colors.\n\n" +
			"[b]Drop a dragged color[/b] on another color to mix the two (hold [b]Shift[/b] to replace it instead), " +
			"or on the canvas to fill there like the bucket. Every color button in the app works the same way." },
		{ title = "Selections", icon = "res://UI/graphics/tools/polygonselect.png", text =
			"The [b]Selection Tool[/b] ([b]M[/b]) keeps your painting inside an area: drag a rectangle or an " +
			"ellipse, draw around an area (lasso), or click a color (magic wand).\n\n" +
			"[b]Shift[/b] adds to the selection, [b]Alt[/b] removes from it, [b]Shift+Alt[/b] keeps the overlap. " +
			"A click without dragging selects nothing again.\n" +
			"[b]A[/b] selects everything, [b]Alt+A[/b] nothing, [b]Ctrl+I[/b] inverts the selection.\n\n" +
			"Brushes and fills then only change the selected pixels." },
		{ title = "Moving around", icon = "res://UI/graphics/tools/pan.png", text =
			"[b]Mouse wheel[/b]: zoom at the cursor. [b]Middle button drag[/b]: move the view.\n" +
			"[b]C[/b]: fit the whole canvas in view. [b]Ctrl+0[/b]: actual size.\n\n" +
			"That's all you need to start. Have fun painting!" },
	],
}

const PHONE := {
	id = "phone",
	title = "Phone and tablet",
	description = "Finger gestures and touch shortcuts.",
	pages = [
		{ title = "Painting with your fingers", icon = "res://UI/graphics/tools/brush.png", text =
			"On a phone or a tablet, one finger paints with the current tool, and a few gestures do the rest. " +
			"They're the same with a pen, which paints with its pressure.\n\n" +
			"The next pages show them." },
		{ title = "Moving the view", icon = "res://UI/graphics/tools/pan.png", text =
			"[b]Two fingers[/b]: move, zoom and turn the canvas. It follows your fingers.\n" +
			"Turning starts once your fingers turn a little, so zooming doesn't tilt it, and it sticks to " +
			"straight angles.\n\n" +
			"[b]Quick pinch[/b] (in or out, then lift right away): fits the whole canvas in view and " +
			"straightens it. Pinching and holding before you lift just zooms." },
		{ title = "Undo and redo", icon = "res://UI/graphics/tools/undo.png", text =
			"[b]Tap with two fingers[/b]: undo.\n" +
			"[b]Tap with three fingers[/b]: redo.\n\n" +
			"The arrows in the toolbar do the same." },
		{ title = "Picking a color", icon = "res://UI/graphics/tools/colorpicker.png", text =
			"[b]Hold one finger still[/b] on the canvas: the color under it shows above your finger. Slide to " +
			"pick another spot, lift to make it the current color.\n\n" +
			"A finger that moves right away paints as usual." },
		{ title = "The color circles", icon = "", text =
			"[b]Tap[/b] a color circle in the toolbar: its color picker opens.\n" +
			"[b]Hold[/b] it: copies the color and lifts it up. Drag it onto another color to mix them, or " +
			"onto the canvas to fill there. Lift your finger to drop it.\n" +
			"[b]Double tap[/b] it: pastes the copied color.\n" +
			"Tap the [b]arrow[/b] between them to swap them." },
		{ title = "The toolbar", icon = "res://UI/graphics/tools/select.png", text =
			"The small [b]arrow[/b] at the end of the toolbar hides it, for more room. The arrow left at the " +
			"edge of the canvas brings it back.\n\n" +
			"In [b]Edit > Preferences > Interface[/b] you can put the toolbar on any side and make its buttons " +
			"bigger or smaller." },
		{ title = "Panels", icon = "res://UI/graphics/tools/layers_icon.png", text =
			"[b]Hold a panel's tab[/b], then drag it: drop it on another panel's tabs, or at an edge to dock it " +
			"there. Dragging the tab right away works too.\n" +
			"[b]Drag the line between two panels[/b] to resize them. You can grab it a little to either side.\n\n" +
			"[b]View > Layouts[/b] has ready layouts, Tablet among them, and saves your own." },
	],
}

## Every tutorial, in menu order.
static func list() -> Array:
	return [PAINTING, PHONE]

## The tutorial with this id, or an empty dictionary.
static func find(id : String) -> Dictionary:
	for tutorial in list():
		if tutorial.id == id:
			return tutorial
	return {}
