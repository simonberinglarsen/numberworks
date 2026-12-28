extends Control
## "Night Shift Arcade" — animated main-menu background for Numberworks.
##
## A deep-space sunset, giant meshing gears, sweeping stage beams, a retro perspective grid,
## a pulsing spectrum wall and a big glowing arcade sun... all wrapped in a neon conveyor
## roller-coaster that carries numbered blocks in a loop around the menu panel. The whole
## scene breathes at the menu theme's 85 BPM (Juhani Junkala "Title Screen": bulbs chase, blocks hop and the sun
## flares on every beat) and pops confetti every two bars. 100% lightweight vector + cached
## gradient textures, pauses automatically while the menu is hidden.

const OUTLINE := Color("#0b1a2b")
const BELT_OUTLINE := Color("#06121f")
const BELT_RAIL := Color("#4fd8d2")
const BELT_TUBE := Color("#12364f")
const BELT_RIB := Color("#9ff7ef")
const BLOCK_BG := {51: Color("#ff6b6b"), 79: Color("#ffd23f"), 0: Color("#fbfbf2"), 99: Color("#6b7dd6")}
const BLOCK_FG := {51: Color("#ffffff"), 79: Color("#3f2c08"), 0: Color("#23343f"), 99: Color("#ffffff")}
const UI_FONT = preload("res://assets/fonts/LilitaOne-Regular.ttf")

const BPM := 85.0
const LOOP_BLOCK_VALS: Array = [4, 51, 13, 79, 29, 0, 7, 99, 16, 64, 3, 23, 8, 12]
const CONFETTI_COLS: Array = [Color("#ffd447"), Color("#5ff2e6"), Color("#ff6b8a"), Color("#fff1c9"), Color("#b08cff"), Color("#7dff9e")]
const BULB_COLS: Array = [Color("#ffd447"), Color("#5ff2e6"), Color("#ff7a9c"), Color("#fff1c9"), Color("#b08cff")]

var _t: float = 0.0
var _stars: Array = []
var _glyphs: Array = []
var _embers: Array = []
var _confetti: Array = []
var _sky_tex: GradientTexture1D
var _glow_tex: GradientTexture2D
var _rng := RandomNumberGenerator.new()
var _last_burst_epoch: int = -1

# conveyor loop path cache (rebuilt only when the viewport size changes)
var _loop_pts := PackedVector2Array()
var _loop_cum := PackedFloat32Array()
var _loop_len: float = 0.0
var _loop_key: String = ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_textures()
	_rng.seed = 20260412

	for i in 46:
		_stars.append({
			"x": _rng.randf(), "y": _rng.randf() * 0.86,
			"r": _rng.randf_range(1.2, 3.4), "ph": _rng.randf() * TAU,
			"sp": _rng.randf_range(0.7, 2.1), "kind": i % 4,
			"col": [Color("#fff6c8"), Color("#8fe0da"), Color("#ffffff"), Color("#ffb7d2")][i % 4],
		})
	var glyph_txt: Array = ["+", "×", "÷", "−", "=", "4", "0", "99", "?", "8"]
	for i in glyph_txt.size():
		_glyphs.append({
			"txt": glyph_txt[i], "x": _rng.randf_range(0.05, 0.95), "y": _rng.randf_range(0.05, 0.95),
			"ph": _rng.randf() * TAU, "size": float(GLYPH_FS[i % GLYPH_FS.size()]),
		})
	for i in 30:
		_embers.append({
			"x": _rng.randf(), "y": _rng.randf(), "sp": _rng.randf_range(0.018, 0.055),
			"ph": _rng.randf() * TAU, "size": _rng.randf_range(2.0, 5.0),
			"col": CONFETTI_COLS[i % CONFETTI_COLS.size()],
		})


func _build_textures() -> void:
	var sky := Gradient.new()
	sky.offsets = PackedFloat32Array([0.0, 0.28, 0.56, 0.80, 1.0])
	sky.colors = PackedColorArray([
		Color("#040819"), Color("#0a1b3f"), Color("#16245b"), Color("#301a5c"), Color("#521e58"),
	])
	_sky_tex = GradientTexture1D.new()
	_sky_tex.gradient = sky
	_sky_tex.width = 256

	var glow := Gradient.new()
	glow.offsets = PackedFloat32Array([0.0, 0.28, 0.58, 0.82, 1.0])
	glow.colors = PackedColorArray([
		Color(1, 1, 1, 1.0), Color(1, 1, 1, 0.62), Color(1, 1, 1, 0.25), Color(1, 1, 1, 0.07), Color(1, 1, 1, 0.0),
	])
	_glow_tex = GradientTexture2D.new()
	_glow_tex.gradient = glow
	_glow_tex.width = 128
	_glow_tex.height = 128
	_glow_tex.fill = GradientTexture2D.FILL_RADIAL
	_glow_tex.fill_from = Vector2(0.5, 0.5)
	_glow_tex.fill_to = Vector2(0.98, 0.5)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_t += delta
	var w: float = size.x
	var h: float = size.y
	if w > 10.0 and h > 10.0:
		_update_particles(delta, w, h)
		# one big confetti pop every 2 bars (8 beats @ 85 BPM = 5.65 s)
		var epoch: int = int(floor(_t * BPM / 60.0 / 8.0))
		if epoch != _last_burst_epoch:
			_last_burst_epoch = epoch
			_spawn_confetti(w, h)
	queue_redraw()


