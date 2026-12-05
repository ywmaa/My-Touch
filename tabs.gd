extends Panel

var current_tab = -1 :
	set(t):
		if t < 0 or t > $Tabs.tab_count-1:
			return
		current_tab = t
		$Tabs.current_tab = current_tab
		ProjectsManager.current_project = ProjectsManager.projects[t]
		emit_signal("tab_changed")
signal tab_changed
signal no_more_tabs

## One project at a time (the "project_tabs" preference off, the default on phones): opening a
## project closes the others, as closing their tabs would (drafts kept, unsaved work asked about),
## and the tabs are hidden. If a close is canceled, both stay open and the tabs show, to switch.
var _closing_others := false
## The project the others were last closed for: a canceled close isn't asked again for it.
var _kept_alone : Project

func _process(_delta):
	var several_allowed : bool = mt_globals.get_config("project_tabs")
	if !several_allowed and !_closing_others and ProjectsManager.projects.size() > 1 \
			and ProjectsManager.current_project != _kept_alone and ProjectsManager.current_project != null:
		_close_others()
	visible = !ToolsManager.painting_mode and (several_allowed or ProjectsManager.projects.size() > 1)
	if $Tabs.tab_count != ProjectsManager.projects.size():
		create_tabs()
	for index in ProjectsManager.projects.size(): 
		var project = ProjectsManager.projects[index]
		var title : String = MTStorage.display_path(project.save_path) + (" *" if project.need_save else "")
		set_tab_title(index, title)


func create_tabs():
	var current_project_index : int = ProjectsManager.projects.find(ProjectsManager.current_project)
	# Rebuilding the tabs moves the current tab around: that mustn't switch projects (and save them)
	$Tabs.set_block_signals(true)
	$Tabs.clear_tabs()
	for project in ProjectsManager.projects:
		$Tabs.add_tab("[unnamed]" if project.save_path == "" else MTStorage.display_path(project.save_path) + (" *" if project.need_save else "") )
	$Tabs.set_block_signals(false)
	current_tab = current_project_index

func _close_others() -> void:
	_closing_others = true
	var kept : Project = ProjectsManager.current_project
	_kept_alone = kept
	for project in ProjectsManager.projects.duplicate():
		if project == kept or !ProjectsManager.projects.has(project):
			continue
		if $Tabs.tab_count != ProjectsManager.projects.size():
			create_tabs()
		# Switching to the opened project saved this one to its scratch file (need_save is off
		# now), and closing deletes scratch files: keep its work as a draft, or ask about it
		if ProjectsManager.is_scratch(project) and project.get_change_count() > 0:
			if mt_globals.get_config("keep_drafts") and !ProjectsManager.drafts_paused:
				ProjectsManager.promote_to_draft(project)
			else:
				project.need_save = true
		var index := ProjectsManager.projects.find(project)
		if await check_save_tab(index):
			index = ProjectsManager.projects.find(project) # (The save dialog may have taken a while)
			ProjectsManager.close_project(index)
			do_close_tab(index)
	# Saving one never saved asks for a path with it current: the opened project comes back
	if ProjectsManager.projects.has(kept) and ProjectsManager.current_project != kept:
		current_tab = ProjectsManager.projects.find(kept)
	_closing_others = false

func close_tab(tab = null) -> void:
	if tab == null:
		tab = $Tabs.get_current_tab()
	var result = await check_save_tab(tab)
	if result:
		ProjectsManager.close_project(tab)
		do_close_tab(tab)


func check_save_tabs() -> bool:
	for i in range($Tabs.get_tab_count()):
		var result = await check_save_tab(i)
		if !result:
			return false
	return true

func check_save_tab(tab) -> bool:
	var project = ProjectsManager.projects[tab]
	if MTStorage.is_draft_path(project.save_path): # Drafts are kept (File > Projects), nothing to ask
		if project.need_save:
			ProjectsManager.save_draft(project)
		return true
	if project.need_save and mt_globals.get_config("confirm_close_project"):
		var dialog = preload("res://UI/windows/accept_dialog/accept_dialog.tscn").instantiate()
		var save_path = project.save_path
		dialog.dialog_text = "Save "+MTStorage.display_path(save_path)+" before closing?"
		#dialog.dialog_autowrap = true
		dialog.get_ok_button().text = "Save and close"
		dialog.add_button("Discard changes", true, "discard")
		dialog.add_cancel_button("Cancel")
		get_parent().add_child(dialog)
		var result = await dialog.ask()
		match result:
			"ok":
				var status : bool
				if MTStorage.is_temp_path(project.save_path): # Never saved, ask where to save
					ProjectsManager.current_project = project
					status = await ProjectsManager.save_as()
				else:
					status = project.save_project()
				if !status:
					return false
			"cancel":
				return false
	if MTStorage.is_temp_path(project.save_path):
		for file in DirAccess.get_files_at(project.project_folder_abs_path):
			DirAccess.remove_absolute(project.project_folder_abs_path+"/"+file)
		DirAccess.remove_absolute(project.project_folder_abs_path)
		DirAccess.remove_absolute(project.save_path)
	return true


func do_close_tab(tab = 0) -> void:
	var current_project_index : int = ProjectsManager.projects.find(ProjectsManager.current_project)
	$Tabs.remove_tab(tab)
	current_tab = -1
	if $Tabs.get_tab_count() == 0:
		emit_signal("no_more_tabs")
	else:
		current_tab = current_project_index

func move_active_tab_to(idx_to) -> void:
	$Tabs.move_tab(current_tab, idx_to)
	var project = ProjectsManager.projects[current_tab]
	ProjectsManager.projects.remove_at(current_tab)
	ProjectsManager.projects.insert(idx_to if idx_to < current_tab else idx_to-1,project)
	current_tab = idx_to


func set_tab_title(index, title) -> void:
	if $Tabs.tab_count < index+1:
		return 
	$Tabs.set_tab_title(index, title)
	


func _on_Projects_resized() -> void:
	$Tabs.get_rect().size.x = get_rect().size.x


func _input(event: InputEvent) -> void:
	# Navigate between tabs using keyboard shortcuts.
	if event.is_action_pressed("ui_focus_prev"):
		current_tab = wrapi(current_tab - 1, 0, $Tabs.get_tab_count())
	elif event.is_action_pressed("ui_focus_next"):
		current_tab = wrapi(current_tab + 1, 0, $Tabs.get_tab_count())

#func _unhandled_input(event: InputEvent) -> void:
#	# Navigate between tabs by hovering tabs then using the mouse wheel.
#	# Only take into account the mouse wheel scrolling on the tabs themselves,
#	# not their content.
#	var rect := get_global_rect()
#	# Roughly matches the height of the tabs bar itself (with some additional tolerance for better usability).
#	rect.size.y = 30
#	if event is InputEventMouseButton and event.pressed and rect.has_point(get_global_mouse_position()):
#		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
#			current_tab = wrapi(current_tab - 1, 0, $Tabs.get_tab_count())
#		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
#			current_tab = wrapi(current_tab + 1, 0, $Tabs.get_tab_count())


func set_current_tab(tab):
	current_tab = tab


func _on_auto_save_timer_timeout():
	for i in range($Tabs.get_tab_count()):
		if ProjectsManager.has_method("auto_save"):
			ProjectsManager.auto_save()
