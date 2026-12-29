extends Control
## Root UI controller: main menu, top bar, floor view, bottom toolbar, hint line, ADD MACHINE
## palette, in-game menu and the LEVEL COMPLETE overlay. All UI is built in code.

const TOP_H := 100.0
const BOTTOM_H := 126.0

const COL_BTN := Color("#1d4d5a")
const COL_BTN_ACTIVE := Color("#ffd166")
const COL_TEXT := Color("#fdf3dc")
const COL_TEXT_DIM := Color("#a7cfd3")
const COL_OK := Color("#9df2b0")
const COL_WARN := Color("#ffd166")
const COL_ACTIVE_TEXT := Color("#2a2410")
const COL_PANEL := Color("#17414e")
const COL_PANEL_BORDER := Color("#2e6e7e")
const COL_DARK_BORDER := Color("#0d2831")

# unified menu design system: primary (gold) and secondary (teal) buttons only, one body font
# size and one screen-title size across main menu / in-game menu / settings / palette sheets
const MENU_FONT := 24
const MENU_TITLE_FONT := 46
const MENU_BTN_H := 80.0
const COL_SECONDARY := Color("#1f5d6e")

var tool: String = "belt"
var view: Control
var up_btn: Button
var title_lbl: Label
var speed_btn: Button
var pause_btn: Button
var toolbar: HBoxContainer
var hint_lbl: Label
var palette_layer: Control
var menu_layer: Control
var ingame_layer: Control
var complete_layer: Control
var continue_btn: Button
var restart_btn: Button
var ig_title_lbl: Label
var ig_resume_btn: Button
var ig_restart_btn: Button
var ig_menu_btn: Button
var menu_foot_lbl: Label
var tool_buttons: Array = []
var _flash_until: int = 0

var _win_pending: bool = false
var _win_delay: float = 0.0
var _saved_level: int = 1
var _cleared_all: bool = false

var _shot_path: String = ""
var _demo_mode: bool = false
var _level_arg: int = 0

# ---- audio (original music + CC0 SFX in assets/audio/, see CREDITS.md) ----
const MUSIC_DB_MIN := -34.0      # music volume 0..1 maps linearly between these dB values
const MUSIC_DB_MAX := -2.0
const SFX_TRIM_MIN := -22.0      # sfx volume 0..1 trims every effect's base dB by 0..-22 dB
# per-effect loudness balancing for the raw CC0 recordings (added to dB passed by callers)
const SFX_GAIN := {
	"click": 5.0, "back": 5.0, "open": 12.0, "close": 12.0, "error": 7.0,
	"belt": 5.0, "erase": 26.0, "machine_place": 4.0, "machine_drop": 8.0,
	"poof": 5.0, "poof_low": 1.0, "poof_debris": 8.0,
	"dup": 18.0, "op_fire": 16.0, "coin": 12.0, "pop": 4.0, "switch": 9.0,
}
const SFX_FILES := {
	"click": "res://assets/audio/click.ogg",
	"back": "res://assets/audio/back.ogg",
	"open": "res://assets/audio/open.ogg",
	"close": "res://assets/audio/close.ogg",
	"error": "res://assets/audio/error.ogg",
	"belt": "res://assets/audio/belt.ogg",
	"erase": "res://assets/audio/erase.ogg",
	"machine_place": "res://assets/audio/machine_place.ogg",
	"machine_drop": "res://assets/audio/machine_drop.ogg",
	"poof": "res://assets/audio/poof.ogg",
	"poof_low": "res://assets/audio/poof_low.ogg",
	"poof_debris": "res://assets/audio/poof_debris.ogg",
	"dup": "res://assets/audio/dup.ogg",
	"op_fire": "res://assets/audio/op_fire.ogg",
	"coin": "res://assets/audio/coin.ogg",
	"pop": "res://assets/audio/pop.ogg",
	"switch": "res://assets/audio/switch.ogg",
}
var _music: AudioStreamPlayer = null
var _music_menu: AudioStream = null
var _music_game: AudioStream = null
var _music_complete: AudioStream = null
var _music_mode: String = "menu"
var _sfx_players: Array = []
var _sfx_streams: Dictionary = {}
var _sfx_idx: int = 0
var _last_erase_sfx_ms: int = 0
var _last_vol_sfx_ms: int = 0
var _fx_sfx_ms: int = 0

# audio settings (persisted in the save file, edited in the SETTINGS sheet)
var music_on: bool = true
var sfx_on: bool = true
var music_vol: float = 0.7
var sfx_vol: float = 0.8
var _settings_dirty: bool = false
var settings_layer: Control = null
var menu_settings_btn: Button = null
var ig_settings_btn: Button = null
var install_btn: Button = null
var install_layer: Control = null
var _install_poll: float = 0.0
var _install_nudge_shown: bool = false
var _copy_log_btn: Button = null
var _settings_build_lbl: Label = null
var _log_heartbeat: float = 3.0
var _build_tag: String = "dev"
var set_music_toggle: Button = null
var set_sfx_toggle: Button = null
var set_music_slider = null
var set_sfx_slider = null
var set_music_val_lbl: Label = null
var set_sfx_val_lbl: Label = null


## Playful chunky UI font (Google Fonts "Lilita One", SIL OFL — see assets/fonts/LilitaOne-OFL.txt).
func _apply_ui_font() -> void:
	var f = load("res://assets/fonts/LilitaOne-Regular.ttf")
	if f == null:
		return
	var th := Theme.new()
	th.default_font = f
	th.default_font_size = 18
	theme = th


func _ready() -> void:
	_apply_ui_font()
	_build_ui()
	_build_main_menu()
	_build_ingame_menu()
	_build_complete_overlay()
	_build_settings()
	_build_install_info()
	_build_audio()

	Sim.changed.connect(_on_sim_changed)
	Sim.floor_changed.connect(_on_floor_changed)
	Sim.win_reached.connect(_on_win)
	Sim.fx.connect(_on_sim_fx_audio)
	_on_floor_changed()

	var args := OS.get_cmdline_user_args()
	var ui_test: bool = false
	for a in args:
		if a.begins_with("--shot="):
			_shot_path = a.substr(7)
		elif a == "--demo":
			_demo_mode = true
		elif a == "--uitest":
			ui_test = true
		elif a.begins_with("--level="):
			_level_arg = int(a.substr(8))
	if ui_test or _demo_mode or _shot_path != "":
		Sim.save_enabled = false        # dev/test runs never touch the player's save file
	_saved_level = clampi(Sim.load_progress(), 1, Levels.TOTAL)
	_load_settings()
	if OS.has_feature("web"):
		var bt = _js_eval("window.nwBuild || 'dev'")
		if bt != null and str(bt) != "" and str(bt) != "<null>" and str(bt) != "null":
			_build_tag = str(bt)
	_log("game boot build=%s level=%d saved=%d web=%s engine=%s web_pb=%s view=%s window=%s | %s" % [_build_tag, Sim.level, _saved_level, str(OS.has_feature("web")), str(Engine.get_version_info().get("string", "")), str(ProjectSettings.get_setting("audio/general/default_playback_type.web")), str(get_viewport().get_visible_rect().size), str(DisplayServer.window_get_size()), _mem_tag()])

	if _demo_mode:
		start_level(Levels.TOTAL)       # demo factory needs all tools + the 4 classic buckets
	elif _level_arg > 0:
		start_level(_level_arg)
	else:
		show_main_menu()

	if ui_test:
		call_deferred("_run_ui_test")
	elif _shot_path != "":
		call_deferred("_run_cli_shot")


func _run_ui_test() -> void:
	var t: Node = load("res://tests/ui_smoke.gd").new()
	t.main = self
	add_child(t)
	await t.run()


