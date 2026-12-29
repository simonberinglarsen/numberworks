extends Control
## Renders the active floor (cute chunky style) and handles pointer input.
## Touch on phones arrives here as emulated mouse events (project setting emulate_mouse_from_touch).

var main = null

const UI_FONT = preload("res://assets/fonts/LilitaOne-Regular.ttf")

var cell_px: float = 66.0
var origin: Vector2 = Vector2.ZERO

var _dragging: bool = false
var _erasing: bool = false
var _path: Array = []
var _last_cell: Vector2i = Vector2i(-1, -1)

# machine dragging (BELT tool: press on a machine, drag it to a new spot, release to drop)
var _machine_drag: MachineData = null
var _machine_press_cell: Vector2i = Vector2i(-1, -1)
var _machine_drag_active: bool = false
var _machine_target: Vector2i = Vector2i.ZERO

# particles + little juice animations (view-space, dt-driven so they keep moving while paused)
var _parts: Array = []
var _time: float = 0.0
var _op_flash: Dictionary = {}
var _dup_flash: Dictionary = {}
var _bucket_pulse: Dictionary = {}
var _pool_flash: Dictionary = {}
var _pin_flash: Dictionary = {}
# screen shake (applied as a draw transform for the board; the background stays put)
var _shake_amp: float = 0.0
var _shake_time: float = 0.0
var _shake_dur: float = 1.0
var _shake_punch: float = 0.0     # extra zoom-punch (e.g. 0.03 = board swells 3% and settles)
var _shake_scale: float = 1.0
var _shake_off: Vector2 = Vector2.ZERO
# particle budget: finite on every device; starts leaner on phones and auto-thins if a frame is slow
var _max_parts: int = 640
var _dense: float = 1.0
var _base_dense: float = 1.0
var _slow_frames: int = 0
var _fast_frames: int = 0
var _lite: bool = false
const FX_SPARK := Color("#fff6c8")

# ------------------------------------------------------------------ palette

const COL_FRAME := Color("#12303a")     # around the board / behind everything
const OUTLINE := Color("#23343f")       # chunky dark outline used on every object
const GRASS_A := Color("#96e3b7")
const GRASS_B := Color("#86d9aa")
const GRASS_TUFT := Color("#70c896")
const WORK_A := Color("#9ed0e2")
const WORK_B := Color("#8fc4d8")
const WORK_TUFT := Color("#7fb6cc")

# belts: teal ribbed tube with cyan side rails (like the animated conveyor belt kit)
const BELT_OUTLINE := Color("#153a40")
const BELT_RAIL := Color("#8fe0da")
const BELT_TUBE := Color("#2c686d")
const BELT_RIB := Color("#8ff0e8")
const BELT_RIB_DARK := Color("#1b464c")
const BRANCH_COL := Color("#ffd23f")

# items
const ITEM_CREAM := Color("#fff3d1")
const ITEM_TEXT := Color("#23343f")
const BLOCK_BG := {51: Color("#ff6b6b"), 79: Color("#ffd23f"), 0: Color("#fbfbf2"), 99: Color("#5b6b8c")}
const BLOCK_FG := {51: Color("#ffffff"), 79: Color("#3f2c08"), 0: Color("#23343f"), 99: Color("#ffffff")}
const PASTELS := [Color("#bfe9ff"), Color("#d8c8ff"), Color("#ffd4a8"), Color("#c5f2c2")]

# machines / machines parts
const TEAL := Color("#6fd3c7")
const TEAL_DARK := Color("#2d5f66")
const TEAL_PANEL := Color("#fff3d1")
const YELLOW := Color("#ffd23f")
const YELLOW_TEXT := Color("#33270a")
const FEM_BADGE := Color("#ffc2d1")     # name badge for machines with a female name
const DUP_BODY := Color("#ff9d6c")
const PIN_IN_COL := Color("#35b5a6")
const PIN_OUT_COL := Color("#ffb24a")
const LIGHT_OK := Color("#37d67a")

# crates / trash
const WOOD := Color("#dcb97c")
const WOOD_LIGHT := Color("#eccf98")
const WOOD_LINE := Color("#c7a062")
const TRASH_BODY := Color("#7c8ea6")
const TRASH_LID := Color("#51627a")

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


# ------------------------------------------------------------------ frame loop

func _ready() -> void:
	set_process(true)
	# Phones (incl. iOS/Android browsers) get a leaner particle budget; still flashy, fewer dots.
	if OS.has_feature("mobile") or OS.has_feature("web_ios") or OS.has_feature("web_android"):
		_lite = true
		_max_parts = 420
		_dense = 0.68
		_base_dense = _dense
	Sim.fx.connect(_on_sim_fx)
	Sim.floor_changed.connect(_on_floor_changed_fx)
	Sim.win_reached.connect(_on_win_fx)


func _process(delta: float) -> void:
	_time += delta
	# auto-throttle: if frames run slower than ~37 fps, thin particle counts a notch; creep back when fast
	if delta > 0.027:
		_slow_frames += 1
		_fast_frames = 0
		if _slow_frames >= 20 and _dense > 0.42:
			_dense = maxf(0.42, _dense - 0.12)
			_max_parts = maxi(260, int(_max_parts * 0.85))
			_slow_frames = 0
	elif delta < 0.019:
		_fast_frames += 1
		_slow_frames = 0
		if _fast_frames >= 150 and _dense < _base_dense:
			_dense = minf(_base_dense, _dense + 0.08)
			_fast_frames = 0
	_update_shake(delta)
	_update_particles(delta)
	queue_redraw()


## Scale a particle burst count by the current density budget (keeps bursts readable on phones).
func _pn(base: int) -> int:
	return maxi(1, int(round(float(base) * _dense)))


func _update_shake(delta: float) -> void:
	if _shake_time <= 0.0:
		_shake_off = Vector2.ZERO
		_shake_scale = 1.0
		_shake_amp = 0.0
		_shake_punch = 0.0
		return
	_shake_time -= delta
	var k: float = clampf(_shake_time / maxf(_shake_dur, 0.001), 0.0, 1.0)
	# decaying wobble + random jitter: a directional thump you can feel, not just buzz
	var wobble := Vector2(sin(_time * 92.0), cos(_time * 77.0)) * 0.65
	var jitter := Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * 0.75
	_shake_off = (wobble + jitter) * _shake_amp * k
	_shake_scale = 1.0 + _shake_punch * k
	if _shake_time <= 0.0:
		_shake_off = Vector2.ZERO
		_shake_scale = 1.0
		_shake_amp = 0.0
		_shake_punch = 0.0


## Kick the screen: amp = max pixel offset, dur = seconds to settle, punch = brief zoom swell
## (0.03 = board swells 3% from its centre and settles back). Strong enough to really feel.
func _add_shake(amp: float, dur: float, punch: float = 0.0) -> void:
	if amp >= _shake_amp or _shake_time <= 0.0:
		_shake_amp = amp
		_shake_dur = dur
		_shake_time = dur
		_shake_punch = punch
	elif dur > _shake_time:
		_shake_time = dur


func _on_floor_changed_fx() -> void:
	_parts.clear()
	_op_flash.clear()
	_dup_flash.clear()
	_bucket_pulse.clear()
	_pool_flash.clear()
	_pin_flash.clear()
	_shake_amp = 0.0
	_shake_time = 0.0
	_shake_punch = 0.0
	_shake_off = Vector2.ZERO
	_shake_scale = 1.0
	cancel_drag()


# ------------------------------------------------------------------ layout / input mapping

func _update_layout() -> void:
	cell_px = minf(size.x / float(FactoryFloor.W), size.y / float(FactoryFloor.H))
	origin = Vector2((size.x - cell_px * FactoryFloor.W) * 0.5, (size.y - cell_px * FactoryFloor.H) * 0.5)


func cell_rect(p: Vector2i) -> Rect2:
	return Rect2(origin + Vector2(p.x, p.y) * cell_px, Vector2(cell_px, cell_px))


func cell_at(pos: Vector2) -> Vector2i:
	_update_layout()
	if cell_px <= 0.0:
		return Vector2i(-1, -1)
	var v: Vector2 = (pos - origin) / cell_px
	return Vector2i(int(floor(v.x)), int(floor(v.y)))


func cancel_drag() -> void:
	_dragging = false
	_erasing = false
	_machine_drag = null
	_machine_drag_active = false
	_path.clear()
	queue_redraw()


# ------------------------------------------------------------------ input

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_pointer_down(event.position)
		else:
			_pointer_up(event.position)
		accept_event()
	elif event is InputEventMouseMotion:
		if _dragging:
			_pointer_move(event.position)
			accept_event()
		elif _erasing:
			_pointer_erase_move(event.position)
			accept_event()
		elif _machine_drag != null:
			_pointer_machine_move(event.position)
			accept_event()


func _pointer_down(pos: Vector2) -> void:
	_update_layout()
	var c := cell_at(pos)
	var f: FactoryFloor = Sim.active_floor()
	if f == null or not f.in_bounds(c) or main == null:
		return
	if main.tool == "belt":
		# pressing on a placed machine's body arms a drag: move the finger to drag it, or release
		# without moving (tap) to enter its interior. Pin tiles are not grab handles: dragging
		# from a pin keeps laying belts out of the machine.
		var cc := f.cell(c)
		if cc.type == GridCell.T.MACHINE and cc.machine != null and cc.machine.parent_floor == f:
			_machine_drag = cc.machine
			_machine_press_cell = c
			_machine_drag_active = false
			_machine_target = cc.machine.top_left
			queue_redraw()
			return
		_dragging = true
		_path = [c]
		_last_cell = c
		queue_redraw()
	elif main.tool == "erase":
		# erase works as a paint brush: erase the cell under the finger, then every cell dragged over
		_erasing = true
		_last_cell = c
		main.handle_tap(c)
	else:
		main.handle_tap(c)


## Cells crossed when moving from one cell to another, one 4-connected step at a time
## (excludes `from`, includes `to`).
func _line_cells(from: Vector2i, to: Vector2i) -> Array:
	var res: Array = []
	var cur := from
	var guard := 0
	while cur != to and guard < 48:
		guard += 1
		var dx: int = to.x - cur.x
		var dy: int = to.y - cur.y
		if absi(dx) >= absi(dy):
			if dx != 0:
				cur = Vector2i(cur.x + signi(dx), cur.y)
			else:
				cur = Vector2i(cur.x, cur.y + signi(dy))
		else:
			if dy != 0:
				cur = Vector2i(cur.x, cur.y + signi(dy))
			else:
				cur = Vector2i(cur.x + signi(dx), cur.y)
		res.append(cur)
	return res


func _pointer_move(pos: Vector2) -> void:
	_update_layout()
	var c := cell_at(pos)
	var f: FactoryFloor = Sim.active_floor()
	if f == null or not f.in_bounds(c):
		return
	if c == _last_cell:
		return
	for step in _line_cells(_last_cell, c):
		if not _path.has(step):
			_path.append(step)
	_last_cell = c
	queue_redraw()


