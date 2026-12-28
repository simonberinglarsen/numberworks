extends Node
## Lean UI smoke test: drives the real scene with synthetic mouse events — main menu,
## level 1 clear + LEVEL COMPLETE overlay, level 12 tools/belts/machine/erase, in-game menu.
## Run:  godot --headless --path C:\code\mathgame -- --uitest

var _fails: int = 0
var _checks: int = 0
var main: Control
var view: Control


func _check(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_fails += 1
		printerr("  FAIL: " + msg)


func _cell_global(p: Vector2i) -> Vector2:
	view._update_layout()
	return view.get_global_transform_with_canvas() * view.cell_rect(p).get_center()


func _press(pos: Vector2) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	e.position = pos
	e.global_position = pos
	get_tree().root.push_input(e, true)


func _release(pos: Vector2) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = false
	e.position = pos
	e.global_position = pos
	get_tree().root.push_input(e, true)


func _motion(pos: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = pos
	e.global_position = pos
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	get_tree().root.push_input(e, true)


func _click(pos: Vector2) -> void:
	_press(pos)
	await get_tree().process_frame
	_release(pos)
	await get_tree().process_frame
	await get_tree().process_frame


func _drag_cells(cells: Array) -> void:
	var prev: Vector2 = _cell_global(cells[0])
	_press(prev)
	await get_tree().process_frame
	for i in range(1, cells.size()):
		var cur: Vector2 = _cell_global(cells[i])
		_motion(prev.lerp(cur, 0.5))
		await get_tree().process_frame
		_motion(cur)
		await get_tree().process_frame
		prev = cur
	_release(prev)
	await get_tree().process_frame
	await get_tree().process_frame


func _find_button(node: Node, text_part: String) -> Button:
	if node is Button and String(node.text).begins_with(text_part):
		return node
	for c in node.get_children():
		var r := _find_button(c, text_part)
		if r != null:
			return r
	return null


func _click_button(b: Button) -> void:
	var r: Rect2 = b.get_global_rect()
	await _click(r.position + r.size * 0.5)


func _tool_button(id: String) -> Button:
	for b in main.tool_buttons:
		if b.get_meta("tool_id") == id:
			return b
	return null


func _tool_ids() -> Array:
	var ids: Array = []
	for b in main.tool_buttons:
		ids.append(b.get_meta("tool_id"))
	return ids


func run() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	view = main.view
	_check(view != null and Sim.root != null, "main scene boots with a floor view")

	# ---- main menu ----
	_check(main.menu_layer.visible and main.ingame_layer != null and main.complete_layer != null, "boot shows the main menu (with in-game menu + complete overlay built)")
	_check(_find_button(main.menu_layer, "PLAY") != null and _find_button(main.menu_layer, "RESTART") != null and _find_button(main.menu_layer, "SETTINGS") != null, "main menu offers PLAY/CONTINUE, RESTART and SETTINGS")
	_check(main.music_on and main._music != null and main._music.playing and main._music.stream == main._music_menu, "menu music is ON by default and playing as soon as the main menu appears")

	# ---- SETTINGS sheet: music/sfx toggles + volume sliders ----
	await _click_button(main.menu_settings_btn)
	_check(main.settings_layer.visible and _find_button(main.settings_layer, "MUSIC ON") != null and _find_button(main.settings_layer, "SFX ON") != null, "SETTINGS opens with MUSIC + SFX toggles and volume sliders")
	await _click_button(main.set_music_toggle)
	_check(not main.music_on and main.set_music_toggle.text == "MUSIC OFF", "music can be toggled off")
	await _click_button(main.set_sfx_toggle)
	_check(not main.sfx_on and main.set_sfx_toggle.text == "SFX OFF", "SFX can be toggled off")
	var sr: Rect2 = main.set_music_slider.get_global_rect()
	await _click(Vector2(sr.position.x + 22.0 + (sr.size.x - 44.0) * 0.25, sr.position.y + sr.size.y * 0.5))
	_check(absf(main.music_vol - 0.25) < 0.06 and String(main.set_music_val_lbl.text) == "%d%%" % int(round(main.music_vol * 100.0)), "music volume slider sets the level (~25%%, got %.2f, label %s)" % [main.music_vol, main.set_music_val_lbl.text])
	await _click_button(_find_button(main.settings_layer, "BACK"))
	_check(not main.settings_layer.visible and main.menu_layer.visible, "BACK closes SETTINGS back to the main menu")
	# restore defaults for the rest of the test
	main.music_on = true
	main.sfx_on = true
	main.music_vol = 0.7
	main.sfx_vol = 0.8
	main._refresh_settings_ui()

	await _click_button(main.continue_btn)
	_check(not main.menu_layer.visible and Sim.level == 1 and String(main.title_lbl.text).begins_with("LV 1"), "PLAY starts level 1; title shows LV 1")
	_check(_tool_ids() == ["belt", "erase"], "level 1 offers only BELT + ERASE (d1/machine locked)")

	# ---- level 1: a plain belt from pool 4 (0,0) to bucket 4 (5,15) wins ----
	var pth: Array = [Vector2i(0, 0)]
	for y in range(1, 15):
		pth.append(Vector2i(0, y))
	for x in range(1, 6):
		pth.append(Vector2i(x, 14))
	pth.append(Vector2i(5, 15))
	await _drag_cells(pth)
	var f: FactoryFloor = Sim.root
	_check(f.cell(Vector2i(0, 1)).dir == 2 and f.cell(Vector2i(5, 14)).dir == 2, "level 1: drag lays the belt from pool 4 down col 0 to bucket 4")
	Sim.paused = true
	for i in 60:
		if not Sim.win:
			Sim.tick()
	_check(Sim.win and f.cell(Vector2i(5, 15)).count >= 10, "level 1 clears after delivering 10 x 4")
	await get_tree().create_timer(1.7).timeout
	_check(main.complete_layer.visible and not main.complete_layer._ok_btn.disabled, "LEVEL COMPLETE overlay appears with the collected numbers and OK ready")
	await _click_button(main.complete_layer._ok_btn)
	_check(not main.complete_layer.visible and Sim.level == 2 and not main.menu_layer.visible and String(main.title_lbl.text).begins_with("LV 2"), "OK on the complete screen continues to level 2")

	# ---- level 12: all tools unlocked (belt, erase, ops, d1, machine, nesting) ----
	main.start_level(12)
	await get_tree().process_frame
	await get_tree().process_frame
	f = Sim.root
	_check(_tool_ids() == ["belt", "erase", "d1", "machine"], "level 12 world toolbar: BELT, ERASE, d1, MACHINE")

	await _drag_cells([Vector2i(0, 0), Vector2i(0, 1), Vector2i(0, 2), Vector2i(1, 2), Vector2i(2, 2), Vector2i(3, 2)])
	_check(f.cell(Vector2i(0, 1)).dir == 2 and f.cell(Vector2i(1, 2)).dir == 1 and f.cell(Vector2i(2, 2)).dir == 1, "drag from pool lays belts along the path")
	await _drag_cells([Vector2i(2, 2), Vector2i(2, 3), Vector2i(2, 4)])
	_check(f.cell(Vector2i(2, 2)).alt_dir == 2 and f.cell(Vector2i(2, 3)).dir == 2, "drag off an existing belt creates a branch")
	await _click_button(_tool_button("erase"))
	await _drag_cells([Vector2i(2, 2), Vector2i(2, 3), Vector2i(2, 4)])
	_check(f.cell(Vector2i(2, 2)).type == GridCell.T.EMPTY and f.cell(Vector2i(2, 3)).type == GridCell.T.EMPTY and f.cell(Vector2i(1, 2)).type == GridCell.T.BELT, "drag-erase wipes dragged tiles only")

	# palette -> m3 -> place -> tap to enter -> place '+' + belt -> UP
	await _click_button(_tool_button("machine"))
	_check(main.palette_layer.visible, "MACHINE opens the palette")
	_check(_find_button(main.palette_layer, "m4") != null and _find_button(main.palette_layer, "m5") == null, "palette offers m1, m2, m3, m4")
	await _click_button(_find_button(main.palette_layer, "m3"))
	_check(main.tool == "machine:m3" and not main.palette_layer.visible, "picking m3 closes the palette")
	await _click(_cell_global(Vector2i(6, 7)))
	_check(f.machines.size() == 1 and main.tool == "belt", "tap places the m3 and returns to the belt tool")
	await _click(_cell_global(Vector2i(6, 7)))
	var m: MachineData = f.machines[0]
	_check(Sim.path.size() == 2 and Sim.active_floor() == m.floor, "tapping the machine descends into its interior")
	_check(String(main.title_lbl.text) == "LV 12  ·  HOME > John" and main.up_btn.visible, "breadcrumb is LV 12 · HOME > John + UP button inside")
	_check(_tool_ids() == ["belt", "erase", "op_+", "op_-", "op_*", "op_/", "d1", "machine"], "inside a level-12 machine: all 4 ops + d1 + nested MACHINE")
	await _click_button(_tool_button("op_+"))
	await _click(_cell_global(Vector2i(6, 7)))
	_check(m.floor.cell(Vector2i(6, 7)).type == GridCell.T.OP, "+ placed inside the machine")
	await _click_button(_tool_button("belt"))
	await _drag_cells([Vector2i(0, 7), Vector2i(1, 7), Vector2i(2, 7), Vector2i(3, 7), Vector2i(4, 7), Vector2i(5, 7), Vector2i(6, 7)])
	_check(m.floor.cell(Vector2i(5, 7)).dir == 1, "belt from centred pin in0 (0,7) reaches the +")
	await _click_button(main.up_btn)
	_check(Sim.path.size() == 1 and not main.up_btn.visible, "UP returns to the world floor")

	# drag the placed machine two cells down: it moves whole (interior stays built)
	var dm: MachineData = f.machines[0]
	await _drag_cells([Vector2i(6, 7), Vector2i(6, 8), Vector2i(6, 9)])
	_check(dm.top_left == Vector2i(5, 9) and f.cell(Vector2i(5, 9)).type == GridCell.T.PIN_IN and f.cell(Vector2i(6, 7)).type == GridCell.T.EMPTY and dm.floor.cell(Vector2i(6, 7)).type == GridCell.T.OP, "dragging a machine moves it whole, interior intact")

	# erase the machine with the ERASE tool: removed whole, blast FX runs without errors
	await _click_button(_tool_button("erase"))
	await _click(_cell_global(Vector2i(6, 10)))
	_check(f.machines.is_empty() and f.cell(Vector2i(5, 9)).type == GridCell.T.EMPTY and f.cell(Vector2i(7, 12)).type == GridCell.T.EMPTY, "ERASE on a machine removes it whole (with explosion FX)")

	# ---- in-game menu: pause -> restart level / main menu -> continue ----
	await _click_button(main.pause_btn)
	_check(main.ingame_layer.visible and Sim.paused and _find_button(main.ingame_layer, "RESTART") != null, "pause button opens the in-game menu (RESUME / RESTART / MAIN MENU / SETTINGS)")
	await _click_button(main.ig_settings_btn)
	_check(main.settings_layer.visible and main.ingame_layer.visible, "SETTINGS opens from the in-game menu too")
	await _click_button(_find_button(main.settings_layer, "BACK"))
	_check(not main.settings_layer.visible and main.ingame_layer.visible, "BACK from SETTINGS returns to the paused in-game menu")
	await _click_button(main.ig_restart_btn)
	_check(not main.ingame_layer.visible and Sim.level == 12 and Sim.tick_count == 0 and not Sim.paused and Sim.root.cell(Vector2i(0, 1)).type == GridCell.T.EMPTY, "RESTART rebuilds and cleans the current level")
	# make an edit, then go MAIN MENU -> CONTINUE: the edit must survive (nothing is rebuilt)
	_check(Sim.lay_path([Vector2i(0, 0), Vector2i(0, 1), Vector2i(0, 2)]), "lay a belt after restart")
	await _click_button(main.pause_btn)
	await _click_button(main.ig_menu_btn)
	_check(main.menu_layer.visible and not main.ingame_layer.visible, "in-game MAIN MENU returns to the main menu")
	_check(String(main.continue_btn.text).contains("LV 12"), "main menu now offers CONTINUE · LV 12")
	await _click_button(main.continue_btn)
	_check(not main.menu_layer.visible and Sim.level == 12 and not Sim.paused and Sim.root.cell(Vector2i(0, 1)).type == GridCell.T.BELT and Sim.root.cell(Vector2i(0, 1)).dir == 2, "CONTINUE resumes the level as it was left — edits remembered, not cleaned")

	# the sim ticks by itself through _process
	var before: int = Sim.tick_count
	await get_tree().create_timer(0.8).timeout
	_check(Sim.tick_count > before, "sim advances with the process loop (%d -> %d)" % [before, Sim.tick_count])

	print("")
	if _fails == 0:
		print("ALL UI CHECKS PASSED (%d checks)" % _checks)
	else:
		print("UI FAILED: %d of %d checks" % [_fails, _checks])
	get_tree().quit(1 if _fails > 0 else 0)