func _process(delta: float) -> void:
	if _flash_until > 0 and Time.get_ticks_msec() > _flash_until:
		_flash_until = 0
		_hint(_hint_for_tool())
	if _win_pending:
		_win_delay -= delta
		if _win_delay <= 0.0:
			_win_pending = false
			_show_complete()
	# web: the browser's install prompt can arrive a moment after the menu opens -> poll for it
	if OS.has_feature("web") and menu_layer.visible and not settings_layer.visible and not install_layer.visible:
		_install_poll -= delta
		if _install_poll <= 0.0:
			_install_poll = 0.4
			_update_install_button()
			# iPhone/iPad (Safari or Chrome): no install prompt exists on iOS, so show the
			# "Add to Home Screen" how-to sheet once, like an install popup
			if install_btn.visible and install_btn.text == "ADD TO HOME" and not _install_nudge_shown:
				_install_nudge_shown = true
				_open_install_info()
	# web diagnostics: heartbeat line (state, fps, particles, memory) every 3 s + COPY LOG feedback
	if OS.has_feature("web"):
		_log_heartbeat -= delta
		if _log_heartbeat <= 0.0:
			_log_heartbeat = 3.0
			_log(_status_line())



# ------------------------------------------------------------------ UI construction

func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# ---- floor view (between top bar and bottom bar) ----
	view = preload("res://src/ui/floor_view.gd").new()
	view.main = self
	view.anchor_left = 0.0
	view.anchor_right = 1.0
	view.anchor_top = 0.0
	view.anchor_bottom = 1.0
	view.offset_left = 0.0
	view.offset_right = 0.0
	view.offset_top = TOP_H
	view.offset_bottom = -BOTTOM_H
	view.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(view)

	# ---- top bar ----
	var top := HBoxContainer.new()
	top.anchor_left = 0.0
	top.anchor_right = 1.0
	top.anchor_top = 0.0
	top.anchor_bottom = 0.0
	top.offset_left = 12.0
	top.offset_right = -12.0
	top.offset_top = 18.0
	top.offset_bottom = TOP_H - 16.0
	top.add_theme_constant_override("separation", 8)
	add_child(top)

	up_btn = Button.new()
	up_btn.text = "UP"
	up_btn.custom_minimum_size = Vector2(96, 0)
	up_btn.focus_mode = Control.FOCUS_NONE
	_style_game_button(up_btn, 20, COL_BTN_ACTIVE, COL_ACTIVE_TEXT, 14)
	up_btn.pressed.connect(_on_up_pressed)
	top.add_child(up_btn)

	title_lbl = Label.new()
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title_lbl.add_theme_font_size_override("font_size", 19)
	title_lbl.add_theme_color_override("font_color", COL_TEXT)
	title_lbl.clip_text = true
	top.add_child(title_lbl)

	speed_btn = Button.new()
	speed_btn.text = "1×"
	speed_btn.custom_minimum_size = Vector2(70, 0)
	speed_btn.focus_mode = Control.FOCUS_NONE
	_style_game_button(speed_btn, 20, COL_BTN, COL_TEXT, 14)
	speed_btn.pressed.connect(_on_speed_pressed)
	top.add_child(speed_btn)

	pause_btn = Button.new()
	pause_btn.text = ""                      # burger icon drawn by src/ui/burger_icon.gd
	pause_btn.tooltip_text = "MENU"
	pause_btn.custom_minimum_size = Vector2(62, 0)
	pause_btn.focus_mode = Control.FOCUS_NONE
	_style_game_button(pause_btn, 20, COL_BTN, COL_TEXT, 14)
	pause_btn.pressed.connect(_on_pause_pressed)
	top.add_child(pause_btn)
	var burger: Control = preload("res://src/ui/burger_icon.gd").new()
	pause_btn.add_child(burger)
	burger.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# ---- bottom bar ----
	var bottom := VBoxContainer.new()
	bottom.anchor_left = 0.0
	bottom.anchor_right = 1.0
	bottom.anchor_top = 1.0
	bottom.anchor_bottom = 1.0
	bottom.offset_left = 12.0
	bottom.offset_right = -12.0
	bottom.offset_top = -BOTTOM_H
	bottom.offset_bottom = -8.0
	bottom.add_theme_constant_override("separation", 4)
	add_child(bottom)

	toolbar = HBoxContainer.new()
	toolbar.custom_minimum_size = Vector2(0, 62)
	toolbar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	toolbar.add_theme_constant_override("separation", 6)
	bottom.add_child(toolbar)

	hint_lbl = Label.new()
	hint_lbl.custom_minimum_size = Vector2(0, 38)
	hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hint_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint_lbl.add_theme_font_size_override("font_size", 15)
	hint_lbl.add_theme_color_override("font_color", COL_TEXT_DIM)
	bottom.add_child(hint_lbl)

	_build_palette()


func _build_palette() -> void:
	palette_layer = Control.new()
	palette_layer.anchor_right = 1.0
	palette_layer.anchor_bottom = 1.0
	palette_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	palette_layer.visible = false
	add_child(palette_layer)

	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.08, 0.10, 0.80)
	dim.anchor_right = 1.0
	dim.anchor_bottom = 1.0
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	palette_layer.add_child(dim)

	var center := CenterContainer.new()
	center.anchor_right = 1.0
	center.anchor_bottom = 1.0
	palette_layer.add_child(center)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _menu_panel_sb())
	panel.custom_minimum_size = Vector2(500, 0)
	center.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	panel.add_child(vb)

	var t := Label.new()
	t.text = "ADD MACHINE"
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_menu_title(t)
	vb.add_child(t)

	for kind in ["m1", "m2", "m3", "m4"]:
		var b := Button.new()
		b.text = "%s    %s" % [kind, MachineData.description(kind)]
		_style_menu_button(b, false)
		b.pressed.connect(_on_palette_pick.bind(kind))
		vb.add_child(b)

	var cancel := Button.new()
	cancel.text = "CANCEL"
	_style_menu_button(cancel, true)
	cancel.pressed.connect(_on_palette_cancel)
	vb.add_child(cancel)


func _build_main_menu() -> void:
	menu_layer = Control.new()
	menu_layer.anchor_right = 1.0
	menu_layer.anchor_bottom = 1.0
	menu_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	menu_layer.visible = false
	add_child(menu_layer)

	# animated factory background (checker floor, glows, stars, conveyor lanes with number blocks)
	var bg: Control = preload("res://src/ui/menu_bg.gd").new()
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	menu_layer.add_child(bg)

	var center := CenterContainer.new()
	center.anchor_right = 1.0
	center.anchor_bottom = 1.0
	menu_layer.add_child(center)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _menu_panel_sb())
	panel.custom_minimum_size = Vector2(500, 0)
	center.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	panel.add_child(vb)

	var title := Label.new()
	title.text = "NUMBERWORKS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_menu_title(title)
	vb.add_child(title)

	var sub := Label.new()
	sub.text = "Build the numbers."
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_menu_text(sub, COL_TEXT_DIM)
	vb.add_child(sub)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 8)
	vb.add_child(spacer)

	continue_btn = Button.new()
	continue_btn.text = "PLAY"
	_style_menu_button(continue_btn, true)
	continue_btn.pressed.connect(_on_continue_pressed)
	vb.add_child(continue_btn)

	restart_btn = Button.new()
	restart_btn.text = "RESTART"
	_style_menu_button(restart_btn, false)
	restart_btn.pressed.connect(_on_restart_game_pressed)
	vb.add_child(restart_btn)

	menu_settings_btn = Button.new()
	menu_settings_btn.text = "SETTINGS"
	_style_menu_button(menu_settings_btn, false)
	menu_settings_btn.pressed.connect(_open_settings)
	vb.add_child(menu_settings_btn)

	# PWA install button: only shown on the web when the app can be installed (hidden elsewhere)
	install_btn = Button.new()
	install_btn.text = "INSTALL"
	_style_menu_button(install_btn, false)
	install_btn.visible = false
	install_btn.pressed.connect(_on_install_pressed)
	vb.add_child(install_btn)

	menu_foot_lbl = Label.new()
	menu_foot_lbl.text = "100 LEVELS  ·  BUILD dev"
	menu_foot_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_menu_text(menu_foot_lbl, COL_TEXT_DIM)
	vb.add_child(menu_foot_lbl)


