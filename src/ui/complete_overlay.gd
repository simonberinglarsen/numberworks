extends Control
## LEVEL COMPLETE overlay: dims the game, keeps a gentle confetti rain going, and "collects the
## collected numbers" — one big chunky card per bucket (in its bucket colour) pops in with an
## overshoot, counts up from 0 to the required amount, then gets a check + sparkle ring.
## Waits for the player to tap OK (signal `confirmed`).

signal confirmed
signal card_done(index: int)     # a bucket card finished counting up (for the pop SFX)

const UI_FONT = preload("res://assets/fonts/LilitaOne-Regular.ttf")

const OUTLINE := Color("#23343f")
const COL_PANEL := Color("#17414e")
const COL_PANEL_BORDER := Color("#2e7d8f")
const COL_TEXT := Color("#fdf3dc")
const COL_TEXT_DIM := Color("#a7cfd3")
const COL_GOLD := Color("#ffd23f")
const COL_GOLD_TEXT := Color("#33270a")
const COL_GOLD_BORDER := Color("#4a3208")
const LIGHT_OK := Color("#37d67a")
const TEAL := Color("#6fd3c7")
const BUCKET_COLORS := {
	"RED": Color("#ff6b6b"),
	"YEL": Color("#ffd23f"),
	"WHT": Color("#f7f4e8"),
	"BLK": Color("#64748f"),
}
const BUCKET_TEXT := {
	"RED": Color("#ffffff"),
	"YEL": Color("#3f2c08"),
	"WHT": Color("#23343f"),
	"BLK": Color("#ffffff"),
}

var _level_num: int = 1
var _title: String = ""
var _buckets: Array = []       # [{target, need, color}]
var _final: bool = false
var _t: float = 0.0
var _active: bool = false
var _ok_btn: Button = null
var _confetti: Array = []
var _lite: bool = false
var _done: Array = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	set_process(true)
	_lite = OS.has_feature("mobile") or OS.has_feature("web_ios") or OS.has_feature("web_android")
	_ok_btn = Button.new()
	_ok_btn.text = "OK"
	_ok_btn.focus_mode = Control.FOCUS_NONE
	_ok_btn.size = Vector2(232, 72)
	_ok_btn.add_theme_font_size_override("font_size", 32)
	_ok_btn.add_theme_color_override("font_color", COL_GOLD_TEXT)
	_ok_btn.add_theme_color_override("font_hover_color", COL_GOLD_TEXT)
	_ok_btn.add_theme_color_override("font_pressed_color", COL_GOLD_TEXT)
	_ok_btn.add_theme_color_override("font_focus_color", COL_GOLD_TEXT)
	_ok_btn.add_theme_color_override("font_disabled_color", Color(0.28, 0.23, 0.10, 0.85))
	_ok_btn.add_theme_stylebox_override("normal", _btn_sb(COL_GOLD, false))
	_ok_btn.add_theme_stylebox_override("hover", _btn_sb(COL_GOLD.lightened(0.12), false))
	_ok_btn.add_theme_stylebox_override("pressed", _btn_sb(COL_GOLD.darkened(0.08), true))
	_ok_btn.add_theme_stylebox_override("disabled", _btn_sb(COL_GOLD.darkened(0.25), true))
	_ok_btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_ok_btn.pressed.connect(_on_ok)
	add_child(_ok_btn)