# ------------------------------------------------------------------ layout helpers


func _unit(w: float, h: float) -> float:
	return clampf(minf(w / 720.0, h / 1055.0), 0.72, 1.55)


func _glow(center: Vector2, radius: float, col: Color) -> void:
	if radius <= 0.5:
		return
	draw_texture_rect(_glow_tex, Rect2(center.x - radius, center.y - radius, radius * 2.0, radius * 2.0), false, col)


func _spectrum_color(t: float) -> Color:
	var stops: Array = [Color("#4be8e0"), Color("#ffd447"), Color("#ff7a59"), Color("#ff5d9e"), Color("#8b7bff"), Color("#4be8e0")]
	var x: float = clampf(t, 0.0, 1.0) * float(stops.size() - 1)
	var i: int = mini(int(x), stops.size() - 2)
	return stops[i].lerp(stops[i + 1], x - float(i))


## Same deterministic per-number look as the in-game blocks (floor_view.gd `_block_look`).
func _block_look(v: int) -> Dictionary:
	if BLOCK_BG.has(v):
		var hh: int = absi(v * 2654435761 + 0x9E3779B9) & 0x7FFFFFFF
		return {"edges": 3 + (hh % 4), "twist": float((hh >> 7) % 5 - 2) * 0.13, "bg": BLOCK_BG[v], "fg": BLOCK_FG[v]}
	var h: int = absi(v * 2654435761 + 0x9E3779B9) & 0x7FFFFFFF
	var hue: float = fposmod(float(v) * 0.61803398875 + 0.07, 1.0)
	var bg := Color.from_hsv(hue, 0.56, 1.0)
	return {"edges": 3 + (h % 4), "twist": float((h >> 7) % 5 - 2) * 0.13, "bg": bg, "fg": Color("#12212e")}