func _build_ingame_menu() -> void:
	ingame_layer = Control.new()
	ingame_layer.anchor_right = 1.0
	ingame_layer.anchor_bottom = 1.0
	ingame_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	ingame_layer.visible = false
	add_child(ingame_layer)

	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.08, 0.10, 0.82)
	dim.anchor_right = 1.0
	dim.anchor_bottom = 1.0
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	ingame_layer.add_child(dim)

	var center := CenterContainer.new()
	center.anchor_right = 1.0
	center.anchor_bottom = 1.0
	ingame_layer.add_child(center)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _menu_panel_sb())
	panel.custom_minimum_size = Vector2(500, 0)
	center.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	panel.add_child(vb)

	ig_title_lbl = Label.new()
	ig_title_lbl.text = "PAUSED"
	ig_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_menu_title(ig_title_lbl)
	vb.add_child(ig_title_lbl)

	var sp := Control.new()
	sp.custom_minimum_size = Vector2(0, 4)
	vb.add_child(sp)

	ig_resume_btn = Button.new()
	ig_resume_btn.text = "RESUME"
	_style_menu_button(ig_resume_btn, true)
	ig_resume_btn.pressed.connect(_on_resume_pressed)
	vb.add_child(ig_resume_btn)

	ig_restart_btn = Button.new()
	ig_restart_btn.text = "RESTART"
	_style_menu_button(ig_restart_btn, false)
	ig_restart_btn.pressed.connect(_on_ingame_restart_pressed)
	vb.add_child(ig_restart_btn)

	ig_menu_btn = Button.new()
	ig_menu_btn.text = "MAIN MENU"
	_style_menu_button(ig_menu_btn, false)
	ig_menu_btn.pressed.connect(_on_ingame_main_menu_pressed)
	vb.add_child(ig_menu_btn)

	ig_settings_btn = Button.new()
	ig_settings_btn.text = "SETTINGS"
	_style_menu_button(ig_settings_btn, false)
	ig_settings_btn.pressed.connect(_open_settings)
	vb.add_child(ig_settings_btn)


func _build_complete_overlay() -> void:
	complete_layer = preload("res://src/ui/complete_overlay.gd").new()
	add_child(complete_layer)
	complete_layer.confirmed.connect(_on_complete_confirmed)
	complete_layer.card_done.connect(_on_card_done)


# ------------------------------------------------------------------ audio

func _load_music(path: String) -> AudioStream:
	if not ResourceLoader.exists(path):
		return null
	var st = load(path)
	if st is AudioStreamOggVorbis:
		st.loop = true
	return st


func _build_audio() -> void:
	_music_menu = _load_music("res://assets/audio/music_menu.ogg")
	_music_game = _load_music("res://assets/audio/music_game.ogg")
	_music_complete = _load_music("res://assets/audio/music_complete.ogg")
	if _music_game != null or _music_menu != null or _music_complete != null:
		_music = AudioStreamPlayer.new()
		_music.stream = _music_game if _music_game != null else _music_menu
		_music.volume_db = -80.0
		add_child(_music)
	for k in SFX_FILES.keys():
		var path: String = SFX_FILES[k]
		if ResourceLoader.exists(path):
			_sfx_streams[k] = load(path)
	# small round-robin pool so several effects can overlap (bucket + op + UI at once)
	for i in 8:
		var pl := AudioStreamPlayer.new()
		add_child(pl)
		_sfx_players.append(pl)


func _music_db() -> float:
	if not music_on or music_vol <= 0.001:
		return -80.0
	return lerpf(MUSIC_DB_MIN, MUSIC_DB_MAX, music_vol)


func _apply_audio_settings() -> void:
	if _music != null:
		_music.volume_db = _music_db()


func _load_settings() -> void:
	var s: Dictionary = Sim.load_settings()
	music_on = bool(s.get("music_on", true))
	sfx_on = bool(s.get("sfx_on", true))
	music_vol = clampf(float(s.get("music_vol", 0.7)), 0.0, 1.0)
	sfx_vol = clampf(float(s.get("sfx_vol", 0.8)), 0.0, 1.0)
	_settings_dirty = false
	_apply_audio_settings()
	_refresh_settings_ui()


func _save_settings() -> void:
	Sim.save_settings({"music_on": music_on, "sfx_on": sfx_on, "music_vol": music_vol, "sfx_vol": sfx_vol})
	_settings_dirty = false


## Play a sound effect (skipped while SFX are off / at 0 volume). db = base tweak, pitch +- vary.
func _sfx(name: String, db: float = 0.0, pitch: float = 1.0, vary: float = 0.0) -> void:
	if not sfx_on or sfx_vol <= 0.001 or _sfx_players.is_empty():
		return
	var st = _sfx_streams.get(name, null)
	if st == null:
		return
	_sfx_idx = (_sfx_idx + 1) % _sfx_players.size()
	var pl: AudioStreamPlayer = _sfx_players[_sfx_idx]
	pl.stream = st
	pl.volume_db = db + float(SFX_GAIN.get(name, 0.0)) + lerpf(SFX_TRIM_MIN, 0.0, sfx_vol)
	pl.pitch_scale = maxf(0.2, pitch + (randf_range(-vary, vary) if vary > 0.0 else 0.0))
	pl.play()


## First real tap / click / key. Desktop starts the music immediately on the main menu; browsers
## may hold the first play() until a user gesture, so this retries the current theme if needed.
func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton or event is InputEventScreenTouch or event is InputEventKey:
		if _music != null and music_on and music_vol > 0.001 and not _music.playing:
			_ensure_music()


## Start / switch the melodic arcade-synth loop: 3 original pieces — main menu, in-game,
## level complete. Music is ON by default and starts as soon as the main menu appears.
func _ensure_music() -> void:
	if _music == null:
		return
	var st: AudioStream = null
	if _music_mode == "menu":
		st = _music_menu
	elif _music_mode == "complete":
		st = _music_complete
	else:
		st = _music_game
	if st == null:
		st = _music_game if _music_game != null else (_music_menu if _music_menu != null else _music_complete)
	if st != null and _music.stream != st:
		_music.stream = st
	_music.volume_db = _music_db()
	if music_on and music_vol > 0.001 and not _music.playing:
		_music.play()


# ------------------------------------------------------------------ SETTINGS sheet (main menu + in-game menu)