func _btn_sb(bg: Color, pressed: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(20)
	sb.border_color = COL_GOLD_BORDER
	sb.set_border_width_all(3)
	sb.shadow_color = Color(0.02, 0.07, 0.09, 0.5)
	sb.shadow_offset = Vector2(0.0, 2.0 if pressed else 6.0)
	sb.content_margin_left = 10.0
	sb.content_margin_right = 10.0
	return sb


func show_level(level_num: int, title: String, buckets: Array, final: bool) -> void:
	_level_num = level_num
	_title = title
	_buckets = buckets.duplicate(true)
	_final = final
	_t = 0.0
	_active = true
	_ok_btn.disabled = true
	_ok_btn.modulate.a = 0.0
	_ok_btn.text = "OK"
	_done.clear()
	for i in _buckets.size():
		_done.append(false)
	_spawn_confetti()
	visible = true
	queue_redraw()


func _on_ok() -> void:
	if not _active:
		return
	_active = false
	visible = false
	confirmed.emit()


func _process(delta: float) -> void:
	if not visible:
		return
	_t += delta
	# notify when each bucket card has finished its count-up (pop sound, once per card)
	for i in _done.size():
		if not _done[i] and _t >= 0.24 + float(i) * 0.17 + 0.22 + 0.6:
			_done[i] = true
			card_done.emit(i)
	# confetti rain keeps drifting while the screen waits for OK (recycled pieces, fixed budget)
	for c in _confetti:
		var life: float = float(c.life) - delta
		if life <= 0.0:
			_respawn_confetti(c, false)
			continue
		c.life = life
		var v: Vector2 = c.vel
		v.y += float(c.grav) * delta
		c.vel = v
		c.pos = Vector2(c.pos) + v * delta
		c.rot = float(c.rot) + float(c.spin) * delta
	# OK button fades/pops in after the cards have landed
	var ready: bool = _t >= 0.7
	if _ok_btn.disabled == ready:
		_ok_btn.disabled = not ready
	_ok_btn.modulate.a = clampf((_t - 0.5) / 0.25, 0.0, 1.0)
	# keep OK centred at the bottom of the panel
	var r := _panel_rect()
	_ok_btn.size = Vector2(232.0, 72.0)
	_ok_btn.position = Vector2(r.get_center().x - 116.0, r.end.y - 104.0)
	queue_redraw()


func _panel_rect() -> Rect2:
	var pw: float = minf(size.x - 36.0, 650.0)
	var ph: float = minf(size.y - 90.0, 630.0)
	return Rect2((size.x - pw) * 0.5, (size.y - ph) * 0.5 - 8.0, pw, ph)


# ------------------------------------------------------------------ confetti

func _spawn_confetti() -> void:
	_confetti.clear()
	var count: int = 44 if _lite else 84
	for i in count:
		var c := {"pos": Vector2.ZERO, "vel": Vector2.ZERO, "rot": 0.0, "spin": 0.0, "size": 10.0, "col": Color.WHITE, "life": 1.0, "max": 1.0, "grav": 0.0}
		_respawn_confetti(c, true)
		_confetti.append(c)


func _respawn_confetti(c: Dictionary, initial: bool) -> void:
	var palette := [BUCKET_COLORS["RED"], BUCKET_COLORS["YEL"], Color("#ffffff"), BUCKET_COLORS["BLK"], TEAL, COL_GOLD, Color("#ffb3c1")]
	var w: float = maxf(size.x, 720.0)
	var h: float = maxf(size.y, 1280.0)
	var y0: float = randf_range(-h * 0.25, h * 0.85) if initial else randf_range(-h * 0.12, -20.0)
	c.pos = Vector2(randf_range(0.0, w), y0)
	c.vel = Vector2(randf_range(-35.0, 35.0), randf_range(80.0, 190.0))
	c.rot = randf_range(0.0, TAU)
	c.spin = randf_range(-4.5, 4.5)
	c.size = randf_range(8.0, 15.0)
	c.col = palette[randi() % palette.size()]
	c.max = randf_range(2.4, 4.2)
	c.life = c.max
	c.grav = 24.0


func _draw_confetti() -> void:
	for c in _confetti:
		var col: Color = c.col
		var t: float = clampf(float(c.life) / 0.6, 0.0, 1.0)
		col.a = 0.85 * t
		var s: float = c.size
		var cs: float = cos(float(c.rot))
		var sn: float = sin(float(c.rot))
		var pos: Vector2 = c.pos
		var ax := Vector2(cs, sn) * s * 0.5
		var ay := Vector2(-sn, cs) * s * 0.32
		draw_colored_polygon(PackedVector2Array([pos - ax - ay, pos + ax - ay, pos + ax + ay, pos - ax + ay]), col)


# ------------------------------------------------------------------ drawing

func _draw() -> void:
	if not _active:
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.07, 0.09, 0.87))
	_draw_confetti()
	var r := _panel_rect()
	var ctr := r.get_center()
	# twinkling stars around the panel
	for i in 12:
		var ang: float = TAU * float(i) / 12.0 + 0.35
		var tw: float = 0.5 + 0.5 * sin(_t * 3.6 + float(i) * 1.7)
		var sp := ctr + Vector2(cos(ang) * (r.size.x * 0.5 + 24.0), sin(ang) * (r.size.y * 0.5 + 14.0))
		var rr: float = 4.0 + 6.0 * tw
		var scol: Color = [COL_GOLD, Color("#ffffff"), TEAL, Color("#ffb3c1")][i % 4]
		scol.a = 0.35 + 0.5 * tw
		draw_line(sp + Vector2(-rr, 0.0), sp + Vector2(rr, 0.0), scol, 2.6, true)
		draw_line(sp + Vector2(0.0, -rr), sp + Vector2(0.0, rr), scol, 2.6, true)
	# panel: shadow, body, border, glossy top strip
	_rr(Rect2(r.position + Vector2(0.0, 9.0), r.size), Color(0.01, 0.05, 0.07, 0.5), 30)
	_rr(r, COL_PANEL, 30, COL_PANEL_BORDER, 4)
	_rr(Rect2(r.position.x + 12.0, r.position.y + 8.0, r.size.x - 24.0, 46.0), Color(1.0, 1.0, 1.0, 0.06), 22)

	var font: Font = UI_FONT
	# title (pops in with an overshoot)
	var tp: float = clampf(_t / 0.42, 0.0, 1.0)
	var tscale: float = 0.65 + 0.35 * _ease_out_back(tp)
	var title: String = "ALL 100 LEVELS CLEAR!" if _final else "LEVEL COMPLETE!"
	# fixed glyph size + transform scale for the pop-in: a font size that changes every frame
	# would allocate a new glyph atlas texture for each integer size (MBs each on the web)
	var tfs: int = _snap_fs(39.0 if _final else 44.0)
	var ty: float = r.position.y + 72.0
	var ttw: float = font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs).x
	draw_set_transform(Vector2(ctr.x, ty), 0.0, Vector2(tscale, tscale))
	draw_string_outline(font, Vector2(-ttw * 0.5, 0.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs, 7, Color(0.04, 0.10, 0.13, 0.95))
	draw_string(font, Vector2(-ttw * 0.5, 0.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs, COL_GOLD)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# subtitle
	var sub: String = ""
	if _final:
		sub = "You built every number from 4!"
	elif _title != "":
		sub = "LEVEL %d  ·  %s" % [_level_num, _title]
	else:
		sub = "LEVEL %d" % _level_num
	_text(sub, Rect2(r.position.x, r.position.y + 96.0, r.size.x, 34.0), 22, COL_TEXT_DIM)

	# cards: one per bucket, in bucket colour, pop in one after another and count up
	var n: int = _buckets.size()
	if n > 0:
		var cw: float = 132.0 if n >= 3 else (176.0 if n == 2 else 232.0)
		var ch: float = 220.0 if n >= 3 else 232.0
		var gap: float = 14.0
		var total_w: float = float(n) * cw + float(n - 1) * gap
		var x0: float = ctr.x - total_w * 0.5
		var y0: float = r.position.y + 150.0
		for i in n:
			var b: Dictionary = _buckets[i]
			var delay: float = 0.24 + float(i) * 0.17
			var k: float = clampf((_t - delay) / 0.4, 0.0, 1.0)
			if k <= 0.0:
				continue
			var pop: float = _ease_out_back(k)
			var cx: float = x0 + float(i) * (cw + gap) + cw * 0.5
			var cy: float = y0 + ch * 0.5
			var card := Rect2(cx - cw * 0.5 * pop, cy - ch * 0.5 * pop, cw * pop, ch * pop)
			if card.size.x < 6.0:
				continue
			var cname: String = String(b.get("color", "RED"))
			var bg: Color = BUCKET_COLORS.get(cname, BUCKET_COLORS["RED"])
			var fg: Color = BUCKET_TEXT.get(cname, Color("#ffffff"))
			var target: int = int(b.get("target", 0))
			var need: int = int(b.get("need", 1))
			var rad: int = int(minf(24.0 * pop, card.size.x * 0.2))
			# shadow + chunky coloured card + dark outline + gloss
			_rr(Rect2(card.position + Vector2(0.0, 7.0 * pop), card.size), Color(0.02, 0.07, 0.09, 0.42), rad)
			_rr(card, bg, rad, OUTLINE, maxf(2.0, 4.0 * pop))
			_rr(Rect2(card.position.x + 8.0 * pop, card.position.y + 6.0 * pop, card.size.x - 16.0 * pop, card.size.y * 0.20), Color(1.0, 1.0, 1.0, 0.22), int(card.size.y * 0.10))
			# target number + count-up 0 -> need, both at FIXED glyph sizes popped in via a
			# draw-transform scale around the card centre (see FS_PALETTE note above)
			var kc: float = clampf((_t - delay - 0.22) / 0.6, 0.0, 1.0)
			var shown: int = int(round(float(need) * (1.0 - pow(1.0 - kc, 3.0))))
			var cnt_txt := "%d/%d" % [shown, need]
			var t_fs: int = _snap_fs(60.0 if target < 10 else (52.0 if target < 100 else 44.0))
			var c_fs: int = _snap_fs(25.0 if cnt_txt.length() <= 4 else 21.0)
			# small dark plate behind the counter for readability
			var plate := Rect2(card.position.x + card.size.x * 0.14, card.position.y + card.size.y * 0.62, card.size.x * 0.72, card.size.y * 0.19)
			_rr(plate, Color(0.05, 0.12, 0.15, 0.34), int(plate.size.y * 0.5))
			# draw in card-local coordinates (0,0 = card centre): the transform adds the centre
			draw_set_transform(Vector2(cx, cy), 0.0, Vector2(pop, pop))
			_text(str(target), Rect2(-cw * 0.5, -ch * 0.5 + ch * 0.12, cw, ch * 0.44), t_fs, fg)
			_text(cnt_txt, Rect2(-cw * 0.5 + cw * 0.14, -ch * 0.5 + ch * 0.62, cw * 0.72, ch * 0.19), c_fs, fg)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			# completion: ring pulse + sparkle stars + green check badge
			var done_t: float = _t - (delay + 0.22 + 0.6)
			if done_t > 0.0 and done_t < 0.45:
				var dk: float = done_t / 0.45
				draw_arc(Vector2(cx, cy), maxf(cw, ch) * 0.52 + dk * 55.0, 0.0, TAU, 28, Color(1.0, 0.92, 0.55, (1.0 - dk) * 0.9), 4.0, true)
				for j in 6:
					var a2: float = TAU * float(j) / 6.0 + 0.4
					var sp2 := Vector2(cx, cy) + Vector2(cos(a2) * (cw * 0.5 + 12.0 + dk * 34.0), sin(a2) * (ch * 0.5 + 6.0 + dk * 26.0))
					var r2: float = 9.0 * (1.0 - dk * 0.5)
					draw_line(sp2 + Vector2(-r2, 0.0), sp2 + Vector2(r2, 0.0), Color(1.0, 0.96, 0.78, 1.0 - dk), 3.0, true)
					draw_line(sp2 + Vector2(0.0, -r2), sp2 + Vector2(0.0, r2), Color(1.0, 0.96, 0.78, 1.0 - dk), 3.0, true)
			if kc >= 1.0:
				var ck := Vector2(card.end.x - 16.0 * pop, card.position.y + 16.0 * pop)
				draw_circle(ck, 13.0 * pop, LIGHT_OK)
				draw_arc(ck, 13.0 * pop, 0.0, TAU, 18, OUTLINE, 2.5, true)
				draw_polyline(PackedVector2Array([ck + Vector2(-6.5, 0.5) * pop, ck + Vector2(-1.5, 5.5) * pop, ck + Vector2(7.0, -5.5) * pop]), Color("#ffffff"), maxf(2.0, 3.2 * pop), true)


# ------------------------------------------------------------------ helpers

func _rr(r: Rect2, col: Color, rad: int, border: Color = Color(0, 0, 0, 0), bw: float = 0.0) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(maxi(0, rad))
	sb.corner_detail = 6
	if bw > 0.0:
		sb.border_color = border
		sb.set_border_width_all(int(round(bw)))
	draw_style_box(sb, r)


## Glyph sizes actually rasterised by the overlay (one atlas texture per size on the web).
const FS_PALETTE := [20, 24, 40, 44, 52, 60]


func _snap_fs(px: float) -> int:
	var best: int = FS_PALETTE[0]
	var bd: float = 1.0e9
	for v in FS_PALETTE:
		var d: float = absf(float(v) - px)
		if d < bd:
			bd = d
			best = int(v)
	return best


func _text(text: String, rect: Rect2, fsize: int, color: Color) -> void:
	if fsize < 4:
		return
	fsize = _snap_fs(float(fsize))
	var font: Font = UI_FONT
	var asc := font.get_ascent(fsize)
	var desc := font.get_descent(fsize)
	var y := rect.position.y + (rect.size.y - (asc + desc)) * 0.5 + asc
	draw_string(font, Vector2(rect.position.x, y), text, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, fsize, color)


func _ease_out_back(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	var c1: float = 1.70158
	var c3: float = c1 + 1.0
	return 1.0 + c3 * pow(x - 1.0, 3.0) + c1 * pow(x - 1.0, 2.0)