func _poly(c: Vector2, radius: float, edges: int, rot0: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in edges:
		var a: float = rot0 + TAU * float(i) / float(edges)
		pts.append(c + Vector2(cos(a), sin(a)) * radius)
	return pts


func _rr(r: Rect2, col: Color, rad: int) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(maxi(0, rad))
	sb.corner_detail = 6
	draw_style_box(sb, r)


# ------------------------------------------------------------------ particles


func _spawn_confetti(w: float, h: float) -> void:
	var u: float = _unit(w, h)
	var cx: float = w * 0.5
	var top_y: float = h * 0.092
	var sun_y: float = top_y + 124.0 * u
	var sun_r: float = 124.0 * u
	var bot_y: float = h - h * 0.092

	# fan burst from the top of the sun
	for i in 24:
		var ang: float = -PI * 0.5 + _rng.randf_range(-1.02, 1.02)
		var spd: float = _rng.randf_range(170.0, 430.0) * u
		_confetti.append({
			"p": Vector2(cx + _rng.randf_range(-0.55, 0.55) * sun_r, sun_y - sun_r * _rng.randf_range(0.72, 1.04)),
			"v": Vector2(cos(ang), sin(ang)) * spd,
			"rot": _rng.randf() * TAU, "vr": _rng.randf_range(-7.0, 7.0),
			"size": _rng.randf_range(5.0, 10.0) * u, "col": CONFETTI_COLS[_rng.randi() % CONFETTI_COLS.size()],
			"life": _rng.randf_range(2.0, 3.1), "max": 3.1, "shape": _rng.randi() % 3,
		})
	# second, smaller pop from behind the bottom belt
	for i in 16:
		var ang2: float = -PI * 0.5 + _rng.randf_range(-0.72, 0.72)
		var spd2: float = _rng.randf_range(150.0, 360.0) * u
		_confetti.append({
			"p": Vector2(cx + _rng.randf_range(-0.42, 0.42) * w, bot_y + _rng.randf_range(-6.0, 10.0) * u),
			"v": Vector2(cos(ang2), sin(ang2)) * spd2,
			"rot": _rng.randf() * TAU, "vr": _rng.randf_range(-8.0, 8.0),
			"size": _rng.randf_range(4.5, 9.0) * u, "col": CONFETTI_COLS[_rng.randi() % CONFETTI_COLS.size()],
			"life": _rng.randf_range(1.7, 2.7), "max": 2.7, "shape": _rng.randi() % 3,
		})


func _update_particles(delta: float, w: float, h: float) -> void:
	var u: float = _unit(w, h)
	var drag: float = exp(-0.85 * delta)
	var alive: Array = []
	for p in _confetti:
		p["life"] = float(p["life"]) - delta
		if float(p["life"]) <= 0.0:
			continue
		var v: Vector2 = p["v"]
		v.y += 430.0 * u * delta
		v *= drag
		p["v"] = v
		var pos: Vector2 = p["p"] + v * delta
		p["p"] = pos
		p["rot"] = float(p["rot"]) + float(p["vr"]) * delta
		if pos.y < h + 40.0 * u and pos.x > -60.0 * u and pos.x < w + 60.0 * u and pos.y > -80.0 * u:
			alive.append(p)
	_confetti = alive


# ------------------------------------------------------------------ conveyor loop path


func _ensure_loop(w: float, h: float, u: float) -> void:
	var key: String = "%d:%d" % [int(w), int(h)]
	if key == _loop_key and _loop_len > 1.0:
		return
	_loop_key = key
	var top_y: float = h * 0.092
	var bot_y: float = h - h * 0.092
	var mx: float = 56.0 * u
	var rad: float = 62.0 * u
	var amp: float = 15.0 * u
	var pts := PackedVector2Array()

	# top-left corner: (mx, top_y+rad) -> (mx+rad, top_y)
	for i in 11:
		var a: float = PI + PI * 0.5 * float(i) / 10.0
		pts.append(Vector2(mx + rad + rad * cos(a), top_y + rad + rad * sin(a)))
	# top run, left -> right, gentle roller-coaster wave
	for i in range(1, 49):
		var t: float = float(i) / 48.0
		pts.append(Vector2(lerpf(mx + rad, w - mx - rad, t), top_y + amp * sin(PI * t) * sin(3.0 * PI * t)))
	# top-right corner
	for i in range(1, 11):
		var a: float = -PI * 0.5 + PI * 0.5 * float(i) / 10.0
		pts.append(Vector2(w - mx - rad + rad * cos(a), top_y + rad + rad * sin(a)))
	# right side down
	for i in range(1, 9):
		pts.append(Vector2(w - mx, lerpf(top_y + rad, bot_y - rad, float(i) / 8.0)))
	# bottom-right corner
	for i in range(1, 11):
		var a: float = PI * 0.5 * float(i) / 10.0
		pts.append(Vector2(w - mx - rad + rad * cos(a), bot_y - rad + rad * sin(a)))
	# bottom run, right -> left, gentle opposite wave
	for i in range(1, 49):
		var t: float = float(i) / 48.0
		pts.append(Vector2(lerpf(w - mx - rad, mx + rad, t), bot_y + amp * sin(PI * t) * sin(3.0 * PI * t)))
	# bottom-left corner
	for i in range(1, 11):
		var a: float = PI * 0.5 + PI * 0.5 * float(i) / 10.0
		pts.append(Vector2(mx + rad + rad * cos(a), bot_y - rad + rad * sin(a)))
	# left side up (last point connects back to the first)
	for i in range(1, 9):
		pts.append(Vector2(mx, lerpf(bot_y - rad, top_y + rad, float(i) / 8.0)))

	_loop_pts = pts
	_loop_cum = PackedFloat32Array()
	_loop_cum.resize(pts.size() + 1)
	_loop_cum[0] = 0.0
	for i in pts.size():
		var d: float = pts[i].distance_to(pts[(i + 1) % pts.size()])
		_loop_cum[i + 1] = _loop_cum[i] + d
	_loop_len = _loop_cum[pts.size()]


func _path_at(dist: float) -> Array:
	var n: int = _loop_pts.size()
	if n < 2 or _loop_len <= 0.001:
		return [Vector2.ZERO, Vector2.RIGHT]
	var d: float = fposmod(dist, _loop_len)
	var lo: int = 0
	var hi: int = n
	while hi - lo > 1:
		var mid: int = (lo + hi) >> 1
		if _loop_cum[mid] <= d:
			lo = mid
		else:
			hi = mid
	var seg: float = _loop_cum[lo + 1] - _loop_cum[lo]
	var t: float = 0.0 if seg <= 0.0001 else (d - _loop_cum[lo]) / seg
	var p0: Vector2 = _loop_pts[lo]
	var p1: Vector2 = _loop_pts[(lo + 1) % n]
	var tan: Vector2 = p1 - p0
	if tan.length_squared() > 0.000001:
		tan = tan.normalized()
	return [p0.lerp(p1, t), tan]


# ------------------------------------------------------------------ main draw


func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	if w < 10.0 or h < 10.0:
		return
	var u: float = _unit(w, h)
	var cx: float = w * 0.5
	var top_y: float = h * 0.092
	var bot_y: float = h - h * 0.092
	var sun_r: float = 124.0 * u
	var sun_y: float = top_y + 124.0 * u
	var beat: float = _t * BPM / 60.0
	var beat_frac: float = fposmod(beat, 1.0)
	var pulse: float = exp(-beat_frac * 5.2)

	_draw_sky(w, h)
	_draw_nebula(w, h, u)
	_draw_stars(w, h, u)
	_draw_beams(w, h, u)
	_draw_grid(w, h, u, cx)
	_draw_sun_halo(w, h, u, cx, sun_y, sun_r, pulse)
	_draw_gears(w, h, u, cx, sun_y, sun_r, top_y, bot_y)
	_draw_sun(cx, sun_y, sun_r, u, pulse)
	_draw_glyphs(w, h, u)
	_draw_embers(w, h, u)
	_draw_spectrum(w, h, u, cx, bot_y, pulse)
	_draw_loop(w, h, u, cx, beat, pulse)
	_draw_confetti(u)
	_draw_marquee(w, h, u, beat)


# ------------------------------------------------------------------ scene layers


func _draw_sky(w: float, h: float) -> void:
	draw_texture_rect(_sky_tex, Rect2(0.0, 0.0, w, h), false)


func _draw_nebula(w: float, h: float, u: float) -> void:
	_glow(Vector2(w * 0.14 + sin(_t * 0.17) * 34.0 * u, h * 0.24 + cos(_t * 0.14) * 26.0 * u), 300.0 * u, Color("#1fd2d2", 0.16))
	_glow(Vector2(w * 0.88 + sin(_t * 0.13 + 2.0) * 32.0 * u, h * 0.34 + sin(_t * 0.19) * 30.0 * u), 320.0 * u, Color("#ff3d9a", 0.13))
	_glow(Vector2(w * 0.16 + cos(_t * 0.16 + 1.0) * 36.0 * u, h * 0.72 + sin(_t * 0.12) * 24.0 * u), 310.0 * u, Color("#ffb23f", 0.11))
	_glow(Vector2(w * 0.86 + sin(_t * 0.15 + 4.0) * 30.0 * u, h * 0.78 + cos(_t * 0.18) * 26.0 * u), 300.0 * u, Color("#6a5cff", 0.13))


func _draw_stars(w: float, h: float, u: float) -> void:
	for s in _stars:
		var tw: float = 0.5 + 0.5 * sin(_t * float(s["sp"]) + float(s["ph"]))
		var col: Color = s["col"]
		col.a = 0.18 + 0.55 * tw
		var p := Vector2(float(s["x"]) * w, float(s["y"]) * h)
		var r: float = float(s["r"]) * u * (0.72 + 0.5 * tw)
		if int(s["kind"]) == 3:
			# four-point sparkle
			var l: float = r * 2.8
			draw_line(p + Vector2(-l, 0.0), p + Vector2(l, 0.0), Color(col, col.a * 0.75), 1.7 * u, true)
			draw_line(p + Vector2(0.0, -l), p + Vector2(0.0, l), Color(col, col.a * 0.75), 1.7 * u, true)
			draw_circle(p, r * 0.75, col)
		else:
			draw_circle(p, r, col)


func _draw_beams(w: float, h: float, u: float) -> void:
	# sweeping stadium spotlights from the top corners + a soft gold uplight from the floor
	_draw_beam(Vector2(-0.06 * w, -0.06 * h), 0.88 + sin(_t * 0.27) * 0.26, h * 1.28, 0.105, Color("#36e3e0"), 0.085)
	_draw_beam(Vector2(1.06 * w, -0.06 * h), PI - 0.88 - sin(_t * 0.23 + 1.2) * 0.26, h * 1.28, 0.105, Color("#ff4f9a"), 0.075)
	_draw_beam(Vector2(w * 0.5, h * 1.04), -PI * 0.5 + sin(_t * 0.21 + 0.7) * 0.42, h * 0.98, 0.085, Color("#ffd447"), 0.055)


func _draw_beam(origin: Vector2, angle: float, length: float, half: float, col: Color, alpha: float) -> void:
	for i in 4:
		var hw: float = half * (1.0 - 0.2 * float(i))
		var a1: float = angle - hw
		var a2: float = angle + hw
		var p1: Vector2 = origin + Vector2(cos(a1), sin(a1)) * length
		var p2: Vector2 = origin + Vector2(cos(a2), sin(a2)) * length
		draw_colored_polygon(PackedVector2Array([origin, p1, p2]), Color(col, alpha * (0.42 + 0.26 * float(i))))


func _draw_grid(w: float, h: float, u: float, cx: float) -> void:
	# retro synthwave floor grid scrolling toward the viewer
	var hz: float = h * 0.615
	var span: float = h - hz
	var teal := Color("#58f0ea")
	var step: float = 86.0 * u
	var count: int = int(ceil(w * 0.78 / step))
	for i in range(-count, count + 1):
		var xb: float = cx + float(i) * step
		draw_line(Vector2(cx, hz), Vector2(xb, h + 20.0), Color(teal, 0.085), 1.7 * u, true)
	# horizontal lines, accelerating toward the bottom
	for k in 18:
		var z: float = fposmod(float(k) / 18.0 + _t * 0.05, 1.0)
		var y: float = hz + span * pow(z, 2.15)
		draw_line(Vector2(0.0, y), Vector2(w, y), Color(teal, 0.045 + 0.17 * z), (1.1 + 2.2 * z) * u, true)
	# glowing horizon seam
	draw_rect(Rect2(0.0, hz - 2.0 * u, w, 4.0 * u), Color("#5ff2e6", 0.20))
	_glow(Vector2(cx, hz), w * 0.42, Color("#35cfd6", 0.10))


func _draw_sun_halo(w: float, h: float, u: float, cx: float, sun_y: float, sun_r: float, pulse: float) -> void:
	# rotating light rays behind the gears and sun
	var rays: int = 16
	for i in rays:
		var ang: float = _t * 0.055 + TAU * float(i) / float(rays)
		var spread: float = 0.042 if i % 2 == 0 else 0.022
		var r0: float = sun_r * 1.04
		var r1: float = sun_r * ((2.45 if i % 2 == 0 else 2.05) + 0.16 * pulse)
		var d0a: Vector2 = Vector2(cos(ang - spread), sin(ang - spread))
		var d0b: Vector2 = Vector2(cos(ang + spread), sin(ang + spread))
		var c := Vector2(cx, sun_y)
		draw_colored_polygon(
			PackedVector2Array([c + d0a * r0, c + d0a * r1, c + d0b * r1, c + d0b * r0]),
			Color("#ffd75a", 0.060 if i % 2 == 0 else 0.040),
		)
	_glow(Vector2(cx, sun_y), sun_r * 3.05, Color("#ffae3d", 0.40 + 0.07 * pulse))
	_glow(Vector2(cx, sun_y), sun_r * 1.72, Color("#ff7a4d", 0.36 + 0.05 * pulse))


func _draw_sun(cx: float, sun_y: float, sun_r: float, u: float, pulse: float) -> void:
	var c := Vector2(cx, sun_y)
	var r: float = sun_r * (1.0 + 0.022 * pulse)
	draw_circle(c, r, Color("#ff536f"))
	draw_circle(c, r * 0.90, Color("#ff6e58"))
	draw_circle(c, r * 0.76, Color("#ff9148"))
	draw_circle(c, r * 0.61, Color("#ffb840"))
	draw_circle(c, r * 0.44, Color("#ffd85c"))
	draw_circle(c, r * 0.27, Color("#fff09a"))
	# classic scrolling cut-out stripes across the lower half
	for i in 7:
		var z: float = fposmod(float(i) / 7.0 + _t * 0.045, 1.0)
		var dy: float = r * (0.03 + 0.94 * z)
		if dy >= r:
			continue
		var half: float = sqrt(maxf(0.0, r * r - dy * dy)) + 2.0 * u
		var thick: float = lerpf(2.0, 11.0, z) * u
		draw_rect(Rect2(cx - half, sun_y + dy, half * 2.0, thick), Color("#111646"))
	# outline + hot inner rim
	draw_arc(c, r, 0.0, TAU, 72, Color("#ffe58f", 0.72), 3.2 * u, true)
	draw_arc(c, r * 0.985, 0.0, TAU, 72, Color("#ff8a5a", 0.38), 7.0 * u, true)
	# bright lens sparkle that flares on every beat
	var sp: Vector2 = c + Vector2(r * 0.58, -r * 0.62)
	var a: float = 0.35 + 0.6 * pulse
	_glow(sp, (26.0 + 18.0 * pulse) * u, Color("#fff6c8", 0.45 * a))
	draw_line(sp + Vector2(-20.0 * u, 0.0), sp + Vector2(20.0 * u, 0.0), Color("#fffbe6", a), 2.6 * u, true)
	draw_line(sp + Vector2(0.0, -20.0 * u), sp + Vector2(0.0, 20.0 * u), Color("#fffbe6", a), 2.6 * u, true)


func _draw_gears(w: float, h: float, u: float, cx: float, sun_y: float, sun_r: float, top_y: float, bot_y: float) -> void:
	# flank gears cuddling the sun (always visible on phones)
	var lc: Vector2 = Vector2(cx - sun_r * 1.34, sun_y + 14.0 * u)
	var rc: Vector2 = Vector2(cx + sun_r * 1.34, sun_y + 18.0 * u)
	_glow(lc, 150.0 * u, Color("#f5a43a", 0.13))
	_glow(rc, 135.0 * u, Color("#2fc7d2", 0.13))
	_draw_gear(lc + Vector2(-112.0 * u, 46.0 * u), 46.0 * u, 8, -_t * 0.52 + 0.3, Color("#ff6b8a"), Color("#ffb6c8"), 0.46, u)
	_draw_gear(lc, 86.0 * u, 12, _t * 0.34, Color("#f0a43a"), Color("#ffe08a"), 0.62, u)
	_draw_gear(rc + Vector2(108.0 * u, 42.0 * u), 43.0 * u, 8, _t * 0.6 + 0.5, Color("#8b7bff"), Color("#c9c0ff"), 0.46, u)
	_draw_gear(rc, 72.0 * u, 10, -_t * 0.42 + 0.2, Color("#27b8cf"), Color("#8ff5ec"), 0.64, u)

	# wide screens get extra big set-dressing gears in the side space
	var side_gap: float = cx - 300.0 * u - 56.0 * u
	if side_gap > 240.0 * u:
		var extra_a: Vector2 = Vector2(cx - 300.0 * u - side_gap * 0.48, h * 0.43)
		var extra_b: Vector2 = Vector2(cx + 300.0 * u + side_gap * 0.48, h * 0.55)
		_glow(extra_a, 210.0 * u, Color("#7a5cff", 0.13))
		_glow(extra_b, 190.0 * u, Color("#ffb23f", 0.12))
		_draw_gear(extra_a + Vector2(108.0 * u, -70.0 * u), 58.0 * u, 9, _t * 0.4 + 0.4, Color("#ff6b8a"), Color("#ffb6c8"), 0.42, u)
		_draw_gear(extra_a, 118.0 * u, 14, -_t * 0.2, Color("#5c4bc4"), Color("#b9acff"), 0.46, u)
		_draw_gear(extra_b + Vector2(-98.0 * u, 68.0 * u), 52.0 * u, 8, _t * 0.46 + 0.2, Color("#2fc7d2"), Color("#8ff5ec"), 0.42, u)
		_draw_gear(extra_b, 102.0 * u, 12, _t * 0.24 + 0.1, Color("#e39a32"), Color("#ffe08a"), 0.44, u)

	# bottom pair peeking out under the menu panel, behind the spectrum wall
	var bl: Vector2 = Vector2(cx - 214.0 * u, bot_y - 96.0 * u)
	var br: Vector2 = Vector2(cx + 220.0 * u, bot_y - 88.0 * u)
	_draw_gear(bl, 66.0 * u, 10, _t * 0.3 + 0.4, Color("#e6a13a"), Color("#ffe08a"), 0.52, u)
	_draw_gear(br, 57.0 * u, 9, -_t * 0.36 + 0.1, Color("#22b6cc"), Color("#8ff5ec"), 0.54, u)


func _draw_gear(c: Vector2, r: float, teeth: int, rot: float, fill: Color, edge: Color, alpha: float, u: float) -> void:
	var pts := PackedVector2Array()
	var r_out: float = r
	var r_in: float = r * 0.81
	var st: float = TAU / float(teeth)
	for i in teeth:
		var a0: float = rot + st * float(i)
		for k in [[0.02, r_in], [0.14, r_out], [0.42, r_out], [0.54, r_in], [0.74, r_in]]:
			var a: float = a0 + st * float(k[0])
			pts.append(c + Vector2(cos(a), sin(a)) * float(k[1]))
	draw_colored_polygon(pts, Color(fill, alpha * 0.85))
	var outline := PackedVector2Array(pts)
	outline.append(pts[0])
	outline.append(pts[1])
	draw_polyline(outline, Color(edge, minf(1.0, alpha + 0.22)), 2.8 * u, true)
	# recessed web
	draw_circle(c, r * 0.64, Color("#08142c"))
	draw_circle(c, r * 0.64, Color(fill, alpha * 0.16))
	draw_arc(c, r * 0.64, 0.0, TAU, 44, Color(edge, alpha * 0.85), 2.2 * u, true)
	# spokes
	for i in 5:
		var a: float = rot + TAU * float(i) / 5.0 + 0.2
		var d := Vector2(cos(a), sin(a))
		draw_line(c + d * r * 0.18, c + d * r * 0.60, Color(edge, 0.18 + 0.28 * alpha), 5.6 * u, true)
	draw_circle(c, r * 0.22, Color(fill, minf(1.0, alpha + 0.2)))
	draw_arc(c, r * 0.22, 0.0, TAU, 28, Color(edge, minf(1.0, alpha + 0.25)), 2.0 * u, true)
	draw_circle(c, r * 0.085, Color("#071226"))


## Glyph sizes for the faint background operators: one glyph atlas texture is allocated per
## (font, size) on the web, so the background text sticks to three fixed sizes.
const GLYPH_FS := [40, 52, 64]


func _snap_glyph_fs(px: float) -> int:
	var best: int = GLYPH_FS[0]
	var bd: float = 1.0e9
	for v in GLYPH_FS:
		var d: float = absf(float(v) - px)
		if d < bd:
			bd = d
			best = int(v)
	return best


func _draw_glyphs(w: float, h: float, u: float) -> void:
	for g in _glyphs:
		var gy: float = float(g["y"]) * h + sin(_t * 0.5 + float(g["ph"])) * 14.0 * u
		var gpos := Vector2(float(g["x"]) * w, gy)
		var gfs: int = _snap_glyph_fs(float(g["size"]) * u)
		var gcol := Color(0.78, 0.92, 0.98, 0.055)
		draw_set_transform(gpos, sin(_t * 0.33 + float(g["ph"])) * 0.32, Vector2.ONE)
		var txt: String = String(g["txt"])
		var tw: float = UI_FONT.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, gfs).x
		draw_string(UI_FONT, Vector2(-tw * 0.5, float(gfs) * 0.34), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, gfs, gcol)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_embers(w: float, h: float, u: float) -> void:
	for e in _embers:
		var yy: float = fposmod(float(e["y"]) - _t * float(e["sp"]), 1.0)
		var xx: float = fposmod(float(e["x"]) + sin(_t * 0.7 + float(e["ph"])) * 0.025, 1.0)
		var p := Vector2(xx * w, yy * h)
		var tw: float = 0.55 + 0.45 * sin(_t * 2.2 + float(e["ph"]))
		var col: Color = e["col"]
		var sz: float = float(e["size"]) * u
		_glow(p, sz * 4.2, Color(col, 0.34 * tw))
		draw_circle(p, sz * 0.55, Color(col.lerp(Color.WHITE, 0.3), 0.72 * tw))