func _pointer_erase_move(pos: Vector2) -> void:
	_update_layout()
	var c := cell_at(pos)
	var f: FactoryFloor = Sim.active_floor()
	if f == null or not f.in_bounds(c):
		return
	if c == _last_cell:
		return
	for step in _line_cells(_last_cell, c):
		main.erase_drag_cell(step)
	_last_cell = c


## Dragging a machine: once the finger leaves the cell where it pressed, the machine ghost
## follows the finger snapped to the grid (target top-left = old top-left + cell delta).
func _pointer_machine_move(pos: Vector2) -> void:
	if _machine_drag == null:
		return
	_update_layout()
	var c := cell_at(pos)
	var f: FactoryFloor = Sim.active_floor()
	if f == null:
		return
	if not _machine_drag_active:
		if c == _machine_press_cell:
			return
		_machine_drag_active = true
	var cc := Vector2i(clampi(c.x, 0, FactoryFloor.W - 1), clampi(c.y, 0, FactoryFloor.H - 1))
	_machine_target = _machine_drag.top_left + (cc - _machine_press_cell)
	queue_redraw()


func _pointer_up(pos: Vector2) -> void:
	if _erasing:
		_pointer_erase_move(pos)
		_erasing = false
		return
	if _machine_drag != null:
		if _machine_drag_active:
			_pointer_machine_move(pos)
			var md: MachineData = _machine_drag
			var tgt: Vector2i = _machine_target
			_machine_drag = null
			_machine_drag_active = false
			queue_redraw()
			if main != null:
				main.handle_machine_drop(md, tgt)
		else:
			_machine_drag = null
			queue_redraw()
			if main != null:
				main.handle_belt_tap(_machine_press_cell)
		return
	if not _dragging:
		return
	_pointer_move(pos)
	_dragging = false
	var pth := _path.duplicate()
	_path.clear()
	queue_redraw()
	if main == null:
		return
	if pth.size() >= 2:
		main.handle_path(pth)
	elif pth.size() == 1:
		main.handle_belt_tap(pth[0])


# ------------------------------------------------------------------ drawing primitives

# rounded-rect styleboxes cached by (colour, radius, border): the floor draws hundreds of them
# every frame, and building a fresh StyleBoxFlat (+ its RenderingServer canvas item) each time was
# a large slice of the per-frame CPU cost on phones. Alpha is quantised to 1/32 steps so pulsing
# flashes reuse the same stylebox instead of spawning a new key every frame.
var _sb_cache: Dictionary = {}

func _rrect(rect: Rect2, color: Color, radius: int, border_color: Color = Color(0, 0, 0, 0), border_w: int = 0) -> void:
	var q := Color(color.r, color.g, color.b, roundf(color.a * 32.0) / 32.0)
	var bq: Color = Color(border_color.r, border_color.g, border_color.b, roundf(border_color.a * 32.0) / 32.0) if border_w > 0 else Color(0, 0, 0, 0)
	var key: String = "%d|%d|%d|%d" % [q.to_rgba32(), radius, border_w, bq.to_rgba32()]
	var sb: StyleBoxFlat = _sb_cache.get(key, null)
	if sb == null:
		if _sb_cache.size() > 480:
			_sb_cache.clear()
		sb = StyleBoxFlat.new()
		sb.bg_color = q
		sb.set_corner_radius_all(radius)
		sb.corner_detail = 6
		if border_w > 0:
			sb.border_color = bq
			sb.set_border_width_all(border_w)
		_sb_cache[key] = sb
	draw_style_box(sb, rect)


## Short palette of font sizes actually rasterised in the floor view. Godot keeps a glyph atlas
## texture per (font, size) and each atlas page costs several MB on the web, so every dynamic
## size is snapped to this palette and "pop" animations scale via the draw transform instead of
## changing the font size every frame (that used to pile up 100+ MB of texture memory).
const FS_PALETTE := [12, 16, 20, 24, 28, 32, 36, 44, 52, 60, 72, 84]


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
	fsize = _snap_fs(float(fsize))
	var font: Font = UI_FONT
	var asc := font.get_ascent(fsize)
	var desc := font.get_descent(fsize)
	var y := rect.position.y + (rect.size.y - (asc + desc)) * 0.5 + asc
	draw_string(font, Vector2(rect.position.x, y), text, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, fsize, color)


func _circle(center: Vector2, radius: float, color: Color, border_color: Color = Color(0, 0, 0, 0), border_w: float = 0.0) -> void:
	draw_circle(center, radius, color)
	if border_w > 0.0:
		draw_arc(center, radius - border_w * 0.5, 0.0, TAU, 20, border_color, border_w, true)


## Soft two-layer drop shadow under a chunky object (drawn before the object itself).
func _shadow(rect: Rect2, radius: int, depth: float = -1.0, alpha: float = 0.26) -> void:
	if depth < 0.0:
		depth = cell_px * 0.075
	var sh := Color(0.03, 0.09, 0.12)
	_rrect(Rect2(rect.position + Vector2(0.0, depth), rect.size), Color(sh, alpha * 0.55), radius)
	_rrect(Rect2(rect.position + Vector2(0.0, depth * 0.5), rect.size), Color(sh, alpha), radius)


# ------------------------------------------------------------------ main draw

func _draw() -> void:
	_update_layout()
	draw_rect(Rect2(Vector2.ZERO, size), COL_FRAME)
	var f: FactoryFloor = Sim.active_floor()
	if f == null:
		return
	# screen shake: the board + everything on it wobbles and zoom-punches around its centre
	var piv: Vector2 = size * 0.5
	draw_set_transform(piv * (1.0 - _shake_scale) + _shake_off, 0.0, Vector2(_shake_scale, _shake_scale))
	_draw_board(f)
	_draw_belts(f)
	for y in FactoryFloor.H:
		for x in FactoryFloor.W:
			var p := Vector2i(x, y)
			var c := f.cell(p)
			match c.type:
				GridCell.T.POOL:
					_draw_pool(p, c)
				GridCell.T.BUCKET:
					_draw_bucket(p, c)
				GridCell.T.TRASH:
					_draw_trash(p)
				GridCell.T.OP:
					_draw_op(p, c, f)
				GridCell.T.DUP:
					_draw_dup(p, c)
				GridCell.T.PIN_IN, GridCell.T.PIN_OUT:
					if f.parent_machine != null:
						_draw_pin_tile(p, c)
	for m in f.machines:
		_draw_machine(f, m)
	_draw_items(f)
	_draw_branch_markers(f)
	if _machine_drag != null and _machine_drag_active:
		_draw_machine_ghost(f, _machine_drag, _machine_target)
	if _dragging and _path.size() > 0:
		_draw_preview()
	if _parts.size() > 0:
		_draw_particles()
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# ------------------------------------------------------------------ board (checkered ground)

func _draw_board(f: FactoryFloor) -> void:
	var inner: bool = f.depth > 0
	var a: Color = WORK_A if inner else GRASS_A
	var b: Color = WORK_B if inner else GRASS_B
	var tuft: Color = WORK_TUFT if inner else GRASS_TUFT
	var gr := Rect2(origin, Vector2(FactoryFloor.W, FactoryFloor.H) * cell_px)
	draw_rect(gr.grow(5.0), OUTLINE)
	for y in FactoryFloor.H:
		for x in FactoryFloor.W:
			var r := cell_rect(Vector2i(x, y))
			draw_rect(r, a if ((x + y) & 1) == 0 else b)
			# tiny three-dot clover on some cells for a bit of hand-made charm
			if ((x * 7 + y * 13 + x * y) % 11) == 0:
				var ctr := r.get_center() + Vector2(cell_px * 0.20, cell_px * 0.22)
				draw_circle(ctr, cell_px * 0.040, tuft)
				draw_circle(ctr + Vector2(-cell_px * 0.075, 0.0), cell_px * 0.032, tuft)
				draw_circle(ctr + Vector2(0.0, -cell_px * 0.075), cell_px * 0.032, tuft)


# ------------------------------------------------------------------ belts

func _belt_out_dirs(c: GridCell) -> Array:
	var res: Array = []
	if c.dir >= 0:
		res.append(c.dir)
	if c.alt_dir >= 0 and c.alt_dir != c.dir:
		res.append(c.alt_dir)
	return res


func _draw_belts(f: FactoryFloor) -> void:
	# Teal ribbed conveyor tube with bright side rails (like the animated conveyor belt kit):
	#   1) dark outline lane, 2) cyan rail band, 3) dark teal tube, 4) sliding rib arcs.
	var r_in: float = cell_px * 0.27
	var rail_w: float = cell_px * 0.055
	var edge_w: float = maxf(2.5, cell_px * 0.05)
	var outer_r: float = r_in + rail_w + edge_w
	var mid_r: float = r_in + rail_w
	var stub_dist: float = cell_px * 0.5 - outer_r
	# soft ground shadow under the whole tube network first
	_belt_layer(f, outer_r, Color(0.03, 0.09, 0.12, 0.24), stub_dist, Vector2(0.0, cell_px * 0.065))
	_belt_layer(f, outer_r, BELT_OUTLINE, stub_dist)
	_belt_layer(f, mid_r, BELT_RAIL, stub_dist)
	_belt_layer(f, r_in, BELT_TUBE, stub_dist)
	# sliding ribs: only tiles that actually move animate; stalled tiles keep their phase frozen,
	# and Sim.tick_progress() stays constant while the game is paused
	var prog: float = Sim.tick_progress()
	for y in FactoryFloor.H:
		for x in FactoryFloor.W:
			var p := Vector2i(x, y)
			var c := f.cell(p)
			if c.type != GridCell.T.BELT:
				continue
			var phase: float = c.anim_t
			if not c.blocked:
				phase += prog - 1.0
			var ctr := cell_rect(p).get_center()
			for d in _belt_out_dirs(c):
				_draw_ribs(f, p, ctr, d, phase)


## Tiles that push blocks onto adjacent belts (so a belt next to them should connect flush to
## them, like the belt entrances into a machine).
func _is_belt_source(f: FactoryFloor, nc: GridCell) -> bool:
	# Same pin ownership rules as the simulation (_pin_is_own): this floor's OWN in pin tiles
	# are sources, this floor's OWN out pin tiles are sinks; pins of machines PLACED ON this
	# floor (world machines, or nested machines on an interior floor) are the other way round.
	# Sources feed adjacent belts, so those belts get a flat/flush entrance under the source.
	match nc.type:
		GridCell.T.POOL, GridCell.T.OP, GridCell.T.DUP:
			return true
		GridCell.T.PIN_OUT:
			return nc.machine != null and nc.machine != f.parent_machine
		GridCell.T.PIN_IN:
			return nc.machine != null and nc.machine == f.parent_machine
	return false


