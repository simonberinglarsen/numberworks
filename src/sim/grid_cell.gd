class_name GridCell
extends RefCounted
## One tile of a factory floor.

enum T { EMPTY, BELT, POOL, BUCKET, TRASH, OP, DUP, MACHINE, PIN_IN, PIN_OUT }

var type: int = T.EMPTY

# --- belt ---
var dir: int = -1          # 0=N 1=E 2=S 3=W, -1 = none
var alt_dir: int = -1      # second output of a branch, -1 = none
var rr: int = 0            # round-robin token for branches
var item = null            # int value on the belt, or null (1 item per tile)
var item_from: Vector2i = Vector2i.ZERO
var blocked: bool = false  # true when the block on this tile could not move this tick (stalled)
var anim_t: float = 0.0    # belt animation clock: advances 1 per tick only while this tile moves

# --- pool ---
var digit: int = 0

# --- bucket ---
var target: int = 0
var need: int = 1
var count: int = 0
var color_name: String = ""

# --- operator / duplicator ---
var op: String = "+"
var inval: Array = [null, null, null, null]  # OP only: one input slot per side, indexed 0=N 1=E 2=S 3=W
var inbuf: Array = [null, null]    # DUP only: single input slot (index 0)
var outbuf: Array = [null, null]   # OP uses slot 0 (the single output), DUP uses both

# --- machine link (MACHINE / PIN_IN / PIN_OUT) ---
var machine = null
var pin_idx: int = 0
