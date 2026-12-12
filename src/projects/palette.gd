class_name MTPalette
extends RefCounted

## Color palettes: swatches to paint with (the Palette panel, palette.* commands). Two of them: the
## app's (kept with the settings, the same in every project) and each project's own (saved with it,
## changed with undo). A Palette effect node can take one's colors.

enum SCOPE { APP, PROJECT }
const SCOPE_NAMES := ["app", "project"]
## The most colors a palette keeps.
const MAX_COLORS := 256

## The palette's colors (the project's: the current project's, empty without one).
static func colors(scope : int, project : Project = null) -> PackedColorArray:
	if scope == SCOPE.PROJECT:
		project = project if project else ProjectsManager.current_project
		# A copy: packed arrays are shared, and changing the project's own would skip the undo step
		return project.palette.duplicate() if project else PackedColorArray()
	return from_text(str(mt_globals.get_config("palette")))

## Replaces the palette's colors. The project's as an undo step named [param action_name].
static func set_colors(scope : int, new_colors : PackedColorArray, action_name := "Palette", project : Project = null) -> bool:
	if new_colors.size() > MAX_COLORS:
		new_colors = new_colors.slice(0, MAX_COLORS)
	if scope == SCOPE.PROJECT:
		project = project if project else ProjectsManager.current_project
		if project == null:
			return false
		project.history.create_action(action_name)
		project.history.add_do_property(project, "palette", new_colors)
		project.history.add_undo_property(project, "palette", project.palette.duplicate())
		project.history.commit_action()
		project.need_save = true
		return true
	mt_globals.set_config("palette", to_text(new_colors))
	return true

static func add(scope : int, color : Color) -> bool:
	var list := colors(scope)
	list.append(color)
	return set_colors(scope, list, "Add Palette Color")

static func remove(scope : int, index : int) -> bool:
	var list := colors(scope)
	if index < 0 or index >= list.size():
		return false
	list.remove_at(index)
	return set_colors(scope, list, "Remove Palette Color")

## Puts the color at [param from] at [param to] (the others shift).
static func move(scope : int, from : int, to : int) -> bool:
	var list := colors(scope)
	if from < 0 or from >= list.size() or to < 0 or to >= list.size() or from == to:
		return false
	var color := list[from]
	list.remove_at(from)
	list.insert(to, color)
	return set_colors(scope, list, "Move Palette Color")

## "#1a1c2c #5d275d ..." (alpha written only when not opaque).
static func to_text(list : PackedColorArray) -> String:
	var words := PackedStringArray()
	for color in list:
		words.append("#" + color.to_html(color.a < 1.0))
	return " ".join(words)

## Colors from hex codes split by spaces, commas, semicolons or lines; what isn't one is skipped.
static func from_text(text : String) -> PackedColorArray:
	var list := PackedColorArray()
	for word in text.replace(",", " ").replace(";", " ").replace("\n", " ").replace("\t", " ").split(" ", false):
		if Color.html_is_valid(word):
			list.append(Color.html(word))
	return list