## One solid layer of the belt lane: round joints at tile centres plus a segment for every
## outgoing direction, and flush connectors to any adjacent source that feeds this belt.
func _belt_layer(f: FactoryFloor, radius: float, color: Color, stub_dist: float, shift: Vector2 = Vector2.ZERO) -> void:
	for y in FactoryFloor.H:
		for x in FactoryFloor.W:
			var p := Vector2i(x, y)
			var c := f.cell(p)
			if c.type != GridCell.T.BELT:
				continue
			var ctr := cell_rect(p).get_center() + shift
			draw_circle(ctr, radius, color)
			var outs := _belt_out_dirs(c)
			for d in outs:
				var v: Vector2 = Vector2(FactoryFloor.DIRS[d])
				var np: Vector2i = p + FactoryFloor.DIRS[d]
				var end_c: Vector2
				if f.in_bounds(np) and f.cell(np).type != GridCell.T.EMPTY:
					# Runs through to the neighbour's centre. If that neighbour is a belt the lane
					# continues into it; if it is a machine pin / op / d1 / bucket / trash / pool,
					# the tile is drawn afterwards on top, so the tube meets it flush ("close up")
					# instead of ending in a rounded stub before it.
					end_c = ctr + v * cell_px
				else:
					# loose end / edge of the floor: rounded cap inside this tile
					end_c = ctr + v * stub_dist
				draw_line(ctr, end_c, color, radius * 2.0, true)
				draw_circle(end_c, radius, color)
			# flush entrance from a source (machine output pin, interior input pin tile, pool,
			# operator, d1): the tile is drawn on top, so the tube meets its box with no gap and
			# no rounded end
			for d in 4:
				if outs.has(d):
					continue
				var np2: Vector2i = p + FactoryFloor.DIRS[d]
				if not f.in_bounds(np2):
					continue
				var nc := f.cell(np2)
				if nc.type == GridCell.T.BELT or nc.type == GridCell.T.EMPTY:
					continue
				if _is_belt_source(f, nc):
					var v2: Vector2 = Vector2(FactoryFloor.DIRS[d])
					var end2: Vector2 = ctr + v2 * cell_px
					draw_line(ctr, end2, color, radius * 2.0, true)
					draw_circle(end2, radius, color)


## Is there an upstream belt on the opposite side pushing along direction d into this tile?
func _belt_has_incoming(f: FactoryFloor, p: Vector2i, d: int) -> bool:
	var up: Vector2i = p - FactoryFloor.DIRS[d]
	if not f.in_bounds(up):
		return false
	var uc := f.cell(up)
	if uc.type != GridCell.T.BELT:
		return false
	return uc.dir == d or uc.alt_dir == d


## Sliding rib arcs inside the tube, like the "bubbles" on the reference conveyor: two curved
## ribs per tile that travel 1 tile per tick along `dir`. They bulge forward (so they also show
## the direction) and fade near the edges, handing over seamlessly to the neighbours' ribs.
## Extents are clipped so the ribs never leave the tube:
##  - backwards: full tile only when the lane comes straight from the opposite side; at a
##    turn or a belt start the ribs stay inside the round joint at the tile centre;
##  - forwards: full tile when the next cell carries the lane on (belt or flush target);
##    at a dead-end stub they stop before the rounded cap at the tile edge.
func _draw_ribs(f: FactoryFloor, p: Vector2i, center: Vector2, dir: int, phase: float) -> void:
	if dir < 0:
		return
	var v: Vector2 = Vector2(FactoryFloor.DIRS[dir])
	var perp := Vector2(-v.y, v.x)
	var r_rib: float = cell_px * 0.27 * 0.82
	var bulge: float = cell_px * 0.17
	var o_min: float = -0.5 if _belt_has_incoming(f, p, dir) else -0.10
	var np: Vector2i = p + FactoryFloor.DIRS[dir]
	var continues: bool = f.in_bounds(np) and f.cell(np).type != GridCell.T.EMPTY
	var o_max: float = 0.5 if continues else (0.5 - bulge / cell_px - 0.03)
	var fade: float = 0.14
	var q: float = phase * 2.0 - floor(phase * 2.0)
	var segs := 8
	for n in 2:
		var o: float = -0.5 + 0.5 * (q + float(n))   # -0.5 .. +0.5 tiles along the lane
		if o < o_min or o > o_max:
			continue
		var alpha: float = clampf(minf((o - o_min) / fade, (o_max - o) / fade), 0.0, 1.0)
		if alpha <= 0.02:
			continue
		var base: Vector2 = center + v * (o * cell_px)
		for pass_i in 2:
			# dark shadow arc first (slightly behind), then the lighter rib arc on top
			var shift: Vector2 = v * (cell_px * (-0.030 if pass_i == 0 else 0.0))
			var col: Color = BELT_RIB_DARK if pass_i == 0 else BELT_RIB
			col.a *= alpha
			var pts := PackedVector2Array()
			for i in segs + 1:
				var th: float = -PI * 0.5 + PI * float(i) / float(segs)
				pts.append(base + shift + perp * (r_rib * sin(th)) + v * (bulge * cos(th)))
			draw_polyline(pts, col, maxf(2.0, cell_px * (0.050 if pass_i == 0 else 0.036)), true)


func _chevron(center: Vector2, dir: int, color: Color, scale_f: float = 1.0) -> void:
	if dir < 0:
		return
	var v: Vector2 = Vector2(FactoryFloor.DIRS[dir])
	var perp := Vector2(-v.y, v.x)
	var tip := center + v * cell_px * 0.13 * scale_f
	var back := center - v * cell_px * 0.08 * scale_f
	var w1 := back + perp * cell_px * 0.13 * scale_f
	var w2 := back - perp * cell_px * 0.13 * scale_f
	draw_polyline(PackedVector2Array([w1, tip, w2]), color, maxf(2.5, cell_px * 0.06 * scale_f), true)


# ------------------------------------------------------------------ tiles

func _draw_pool(p: Vector2i, c: GridCell) -> void:
	var box := cell_rect(p).grow(-cell_px * 0.07)
	# pulse + teal glow every time the pool emits a block
	var pulse: float = 0.0
	if _pool_flash.has(p):
		pulse = clampf(1.0 - (_time - float(_pool_flash[p])) / 0.36, 0.0, 1.0)
	if pulse > 0.0:
		draw_circle(box.get_center(), box.size.x * (0.62 + 0.30 * (1.0 - pulse)), Color(0.70, 0.98, 0.95, 0.42 * pulse))
		box = box.grow(pulse * cell_px * 0.045)
	_shadow(box, int(cell_px * 0.22))
	_rrect(box, TEAL, int(cell_px * 0.22), OUTLINE, 3)
	# corner rivets
	for k in [Vector2(0.17, 0.18), Vector2(0.83, 0.18), Vector2(0.17, 0.80), Vector2(0.83, 0.80)]:
		draw_circle(box.position + Vector2(box.size.x * k.x, box.size.y * k.y), cell_px * 0.045, TEAL_DARK)
	# cream display with the digit
	var panel := Rect2(box.position.x + box.size.x * 0.19, box.position.y + box.size.y * 0.20, box.size.x * 0.62, box.size.y * 0.60)
	_rrect(panel, TEAL_PANEL, int(cell_px * 0.15), OUTLINE, 2)
	_text(str(c.digit), panel, int(cell_px * 0.44), ITEM_TEXT)


func _draw_bucket(p: Vector2i, c: GridCell) -> void:
	var col: Color = BUCKET_COLORS.get(c.color_name, Color.WHITE)
	var box := cell_rect(p).grow(-cell_px * 0.04)
	var full: bool = c.count >= c.need
	# pulse when a block was just counted: 1 -> 0 over 0.3 s (drives glow ring + pill bump)
	var pk: String = "%d,%d" % [p.x, p.y]
	var pulse: float = 0.0
	if _bucket_pulse.has(pk):
		pulse = clampf(1.0 - (_time - float(_bucket_pulse[pk])) / 0.45, 0.0, 1.0)
	if pulse > 0.0:
		var gc: Color = BUCKET_COLORS.get(c.color_name, Color.WHITE)
		gc.a = 0.55 * pulse
		draw_circle(box.get_center(), box.size.x * (0.60 + 0.32 * (1.0 - pulse)), gc)
	_shadow(box, int(cell_px * 0.18))
	_rrect(box, WOOD, int(cell_px * 0.18), OUTLINE, 3)
	var inner := box.grow(-cell_px * 0.085)
	_rrect(inner, WOOD_LIGHT, int(cell_px * 0.10))
	# plank lines
	for k in [0.36, 0.68]:
		var ly: float = inner.position.y + inner.size.y * float(k)
		draw_line(Vector2(inner.position.x + 3.0, ly), Vector2(inner.end.x - 3.0, ly), WOOD_LINE, maxf(1.5, cell_px * 0.028), true)
	# target number
	_text(str(c.target), Rect2(inner.position.x, inner.position.y, inner.size.x, inner.size.y * 0.56), int(cell_px * 0.36), Color("#3a2a14"))
	# counter pill: the bucket colour plus the running count (buckets accept matching numbers
	# forever, +1 for every delivered block)
	var gw := inner.size.x * 0.76
	var gh := cell_px * 0.21
	var gr := Rect2(inner.position.x + (inner.size.x - gw) * 0.5, inner.position.y + inner.size.y * 0.64, gw, gh)
	var has_any: bool = c.count > 0
	var pill_col: Color = col if has_any else Color("#4a3620")
	var pill_txt: Color = BUCKET_TEXT.get(c.color_name, ITEM_TEXT) if has_any else Color("#cdb994")
	if pulse > 0.0:
		# bump the pill and pop a short-lived ring around it
		gr = gr.grow(pulse * cell_px * 0.06)
		gh = gr.size.y
		draw_arc(gr.get_center(), gr.size.x * 0.5 + cell_px * 0.14 * (1.0 - pulse), 0.0, TAU, 28, Color(col.lightened(0.25), 0.9 * pulse), maxf(2.5, cell_px * 0.075 * pulse), true)
	_rrect(gr, pill_col, int(gh * 0.5), OUTLINE, 2)
	# goal progress: collected / required (buckets keep counting past the goal until the level ends)
	var cnt_txt := "%d/%d" % [c.count, c.need]
	var cnt_len: int = cnt_txt.length()
	var cnt_fs := int(cell_px * (0.19 if cnt_len <= 4 else (0.16 if cnt_len == 5 else (0.132 if cnt_len == 6 else 0.11))))
	_text(cnt_txt, gr, cnt_fs, pill_txt)
	# gold corner brackets
	var cs := cell_px * 0.13
	for k in [Vector2(inner.position.x, inner.position.y), Vector2(inner.end.x - cs, inner.position.y), Vector2(inner.position.x, inner.end.y - cs), Vector2(inner.end.x - cs, inner.end.y - cs)]:
		_rrect(Rect2(k, Vector2(cs, cs)), YELLOW, int(cs * 0.3), OUTLINE, 2)
	# filled check mark
	if full:
		var ck := Vector2(inner.end.x - cell_px * 0.28, inner.position.y + cell_px * 0.20)
		var pts := PackedVector2Array([ck + Vector2(-cell_px * 0.09, 0.0), ck + Vector2(-cell_px * 0.02, cell_px * 0.08), ck + Vector2(cell_px * 0.11, -cell_px * 0.08)])
		draw_polyline(pts, Color("#1f8a70"), maxf(3.0, cell_px * 0.065), true)


