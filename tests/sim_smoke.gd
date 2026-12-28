extends SceneTree
## Lean sim smoke suite: just the core rules, fast (< 1 s).
## Run:  godot --headless --path C:\code\mathgame -s res://tests/sim_smoke.gd

const SimScript = preload("res://src/sim/sim.gd")
const H := FactoryFloor.H

var _fails: int = 0
var _checks: int = 0


func _initialize() -> void:
	_test_belts_and_branches()
	_test_operators()
	_test_machines()
	_test_buckets_and_frames()
	_test_levels()
	print("")
	if _fails == 0:
		print("ALL TESTS PASSED (%d checks)" % _checks)
	else:
		print("FAILED: %d of %d checks" % [_fails, _checks])
	quit(1 if _fails > 0 else 0)


func _check(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_fails += 1
		printerr("  FAIL: " + msg)


func _new_sim():
	return SimScript.new()


func _item_count(f: FactoryFloor) -> int:
	var n := 0
	for c in f.cells:
		match c.type:
			GridCell.T.BELT:
				if c.item != null:
					n += 1
			GridCell.T.BUCKET:
				n += c.count
			GridCell.T.OP:
				for v in c.inval:
					if v != null:
						n += 1
				if c.outbuf[0] != null:
					n += 1
			GridCell.T.DUP:
				if c.inbuf[0] != null:
					n += 1
				for v in c.outbuf:
					if v != null:
						n += 1
	return n


# ------------------------------------------------------------------ belts & branches

func _test_belts_and_branches() -> void:
	print("- belts & branches: 1/tick flow, half-pace round robin, stuck arm skips, conservation, rib clock")
	# straight: pool 5 -> belts -> bucket counts steadily; ribs advance only where the lane moves
	var f := FactoryFloor.new(0)
	f.make_pool(Vector2i(0, 0), 5)
	f.make_belt(Vector2i(1, 0), 1)
	var jb := f.make_belt(Vector2i(2, 0), 1)
	f.make_bucket(Vector2i(3, 0), 5, 1, "WHT")
	for t in 20:
		f.tick()
	var c1: int = f.cell(Vector2i(3, 0)).count
	for t in 10:
		f.tick()
	_check(f.cell(Vector2i(3, 0)).count == c1 + 10, "straight belt delivers 1/tick")
	_check(jb.item == 5 and not jb.blocked, "pipeline stays packed and moving")
	var t0: float = jb.anim_t
	for t in 5:
		f.tick()
	_check(jb.anim_t == t0 + 5.0, "rib clock advances 1/tick on a moving tile")

	# branch with a dead-end stub: stub parks 1 block + freezes its ribs; open arm keeps full pace, conserved
	var g := FactoryFloor.new(0)
	g.make_pool(Vector2i(0, 0), 5)
	var jg := g.make_belt(Vector2i(1, 0), 1)
	jg.alt_dir = 2
	g.make_belt(Vector2i(1, 1), 2)            # stub pointing at empty (1,2)
	g.make_belt(Vector2i(2, 0), 1)
	g.make_bucket(Vector2i(3, 0), 5, 1, "WHT")
	for t in 20:
		g.tick()
	var stub := g.cell(Vector2i(1, 1))
	var mainc := g.cell(Vector2i(2, 0))
	_check(stub.item == 5 and stub.blocked and not mainc.blocked, "dead-end arm stalls, main arm flows")
	var stub_t: float = stub.anim_t
	var main_t: float = mainc.anim_t
	var g1: int = g.cell(Vector2i(3, 0)).count
	for t in 20:
		g.tick()
	_check(stub.anim_t == stub_t, "stalled tile's rib clock is frozen")
	_check(mainc.anim_t == main_t + 20.0, "open arm's rib clock keeps running")
	_check(g.cell(Vector2i(3, 0)).count == g1 + 20, "open arm still delivers at full pace")
	_check(_item_count(g) == 40, "conserved: 40 items for 40 pushes (%d)" % _item_count(g))

	# branch with both arms open: strict alternation, half pace each, nothing created
	var h := FactoryFloor.new(0)
	h.make_pool(Vector2i(0, 0), 5)
	var hb := h.make_belt(Vector2i(1, 0), 1)
	hb.alt_dir = 2
	h.make_belt(Vector2i(2, 0), 1)
	h.make_bucket(Vector2i(3, 0), 5, 1, "WHT")
	h.make_belt(Vector2i(1, 1), 2)
	h.make_bucket(Vector2i(1, 2), 5, 1, "WHT")
	for t in 60:
		h.tick()
	var ca: int = h.cell(Vector2i(3, 0)).count
	var cb: int = h.cell(Vector2i(1, 2)).count
	_check(ca + cb >= 56 and absi(ca - cb) <= 1, "both arms alternate evenly, total conserved (%d / %d in 60 ticks)" % [ca, cb])
	_check(_item_count(h) == 60, "60 items for 60 pushes (%d)" % _item_count(h))
	var ca0: int = ca
	for t in 40:
		h.tick()
	_check(absi((h.cell(Vector2i(3, 0)).count - ca0) - 20) <= 1, "each arm runs at half pace (~0.5/tick)")


# ------------------------------------------------------------------ operators

func _test_operators() -> void:
	print("- operators: per-side inputs, waits for EVERY connected belt, + and x n-ary, - binary")
	# 1s from west + 4s from north -> only 5s, never 4+4=8; full pace
	var f := FactoryFloor.new(0)
	f.make_pool(Vector2i(0, 2), 1)
	f.make_belt(Vector2i(1, 2), 1)
	f.make_belt(Vector2i(2, 2), 1)
	f.make_pool(Vector2i(3, 0), 4)
	f.make_belt(Vector2i(3, 1), 2)
	f.make_op(Vector2i(3, 2), "+")
	f.make_belt(Vector2i(4, 2), 1)
	f.make_belt(Vector2i(5, 2), 1)
	f.make_bucket(Vector2i(6, 2), 5, 1, "WHT")
	var seen: Array = []
	for t in 50:
		f.tick()
		for p in [Vector2i(4, 2), Vector2i(5, 2)]:
			if f.cell(p).item != null and not seen.has(f.cell(p).item):
				seen.append(f.cell(p).item)
	_check(seen == [5], "west 1s + north 4s -> always 5 (seen %s)" % str(seen))
	var c1: int = f.cell(Vector2i(6, 2)).count
	for t in 20:
		f.tick()
	_check(f.cell(Vector2i(6, 2)).count == c1 + 20, "fires every tick while both inputs are fed")

	# skewed feeds: north 4s full rate, west 1s half pace (branch) -> still always 5, rate ~0.5/tick
	var g := FactoryFloor.new(0)
	g.make_pool(Vector2i(0, 3), 1)
	var gb := g.make_belt(Vector2i(1, 3), 1)
	gb.alt_dir = 2
	g.make_belt(Vector2i(2, 3), 1)
	g.make_belt(Vector2i(1, 4), 2)
	g.make_bucket(Vector2i(1, 5), 1, 1, "WHT")   # alt arm carries 1s, accepts them so the branch splits evenly
	g.make_pool(Vector2i(3, 1), 4)
	g.make_belt(Vector2i(3, 2), 2)
	g.make_op(Vector2i(3, 3), "+")
	g.make_belt(Vector2i(4, 3), 1)
	g.make_belt(Vector2i(5, 3), 1)
	g.make_bucket(Vector2i(6, 3), 5, 1, "WHT")
	var seen_b: Array = []
	for t in 50:
		g.tick()
		for p in [Vector2i(4, 3), Vector2i(5, 3)]:
			if g.cell(p).item != null and not seen_b.has(g.cell(p).item):
				seen_b.append(g.cell(p).item)
	_check(seen_b == [5], "skewed feeds -> still only 5s (seen %s)" % str(seen_b))
	var g1: int = g.cell(Vector2i(6, 3)).count
	for t in 20:
		g.tick()
	_check(absi((g.cell(Vector2i(6, 3)).count - g1) - 10) <= 1, "rate follows the slower input (~0.5/tick, got %d in 20)" % (g.cell(Vector2i(6, 3)).count - g1))

	# 3 belts into '+': west 1s, north 4s, south belt empty -> holds 1 & 4, belts stop, no output;
	# then the south belt starts producing 2s -> 1+4+2 = 7, one per tick
	var h := FactoryFloor.new(0)
	h.make_pool(Vector2i(0, 2), 1)
	h.make_belt(Vector2i(1, 2), 1)
	h.make_belt(Vector2i(2, 2), 1)
	h.make_pool(Vector2i(3, 0), 4)
	h.make_belt(Vector2i(3, 1), 2)
	h.make_belt(Vector2i(3, 3), 0)            # connected south belt, no source yet
	h.make_op(Vector2i(3, 2), "+")
	h.make_belt(Vector2i(4, 2), 1)
	h.make_belt(Vector2i(5, 2), 1)
	h.make_bucket(Vector2i(6, 2), 7, 1, "WHT")
	for t in 20:
		h.tick()
	var op := h.cell(Vector2i(3, 2))
	_check(op.inval[3] == 1 and op.inval[0] == 4 and op.outbuf[0] == null and h.cell(Vector2i(6, 2)).count == 0, "3 inputs: holds 1 and 4, waits while the 3rd belt is empty")
	_check(h.cell(Vector2i(2, 2)).item == 1 and h.cell(Vector2i(3, 1)).item == 4, "waiting input belts stop (backpressure)")
	h.make_pool(Vector2i(3, 4), 2)
	var seen_h: Array = []
	for t in 40:
		h.tick()
		for p in [Vector2i(4, 2), Vector2i(5, 2)]:
			if h.cell(p).item != null and not seen_h.has(h.cell(p).item):
				seen_h.append(h.cell(p).item)
	_check(seen_h == [7] and h.cell(Vector2i(6, 2)).count > 25, "3 inputs add up: 1+4+2=7 steady (%s, %d)" % [str(seen_h), h.cell(Vector2i(6, 2)).count])

	# one input waits; x with 3 inputs multiplies; - with 3 connected inputs never fires
	var k := FactoryFloor.new(0)
	k.make_pool(Vector2i(0, 0), 5)
	k.make_belt(Vector2i(1, 0), 1)
	k.make_op(Vector2i(2, 0), "+")
	for t in 10:
		k.tick()
	_check(k.cell(Vector2i(2, 0)).inval[3] == 5 and k.cell(Vector2i(2, 0)).outbuf[0] == null and k.cell(Vector2i(1, 0)).item == 5, "single input: op waits, belt stops")
	var q := FactoryFloor.new(0)
	q.make_pool(Vector2i(0, 2), 2)
	q.make_belt(Vector2i(1, 2), 1)
	q.make_belt(Vector2i(2, 2), 1)
	q.make_pool(Vector2i(3, 0), 3)
	q.make_belt(Vector2i(3, 1), 2)
	q.make_pool(Vector2i(3, 4), 4)
	q.make_belt(Vector2i(3, 3), 0)
	q.make_op(Vector2i(3, 2), "*")
	q.make_belt(Vector2i(4, 2), 1)
	q.make_belt(Vector2i(5, 2), 1)
	q.make_bucket(Vector2i(6, 2), 24, 1, "WHT")
	for t in 40:
		q.tick()
	_check(q.cell(Vector2i(6, 2)).count > 25, "x with 3 inputs: 2*3*4 = 24 at full pace (%d)" % q.cell(Vector2i(6, 2)).count)
	var n := FactoryFloor.new(0)
	n.make_pool(Vector2i(0, 2), 1)
	n.make_belt(Vector2i(1, 2), 1)
	n.make_belt(Vector2i(2, 2), 1)
	n.make_pool(Vector2i(3, 0), 4)
	n.make_belt(Vector2i(3, 1), 2)
	n.make_pool(Vector2i(3, 4), 2)
	n.make_belt(Vector2i(3, 3), 0)
	n.make_op(Vector2i(3, 2), "-")
	n.make_belt(Vector2i(4, 2), 1)
	n.make_belt(Vector2i(5, 2), 1)
	n.make_bucket(Vector2i(6, 2), 99, 1, "WHT")
	for t in 25:
		n.tick()
	_check(n.cell(Vector2i(3, 2)).outbuf[0] == null and n.cell(Vector2i(6, 2)).count == 0, "- with 3 connected belts holds them and never fires")


# ------------------------------------------------------------------ machines (throughput, nesting)

func _test_machines() -> void:
	print("- machines: interior rate == parent output rate (1/tick), nested L0>L1>L2 also 1/tick")
	# m3 (2 in -> 4 out) through the Sim API: interior '+' (3 + 2 = 5) -> parent out pin -> bucket (retargeted to 5)
	var s = _new_sim()
	s.build_level(100)   # final level: every tool unlocked, 4 buckets on the classic slots
	s.root.cell(Vector2i(7, H - 1)).target = 5
	s.root.make_pool(Vector2i(4, 0), 3)   # test-only extra pools for the 3 + 2 = 5 machine
	s.root.make_pool(Vector2i(2, 0), 2)
	_check(s.place_machine(Vector2i(6, 9), "m3"), "place m3 at body col 6, top row 9")
	var m: MachineData = s.root.machines[0]
	s.enter_machine(m)
	_check(s.active_floor() == m.floor and m.floor.depth == 1, "enter machine -> interior floor at depth 1")
	# interior pins are centred: in0 (0,7), in1 (0,8) on the left; out0..out3 (9,6)..(9,9) on the right
	_check(m.floor.cell(Vector2i(0, 7)).type == GridCell.T.PIN_IN and m.floor.cell(Vector2i(0, 8)).pin_idx == 1 and m.floor.cell(Vector2i(9, 6)).type == GridCell.T.PIN_OUT and m.floor.cell(Vector2i(9, 9)).pin_idx == 3, "interior pins are centred: in rows 7,8 (left) / out rows 6..9 (right)")
	s.place_op(Vector2i(6, 7), "+")
	s.lay_path([Vector2i(0, 7), Vector2i(1, 7), Vector2i(2, 7), Vector2i(3, 7), Vector2i(4, 7), Vector2i(5, 7), Vector2i(6, 7)])
	s.lay_path([Vector2i(0, 8), Vector2i(1, 8), Vector2i(2, 8), Vector2i(3, 8), Vector2i(4, 8), Vector2i(5, 8), Vector2i(6, 8), Vector2i(6, 7)])
	s.lay_path([Vector2i(6, 7), Vector2i(7, 7), Vector2i(8, 7), Vector2i(8, 6), Vector2i(9, 6)])
	s.go_up()
	s.lay_path([Vector2i(4, 0), Vector2i(4, 1), Vector2i(4, 2), Vector2i(4, 3), Vector2i(4, 4), Vector2i(4, 5), Vector2i(4, 6), Vector2i(4, 7), Vector2i(4, 8), Vector2i(4, 9), Vector2i(5, 9)])
	s.lay_path([Vector2i(2, 0), Vector2i(2, 1), Vector2i(2, 2), Vector2i(2, 3), Vector2i(2, 4), Vector2i(2, 5), Vector2i(2, 6), Vector2i(2, 7), Vector2i(2, 8), Vector2i(2, 9), Vector2i(2, 10), Vector2i(3, 10), Vector2i(4, 10), Vector2i(5, 10)])
	s.lay_path([Vector2i(7, 9), Vector2i(8, 9), Vector2i(8, 10), Vector2i(8, 11), Vector2i(8, 12), Vector2i(8, 13), Vector2i(8, 14), Vector2i(7, 14), Vector2i(7, 15)])
	for t in 50:
		s.tick()
	var b: GridCell = s.root.cell(Vector2i(7, H - 1))
	var c1: int = b.count
	for t in 40:
		s.tick()
	_check(b.count - c1 == 40, "parent gets exactly 1/tick from the machine (got %d in 40 ticks)" % (b.count - c1))

	# nested: L0 m2 (1->2, only in0/out0 wired) -> L1 m1 (1->1 pass-through) -> L2 belts; pins work on every level
	var s2 = _new_sim()
	s2.build_level(100)
	s2.root.cell(Vector2i(7, H - 1)).target = 5
	s2.root.make_pool(Vector2i(8, 0), 5)   # test-only pool so the pass-through value differs from 1
	_check(s2.place_machine(Vector2i(6, 9), "m2"), "outer m2 placed")
	var outer: MachineData = s2.root.machines[0]
	s2.enter_machine(outer)
	var l1: FactoryFloor = s2.active_floor()
	_check(s2.place_machine(Vector2i(4, 6), "m1"), "inner m1 placed on L1")
	var inner: MachineData = l1.machines[0]
	# outer m2 (1->2) interior pins: in0 (0,7), out0 (9,7) / out1 (9,8). Inner m1 occupies
	# cols 3-5 rows 6-7, so approach its in0 (3,6) along row 6.
	s2.lay_path([Vector2i(0, 7), Vector2i(1, 7), Vector2i(1, 6), Vector2i(2, 6), Vector2i(3, 6)])
	s2.lay_path([Vector2i(5, 6), Vector2i(6, 6), Vector2i(7, 6), Vector2i(8, 6), Vector2i(8, 7), Vector2i(9, 7)])
	s2.enter_machine(inner)
	_check(l1.depth == 1 and s2.active_floor().depth == 2 and not s2.place_machine(Vector2i(4, 6), "m1"), "depth 2 reached; no machines allowed at depth 2")
	s2.lay_path([Vector2i(0, 7), Vector2i(1, 7), Vector2i(2, 7), Vector2i(3, 7), Vector2i(4, 7), Vector2i(5, 7), Vector2i(6, 7), Vector2i(7, 7), Vector2i(8, 7), Vector2i(9, 7)])
	s2.go_up()
	s2.go_up()
	s2.lay_path([Vector2i(8, 0), Vector2i(8, 1), Vector2i(8, 2), Vector2i(7, 2), Vector2i(6, 2), Vector2i(5, 2), Vector2i(4, 2), Vector2i(4, 3), Vector2i(4, 4), Vector2i(4, 5), Vector2i(4, 6), Vector2i(4, 7), Vector2i(4, 8), Vector2i(4, 9), Vector2i(5, 9)])
	s2.lay_path([Vector2i(7, 9), Vector2i(8, 9), Vector2i(9, 9), Vector2i(9, 10), Vector2i(9, 11), Vector2i(9, 12), Vector2i(9, 13), Vector2i(9, 14), Vector2i(8, 14), Vector2i(7, 14), Vector2i(7, 15)])
	for t in 70:
		s2.tick()
	var b2: GridCell = s2.root.cell(Vector2i(7, H - 1))
	var d1: int = b2.count
	for t in 40:
		s2.tick()
	_check(b2.count - d1 == 40, "nested L0 > L1 > L2 keeps 1/tick (got %d in 40 ticks)" % (b2.count - d1))
	_check(outer.inbox.size() == 1 and outer.outbox.size() == 2 and inner.inbox.size() == 1 and inner.outbox.size() == 1, "pin buffers: m2 = 1 in / 2 out, m1 = 1 in / 1 out")
	s.free()
	s2.free()

	# moving a machine (drag): belts under the new footprint are wiped, permanent sources block
	var s3 = _new_sim()
	s3.build_level(100)
	_check(s3.place_machine(Vector2i(6, 4), "m2"), "m2 for moving placed")   # top_left (5,4), rows 4-5
	var mm: MachineData = s3.root.machines[0]
	s3.lay_path([Vector2i(2, 6), Vector2i(3, 6), Vector2i(4, 6), Vector2i(5, 6), Vector2i(6, 6), Vector2i(7, 6), Vector2i(8, 6), Vector2i(9, 6)])
	_check(not s3.can_move_machine(mm, Vector2i(0, 0)) and not s3.can_move_machine(mm, Vector2i(0, 14)), "can't drop a machine onto pools or a bucket")
	var wiped: int = s3.move_machine(mm, Vector2i(5, 6))
	_check(wiped == 3 and mm.top_left == Vector2i(5, 6), "move over belts wipes just those 3 belts (got %d)" % wiped)
	_check(s3.root.cell(Vector2i(5, 6)).type == GridCell.T.PIN_IN and s3.root.cell(Vector2i(7, 6)).type == GridCell.T.PIN_OUT and s3.root.cell(Vector2i(6, 7)).type == GridCell.T.MACHINE, "footprint re-written at the new spot")
	_check(s3.root.cell(Vector2i(5, 4)).type == GridCell.T.EMPTY and s3.root.cell(Vector2i(7, 4)).type == GridCell.T.EMPTY, "old footprint cleared")
	_check(s3.root.cell(Vector2i(4, 6)).type == GridCell.T.BELT and s3.root.cell(Vector2i(8, 6)).type == GridCell.T.BELT, "belts outside the footprint survive")
	_check(s3.place_machine(Vector2i(2, 10), "m1"), "neighbour m1 placed")   # top_left (1,10), cols 1-3 rows 10-11
	_check(not s3.can_move_machine(mm, Vector2i(2, 10)), "another machine's cells block the move")
	s3.enter_machine(mm)
	var l1b: FactoryFloor = s3.active_floor()
	s3.place_machine(Vector2i(6, 3), "m1")      # nested m1: top_left (5,3) cols 5-7 rows 3-4
	var nm: MachineData = l1b.machines[0]
	_check(s3.move_machine(nm, Vector2i(7, 4)) == 0 and nm.parent_floor == l1b, "nested machine moves on L1 (empty destination)")
	_check(not s3.can_move_machine(nm, Vector2i(7, 6)), "fixed interior out pin (9,7) can never be overwritten")
	s3.free()


# ------------------------------------------------------------------ buckets, frames, bits

func _test_buckets_and_frames() -> void:
	print("- buckets: matching numbers count forever, wrong numbers block; frames/depth/erase sanity")
	var f := FactoryFloor.new(0)
	f.make_pool(Vector2i(0, 0), 0)
	f.make_belt(Vector2i(1, 0), 1)
	f.make_bucket(Vector2i(2, 0), 0, 1, "WHT")
	for t in 23:
		f.tick()
	_check(f.cell(Vector2i(2, 0)).count == 22, "bucket accepts matching numbers forever (+1 each, 22 after 23 ticks)")
	var f2 := FactoryFloor.new(0)
	f2.make_pool(Vector2i(0, 0), 5)
	f2.make_belt(Vector2i(1, 0), 1)
	f2.make_bucket(Vector2i(2, 0), 51, 1, "RED")
	for t in 8:
		f2.tick()
	_check(f2.cell(Vector2i(2, 0)).count == 0 and f2.cell(Vector2i(1, 0)).item == 5, "wrong number refused, block waits on the belt")
	_check(FactoryFloor.apply_op("-", 2, 5) == 3 and FactoryFloor.apply_op("/", 25, 5) == 5 and FactoryFloor.apply_op("/", 23, 2) == 11 and FactoryFloor.apply_op("/", 2, 23) == 11 and FactoryFloor.apply_op("/", 7, 0) == null, "operator math: |2-5|=3, 25/5=5, 23/2=11 (int mode), /0 waits")

	var s = _new_sim()
	s.build_level(100)
	_check(s.root.cells.any(func(c): return c.type == GridCell.T.TRASH) == false, "no trash tile in the level")
	_check(s.root.cells.filter(func(c): return c.type == GridCell.T.POOL).size() == 1 and s.root.cell(Vector2i(0, 0)).type == GridCell.T.POOL, "every level has a single input pool at (0,0)")
	_check(MachineData.counts_for("m1") == Vector2i(1, 1) and MachineData.counts_for("m2") == Vector2i(1, 2) and MachineData.counts_for("m3") == Vector2i(2, 4) and MachineData.counts_for("m4") == Vector2i(2, 1), "frames: m1 1->1, m2 1->2, m3 2->4, m4 2->1")
	var uniq := {}
	for nm in MachineData.MALE_NAMES + MachineData.FEMALE_NAMES:
		uniq[nm] = true
	_check(uniq.size() == 100 and MachineData.MALE_NAMES.size() == 50 and MachineData.FEMALE_NAMES.size() == 50, "name list: 100 unique names (50 male + 50 female)")
	_check(MachineData.name_for_serial(1) == "John" and MachineData.name_for_serial(2) == "Betty" and MachineData.name_for_serial(3) == "Mike" and MachineData.name_for_serial(4) == "Mary" and MachineData.name_for_serial(99) == "Gus" and MachineData.name_for_serial(100) == "Tilly" and MachineData.name_for_serial(101) == "John", "machine names alternate male/female and wrap after 100")
	_check(s.place_machine(Vector2i(4, 3), "m3"), "place m3")
	_check(s.root.machines[0].name == "John" and s.root.machines[0].gender == "M" and s.root.machines[0].display_name() == "John", "first machine is John (male)")
	_check(s.root.machines[0].size == Vector2i(3, 4) and s.root.cell(Vector2i(3, 4)).type == GridCell.T.PIN_IN and s.root.cell(Vector2i(5, 6)).type == GridCell.T.PIN_OUT and s.root.cell(Vector2i(5, 6)).pin_idx == 3, "m3: 3x4 with 2 in / 4 out")
	_check(not s.place_machine(Vector2i(4, 3), "m2"), "no overlapping placement")
	_check(s.place_machine(Vector2i(8, 9), "m2"), "place m2")
	_check(s.root.machines[1].name == "Betty" and s.root.machines[1].gender == "F" and s.root.machines[1].serial == 2, "second machine is Betty (female)")
	_check(s.root.machines[1].size == Vector2i(3, 2) and s.root.cell(Vector2i(7, 9)).type == GridCell.T.PIN_IN and s.root.cell(Vector2i(9, 10)).type == GridCell.T.PIN_OUT and s.root.cell(Vector2i(9, 10)).pin_idx == 1, "m2: 3x2 with 1 in / 2 out")
	_check(s.erase(Vector2i(8, 10)) and s.root.machines.size() == 1 and s.root.cell(Vector2i(7, 9)).type == GridCell.T.EMPTY, "erasing a machine clears its whole footprint")
	_check(s.place_machine(Vector2i(8, 11), "m4"), "place m4")
	_check(s.root.machines[1].size == Vector2i(3, 2) and s.root.cell(Vector2i(7, 11)).type == GridCell.T.PIN_IN and s.root.cell(Vector2i(7, 12)).type == GridCell.T.PIN_IN and s.root.cell(Vector2i(9, 11)).type == GridCell.T.PIN_OUT and s.root.cell(Vector2i(9, 12)).type == GridCell.T.MACHINE, "m4: 3x2 with 2 in / 1 out")
	_check(s.erase(Vector2i(8, 12)) and s.root.machines.size() == 1, "m4 erased whole")
	s.free()


# ------------------------------------------------------------------ levels & progression

func _test_levels() -> void:
	print("- levels: 100 deterministic draft levels — random inputs/outputs, 1-2 primes, 1-4 buckets, unlocks, level 1 belt-only win")
	var ok := true
	var bands := true
	for n in range(1, 101):
		var d: Dictionary = Levels.get_level(n)
		var bs: Array = d.get("buckets", [])
		var want: int = 1 if n <= 5 else (2 if n <= 14 else (3 if n <= 19 else 4))
		if bs.size() != want:
			bands = false
		var inp: int = int(d.get("input", -1))
		if n <= 5:
			if inp != 4:
				ok = false
		else:
			var center: int = mini(n, 99)
			if inp < 1 or inp > 99 or absi(inp - center) > 5:
				ok = false
		var used := {}
		var targets := {}
		var primes := 0
		for b in bs:
			var t: int = int(b["target"])
			var need: int = int(b["need"])
			if need <= 0 or need > 99 or t < 0 or t > 99:
				ok = false
			if used.has(b["color"]) or targets.has(t):
				ok = false
			used[b["color"]] = true
			targets[t] = true
			if Levels._is_prime(t):
				primes += 1
		if n >= 2 and (primes < 1 or primes > 2):
			ok = false
		if n == 1 and primes != 0:
			ok = false
	_check(ok, "100 draft levels: targets 0..99 all distinct, 1-2 prime targets each (L1 tutorial 4), inputs 4 for L1-5 then level +-5 (clamped 1..99), needs 1..99")
	_check(bands, "output buckets ramp: 1 (L1-5), 2 (L6-14), 3 (L15-19), 4 (L20-100)")
	_check(Levels.get_level(1)["buckets"][0]["target"] == 4 and Levels.get_level(1)["buckets"][0]["need"] == 10 and Levels.get_level(1)["input"] == 4, "level 1: input 4, collect 10 x 4 (a plain belt)")
	var l100: Array = Levels.get_level(100)["buckets"]
	_check(l100.size() == 4 and l100[0]["target"] == 51 and l100[1]["target"] == 79 and l100[2]["target"] == 0 and l100[3]["target"] == 99, "level 100 = classic finale buckets [51, 79, 0, 99] (1 prime: 79)")
	var a37: Dictionary = Levels.get_level(37)
	var b37: Dictionary = Levels.get_level(37)
	_check(a37["input"] == b37["input"] and a37["buckets"] == b37["buckets"], "levels are deterministic (level 37 identical on repeated calls)")
	var all_ok := true
	for n in range(2, 101):
		var pr := 0
		for b in Levels.get_level(n)["buckets"]:
			if Levels._is_prime(int(b["target"])):
				pr += 1
		if (pr < 1) or (pr > 2):
			all_ok = false
	_check(all_ok, "every level 2..100 has 1 or 2 prime outputs")
	var u1: Dictionary = Levels.unlock_for(1)
	var u2: Dictionary = Levels.unlock_for(2)
	var u3: Dictionary = Levels.unlock_for(3)
	_check(not u1["machine"] and u1["ops"].is_empty() and not u1["d1"] and u2["machine"] and not u2["d1"] and u2["ops"] == ["+", "-", "*", "/"] and u3["d1"], "unlocks: L1 belt only, L2 machine + all 4 ops, L3 + d1")
	_check(not Levels.unlock_for(5)["nest"] and Levels.unlock_for(6)["nest"], "unlocks: nested machines from L6")

	# level 1 solved with a plain belt from the 4 pool to the 4 bucket -> win at 10
	var s = _new_sim()
	s.save_enabled = false
	s.build_level(1)
	var bucket: GridCell = s.root.cell(Vector2i(5, 15))
	_check(bucket.type == GridCell.T.BUCKET and bucket.target == 4 and bucket.need == 10 and s.root.cells.filter(func(c): return c.type == GridCell.T.BUCKET).size() == 1, "level 1 has just bucket 4 at (5,15) needing 10")
	_check(not s.place_dup(Vector2i(2, 2)) and not s.place_machine(Vector2i(4, 4), "m1"), "level 1: d1 and machines are locked")
	var pth: Array = [Vector2i(0, 0)]
	for y in range(1, 15):
		pth.append(Vector2i(0, y))
	for x in range(1, 6):
		pth.append(Vector2i(x, 14))
	pth.append(Vector2i(5, 15))
	_check(s.lay_path(pth), "level 1 belt path from pool 4 to bucket 4")
	for t in 6:
		s.tick()
	_check(not s.win, "no win yet at 6 ticks")
	for t in 50:
		s.tick()
	_check(s.win and bucket.count >= 10 and s.all_buckets_full(), "level 1 clears with a plain belt (count %d >= 10)" % bucket.count)
	s.free()