func _draw_spectrum(w: float, h: float, u: float, cx: float, bot_y: float, pulse: float) -> void:
	# pumped-up equalizer wall rising behind the bottom belt
	var n_bars: int = 27
	var bw: float = 9.0 * u
	var gap: float = 9.0 * u
	var total: float = float(n_bars) * bw + float(n_bars - 1) * gap
	var x0: float = cx - total * 0.5
	var baseline: float = bot_y + 14.0 * u
	_glow(Vector2(cx, baseline - 64.0 * u), total * 0.78, Color("#ffb23f", 0.14 + 0.05 * pulse))
	for i in n_bars:
		var edge: float = absf((float(i) + 0.5) / float(n_bars) - 0.5) * 2.0
		var win: float = 0.56 + 0.44 * (1.0 - edge * edge)
		var v: float = 0.44 + 0.25 * sin(_t * 2.3 + float(i) * 0.62) + 0.18 * sin(_t * 3.9 + float(i) * 1.37) + 0.12 * sin(_t * 1.1 + float(i) * 0.23)
		v = clampf(v, 0.06, 1.0) * (0.70 + 0.30 * pulse) * win
		var hgt: float = (18.0 + 128.0 * v) * u
		var x: float = x0 + float(i) * (bw + gap)
		var col: Color = _spectrum_color(float(i) / float(n_bars - 1))
		col.a = 0.58
		draw_rect(Rect2(x, baseline - hgt + bw * 0.5, bw, maxf(1.0, hgt - bw * 0.5)), col)
		draw_circle(Vector2(x + bw * 0.5, baseline - hgt + bw * 0.5), bw * 0.5, col)
		# bright cap + tiny reflection bead
		draw_circle(Vector2(x + bw * 0.5, baseline - hgt + bw * 0.5), bw * 0.24, Color(1.0, 1.0, 1.0, 0.26 + 0.22 * pulse))
		draw_circle(Vector2(x + bw * 0.5, baseline - 6.0 * u), bw * 0.28, Color(col, 0.55))