func _draw_trash(p: Vector2i) -> void:
	var box := cell_rect(p).grow(-cell_px * 0.09)
	_shadow(box, int(cell_px * 0.17))
	_rrect(box, TRASH_BODY, int(cell_px * 0.17), OUTLINE, 3)
	# lid
	var lid := Rect2(box.position.x - cell_px * 0.035, box.position.y - cell_px * 0.02, box.size.x + cell_px * 0.07, box.size.y * 0.24)
	_rrect(lid, TRASH_LID, int(cell_px * 0.10), OUTLINE, 3)
	# handle
	var hw := cell_px * 0.20
	_rrect(Rect2(lid.get_center().x - hw * 0.5, lid.position.y - cell_px * 0.055, hw, cell_px * 0.10), TRASH_LID, int(cell_px * 0.05), OUTLINE, 2)
	# ribs + label
	_text("TRASH", Rect2(box.position.x, box.position.y + box.size.y * 0.26, box.size.x, box.size.y * 0.66), int(cell_px * 0.16), Color("#eef3fa"))


func _op_glyph(op: String) -> String:
	if op == "*":
		return "×"
	if op == "/":
		return "÷"
	return op  # + and -


func _draw_op(p: Vector2i, c: GridCell, f: FactoryFloor) -> void:
	var box := cell_rect(p).grow(-cell_px * 0.07)
	# flash when the operator just fired: a warm halo + a little badge bump
	var fl: float = 0.0
	if _op_flash.has(p):
		fl = clampf(1.0 - (_time - float(_op_flash[p])) / 0.45, 0.0, 1.0)
	if fl > 0.0:
		draw_circle(box.get_center(), box.size.x * (0.56 + 0.34 * (1.0 - fl)), Color(1.0, 0.86, 0.36, 0.52 * fl))
	_shadow(box, int(cell_px * 0.22))
	_rrect(box, TEAL, int(cell_px * 0.22), OUTLINE, 3)
	for k in [Vector2(0.16, 0.14), Vector2(0.84, 0.14), Vector2(0.16, 0.72), Vector2(0.84, 0.72)]:
		draw_circle(box.position + Vector2(box.size.x * k.x, box.size.y * k.y), cell_px * 0.036, TEAL_DARK)
	# yellow badge with the operator glyph (nudged up to leave room for the input lights)
	var bw := box.size.x * 0.60
	var bh := box.size.y * 0.42
	var badge := Rect2(box.position.x + (box.size.x - bw) * 0.5, box.position.y + box.size.y * 0.11, bw, bh)
	if fl > 0.0:
		badge = badge.grow(fl * cell_px * 0.065)
	_rrect(badge, YELLOW.lightened(0.3 * fl), int(cell_px * 0.13), OUTLINE, 2)
	_text(_op_glyph(c.op), badge, int(cell_px * 0.32), YELLOW_TEXT)
	# lights along the bottom: one per input side in N, E, S, W order, then the output.
	#  faint dot  = no belt feeds that side
	#  dark ring  = belt connected, slot still waiting for its block
	#  yellow     = slot holds a block (or the output slot holds a result)
	var conn: Array = f.op_connected(p)
	var dot_r := cell_px * 0.047
	var dy := box.position.y + box.size.y * 0.81
	var slots := [0.12, 0.305, 0.49, 0.675, 0.86]
	var fills := [c.inval[0] != null, c.inval[1] != null, c.inval[2] != null, c.inval[3] != null, c.outbuf[0] != null]
	var conns := [conn[0], conn[1], conn[2], conn[3], true]
	for i in 5:
		var pos := Vector2(box.position.x + box.size.x * float(slots[i]), dy)
		if not conns[i]:
			draw_circle(pos, dot_r * 0.42, TEAL_DARK)
		elif fills[i]:
			_circle(pos, dot_r, YELLOW, OUTLINE, 1.5)
		else:
			_circle(pos, dot_r * 0.82, Color("#17454d"), OUTLINE, 1.5)


func _draw_dup(p: Vector2i, c: GridCell) -> void:
	var box := cell_rect(p).grow(-cell_px * 0.07)
	var fl: float = 0.0
	if _dup_flash.has(p):
		fl = clampf(1.0 - (_time - float(_dup_flash[p])) / 0.38, 0.0, 1.0)
	if fl > 0.0:
		draw_circle(box.get_center(), box.size.x * (0.54 + 0.28 * (1.0 - fl)), Color(1.0, 0.78, 0.5, 0.46 * fl))
	_shadow(box, int(cell_px * 0.22))
	_rrect(box, DUP_BODY.lightened(0.18 * fl), int(cell_px * 0.22), OUTLINE, 3)
	for k in [Vector2(0.16, 0.15), Vector2(0.84, 0.15), Vector2(0.16, 0.80), Vector2(0.84, 0.80)]:
		draw_circle(box.position + Vector2(box.size.x * k.x, box.size.y * k.y), cell_px * 0.038, Color("#a8502a"))
	var bw := box.size.x * 0.62
	var bh := box.size.y * 0.46
	var badge := Rect2(box.position.x + (box.size.x - bw) * 0.5, box.position.y + box.size.y * 0.14, bw, bh)
	if fl > 0.0:
		badge = badge.grow(fl * cell_px * 0.05)
	_rrect(badge, TEAL_PANEL, int(cell_px * 0.13), OUTLINE, 2)
	_text("d1", badge, int(cell_px * 0.30), ITEM_TEXT)
	# buffer lights: in, out0, out1
	var dot_r := cell_px * 0.05
	var dy := box.position.y + box.size.y * 0.80
	var xs := [box.position.x + box.size.x * 0.26, box.position.x + box.size.x * 0.50, box.position.x + box.size.x * 0.74]
	var filleds := [c.inbuf[0] != null, c.outbuf[0] != null, c.outbuf[1] != null]
	for i in 3:
		_circle(Vector2(xs[i], dy), dot_r, YELLOW if filleds[i] else Color("#a8502a"), OUTLINE, 1.5)


func _draw_pin_tile(p: Vector2i, c: GridCell) -> void:
	var box := cell_rect(p).grow(-cell_px * 0.10)
	var is_in: bool = c.type == GridCell.T.PIN_IN
	var col: Color = PIN_IN_COL if is_in else PIN_OUT_COL
	_shadow(box, int(cell_px * 0.20))
	_rrect(box, col, int(cell_px * 0.20), OUTLINE, 3)
	for k in [Vector2(0.16, 0.16), Vector2(0.84, 0.16), Vector2(0.16, 0.84), Vector2(0.84, 0.84)]:
		draw_circle(box.position + Vector2(box.size.x * k.x, box.size.y * k.y), cell_px * 0.032, OUTLINE)
	var label := ("i%d" if is_in else "o%d") % (c.pin_idx + 1)
	_text(label, box, int(cell_px * 0.26), ITEM_TEXT)


func _draw_machine(f: FactoryFloor, m: MachineData) -> void:
	var tl: Vector2i = m.top_left
	var outer := Rect2(origin + Vector2(tl.x, tl.y) * cell_px, Vector2(m.size.x, m.size.y) * cell_px)
	var box := outer.grow(-cell_px * 0.06)
	_shadow(box, int(cell_px * 0.26), cell_px * 0.095, 0.30)
	_rrect(box, TEAL, int(cell_px * 0.26), OUTLINE, 4)
	# corner rivets
	for k in [Vector2(0.05, 0.05), Vector2(0.95, 0.05), Vector2(0.05, 0.95), Vector2(0.95, 0.95)]:
		draw_circle(box.position + Vector2(box.size.x * k.x, box.size.y * k.y), cell_px * 0.045, TEAL_DARK)
	# pins
	for yy in m.size.y:
		for xx in 3:
			var fp := Vector2i(tl.x + xx, tl.y + yy)
			var fc := f.cell(fp)
			if fc.type == GridCell.T.PIN_IN or fc.type == GridCell.T.PIN_OUT:
				var pr := cell_rect(fp).grow(-cell_px * 0.20)
				var is_in: bool = fc.type == GridCell.T.PIN_IN
				var pcol: Color = PIN_IN_COL if is_in else PIN_OUT_COL
				if not is_in and _pin_flash.has(fp):
					var pfl: float = clampf(1.0 - (_time - float(_pin_flash[fp])) / 0.34, 0.0, 1.0)
					if pfl > 0.0:
						draw_circle(pr.get_center(), cell_px * (0.26 + 0.22 * (1.0 - pfl)), Color(1.0, 0.80, 0.38, 0.62 * pfl))
						pr = pr.grow(pfl * cell_px * 0.04)
				_rrect(pr, pcol, int(cell_px * 0.18), OUTLINE, 2)
				var label := ("i%d" if is_in else "o%d") % (fc.pin_idx + 1)
				_text(label, pr, int(cell_px * 0.20), ITEM_TEXT)
	# name badge centred in the middle column (yellow = male name, pink = female name)
	var body_ctr := Vector2(outer.position.x + outer.size.x * 0.5, outer.position.y + outer.size.y * 0.5)
	var bw := cell_px * 0.86
	var bh := cell_px * 0.46
	var badge := Rect2(body_ctr.x - bw * 0.5, body_ctr.y - bh * 0.5, bw, bh)
	var nm: String = m.display_name()
	_rrect(badge, _machine_badge_color(m), int(cell_px * 0.12), OUTLINE, 2)
	_text(nm, badge, _machine_name_font(nm), YELLOW_TEXT)
	# small frame-kind tag under the name so the pin layout (m1..m4) stays readable
	_draw_kind_tag(m.kind, Vector2(body_ctr.x, badge.end.y + cell_px * 0.055))
	# status light above the badge: green when the interior has been wired
	var lit: bool = m.floor != null and Sim.floor_has_content(m.floor)
	_circle(Vector2(body_ctr.x, body_ctr.y - cell_px * 0.62), cell_px * 0.06, LIGHT_OK if lit else TEAL_DARK, OUTLINE, 2.0)


func _machine_badge_color(m: MachineData) -> Color:
	return FEM_BADGE if m.gender == "F" else YELLOW


func _machine_name_font(nm: String) -> int:
	if nm.length() <= 4:
		return int(cell_px * 0.28)
	if nm.length() == 5:
		return int(cell_px * 0.225)
	return int(cell_px * 0.18)