func _build_settings() -> void:
	settings_layer = Control.new()
	settings_layer.anchor_right = 1.0
	settings_layer.anchor_bottom = 1.0
	settings_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	settings_layer.visible = false
	add_child(settings_layer)

	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.08, 0.10, 0.88)
	dim.anchor_right = 1.0
	dim.anchor_bottom = 1.0
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	settings_layer.add_child(dim)

	var center := CenterContainer.new()
	center.anchor_right = 1.0
	center.anchor_bottom = 1.0
	settings_layer.add_child(center)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _menu_panel_sb())
	panel.custom_minimum_size = Vector2(540, 0)
	center.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	panel.add_child(vb)

	var title := Label.new()
	title.text = "SETTINGS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_menu_title(title)
	vb.add_child(title)

	set_music_toggle = Button.new()
	set_music_toggle.text = "MUSIC ON"
	set_music_toggle.pressed.connect(_on_music_toggle)
	vb.add_child(set_music_toggle)

	var mrow := HBoxContainer.new()
	var msp := Control.new()
	msp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mrow.add_child(msp)
	set_music_val_lbl = Label.new()
	set_music_val_lbl.text = "70%"
	_style_menu_text(set_music_val_lbl, COL_TEXT_DIM)
	mrow.add_child(set_music_val_lbl)
	vb.add_child(mrow)

	var slider_script = preload("res://src/ui/sound_slider.gd")
	set_music_slider = slider_script.new()
	set_music_slider.fill_color = Color("#ffd23f")
	set_music_slider.value_changed.connect(_on_music_vol_changed)
	vb.add_child(set_music_slider)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 6)
	vb.add_child(gap)

	set_sfx_toggle = Button.new()
	set_sfx_toggle.text = "SFX ON"
	set_sfx_toggle.pressed.connect(_on_sfx_toggle)
	vb.add_child(set_sfx_toggle)

	var srow := HBoxContainer.new()
	var ssp := Control.new()
	ssp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	srow.add_child(ssp)
	set_sfx_val_lbl = Label.new()
	set_sfx_val_lbl.text = "80%"
	_style_menu_text(set_sfx_val_lbl, COL_TEXT_DIM)
	srow.add_child(set_sfx_val_lbl)
	vb.add_child(srow)

	set_sfx_slider = slider_script.new()
	set_sfx_slider.fill_color = Color("#6fd3c7")
	set_sfx_slider.value_changed.connect(_on_sfx_vol_changed)
	vb.add_child(set_sfx_slider)

	var gap2 := Control.new()
	gap2.custom_minimum_size = Vector2(0, 6)
	vb.add_child(gap2)

	# diagnostic log access (web only): opens the on-device log panel (scrollable text + COPY LOG)
	_copy_log_btn = Button.new()
	_copy_log_btn.text = "VIEW LOG"
	_style_menu_button(_copy_log_btn, false)
	_copy_log_btn.visible = OS.has_feature("web")
	_copy_log_btn.pressed.connect(_on_copy_log_pressed)
	vb.add_child(_copy_log_btn)

	var back := Button.new()
	back.text = "BACK"
	_style_menu_button(back, false)
	back.pressed.connect(_close_settings)
	vb.add_child(back)

	# which web build is this? (stamped by publish.ps1; "dev" on desktop / local test runs)
	_settings_build_lbl = Label.new()
	_settings_build_lbl.text = "BUILD " + _build_tag
	_settings_build_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_menu_text(_settings_build_lbl, COL_TEXT_DIM)
	vb.add_child(_settings_build_lbl)


func _refresh_settings_ui(update_sliders: bool = true) -> void:
	if set_music_toggle == null:
		return
	set_music_toggle.text = "MUSIC ON" if music_on else "MUSIC OFF"
	_style_menu_button(set_music_toggle, music_on)
	set_sfx_toggle.text = "SFX ON" if sfx_on else "SFX OFF"
	_style_menu_button(set_sfx_toggle, sfx_on)
	set_music_val_lbl.text = "%d%%" % int(round(music_vol * 100.0))
	set_sfx_val_lbl.text = "%d%%" % int(round(sfx_vol * 100.0))
	if update_sliders:
		set_music_slider.set_value_silent(music_vol)
		set_music_slider.set_dimmed(not music_on)
		set_sfx_slider.set_value_silent(sfx_vol)
		set_sfx_slider.set_dimmed(not sfx_on)


func _open_settings() -> void:
	_sfx("open", -8)
	_log("open_settings from=%s build=%s" % [("menu" if menu_layer.visible else "game"), _build_tag])
	_refresh_settings_ui()
	if _settings_build_lbl != null:
		_settings_build_lbl.text = "BUILD " + _build_tag
	settings_layer.visible = true


func _close_settings() -> void:
	if _settings_dirty:
		_save_settings()
	settings_layer.visible = false
	_sfx("back", -8)
	_log("close_settings")


func _on_music_toggle() -> void:
	music_on = not music_on
	_apply_audio_settings()
	if music_on:
		_ensure_music()
	_refresh_settings_ui()
	_save_settings()
	if music_on:
		_sfx("click", -6)


func _on_sfx_toggle() -> void:
	sfx_on = not sfx_on
	_refresh_settings_ui()
	_save_settings()
	if sfx_on:
		_sfx("click", -6)


func _on_music_vol_changed(v: float) -> void:
	music_vol = clampf(v, 0.0, 1.0)
	_apply_audio_settings()
	if music_on and music_vol > 0.001:
		_ensure_music()
	_settings_dirty = true
	_refresh_settings_ui(false)


func _on_sfx_vol_changed(v: float) -> void:
	sfx_vol = clampf(v, 0.0, 1.0)
	_settings_dirty = true
	_refresh_settings_ui(false)
	var now: int = Time.get_ticks_msec()
	if now - _last_vol_sfx_ms > 110:
		_last_vol_sfx_ms = now
		_sfx("click", -5)


# ------------------------------------------------------------------ diagnostics log (web only)

## Append a line to the on-device diagnostic log (localStorage ring buffer, survives crashes).
func _log(msg: String) -> void:
	if not OS.has_feature("web"):
		return
	_js_eval("window.nwLog && (window.nwLog('game', %s), 1)" % JSON.stringify(msg))


func _screen_name() -> String:
	var s: String = "game"
	if menu_layer.visible:
		s = "menu"
	elif complete_layer.visible:
		s = "complete"
	if ingame_layer.visible:
		s += "+paused"
	if settings_layer.visible:
		s += "+settings"
	if install_layer.visible:
		s += "+install"
	return s


func _status_line() -> String:
	var d: int = -1
	var nitems: int = 0
	var nmach: int = 0
	if Sim.root != null and Sim.path.size() > 0:
		var f: FactoryFloor = Sim.active_floor()
		d = f.depth
		nmach = f.machines.size()
		for c in f.cells:
			if c.item != null:
				nitems += 1
	var nparts: int = 0
	var vcell: float = 0.0
	if view != null:
		var pp = view.get("_parts")
		if pp != null:
			nparts = pp.size()
		var vc = view.get("cell_px")
		if vc != null:
			vcell = float(vc)
	var draws: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var prims: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	var res_count: int = int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT))
	var bufmem: float = Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / 1048576.0
	var vidmem: float = Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0
	return "hb screen=%s level=%d depth=%d path=%d tick=%d win=%s speed=%d fps=%d parts=%d cell=%.1f items=%d mach=%d | %s res=%d draws=%d prims=%d bufmem=%.1fMB vidmem=%.1fMB" % [_screen_name(), Sim.level, d, Sim.path.size(), Sim.tick_count, str(Sim.win), Sim.speed, Engine.get_frames_per_second(), nparts, vcell, nitems, nmach, _mem_tag(), res_count, draws, prims, bufmem, vidmem]


## Compact memory snapshot for event log lines (so a crash right after an event still has numbers).
func _mem_tag() -> String:
	var mem: String = str(_js_eval("(window.nwMem && window.nwMem()) || 'wasm=n/a'"))
	var nodes: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var objs: int = int(Performance.get_monitor(Performance.OBJECT_COUNT))
	var texmem: float = Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0
	return "%s nodes=%d orphan=%d objs=%d texmem=%.1fMB" % [mem, nodes, orphans, objs, texmem]


func _on_copy_log_pressed() -> void:
	_sfx("click", -6)
	_log("open_log_panel")
	if not OS.has_feature("web"):
		return
	# opens an HTML overlay (above the canvas) showing the persistent log with a COPY LOG button;
	# the copy runs inside a real DOM click so iOS Safari / standalone web apps allow it
	_js_eval("window.nwShowLogPanel && (window.nwShowLogPanel(), 1)")


# ------------------------------------------------------------------ PWA install (web only)

func _js_eval(expr: String):
	if not OS.has_feature("web"):
		return null
	if not Engine.has_singleton("JavaScriptBridge"):
		return null
	return Engine.get_singleton("JavaScriptBridge").eval(expr)