func _draw_loop(w: float, h: float, u: float, cx: float, beat: float, pulse: float) -> void:
	_ensure_loop(w, h, u)
	if _loop_pts.size() < 3:
		return
	var closed := PackedVector2Array(_loop_pts)
	closed.append(_loop_pts[0])

	# neon bloom + chunky belt body
	draw_polyline(closed, Color("#49ece8", 0.07), 92.0 * u, true)
	draw_polyline(closed, Color("#49ece8", 0.13 + 0.05 * pulse), 72.0 * u, true)
	draw_polyline(closed, BELT_OUTLINE, 60.0 * u, true)
	draw_polyline(closed, BELT_RAIL, 52.0 * u, true)
	draw_polyline(closed, Color("#2a9aa5"), 46.0 * u, true)
	draw_polyline(closed, BELT_TUBE, 33.0 * u, true)
	draw_polyline(closed, Color("#0d2a40"), 18.0 * u, true)

	# glowing belt ribs flowing along the tube
	var rib_step: float = 43.0 * u
	var offset: float = fposmod(_t * 58.0 * u, rib_step)
	var s: float = offset
	while s < _loop_len:
		var smp: Array = _path_at(s)
		var p: Vector2 = smp[0]
		var tan: Vector2 = smp[1]
		var nrm := Vector2(-tan.y, tan.x)
		draw_line(p - nrm * 12.5 * u, p + nrm * 12.5 * u, Color(BELT_RIB, 0.66), 3.8 * u, true)
		draw_circle(p - nrm * 12.5 * u, 2.1 * u, Color(BELT_RIB, 0.70))
		draw_circle(p + nrm * 12.5 * u, 2.1 * u, Color(BELT_RIB, 0.70))
		s += rib_step

	# numbered blocks riding the loop, hopping on the beat
	var n: int = LOOP_BLOCK_VALS.size()
	var spacing: float = _loop_len / float(n)
	var speed: float = 57.0 * u
	for i in n:
		var dist: float = fposmod(float(i) * spacing + speed * _t, _loop_len)
		var smp2: Array = _path_at(dist)
		var pos: Vector2 = smp2[0]
		var hop: float = (0.35 + 0.65 * pulse) * 4.5 * u
		pos.y -= hop
		var radius: float = (25.0 + 1.3 * pulse) * u
		_draw_bg_block(pos, int(LOOP_BLOCK_VALS[i]), radius, pulse)