## Tiny dark pill with the frame kind (m1..m4), top-centred at pos.
func _draw_kind_tag(kind: String, pos: Vector2) -> void:
	var kw := cell_px * 0.52
	var kh := cell_px * 0.25
	var r := Rect2(pos.x - kw * 0.5, pos.y, kw, kh)
	_rrect(r, TEAL_DARK, int(kh * 0.5), OUTLINE, 1)
	_text(kind, r, int(cell_px * 0.17), Color("#fdf3dc"))


# ------------------------------------------------------------------ items

func _draw_items(f: FactoryFloor) -> void:
	var t: float = Sim.tick_progress()
	for y in FactoryFloor.H:
		for x in FactoryFloor.W:
			var p := Vector2i(x, y)
			var c := f.cell(p)
			if c.type != GridCell.T.BELT or c.item == null:
				continue
			var to_c := cell_rect(p).get_center()
			var from_c := to_c
			if f.in_bounds(c.item_from) and c.item_from != p:
				from_c = cell_rect(c.item_from).get_center()
			var pos := from_c.lerp(to_c, t)
			_draw_block(pos, c.item)


## Deterministic look for a numbered block: a regular polygon with 3..6 edges, a small twist and
## a pastel hue, all derived from the number itself — so the same number always looks the same
## and different numbers look different. 0 / 51 / 79 / 99 keep their iconic bucket colours.
func _block_look(v: int) -> Dictionary:
	if BLOCK_BG.has(v):
		var hh: int = absi(v * 2654435761 + 0x9E3779B9) & 0x7FFFFFFF
		return {"edges": 3 + (hh % 4), "twist": float((hh >> 7) % 5 - 2) * 0.13, "bg": BLOCK_BG[v], "fg": BLOCK_FG[v]}
	var h: int = absi(v * 2654435761 + 0x9E3779B9) & 0x7FFFFFFF
	var hue: float = fposmod(float(v) * 0.61803398875 + 0.07, 1.0)
	return {"edges": 3 + (h % 4), "twist": float((h >> 7) % 5 - 2) * 0.13, "bg": Color.from_hsv(hue, 0.46, 0.98), "fg": ITEM_TEXT}