## Simple instructions sheet for browsers that cannot show a native install prompt (iOS Safari).
func _build_install_info() -> void:
	install_layer = Control.new()
	install_layer.anchor_right = 1.0
	install_layer.anchor_bottom = 1.0
	install_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	install_layer.visible = false
	add_child(install_layer)

	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.08, 0.10, 0.86)
	dim.anchor_right = 1.0
	dim.anchor_bottom = 1.0
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	install_layer.add_child(dim)

	var center := CenterContainer.new()
	center.anchor_right = 1.0
	center.anchor_bottom = 1.0
	install_layer.add_child(center)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _menu_panel_sb())
	panel.custom_minimum_size = Vector2(500, 0)
	center.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	panel.add_child(vb)

	var title := Label.new()
	title.text = "INSTALL"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_menu_title(title)
	vb.add_child(title)

	var sub := Label.new()
	sub.text = "Play fullscreen from your home screen."
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_menu_text(sub, COL_TEXT)
	vb.add_child(sub)

	for step in ["1   Tap Share", "2   Add to Home Screen", "3   Tap Add"]:
		var l := Label.new()
		l.text = step
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_style_menu_text(l, COL_TEXT_DIM)
		vb.add_child(l)

	var sp := Control.new()
	sp.custom_minimum_size = Vector2(0, 6)
	vb.add_child(sp)

	var ok_btn := Button.new()
	ok_btn.text = "GOT IT"
	_style_menu_button(ok_btn, true)
	ok_btn.pressed.connect(_close_install_info)
	vb.add_child(ok_btn)


## Show / hide the main-menu INSTALL button depending on browser installability & standalone mode.
func _update_install_button() -> void:
	if install_btn == null:
		return
	if not OS.has_feature("web"):
		install_btn.visible = false
		return
	var standalone: bool = bool(_js_eval("!!(window.nwIsStandalone && window.nwIsStandalone())"))
	var can_native: bool = bool(_js_eval("!!(window.nwCanInstall && window.nwCanInstall())"))
	var is_ios: bool = bool(_js_eval("!!(window.nwIsIOS && window.nwIsIOS())"))
	var show: bool = (not standalone) and (can_native or is_ios)
	install_btn.visible = show
	if show:
		install_btn.text = "INSTALL" if can_native else "ADD TO HOME"


func _on_install_pressed() -> void:
	_sfx("click", -6)
	if OS.has_feature("web"):
		var can_native: bool = bool(_js_eval("!!(window.nwCanInstall && window.nwCanInstall())"))
		_log("install_click can_native=%s ios=%s" % [str(can_native), str(_js_eval("!!(window.nwIsIOS && window.nwIsIOS())"))])
		if can_native:
			# opens the browser's native "Install app" dialog (allowed inside this tap)
			_js_eval("(window.nwInstall && window.nwInstall()) ? 'ok' : 'none'")
			_update_install_button()
			return
	_open_install_info()


func _open_install_info() -> void:
	_sfx("open", -8)
	install_layer.visible = true


func _close_install_info() -> void:
	_sfx("back", -8)
	install_layer.visible = false


func _on_card_done(index: int) -> void:
	_sfx("pop", -7.0 + float(index) * 0.8, 1.0 + 0.07 * float(index))


## Sim fx events → light sound effects (only for the floor on screen; pool/pin ticks stay silent).
## Rate-limited to ~11 play() calls/s: a busy factory at 4× speed would otherwise fire dozens of
## barely-audible op/dup blips every second, which is needless audio load on phones.
func _on_sim_fx_audio(f: FactoryFloor, ev: Dictionary) -> void:
	if f == null or Sim.active_floor() != f:
		return
	var now_ms: int = Time.get_ticks_msec()
	if now_ms - _fx_sfx_ms < 90:
		return
	_fx_sfx_ms = now_ms
	match String(ev.get("k", "")):
		"bucket":
			_sfx("coin", -13.0, 1.0, 0.06)
		"op":
			_sfx("op_fire", -19.0, 1.0, 0.14)
		"dup":
			_sfx("dup", -19.0, 1.0, 0.1)


# ------------------------------------------------------------------ menu design system helpers

func _menu_panel_sb() -> StyleBoxFlat:
	var psb := _mk_sb(COL_PANEL, 28)
	psb.border_color = COL_PANEL_BORDER
	psb.set_border_width_all(3)
	psb.shadow_color = Color(0.01, 0.05, 0.07, 0.5)
	psb.shadow_offset = Vector2(0, 8)
	psb.content_margin_left = 24
	psb.content_margin_right = 24
	psb.content_margin_top = 20
	psb.content_margin_bottom = 20
	return psb


func _style_menu_title(l: Label) -> void:
	l.add_theme_font_size_override("font_size", MENU_TITLE_FONT)
	l.add_theme_color_override("font_color", COL_BTN_ACTIVE)
	l.add_theme_color_override("font_shadow_color", Color("#092028"))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 3)


func _style_menu_text(l: Label, col: Color) -> void:
	l.add_theme_font_size_override("font_size", MENU_FONT)
	l.add_theme_color_override("font_color", col)


## primary = gold action button, secondary = teal button. Same height, radius and font everywhere.
func _style_menu_button(b: Button, primary: bool) -> void:
	b.custom_minimum_size = Vector2(0, MENU_BTN_H)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.focus_mode = Control.FOCUS_NONE
	_style_game_button(b, MENU_FONT, COL_BTN_ACTIVE if primary else COL_SECONDARY, COL_ACTIVE_TEXT if primary else COL_TEXT, 18)


# ------------------------------------------------------------------ styling helpers

func _mk_sb(bg: Color, radius: int = 12) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	return sb


func _style_button(b: Button, font_size: int = 20, bg: Color = COL_BTN, fg: Color = COL_TEXT) -> void:
	b.add_theme_font_size_override("font_size", font_size)
	b.add_theme_color_override("font_color", fg)
	b.add_theme_color_override("font_hover_color", fg)
	b.add_theme_color_override("font_pressed_color", fg)
	b.add_theme_color_override("font_focus_color", fg)
	b.add_theme_color_override("font_disabled_color", Color("#5f7f86"))
	b.add_theme_stylebox_override("normal", _mk_sb(bg))
	b.add_theme_stylebox_override("hover", _mk_sb(bg.lightened(0.08)))
	b.add_theme_stylebox_override("pressed", _mk_sb(bg.lightened(0.16)))
	b.add_theme_stylebox_override("disabled", _mk_sb(Color("#14323c")))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.set_meta("base_bg", bg)
	b.set_meta("base_fg", fg)


## Chunky game-style button: dark outline, drop shadow, deeper "pressed" look.
func _style_game_button(b: Button, font_size: int, bg: Color, fg: Color, radius: int = 16) -> void:
	b.add_theme_font_size_override("font_size", font_size)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(c, fg)
	b.add_theme_color_override("font_disabled_color", Color(fg, 0.45))
	for st in ["normal", "hover", "pressed", "disabled"]:
		var sb := _mk_sb(bg, radius)
		sb.border_color = COL_DARK_BORDER
		sb.set_border_width_all(3)
		sb.shadow_color = Color(0.02, 0.07, 0.09, 0.42)
		sb.shadow_offset = Vector2(0.0, 5.0)
		if st == "hover":
			sb.bg_color = bg.lightened(0.09)
		elif st == "pressed":
			sb.bg_color = bg.darkened(0.06)
			sb.shadow_offset = Vector2(0.0, 2.0)
		elif st == "disabled":
			sb.bg_color = bg.darkened(0.35)
			sb.shadow_offset = Vector2(0.0, 2.0)
		b.add_theme_stylebox_override(st, sb)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.set_meta("base_bg", bg)
	b.set_meta("base_fg", fg)