func _draw_bg_block(center: Vector2, v: int, radius: float, pulse: float = 0.0) -> void:
	var look := _block_look(v)
	var edges: int = int(look["edges"])
	var rot0: float = (-PI * 0.25 if edges == 4 else -PI * 0.5) + float(look["twist"])
	var bg: Color = look["bg"]
	# coloured glow halo + shadow
	_glow(center, radius * 2.45, Color(bg, 0.34 + 0.16 * pulse))
	draw_colored_polygon(_poly(center + Vector2(0.0, radius * 0.18), radius + 1.0, edges, rot0), Color(0.01, 0.03, 0.08, 0.55))
	draw_colored_polygon(_poly(center, radius + 4.2, edges, rot0), OUTLINE)
	draw_colored_polygon(_poly(center, radius, edges, rot0), bg)
	# bottom bevel + glossy top highlight
	draw_colored_polygon(_poly(center + Vector2(0.0, radius * 0.10), radius * 0.84, edges, rot0), Color(0.05, 0.08, 0.16, 0.18))
	draw_colored_polygon(_poly(center + Vector2(-radius * 0.16, -radius * 0.24), radius * 0.56, edges, rot0), Color(1.0, 1.0, 1.0, 0.24))
	draw_circle(center + Vector2(-radius * 0.36, -radius * 0.44), maxf(1.6, radius * 0.105), Color(1.0, 1.0, 1.0, 0.6))
	var txt := str(v)
	# quantise to 4 px steps so the pulsing block radius doesn't spawn a new glyph atlas per beat
	var fs: int = maxi(8, int(round(radius * (1.0 if txt.length() <= 2 else 0.68) / 4.0)) * 4)
	var tw: float = UI_FONT.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var asc := UI_FONT.get_ascent(fs)
	var desc := UI_FONT.get_descent(fs)
	var fg: Color = look["fg"]
	draw_string(UI_FONT, center + Vector2(-tw * 0.5 + 1.4, (asc - desc) * 0.5 + 1.8), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.02, 0.05, 0.10, 0.28))
	draw_string(UI_FONT, center + Vector2(-tw * 0.5, (asc - desc) * 0.5), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, fg)