func _poly_pts(center: Vector2, radius: float, edges: int, rot0: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in edges:
		var a: float = rot0 + TAU * float(i) / float(edges)
		pts.append(center + Vector2(cos(a), sin(a)) * radius)
	return pts


func _draw_block(center: Vector2, value) -> void:
	var v: int = int(value)
	var look := _block_look(v)
	var edges: int = int(look["edges"])
	var radius: float = cell_px * [0.42, 0.37, 0.385, 0.40][edges - 3]
	# squares sit as axis-aligned boxes (plus twist); other polygons point up
	var rot0: float = (-PI * 0.25 if edges == 4 else -PI * 0.5) + float(look["twist"])
	# soft drop shadow, chunky dark outline, coloured body, inner gloss + shine dot
	draw_colored_polygon(_poly_pts(center + Vector2(0.0, cell_px * 0.065), radius, edges, rot0), Color(0.03, 0.09, 0.12, 0.30))
	var ol_w: float = maxf(2.5, cell_px * 0.058)
	draw_colored_polygon(_poly_pts(center, radius + ol_w * 0.62, edges, rot0), OUTLINE)
	draw_colored_polygon(_poly_pts(center, radius, edges, rot0), look["bg"])
	draw_colored_polygon(_poly_pts(center + Vector2(-radius * 0.16, -radius * 0.22), radius * 0.56, edges, rot0), Color(1.0, 1.0, 1.0, 0.20))
	draw_circle(center + Vector2(-radius * 0.34, -radius * 0.42), maxf(1.6, radius * 0.10), Color(1.0, 1.0, 1.0, 0.50))
	var txt := str(v)
	var r := Rect2(center - Vector2(radius, radius), Vector2(radius, radius) * 2.0)
	var fs := int(cell_px * (0.37 if txt.length() <= 2 else (0.27 if txt.length() == 3 else 0.20)))
	if edges == 3:
		fs = int(float(fs) * 0.86)
	elif edges == 5:
		fs = int(float(fs) * 0.94)
	_text(txt, r, fs, look["fg"])


## Yellow chevrons on the edge a branch leaves through — drawn above blocks so a branch
## stays visible even when a numbered block is sitting on the belt tile.
func _draw_branch_markers(f: FactoryFloor) -> void:
	for y in FactoryFloor.H:
		for x in FactoryFloor.W:
			var c := f.cell(Vector2i(x, y))
			if c.type != GridCell.T.BELT or c.alt_dir == -1 or c.alt_dir == c.dir:
				continue
			var v: Vector2 = Vector2(FactoryFloor.DIRS[c.alt_dir])
			var perp := Vector2(-v.y, v.x)
			var mid := cell_rect(Vector2i(x, y)).get_center() + v * cell_px * 0.40
			var tip := mid + v * cell_px * 0.10
			var w1 := mid - v * cell_px * 0.04 + perp * cell_px * 0.10
			var w2 := mid - v * cell_px * 0.04 - perp * cell_px * 0.10
			var pts := PackedVector2Array([w1, tip, w2])
			draw_polyline(pts, OUTLINE, maxf(4.0, cell_px * 0.13), true)
			draw_polyline(pts, BRANCH_COL, maxf(2.5, cell_px * 0.075), true)


# ------------------------------------------------------------------ drag preview

func _draw_preview() -> void:
	for i in _path.size():
		var p: Vector2i = _path[i]
		var r := cell_rect(p).grow(-cell_px * 0.08)
		var last: bool = i == _path.size() - 1
		_rrect(r, Color(1.0, 0.82, 0.25, 0.34 if last else 0.16), int(cell_px * 0.18), Color("#ffd23f"), 3)
	if _path.size() >= 2:
		var a: Vector2i = _path[_path.size() - 2]
		var b: Vector2i = _path[_path.size() - 1]
		var d := FactoryFloor.dir_between(a, b)
		if d != -1:
			var ctr := cell_rect(b).get_center()
			_chevron(ctr, d, OUTLINE, 1.25)
			_chevron(ctr, d, BRANCH_COL, 1.0)


# ------------------------------------------------------------------ machine drag ghost

## Translucent preview of the dragged machine at its snapped destination: green when the drop is
## valid, red when something permanent (pool, bucket, pin, other machine) is in the way. Orange
## X marks on belts warn that those belts will be deleted underneath.
func _draw_machine_ghost(f: FactoryFloor, m: MachineData, tl: Vector2i) -> void:
	var valid: bool = Sim.can_move_machine(m, tl)
	var outer := Rect2(origin + Vector2(tl.x, tl.y) * cell_px, Vector2(m.size.x, m.size.y) * cell_px)
	var box := outer.grow(-cell_px * 0.06)
	_shadow(box, int(cell_px * 0.26), cell_px * 0.095, 0.22)
	var col: Color = Color(0.55, 0.95, 0.70, 0.60) if valid else Color(1.0, 0.45, 0.42, 0.60)
	var edge: Color = Color("#f2fff7") if valid else Color("#ffe0dc")
	_rrect(box, col, int(cell_px * 0.26), edge, 4)
	for yy in m.size.y:
		for xx in 3:
			var p: Vector2i = tl + Vector2i(xx, yy)
			if not f.in_bounds(p):
				continue
			var c := f.cell(p)
			if c.machine == m:
				continue
			if c.type == GridCell.T.BELT:
				# belts under the machine are wiped -> orange X warning
				var xc := cell_rect(p).get_center()
				var dd := cell_px * 0.16
				var w := maxf(3.0, cell_px * 0.075)
				draw_line(xc + Vector2(-dd, -dd), xc + Vector2(dd, dd), Color("#ff9a3c"), w, true)
				draw_line(xc + Vector2(dd, -dd), xc + Vector2(-dd, dd), Color("#ff9a3c"), w, true)
			elif c.type != GridCell.T.EMPTY:
				# permanent source / sink / structure in the way -> red block
				_rrect(cell_rect(p).grow(-cell_px * 0.08), Color(1.0, 0.25, 0.22, 0.34), int(cell_px * 0.16), Color("#ffb0a8"), 2)
	# pin colours of the frame
	for k in m.in_count:
		_rrect(cell_rect(tl + Vector2i(0, k)).grow(-cell_px * 0.24), Color(PIN_IN_COL, 0.9), int(cell_px * 0.16), edge, 1)
	for k in m.out_count:
		_rrect(cell_rect(tl + Vector2i(2, k)).grow(-cell_px * 0.24), Color(PIN_OUT_COL, 0.9), int(cell_px * 0.16), edge, 1)
	var badge := Rect2(outer.position.x + outer.size.x * 0.5 - cell_px * 0.43, outer.position.y + outer.size.y * 0.5 - cell_px * 0.23, cell_px * 0.86, cell_px * 0.46)
	_rrect(badge, Color(_machine_badge_color(m), 0.95), int(cell_px * 0.12), OUTLINE, 2)
	var gnm: String = m.display_name()
	_text(gnm, badge, _machine_name_font(gnm), YELLOW_TEXT)
	_draw_kind_tag(m.kind, Vector2(badge.get_center().x, badge.end.y + cell_px * 0.055))
	# pulsing outline around where the machine currently sits
	var old_outer := Rect2(origin + Vector2(m.top_left) * cell_px, Vector2(m.size) * cell_px).grow(-cell_px * 0.03)
	var pa: float = 0.60 + 0.30 * sin(_time * 9.0)
	draw_rect(old_outer, Color(1.0, 0.82, 0.25, pa), false, maxf(3.0, cell_px * 0.06))


# ------------------------------------------------------------------ particles / juice

func _spawn_particle(kind: String, pos: Vector2, vel: Vector2, life: float, psize: float, color: Color, grav: float = 0.0, drag: float = 0.0, rot: float = 0.0, spin: float = 0.0, txt: String = "") -> void:
	if _parts.size() >= _max_parts:
		_parts.pop_front()
	_parts.append({"k": kind, "pos": pos, "vel": vel, "life": life, "max": life, "size": psize, "col": color, "grav": grav, "drag": drag, "rot": rot, "spin": spin, "txt": txt})


func _update_particles(delta: float) -> void:
	if _parts.is_empty():
		return
	var keep: Array = []
	for p in _parts:
		var life: float = float(p.life) - delta
		if life <= 0.0:
			continue
		p.life = life
		var v: Vector2 = p.vel
		v.y += float(p.grav) * delta
		if float(p.drag) > 0.0:
			v *= maxf(0.0, 1.0 - float(p.drag) * delta)
		p.vel = v
		p.pos = Vector2(p.pos) + v * delta
		p.rot = float(p.rot) + float(p.spin) * delta
		keep.append(p)
	_parts = keep


func _draw_particles() -> void:
	for p in _parts:
		var t: float = clampf(float(p.life) / float(p.max), 0.0, 1.0)   # 1 = fresh, 0 = gone
		var pos: Vector2 = p.pos
		var psize: float = p.size
		var col: Color = p.col
		match String(p.k):
			"dot":
				col.a *= minf(1.0, t * 1.6)
				draw_circle(pos, psize * (0.35 + 0.65 * t), col)
			"confetti", "shard":
				col.a *= minf(1.0, t * 2.2)
				var w: float = psize
				var h: float = psize * (0.62 if String(p.k) == "confetti" else 0.42)
				var cs: float = cos(float(p.rot))
				var sn: float = sin(float(p.rot))
				var ax := Vector2(cs, sn) * w * 0.5
				var ay := Vector2(-sn, cs) * h * 0.5
				draw_colored_polygon(PackedVector2Array([pos - ax - ay, pos + ax - ay, pos + ax + ay, pos - ax + ay]), col)
			"dust":
				col.a *= t * t * 0.62
				draw_circle(pos, psize * (1.7 - 0.5 * t), col)
			"glow":
				col.a *= t * t * 0.62
				draw_circle(pos, psize * (1.15 + 0.55 * (1.0 - t)), col)
			"ring":
				col.a *= t * t
				draw_arc(pos, psize * (0.35 + 0.95 * (1.0 - t)), 0.0, TAU, 24, col, maxf(3.0, psize * 0.15 * t + 2.0), true)
			"star":
				col.a *= minf(1.0, t * 1.8)
				var r: float = psize * (0.55 + 0.45 * t)
				var sw: float = maxf(2.5, r * 0.36)
				draw_line(pos + Vector2(-r, 0.0), pos + Vector2(r, 0.0), col, sw, true)
				draw_line(pos + Vector2(0.0, -r), pos + Vector2(0.0, r), col, sw, true)
			"ray":
				col.a *= minf(1.0, t * 1.5)
				var dv := Vector2(p.vel)
				if dv.length_squared() < 0.0001:
					dv = Vector2.RIGHT
				dv = dv.normalized()
				var r0: float = psize * (1.10 - 0.45 * t)
				var r1: float = psize * (1.50 - 0.35 * t)
				draw_line(pos + dv * r0, pos + dv * r1, col, maxf(2.5, psize * 0.11), true)
			"text":
				var alpha: float = clampf(t * 2.6, 0.0, 1.0)
				var s_txt: String = String(p.txt)
				if s_txt != "":
					var font: Font = UI_FONT
					# pop in oversized, settle, tilt randomly and wobble while floating up:
					# white fill, thick black border, hard black drop shadow.
					# The glyph size is FIXED per popup (snapped to FS_PALETTE) and the pop-in is a
					# draw-transform scale: animating the font size through 20 integers would
					# allocate a fresh glyph atlas texture for every integer (MBs each on web).
					var fs: int = _snap_fs(psize)
					var pop: float = 1.0 + 0.38 * (1.0 - t)
					var tw: float = font.get_string_size(s_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
					var asc := font.get_ascent(fs)
					var desc := font.get_descent(fs)
					var tilt: float = float(p.rot) + sin(_time * 7.5 + float(p.spin)) * 0.06
					var base_pos: Vector2 = size * 0.5 * (1.0 - _shake_scale) + _shake_off
					draw_set_transform(base_pos + pos * _shake_scale, tilt, Vector2(_shake_scale * pop, _shake_scale * pop))
					var base := Vector2(-tw * 0.5, (asc - desc) * 0.5)
					var black := Color(0.0, 0.0, 0.0, alpha)
					var out_w: int = maxi(5, int(round(float(fs) * 0.22)))      # thick chunky border
					var shadow_off := Vector2(float(fs) * 0.065, float(fs) * 0.085)
					draw_string_outline(font, base + shadow_off, s_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, out_w, black)
					draw_string(font, base + shadow_off, s_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, black)
					draw_string_outline(font, base, s_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, out_w, black)
					draw_string(font, base, s_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1.0, 1.0, 1.0, alpha))
					draw_set_transform(base_pos, 0.0, Vector2(_shake_scale, _shake_scale))


## Random pick from a small list of comic words.
func _pick(words: Array) -> String:
	return String(words[randi() % words.size()])


## Floating text popup: always white with a thick black border (drawn in _draw_particles).
## Comic sound words are scaled up and tilt harder than numbers / +1.
func _spawn_text(pos: Vector2, vel: Vector2, life: float, psize: float, txt: String, comic: bool = false) -> void:
	var tilt: float = randf_range(-0.38, 0.38) if comic else randf_range(-0.15, 0.15)
	var size_mul: float = 1.38 if comic else 1.0
	_spawn_particle("text", pos, vel, life, psize * size_mul, Color(1.0, 1.0, 1.0, 1.0), 0.0, 1.4, tilt, randf_range(0.0, TAU), txt)


func _on_sim_fx(f: FactoryFloor, ev: Dictionary) -> void:
	if f == null or Sim.active_floor() != f:
		return
	_update_layout()
	match String(ev.get("k", "")):
		"bucket":
			_fx_bucket(ev.get("p"), String(ev.get("col", "")))
		"op":
			_fx_op(ev.get("p"), ev.get("val"))
		"dup":
			_fx_dup(ev.get("p"))
		"pool":
			_fx_pool(ev.get("p"))
		"pin_out":
			_fx_pin_out(ev.get("p"))


## Bucket accepted a block: big colour-matched confetti fountain + stars + double ring + pill bump.
func _fx_bucket(p: Vector2i, color_name: String) -> void:
	var c: Color = BUCKET_COLORS.get(color_name, Color("#ffd23f"))
	var ctr := cell_rect(p).get_center()
	var s := cell_px
	_bucket_pulse["%d,%d" % [p.x, p.y]] = _time
	_add_shake(2.6, 0.17, 0.008)
	var extras := [YELLOW, Color("#ffffff"), PIN_IN_COL, Color("#bff3ee")]
	# soft glow + radial flash lines
	_spawn_particle("glow", ctr, Vector2.ZERO, 0.5, s * 0.95, Color(c.lightened(0.15), 0.85))
	var nr: int = _pn(8)
	for i in nr:
		var ra: float = TAU * float(i) / float(nr) + randf_range(-0.25, 0.25)
		_spawn_particle("ray", ctr, Vector2(cos(ra), sin(ra)) * s, randf_range(0.28, 0.42), s * 0.46, Color(c.lightened(0.35), 0.95))
	# two expanding rings
	_spawn_particle("ring", ctr, Vector2.ZERO, 0.55, s * 1.18, Color(c.lightened(0.25), 0.95))
	_spawn_particle("ring", ctr, Vector2.ZERO, 0.36, s * 0.62, Color(1.0, 0.95, 0.75, 0.95))
	# confetti fountain
	for i in _pn(26):
		var ang: float = randf_range(-PI * 0.95, -PI * 0.05)
		var sp: float = randf_range(2.1, 5.0) * s
		var pc: Color = c.lightened(randf_range(0.0, 0.3)) if i % 3 != 0 else extras[i % extras.size()]
		_spawn_particle("confetti", ctr + Vector2(randf_range(-0.25, 0.25), randf_range(-0.26, 0.04)) * s, Vector2(cos(ang), sin(ang)) * sp, randf_range(0.65, 1.15), randf_range(0.14, 0.23) * s, pc, s * 7.0, 1.0, randf_range(0.0, TAU), randf_range(-13.0, 13.0))
	for i in _pn(10):
		var a2: float = randf_range(-PI * 0.88, -PI * 0.12)
		_spawn_particle("star", ctr + Vector2(randf_range(-0.26, 0.26), randf_range(-0.24, 0.1)) * s, Vector2(cos(a2), sin(a2)) * randf_range(0.9, 2.3) * s, randf_range(0.42, 0.7), randf_range(0.15, 0.24) * s, FX_SPARK, s * 2.0, 2.0)
	# floating "+1" popup — sometimes the bucket makes a cartoon munching sound instead
	var btxt: String = _pick(["+1", "+1", "+1", "+1", "YUM!", "NOM!", "GULP!", "MUNCH!"])
	_spawn_text(ctr + Vector2(0.0, -s * 0.16), Vector2(randf_range(-0.25, 0.25), -1.8) * s, 0.85, s * 0.36, btxt, btxt != "+1")


## Operator fired: big warm burst — glow, radial flash, double ring, sparks, stars and the result number.
func _fx_op(p: Vector2i, val = null) -> void:
	_op_flash[p] = _time
	_add_shake(1.8, 0.13)
	var ctr := cell_rect(p).get_center()
	var s := cell_px
	_spawn_particle("glow", ctr, Vector2.ZERO, 0.46, s * 0.95, Color(1.0, 0.86, 0.40, 0.78))
	var nr: int = _pn(10)
	for i in nr:
		var ra: float = TAU * float(i) / float(nr) + randf_range(-0.2, 0.2)
		_spawn_particle("ray", ctr, Vector2(cos(ra), sin(ra)) * s, randf_range(0.26, 0.4), s * 0.5, FX_SPARK)
	_spawn_particle("ring", ctr, Vector2.ZERO, 0.5, s * 0.98, Color(1.0, 0.86, 0.36, 0.96))
	_spawn_particle("ring", ctr, Vector2.ZERO, 0.32, s * 0.52, Color(1.0, 0.97, 0.8, 0.96))
	for i in _pn(18):
		var ang: float = randf_range(0.0, TAU)
		var sp: float = randf_range(1.7, 3.8) * s
		_spawn_particle("dot", ctr + Vector2(randf_range(-0.16, 0.16), randf_range(-0.2, 0.1)) * s, Vector2(cos(ang), sin(ang)) * sp, randf_range(0.38, 0.62), randf_range(0.065, 0.105) * s, YELLOW if i % 2 == 0 else Color("#ffffff"), s * 2.4, 2.2)
	for i in _pn(6):
		var a2: float = randf_range(0.0, TAU)
		_spawn_particle("star", ctr + Vector2(cos(a2), sin(a2)) * s * 0.28, Vector2(cos(a2), sin(a2)) * randf_range(1.0, 2.2) * s, randf_range(0.38, 0.6), randf_range(0.13, 0.2) * s, FX_SPARK, s * 1.6, 1.8)
	_spawn_particle("star", ctr, Vector2(0.0, -s * 0.8), 0.42, s * 0.3, Color("#ffffff"), s * 1.2, 1.5)
	if val != null:
		_spawn_text(ctr + Vector2(0.0, -s * 0.12), Vector2(randf_range(-0.2, 0.2), -1.7) * s, 0.8, s * 0.42, str(int(val)), false)


## Duplicator copied a block: pastel starburst with glow, double ring and sparks.
func _fx_dup(p: Vector2i) -> void:
	_dup_flash[p] = _time
	_add_shake(1.4, 0.11)
	var ctr := cell_rect(p).get_center()
	var s := cell_px
	_spawn_particle("glow", ctr, Vector2.ZERO, 0.4, s * 0.8, Color(1.0, 0.82, 0.55, 0.72))
	_spawn_particle("ring", ctr, Vector2.ZERO, 0.42, s * 0.84, Color(1.0, 0.85, 0.6, 0.92))
	_spawn_particle("ring", ctr, Vector2.ZERO, 0.28, s * 0.42, Color(1.0, 0.96, 0.85, 0.9))
	for i in _pn(13):
		var ang: float = randf_range(0.0, TAU)
		var sp: float = randf_range(1.1, 2.8) * s
		if i % 3 == 0:
			_spawn_particle("star", ctr + Vector2(cos(ang), sin(ang)) * s * 0.22, Vector2(cos(ang), sin(ang)) * sp, randf_range(0.36, 0.56), randf_range(0.12, 0.18) * s, FX_SPARK, s * 1.4, 2.0)
		else:
			_spawn_particle("dot", ctr + Vector2(randf_range(-0.2, 0.2), randf_range(-0.2, 0.15)) * s, Vector2(cos(ang), sin(ang)) * sp, randf_range(0.34, 0.56), randf_range(0.06, 0.1) * s, PASTELS[i % PASTELS.size()], s * 1.4, 2.0)
	if randf() < 0.28:
		_spawn_text(ctr + Vector2(0.0, -s * 0.14), Vector2(randf_range(-0.2, 0.2), -1.4) * s, 0.65, s * 0.32, _pick(["ZIP!", "ZAP!", "TWIN!", "COPY!"]), true)


## Pool pushed a block onto its belt: teal glow, ring and a little spray of sparkles.
func _fx_pool(p: Vector2i) -> void:
	_pool_flash[p] = _time
	var ctr := cell_rect(p).get_center()
	var s := cell_px
	_spawn_particle("glow", ctr, Vector2.ZERO, 0.34, s * 0.64, Color(0.70, 0.98, 0.95, 0.75))
	_spawn_particle("ring", ctr, Vector2.ZERO, 0.32, s * 0.76, Color(0.75, 1.0, 0.95, 0.92))
	for i in _pn(6):
		var ang: float = randf_range(0.0, TAU)
		var sp: float = randf_range(0.9, 2.1) * s
		if i == 0:
			_spawn_particle("star", ctr + Vector2(randf_range(-0.2, 0.2), randf_range(-0.2, 0.2)) * s, Vector2(cos(ang), sin(ang)) * sp, randf_range(0.3, 0.46), randf_range(0.11, 0.17) * s, FX_SPARK, s * 1.0, 2.0)
		else:
			_spawn_particle("dot", ctr + Vector2(randf_range(-0.22, 0.22), randf_range(-0.22, 0.18)) * s, Vector2(cos(ang), sin(ang)) * sp, randf_range(0.28, 0.44), randf_range(0.05, 0.085) * s, Color("#aef5ec"), s * 1.2, 2.0)
	if randf() < 0.12:
		_spawn_text(ctr + Vector2(randf_range(-0.15, 0.15), -s * 0.22), Vector2(randf_range(-0.2, 0.2), -1.3) * s, 0.6, s * 0.32, _pick(["BLIP!", "BLOOP!", "POP!", "ZAP!"]), true)


## Machine output pin pushed a block onto the parent belt: orange "out" pop + pin flash.
func _fx_pin_out(p: Vector2i) -> void:
	_pin_flash[p] = _time
	var ctr := cell_rect(p).get_center()
	var s := cell_px
	_spawn_particle("glow", ctr, Vector2.ZERO, 0.32, s * 0.62, Color(1.0, 0.74, 0.32, 0.75))
	_spawn_particle("ring", ctr, Vector2.ZERO, 0.34, s * 0.84, Color(1.0, 0.78, 0.36, 0.95))
	for i in _pn(8):
		var ang: float = randf_range(0.0, TAU)
		var sp: float = randf_range(1.2, 2.6) * s
		_spawn_particle("dot", ctr, Vector2(cos(ang), sin(ang)) * sp, randf_range(0.3, 0.48), randf_range(0.055, 0.09) * s, PIN_OUT_COL if i % 2 == 0 else YELLOW, s * 1.7, 2.2)
	for i in 2:
		var a2: float = randf_range(0.0, TAU)
		_spawn_particle("star", ctr, Vector2(cos(a2), sin(a2)) * randf_range(0.9, 1.6) * s, 0.34, s * 0.15, FX_SPARK, s * 1.4, 2.0)


func _dust_puff(pos: Vector2, count: int, s: float) -> void:
	for i in count:
		_spawn_particle("dust", pos + Vector2(randf_range(-0.34, 0.34), randf_range(-0.1, 0.15)) * s, Vector2(randf_range(-0.7, 0.7), randf_range(-1.1, -0.25)) * s, randf_range(0.45, 0.78), randf_range(0.22, 0.36) * s, Color("#f2fbf5"), s * 0.4, 1.5)


## LEVEL CLEAR: confetti storm + glow/ring bursts over the whole board, and a big screen kick.
func _on_win_fx() -> void:
	_update_layout()
	_add_shake(15.0, 0.75, 0.05)
	var s := cell_px
	var palette := [BUCKET_COLORS["RED"], BUCKET_COLORS["YEL"], Color("#ffffff"), BUCKET_COLORS["BLK"], TEAL, YELLOW]
	for i in _pn(150):
		var x: float = origin.x + randf_range(0.02, 0.98) * s * FactoryFloor.W
		var y: float = origin.y + randf_range(-0.05, 0.22) * s * FactoryFloor.H
		_spawn_particle("confetti", Vector2(x, y), Vector2(randf_range(-1.6, 1.6), randf_range(0.5, 2.6)) * s, randf_range(1.3, 2.4), randf_range(0.14, 0.24) * s, palette[i % palette.size()], s * 2.8, 0.6, randf_range(0.0, TAU), randf_range(-8.0, 8.0))
	for i in _pn(14):
		var rp := Vector2(origin.x + randf_range(0.1, 0.9) * s * FactoryFloor.W, origin.y + randf_range(0.1, 0.8) * s * FactoryFloor.H)
		_spawn_particle("glow", rp, Vector2.ZERO, randf_range(0.55, 0.85), s * randf_range(1.6, 2.6), Color(palette[i % palette.size()], 0.6))
		_spawn_particle("ring", rp, Vector2.ZERO, randf_range(0.5, 0.75), s * randf_range(1.5, 2.3), Color(palette[(i + 2) % palette.size()], 0.92))
		_spawn_text(rp + Vector2(0.0, -s * 0.2), Vector2(randf_range(-0.3, 0.3), -1.4) * s, 0.95, s * 0.44, _pick(["BOOM!", "ZAP!", "POW!", "WOW!", "YAY!", "NICE!", "WOOHOO!", "YIPPEE!", "HURRAY!", "GO!", "+1"]), true)


# ---- fx hooks called by main after edit actions ----

func fx_erase_cell(c: Vector2i) -> void:
	_update_layout()
	var s := cell_px
	var ctr := cell_rect(c).get_center()
	for i in _pn(7):
		_spawn_particle("dust", ctr + Vector2(randf_range(-0.24, 0.24), randf_range(-0.15, 0.2)) * s, Vector2(randf_range(-0.7, 0.7), randf_range(-1.2, -0.3)) * s, randf_range(0.36, 0.58), randf_range(0.2, 0.31) * s, Color("#f4fbf6"), s * 0.4, 1.8)
	for i in _pn(3):
		var ang: float = randf_range(0.0, TAU)
		_spawn_particle("dot", ctr, Vector2(cos(ang), sin(ang)) * randf_range(1.0, 2.0) * s, randf_range(0.28, 0.44), randf_range(0.055, 0.085) * s, Color("#9fb7b0"), s * 2.2, 2.0)


func fx_puff_cell(c: Vector2i, col: Color) -> void:
	_update_layout()
	var s := cell_px
	var ctr := cell_rect(c).get_center()
	_spawn_particle("glow", ctr, Vector2.ZERO, 0.36, s * 0.7, Color(col, 0.65))
	_spawn_particle("ring", ctr, Vector2.ZERO, 0.38, s * 0.78, Color(col, 0.92))
	var nr: int = _pn(6)
	for i in nr:
		var ra: float = TAU * float(i) / float(nr) + randf_range(-0.2, 0.2)
		_spawn_particle("ray", ctr, Vector2(cos(ra), sin(ra)) * s, 0.3, s * 0.4, Color(col.lightened(0.3), 0.95))
	for i in _pn(12):
		var ang: float = randf_range(0.0, TAU)
		var sp: float = randf_range(1.1, 2.7) * s
		_spawn_particle("dot", ctr, Vector2(cos(ang), sin(ang)) * sp, randf_range(0.34, 0.54), randf_range(0.055, 0.09) * s, col, s * 1.5, 2.5)
	for i in 3:
		var a2: float = randf_range(0.0, TAU)
		_spawn_particle("star", ctr + Vector2(cos(a2), sin(a2)) * s * 0.2, Vector2(cos(a2), sin(a2)) * s * 1.1, 0.42, s * 0.16, FX_SPARK, s * 1.0, 2.0)


func _shadow_ring(center: Vector2, radius: float, col: Color, life: float) -> void:
	_spawn_particle("ring", center, Vector2.ZERO, life, radius, col)


## Belt laid: sparkles pop along every new tile of the path, with a ring + burst at the loose end.
func fx_belt_laid(pth: Array) -> void:
	if pth.is_empty():
		return
	_update_layout()
	var s := cell_px
	var last_i: int = pth.size() - 1
	for i in pth.size():
		var cp := cell_rect(pth[i]).get_center()
		if i == last_i or i % 2 == 0:
			_spawn_particle("dot", cp + Vector2(randf_range(-0.22, 0.22), randf_range(-0.22, 0.22)) * s, Vector2(randf_range(-0.5, 0.5), randf_range(-1.3, -0.35)) * s, randf_range(0.3, 0.5), randf_range(0.05, 0.08) * s, Color("#c8f7f2"), s * 1.0, 1.8)
		if i % 3 == 0:
			_spawn_particle("star", cp + Vector2(randf_range(-0.2, 0.2), randf_range(-0.2, 0.2)) * s, Vector2(randf_range(-0.4, 0.4), -0.9 * s), 0.36, s * 0.12, FX_SPARK, s * 0.8, 2.0)
	var ctr := cell_rect(pth[last_i]).get_center()
	_spawn_particle("glow", ctr, Vector2.ZERO, 0.34, s * 0.62, Color(0.75, 1.0, 0.95, 0.7))
	_spawn_particle("ring", ctr, Vector2.ZERO, 0.34, s * 0.62, Color(0.75, 1.0, 0.95, 0.9))
	for i in _pn(8):
		var ang: float = randf_range(0.0, TAU)
		_spawn_particle("dot", ctr + Vector2(randf_range(-0.18, 0.18), randf_range(-0.18, 0.18)) * s, Vector2(cos(ang), sin(ang)) * randf_range(1.0, 2.2) * s, randf_range(0.28, 0.44), randf_range(0.05, 0.085) * s, Color("#c8f7f2"), s * 1.4, 2.0)


func fx_machine_placed(m: MachineData) -> void:
	_update_layout()
	var s := cell_px
	_add_shake(11.0, 0.42, 0.03)
	var outer := Rect2(origin + Vector2(m.top_left) * s, Vector2(m.size) * s)
	var ctr := outer.get_center()
	_spawn_particle("glow", ctr, Vector2.ZERO, 0.55, s * (1.2 + 0.35 * m.size.y), Color(1.0, 0.9, 0.52, 0.72))
	var nr: int = _pn(10)
	for i in nr:
		var ra: float = TAU * float(i) / float(nr) + randf_range(-0.18, 0.18)
		_spawn_particle("ray", ctr, Vector2(cos(ra), sin(ra)) * s, randf_range(0.3, 0.46), s * (0.6 + 0.12 * m.size.y), FX_SPARK)
	_dust_puff(outer.position + Vector2(outer.size.x * 0.5, outer.size.y), _pn(22), s)
	_spawn_particle("ring", ctr, Vector2.ZERO, 0.6, s * (1.7 + 0.32 * m.size.y), Color(1.0, 0.86, 0.4, 0.96))
	_spawn_particle("ring", ctr, Vector2.ZERO, 0.4, s * 0.95, Color(1.0, 0.97, 0.8, 0.95))
	for i in _pn(18):
		var ang: float = randf_range(0.0, TAU)
		_spawn_particle("star", ctr + Vector2(cos(ang) * m.size.x * 0.35, sin(ang) * m.size.y * 0.4) * s, Vector2(cos(ang), sin(ang)) * randf_range(1.4, 3.2) * s, randf_range(0.45, 0.8), randf_range(0.15, 0.24) * s, FX_SPARK, s * 1.4, 2.0)
	_spawn_text(ctr + Vector2(randf_range(-0.25, 0.25), -outer.size.y * 0.34), Vector2(randf_range(-0.25, 0.25), -1.5) * s, 0.9, s * (0.5 + 0.06 * float(m.size.x * m.size.y) / 6.0), _pick(["TA-DA!", "ZAP!", "BOOM!", "POP!", "CLUNK!", "BAM!", "SHABANG!"]), true)


## Machine dropped at a new spot: dust where it was, landing burst at the new spot (glow, rays,
## rings, stars, dust) and a shower of teal shards for every belt that got wiped underneath.
func fx_machine_dropped(m: MachineData, old_tl: Vector2i, wiped: Array) -> void:
	_update_layout()
	var s := cell_px
	_add_shake(11.0 + minf(3.0, float(wiped.size()) * 0.6), 0.42, 0.03)
	var old_outer := Rect2(origin + Vector2(old_tl) * s, Vector2(m.size) * s)
	for i in _pn(16):
		var pos := old_outer.position + Vector2(randf_range(0.05, 0.95) * old_outer.size.x, randf_range(0.1, 0.95) * old_outer.size.y)
		_spawn_particle("dust", pos, Vector2(randf_range(-0.6, 0.6), randf_range(-1.0, -0.25)) * s, randf_range(0.42, 0.7), randf_range(0.22, 0.34) * s, Color("#eef8f2"), s * 0.4, 1.5)
	var outer := Rect2(origin + Vector2(m.top_left) * s, Vector2(m.size) * s)
	var ctr := outer.get_center()
	_spawn_particle("glow", ctr, Vector2.ZERO, 0.55, s * (1.2 + 0.35 * m.size.y), Color(0.62, 0.98, 0.82, 0.72))
	var nr: int = _pn(10)
	for i in nr:
		var ra: float = TAU * float(i) / float(nr) + randf_range(-0.18, 0.18)
		_spawn_particle("ray", ctr, Vector2(cos(ra), sin(ra)) * s, randf_range(0.3, 0.46), s * (0.6 + 0.12 * m.size.y), Color(0.8, 1.0, 0.92, 0.95))
	_dust_puff(outer.position + Vector2(outer.size.x * 0.5, outer.size.y), _pn(24), s)
	_spawn_particle("ring", ctr, Vector2.ZERO, 0.56, s * (1.6 + 0.32 * m.size.y), Color(0.6, 0.96, 0.78, 0.96))
	_spawn_particle("ring", ctr, Vector2.ZERO, 0.38, s * 0.9, Color(1.0, 0.95, 0.7, 0.95))
	for i in _pn(16):
		var ang: float = randf_range(0.0, TAU)
		_spawn_particle("star", ctr + Vector2(cos(ang) * m.size.x * 0.32, sin(ang) * m.size.y * 0.38) * s, Vector2(cos(ang), sin(ang)) * randf_range(1.2, 2.8) * s, randf_range(0.4, 0.7), randf_range(0.14, 0.22) * s, FX_SPARK, s * 1.5, 2.0)
	_spawn_text(ctr + Vector2(randf_range(-0.25, 0.25), -outer.size.y * 0.34), Vector2(randf_range(-0.25, 0.25), -1.5) * s, 0.9, s * (0.5 + 0.06 * float(m.size.x * m.size.y) / 6.0), _pick(["WHAM!", "CLUNK!", "THUD!", "BONK!", "BAM!", "PLOP!", "BOOF!"]), true)
	for cellp in wiped:
		var cc := cell_rect(cellp).get_center()
		_spawn_particle("glow", cc, Vector2.ZERO, 0.36, s * 0.66, Color(BELT_RAIL, 0.7))
		_spawn_particle("ring", cc, Vector2.ZERO, 0.36, s * 0.7, Color(BELT_RAIL, 0.92))
		for k in _pn(8):
			var a: float = randf_range(-PI, 0.0)
			var col: Color = BELT_RAIL if k % 2 == 0 else BELT_TUBE
			_spawn_particle("shard", cc + Vector2(randf_range(-0.22, 0.22), randf_range(-0.22, 0.22)) * s, Vector2(cos(a), sin(a)) * randf_range(1.8, 4.2) * s, randf_range(0.5, 0.85), randf_range(0.16, 0.25) * s, col, s * 8.0, 1.0, randf_range(0.0, TAU), randf_range(-12.0, 12.0))


## Machine erased: a footprint-sized explosion to match the drop/place burst — warm glow + rays,
## double ring, dust across the whole footprint, stars, and a shower of teal / badge / pin shards.
## Bigger frames (m3 = 12 tiles) burst roughly twice as big as m1/m2/m4 (6 tiles).
func fx_machine_erased(m: MachineData) -> void:
	_update_layout()
	var s := cell_px
	var area_k: float = float(m.size.x * m.size.y) / 6.0
	_add_shake(11.0 + minf(3.5, area_k * 1.5), 0.44, 0.03)
	var outer := Rect2(origin + Vector2(m.top_left) * s, Vector2(m.size) * s)
	var ctr := outer.get_center()
	# warm core glow + radial flash lines
	_spawn_particle("glow", ctr, Vector2.ZERO, 0.56, s * (1.3 + 0.4 * m.size.y) * (0.85 + 0.15 * area_k), Color(1.0, 0.72, 0.42, 0.80))
	var nr: int = _pn(int(round(10.0 * area_k)))
	for i in nr:
		var ra: float = TAU * float(i) / float(nr) + randf_range(-0.15, 0.15)
		_spawn_particle("ray", ctr, Vector2(cos(ra), sin(ra)) * s, randf_range(0.3, 0.5), s * (0.7 + 0.14 * m.size.y) * (0.9 + 0.12 * area_k), Color(1.0, 0.86, 0.62, 0.95))
	# dust kicked up from the ground and across the whole footprint
	_dust_puff(ctr + Vector2(0.0, outer.size.y * 0.32), _pn(int(round(24.0 * area_k))), s)
	for i in _pn(int(round(10.0 * area_k))):
		var dp := outer.position + Vector2(randf_range(0.08, 0.92) * outer.size.x, randf_range(0.1, 0.9) * outer.size.y)
		_spawn_particle("dust", dp, Vector2(randf_range(-1.0, 1.0), randf_range(-0.8, 0.2)) * s, randf_range(0.45, 0.72), randf_range(0.24, 0.38) * s, Color("#ffe9d6"), s * 0.3, 1.4)
	# double ring: warm outer, teal inner
	_spawn_particle("ring", ctr, Vector2.ZERO, 0.56, s * (1.7 + 0.35 * m.size.y) * (0.9 + 0.15 * area_k), Color(1.0, 0.68, 0.36, 0.96))
	_spawn_particle("ring", ctr, Vector2.ZERO, 0.4, s * (1.05 + 0.2 * m.size.y), Color(0.62, 0.98, 0.88, 0.95))
	# stars flying out from the frame edge
	for i in _pn(int(round(18.0 * area_k))):
		var ang: float = randf_range(0.0, TAU)
		var edge := Vector2(cos(ang) * m.size.x * 0.34, sin(ang) * m.size.y * 0.4) * s
		_spawn_particle("star", ctr + edge, Vector2(cos(ang), sin(ang)) * randf_range(1.4, 3.3) * s, randf_range(0.45, 0.8), randf_range(0.15, 0.25) * s, FX_SPARK, s * 1.4, 2.0)
	# shards: teal frame pieces, badge colour, yellow + pin colours
	var shard_cols := [TEAL, TEAL.darkened(0.15), _machine_badge_color(m), YELLOW, PIN_IN_COL, PIN_OUT_COL, BELT_RAIL]
	for i in _pn(int(round(26.0 * area_k))):
		var sp0 := outer.position + Vector2(randf_range(0.08, 0.92) * outer.size.x, randf_range(0.08, 0.92) * outer.size.y)
		var a: float = randf_range(-PI, 0.0)
		var col: Color = shard_cols[i % shard_cols.size()]
		_spawn_particle("shard", sp0, Vector2(cos(a), sin(a)) * randf_range(1.8, 4.4) * s + Vector2(0.0, -0.4 * s), randf_range(0.55, 0.95), randf_range(0.16, 0.26) * s, col, s * 8.0, 1.0, randf_range(0.0, TAU), randf_range(-13.0, 13.0))
	# a comic sound effect floats up out of the blast (random word, random tilt)
	_spawn_text(ctr + Vector2(randf_range(-0.25, 0.25), -outer.size.y * 0.32), Vector2(randf_range(-0.25, 0.25), -1.5) * s, 0.95, s * (0.52 + 0.06 * area_k), _pick(["POOF!", "POW!", "BAM!", "ZAP!", "BOOM!", "BONK!", "KA-POW!", "WHOOSH!", "KABLAM!"]), true)