func _set_btn_active(b: Button, active: bool) -> void:
	if b.has_meta("icon_button"):
		# toolbar buttons draw their own game-style face/icon (src/ui/tool_icon.gd)
		for c in b.get_children():
			if c.has_method("set_active"):
				c.set_active(active)
		return
	var base: Color = b.get_meta("base_bg")
	var base_fg: Color = b.get_meta("base_fg")
	var bg := COL_BTN_ACTIVE if active else base
	var fg := COL_ACTIVE_TEXT if active else base_fg
	b.add_theme_stylebox_override("normal", _mk_sb(bg))
	b.add_theme_stylebox_override("hover", _mk_sb(bg.lightened(0.08)))
	b.add_theme_stylebox_override("pressed", _mk_sb(bg.lightened(0.16)))
	b.add_theme_color_override("font_color", fg)
	b.add_theme_color_override("font_hover_color", fg)
	b.add_theme_color_override("font_pressed_color", fg)


# ------------------------------------------------------------------ hints

func _op_display(sym: String) -> String:
	# NOTE: keep glyphs inside Latin-1 (× ÷ ·). Arrows like → or − (U+2212) are not in the
	# built-in font and render as tofu boxes in the web export (no OS font fallback there).
	match sym:
		"*":
			return "×"
		"/":
			return "÷"
	return sym


func _hint_for_tool() -> String:
	var f: FactoryFloor = Sim.active_floor()
	match tool:
		"belt":
			if f.depth == 0:
				return "DRAG from the pool to lay belt · drag a belt to branch · tap a machine to enter · drag a machine to move it"
			return "DRAG from a pin to lay belt · drag a belt to branch · tap/drag a machine to enter or move it"
		"erase":
			return "TAP or DRAG across tiles to erase them · machines are erased whole"
		"d1":
			return "TAP an empty tile to place the duplicator d1  (1 in -> 2 out, both at full pace)"
		"machine":
			return "pick a machine frame"
	if tool.begins_with("op_"):
		var osym := tool.substr(3)
		if osym == "+" or osym == "*":
			return "TAP an empty tile to place  %s  ·  needs 1 block from EVERY connected input belt (2-4)  ·  1 output" % _op_display(osym)
		if osym == "/":
			return "TAP to place %s · exactly 2 connected input belts · bigger / smaller, rounded down (23 / 2 = 11) · 1 output" % _op_display(osym)
		return "TAP an empty tile to place  %s  ·  exactly 2 connected input belts  ·  1 output" % _op_display(osym)
	if tool.begins_with("machine:"):
		var kind := tool.substr(8)
		var counts := MachineData.counts_for(kind)
		var h: int = maxi(maxi(counts.x, counts.y), 2)
		return "TAP the floor to place %s  (%d in -> %d out)  ·  footprint 3 × %d tiles" % [kind, counts.x, counts.y, h]
	return ""


func _flash(text: String, ms: int = 2800) -> void:
	_log("flash: " + text)
	_flash_until = Time.get_ticks_msec() + ms
	hint_lbl.text = text
	hint_lbl.add_theme_color_override("font_color", COL_WARN)


func _hint(text: String) -> void:
	hint_lbl.text = text
	hint_lbl.add_theme_color_override("font_color", COL_TEXT_DIM)


func _refresh_hint() -> void:
	_flash_until = 0
	_hint(_hint_for_tool())


# ------------------------------------------------------------------ tool selection

func _set_tool(id: String) -> void:
	tool = id
	_update_toolbar_highlight()
	_refresh_hint()


func _update_toolbar_highlight() -> void:
	for b in tool_buttons:
		var tid: String = b.get_meta("tool_id")
		var active: bool = (tid == tool) or (tid == "machine" and tool.begins_with("machine:"))
		_set_btn_active(b, active)


func _on_tool_pressed(id: String) -> void:
	_log("tool %s" % id)
	if id == "machine":
		_open_palette()
	else:
		_sfx("click", -8)
		_set_tool(id)


func _open_palette() -> void:
	_sfx("open", -8)
	_log("open_palette depth=%d" % Sim.active_floor().depth)
	palette_layer.visible = true


func _close_palette() -> void:
	palette_layer.visible = false


func _on_palette_cancel() -> void:
	_sfx("back", -8)
	_close_palette()


func _on_palette_pick(kind: String) -> void:
	_sfx("click", -7)
	_log("palette_pick %s" % kind)
	_close_palette()
	_set_tool("machine:" + kind)


# ------------------------------------------------------------------ level flow / menus

func _refresh_menu() -> void:
	_update_install_button()
	if _saved_level > 1:
		continue_btn.text = "CONTINUE · LV %d" % _saved_level
	else:
		continue_btn.text = "PLAY"
	restart_btn.disabled = (_saved_level <= 1)
	menu_foot_lbl.text = _menu_footer_text()


func _menu_footer_text() -> String:
	if _cleared_all:
		return "ALL CLEAR!  ·  BUILD " + _build_tag
	return "100 LEVELS  ·  BUILD " + _build_tag


func show_main_menu() -> void:
	_win_pending = false
	_log("show_main_menu level=%d | %s" % [Sim.level, _mem_tag()])
	_music_mode = "menu"
	_ensure_music()            # menu theme ON by default as soon as the main menu is shown
	menu_layer.visible = true
	ingame_layer.visible = false
	complete_layer.visible = false
	settings_layer.visible = false
	install_layer.visible = false
	_close_palette()
	Sim.paused = true
	if view != null:
		view.set_process(false)
	_refresh_menu()


func _on_continue_pressed() -> void:
	_sfx("click", -6)
	# CONTINUE resumes the level exactly as it was left (belts, machines, interiors, progress);
	# only RESTART rebuilds / cleans a level.
	if Sim.root != null and Sim.level == _saved_level and not Sim.win and not _cleared_all:
		_resume_session_level()
	else:
		start_level(_saved_level)


## Come back from the main menu to the level that is still in memory — nothing is rebuilt.
func _resume_session_level() -> void:
	_log("resume_session level=%d" % Sim.level)
	_win_pending = false
	menu_layer.visible = false
	ingame_layer.visible = false
	complete_layer.visible = false
	settings_layer.visible = false
	install_layer.visible = false
	_close_palette()
	_music_mode = "game"
	_ensure_music()
	Sim.paused = false
	if view != null:
		view.cancel_drag()
		view.set_process(true)
	up_btn.visible = Sim.path.size() > 1
	speed_btn.text = "%d×" % Sim.speed
	_refresh_title()
	_rebuild_toolbar()
	_refresh_hint()


func _on_restart_game_pressed() -> void:
	_sfx("click", -6)
	_cleared_all = false
	start_level(1)


func start_level(n: int) -> void:
	n = clampi(n, 1, Levels.TOTAL)
	_log("start_level level=%d" % n)
	_music_mode = "game"
	_ensure_music()
	_cleared_all = false
	_win_pending = false
	menu_layer.visible = false
	ingame_layer.visible = false
	complete_layer.visible = false
	settings_layer.visible = false
	install_layer.visible = false
	_close_palette()
	if view != null:
		view.set_process(true)
	Sim.build_level(n)
	Sim.paused = false
	speed_btn.text = "1×"
	Sim.save_progress(n)
	_saved_level = n
	_flash(_goal_text(n), 4200)
	_log("level_ready level=%d | %s" % [n, _mem_tag()])


func _goal_text(n: int) -> String:
	var def: Dictionary = Levels.get_level(n)
	var parts: Array = []
	for b in def.get("buckets", []):
		parts.append("%d x %d" % [int(b["target"]), int(b["need"])])
	var head: String = "LEVEL %d" % n
	var title: String = String(def.get("title", ""))
	if title != "":
		head += " · " + title
	return "%s  —  IN %d  ·  GOAL: collect %s" % [head, int(def.get("input", 4)), ", ".join(parts)]