func _draw_confetti(u: float) -> void:
	for p in _confetti:
		var life: float = float(p["life"])
		var a: float = clampf(life / 0.55, 0.0, 1.0)
		var col: Color = p["col"]
		var pos: Vector2 = p["p"]
		var sz: float = float(p["size"])
		var rot: float = float(p["rot"])
		if int(p["shape"]) == 2:
			_glow(pos, sz * 2.8, Color(col, 0.32 * a))
			draw_circle(pos, sz * 0.52, Color(col, a))
			continue
		var d := Vector2(cos(rot), sin(rot))
		var n := Vector2(-d.y, d.x)
		if int(p["shape"]) == 0:
			# spinning rectangle
			var hw: float = sz * 1.25
			var hh: float = sz * 0.55 * (0.45 + 0.55 * absf(cos(rot * 1.7)))
			draw_colored_polygon(PackedVector2Array([pos - d * hw - n * hh, pos + d * hw - n * hh, pos + d * hw + n * hh, pos - d * hw + n * hh]), Color(col, a))
		else:
			# triangle streamer
			draw_colored_polygon(PackedVector2Array([pos - d * sz, pos + d * sz * 0.6 - n * sz * 0.7, pos + d * sz * 0.6 + n * sz * 0.7]), Color(col, a))


func _draw_marquee(w: float, h: float, u: float, beat: float) -> void:
	# chasing arcade-cabinet bulbs around the whole viewport
	var inset: float = 11.0 * u
	var spacing: float = 45.0 * u
	var idx: int = 0
	var nx: int = maxi(2, int((w - 2.0 * inset) / spacing) + 1)
	for row in 2:
		var y: float = inset if row == 0 else h - inset
		for i in nx:
			_draw_bulb(Vector2(lerpf(inset, w - inset, float(i) / float(nx - 1)), y), idx, u, beat)
			idx += 1
	var ny: int = maxi(1, int((h - 2.0 * inset - 2.0 * spacing) / spacing))
	for side in 2:
		var x: float = inset if side == 0 else w - inset
		for i in ny:
			var y: float = inset + spacing + (h - 2.0 * inset - 2.0 * spacing) * float(i) / float(maxi(1, ny - 1))
			_draw_bulb(Vector2(x, y), idx, u, beat)
			idx += 1


func _draw_bulb(p: Vector2, idx: int, u: float, beat: float) -> void:
	var base_col: Color = BULB_COLS[idx % BULB_COLS.size()]
	var sweep: float = 0.5 + 0.5 * sin(TAU * beat * 0.5 - float(idx) * 0.56)
	var g: float = 0.22 + 0.78 * sweep * sweep
	_glow(p, (13.0 + 9.0 * g) * u, Color(base_col, 0.22 + 0.42 * g))
	draw_circle(p, 5.7 * u, Color("#07121f"))
	draw_circle(p, 4.1 * u, Color(base_col.lerp(Color.WHITE, 0.12 + 0.34 * g), 0.72 + 0.28 * g))
	draw_circle(p + Vector2(-1.2, -1.2) * u, 1.25 * u, Color(1.0, 1.0, 1.0, 0.55 + 0.25 * g))