func _on_pause_pressed() -> void:
	if _win_pending:
		return
	_open_ingame_menu()


func _open_ingame_menu() -> void:
	if complete_layer.visible or menu_layer.visible:
		return
	_log("open_ingame_menu level=%d depth=%d | %s" % [Sim.level, Sim.active_floor().depth, _mem_tag()])
	_close_palette()
	_sfx("open", -8)
	if view != null:
		view.cancel_drag()
		view.set_process(false)
	Sim.paused = true
	settings_layer.visible = false
	ingame_layer.visible = true


func _on_resume_pressed() -> void:
	_sfx("click", -7)
	ingame_layer.visible = false
	Sim.paused = false
	if view != null:
		view.set_process(true)


func _on_ingame_restart_pressed() -> void:
	_sfx("click", -7)
	ingame_layer.visible = false
	start_level(Sim.level)


func _on_ingame_main_menu_pressed() -> void:
	_sfx("back", -7)
	ingame_layer.visible = false
	show_main_menu()


func _show_complete() -> void:
	_log("show_complete level=%d | %s" % [Sim.level, _mem_tag()])
	var buckets: Array = []
	for c in Sim.root.cells:
		if c.type == GridCell.T.BUCKET:
			buckets.append({"target": c.target, "need": c.need, "color": c.color_name})
	if view != null:
		view.set_process(false)
	# switch to the level-complete piece while the results screen is up
	_music_mode = "complete"
	_ensure_music()
	complete_layer.show_level(Sim.level, String(Sim.current_def.get("title", "")), buckets, Sim.level >= Levels.TOTAL)


func _on_complete_confirmed() -> void:
	_sfx("click", -5)
	_log("complete_ok level=%d" % Sim.level)
	if Sim.level >= Levels.TOTAL:
		# all 100 cleared: back to a fresh menu (PLAY level 1)
		Sim.save_progress(1)
		_saved_level = 1
		show_main_menu()
		_cleared_all = true
		menu_foot_lbl.text = _menu_footer_text()
	else:
		start_level(Sim.level + 1)


# ------------------------------------------------------------------ editing actions

func handle_tap(c: Vector2i) -> void:
	var f: FactoryFloor = Sim.active_floor()
	if not f.in_bounds(c):
		return
	if tool == "erase":
		var em: MachineData = _machine_erased_at(f, c)
		if Sim.erase(c):
			_log("erase cell=%d,%d machine=%s" % [c.x, c.y, str(em != null)])
			if em != null:
				view.fx_machine_erased(em)
				_sfx("poof", -1.0, 1.0, 0.05)
				_sfx("poof_low", -5.0, 1.0, 0.04)
				_sfx("poof_debris", -8.0, 1.0, 0.06)
			else:
				view.fx_erase_cell(c)
				_sfx("erase", -11.0, 1.0, 0.12)
		else:
			_flash("nothing to erase there")
			_sfx("error", -9)
		return
	if tool == "d1":
		if Sim.place_dup(c):
			_log("place d1 cell=%d,%d" % [c.x, c.y])
			view.fx_puff_cell(c, Color("#ffb38a"))
			_sfx("pop", -7.0, 1.0, 0.08)
		else:
			_flash("can't place d1 there — needs an empty tile")
			_sfx("error", -9)
		return
	if tool.begins_with("op_"):
		var sym := tool.substr(3)
		if f.depth < 1:
			_flash("operators live inside machines — tap a machine to go inside")
			_sfx("error", -9)
		elif Sim.place_op(c, sym):
			_log("place op %s cell=%d,%d" % [sym, c.x, c.y])
			view.fx_puff_cell(c, Color("#ffe07a"))
			_sfx("pop", -7.0, 1.0, 0.08)
		else:
			_flash("can't place the operator there — needs an empty tile")
			_sfx("error", -9)
		return
	if tool.begins_with("machine:"):
		var kind := tool.substr(8)
		if Sim.place_machine(c, kind):
			_log("place machine %s cell=%d,%d total=%d" % [kind, c.x, c.y, f.machines.size()])
			var fm: MachineData = f.machines.back()
			view.fx_machine_placed(fm)
			_sfx("machine_place", -3.0, 1.0, 0.04)
			_set_tool("belt")
		else:
			var counts := MachineData.counts_for(kind)
			var h: int = maxi(maxi(counts.x, counts.y), 2)
			_flash("doesn't fit there — %s needs 3 × %d empty tiles around the tapped cell" % [kind, h])
			_sfx("error", -9)
		return


## Machine that erasing cell c would remove (body or pin of a machine placed on floor f),
## or null for ordinary tiles / this floor's own fixed pin tiles.
func _machine_erased_at(f: FactoryFloor, c: Vector2i) -> MachineData:
	if f == null or not f.in_bounds(c):
		return null
	var cc := f.cell(c)
	if cc.machine == null or cc.machine.parent_floor != f or cc.machine == f.parent_machine:
		return null
	return cc.machine


## Called by the view while drag-erasing: silent (no "nothing to erase" flash spam).
func erase_drag_cell(c: Vector2i) -> void:
	var em: MachineData = _machine_erased_at(Sim.active_floor(), c)
	if Sim.erase(c):
		if em != null:
			view.fx_machine_erased(em)
			_sfx("poof", -1.0, 1.0, 0.05)
			_sfx("poof_low", -5.0, 1.0, 0.04)
			_sfx("poof_debris", -8.0, 1.0, 0.06)
		else:
			view.fx_erase_cell(c)
			var now: int = Time.get_ticks_msec()
			if now - _last_erase_sfx_ms > 70:
				_last_erase_sfx_ms = now
				_sfx("erase", -12.0, 1.0, 0.12)


func handle_belt_tap(c: Vector2i) -> void:
	var f: FactoryFloor = Sim.active_floor()
	if not f.in_bounds(c):
		return
	var cc := f.cell(c)
	if cc.machine != null and cc.machine.parent_floor == f and cc.machine.floor != null:
		Sim.enter_machine(cc.machine)


func handle_path(pth: Array) -> void:
	if Sim.lay_path(pth):
		_log("belt_path n=%d from=%d,%d depth=%d" % [pth.size(), pth[0].x, pth[0].y, Sim.active_floor().depth])
		view.fx_belt_laid(pth)
		_sfx("belt", -9.0, 1.0, 0.12)
	else:
		_flash("nothing to build along that path")
		_sfx("error", -9)


## Called by the view when a dragged machine is released at new_tl (its new top-left corner).
## Valid drop: belts under the new footprint are wiped by Sim.move_machine, dust/particles play.
func handle_machine_drop(m: MachineData, new_tl: Vector2i) -> bool:
	if m == null or new_tl == m.top_left:
		return false
	var f: FactoryFloor = Sim.active_floor()
	if not Sim.can_move_machine(m, new_tl):
		_flash("can't move there — only belts can be under a machine (pools, buckets, pins and machines stay)")
		_sfx("error", -9)
		return false
	var old_tl: Vector2i = m.top_left
	var wiped: Array = []
	for yy in m.size.y:
		for xx in 3:
			var p: Vector2i = new_tl + Vector2i(xx, yy)
			var pc := f.cell(p)
			if pc.machine != m and pc.type == GridCell.T.BELT:
				wiped.append(p)
	_log("move_machine %s %d,%d -> %d,%d" % [m.kind, old_tl.x, old_tl.y, new_tl.x, new_tl.y])
	Sim.move_machine(m, new_tl)
	view.fx_machine_dropped(m, old_tl, wiped)
	_sfx("machine_drop", -3.0, 1.0, 0.05)
	return true


# ------------------------------------------------------------------ top bar buttons

func _on_up_pressed() -> void:
	_sfx("click", -8)
	Sim.go_up()


func _on_speed_pressed() -> void:
	_sfx("switch", -8, 1.0, 0.04)
	var speeds := [1, 2, 4]
	var i := speeds.find(Sim.speed)
	Sim.speed = speeds[(i + 1) % speeds.size()]
	_log("speed %d" % Sim.speed)
	speed_btn.text = "%d×" % Sim.speed


# ------------------------------------------------------------------ simulation signals

func _on_sim_changed() -> void:
	pass


func _on_floor_changed() -> void:
	if view != null:
		view.cancel_drag()
	_close_palette()
	tool = "belt"
	up_btn.visible = Sim.path.size() > 1
	_refresh_title()
	_rebuild_toolbar()
	_refresh_hint()
	_log("floor_changed path=%d depth=%d title=%s | %s" % [Sim.path.size(), Sim.active_floor().depth, _title_text(), _mem_tag()])


func _on_win() -> void:
	# the last bucket reached its goal: pause the sim, let the confetti pop, then show the overlay
	_log("WIN level=%d tick=%d | %s" % [Sim.level, Sim.tick_count, _mem_tag()])
	_refresh_title()
	Sim.paused = true
	_flash("LEVEL COMPLETE!", 5000)
	_win_pending = true
	_win_delay = 0.65


## Title bar = level number + place breadcrumb: "LV 3 · HOME", "LV 3 · HOME > John",
## nested "LV 3 · HOME > John > Betty".
func _refresh_title() -> void:
	title_lbl.text = _title_text()
	var n: int = title_lbl.text.length()
	# shrink the font for long nested breadcrumbs so the whole path stays readable
	title_lbl.add_theme_font_size_override("font_size", 19 if n <= 24 else (16 if n <= 34 else 13))
	title_lbl.add_theme_color_override("font_color", COL_OK if Sim.win else COL_TEXT)


func _title_text() -> String:
	var crumbs: Array = ["HOME"]
	for i in range(1, Sim.path.size()):
		var fl: FactoryFloor = Sim.path[i]
		crumbs.append(fl.parent_machine.display_name())
	return "LV %d  ·  %s" % [Sim.level, " > ".join(crumbs)]


func _rebuild_toolbar() -> void:
	for c in toolbar.get_children():
		toolbar.remove_child(c)
		c.queue_free()
	tool_buttons.clear()
	var f: FactoryFloor = Sim.active_floor()
	var u: Dictionary = Sim.unlocks
	var defs: Array = [["belt", "BELT"], ["erase", "ERASE"]]
	if f.depth >= 1:
		var ops: Array = u.get("ops", [])
		for pair in [["+", "op_+"], ["-", "op_-"], ["*", "op_*"], ["/", "op_/"]]:
			if ops.has(pair[0]):
				defs.append([pair[1], _op_display(pair[0])])
	if bool(u.get("d1", false)):
		defs.append(["d1", "d1"])
	if (f.depth == 0 and bool(u.get("machine", false))) or (f.depth == 1 and bool(u.get("nest", false))):
		defs.append(["machine", "MACHINE"])
	var icon_script = preload("res://src/ui/tool_icon.gd")
	for d in defs:
		var b := Button.new()
		b.text = ""                                  # icon-only button: the chunky icon is drawn by ToolIcon
		b.tooltip_text = String(d[1])
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.size_flags_vertical = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 60)
		b.focus_mode = Control.FOCUS_NONE
		# transparent Button styleboxes: ToolIcon draws the whole game-style button + icon itself
		for st in ["normal", "hover", "pressed", "disabled", "focus"]:
			b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
		b.set_meta("icon_button", true)
		b.set_meta("tool_id", d[0])
		b.pressed.connect(_on_tool_pressed.bind(d[0]))
		toolbar.add_child(b)
		var ic: Control = icon_script.new()
		ic.kind = String(d[0])
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(ic)
		ic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		b.button_down.connect(ic.set_held.bind(true))
		b.button_up.connect(ic.set_held.bind(false))
		b.mouse_entered.connect(ic.set_hovered.bind(true))
		b.mouse_exited.connect(ic.set_hovered.bind(false))
		tool_buttons.append(b)
	_update_toolbar_highlight()


# ------------------------------------------------------------------ dev helpers: --demo and --shot=path

func _run_cli_shot() -> void:
	if _demo_mode:
		_build_demo()
	await _save_shot(_shot_path)
	if _demo_mode:
		# also capture the inside of the demo machine and the palette sheet
		var base: String = _shot_path.get_basename()
		Sim.enter_machine(Sim.root.machines[0])
		await _save_shot(base + "_inside.png")
		Sim.go_up()
		_open_palette()
		await _save_shot(base + "_palette.png")
	get_tree().quit()


func _save_shot(path: String) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(path)


## Builds a small working factory (pool 4 -> d1 -> m3('-') -> 0s -> bucket 0 WHT) for screenshots/tests.
func _build_demo() -> void:
	Sim.place_dup(Vector2i(8, 3))
	# the single "4" pool at (0,0) feeds d1 along the top row, then down col 8
	Sim.lay_path([Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(3, 0), Vector2i(4, 0), Vector2i(5, 0), Vector2i(6, 0), Vector2i(7, 0), Vector2i(8, 0), Vector2i(8, 1), Vector2i(8, 2), Vector2i(8, 3)])
	# m3 (2 in -> 4 out) sits at top_left (5,6), rows 6-9: in0 (5,6), in1 (5,7)
	# arm A: d1 south output -> row 4/5 -> row 6 -> in0
	Sim.lay_path([Vector2i(8, 4), Vector2i(7, 4), Vector2i(6, 4), Vector2i(5, 4), Vector2i(4, 4), Vector2i(4, 5), Vector2i(4, 6), Vector2i(5, 6)])
	# arm B: d1 west output -> row 3 -> col 3 -> row 7 -> in1
	Sim.lay_path([Vector2i(7, 3), Vector2i(6, 3), Vector2i(5, 3), Vector2i(4, 3), Vector2i(3, 3), Vector2i(3, 4), Vector2i(3, 5), Vector2i(3, 6), Vector2i(3, 7), Vector2i(4, 7), Vector2i(5, 7)])
	Sim.place_machine(Vector2i(6, 6), "m3")
	var m: MachineData = Sim.root.machines[0]
	# inside m3 the pins are centred: in0 (0,7), in1 (0,8) on the left; out0 (9,6) [4 outs: rows 6..9]
	Sim.enter_machine(m)
	Sim.place_op(Vector2i(6, 7), "-")
	Sim.lay_path([Vector2i(0, 7), Vector2i(1, 7), Vector2i(2, 7), Vector2i(3, 7), Vector2i(4, 7), Vector2i(5, 7), Vector2i(6, 7)])
	Sim.lay_path([Vector2i(0, 8), Vector2i(1, 8), Vector2i(2, 8), Vector2i(3, 8), Vector2i(4, 8), Vector2i(5, 8), Vector2i(6, 8), Vector2i(6, 7)])
	Sim.lay_path([Vector2i(6, 7), Vector2i(7, 7), Vector2i(8, 7), Vector2i(8, 6), Vector2i(9, 6)])
	Sim.go_up()
	# out0 -> east, south down col 9, west along row 14, south into bucket 0 (5,15)
	Sim.lay_path([Vector2i(7, 6), Vector2i(8, 6), Vector2i(9, 6), Vector2i(9, 7), Vector2i(9, 8), Vector2i(9, 9), Vector2i(9, 10), Vector2i(9, 11), Vector2i(9, 12), Vector2i(9, 13), Vector2i(9, 14), Vector2i(8, 14), Vector2i(7, 14), Vector2i(6, 14), Vector2i(5, 14), Vector2i(5, 15)])
	Sim.paused = true
	Sim.acc = 0.0
	for i in 48:
		Sim.tick()
	Sim.acc = 0.3
