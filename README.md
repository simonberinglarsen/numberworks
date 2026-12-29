# Numberworks

Godot 4.8 · GDScript · Compatibility renderer (WebGL2) · portrait phone-first · web export ready.

A complete little math-factory puzzle with **100 levels**. Every level starts from one infinite
gray **input pool** (digit `4` on levels 1–5, then a randomised digit near the level number);
your job is to **collect a required amount of each target number** into the buckets (1–4
buckets per level). Build **conveyor belts**, **machines** (pin frames `m1 1→1`, `m2 1→2`,
`m3 2→4`, `m4 2→1`), **`d1` duplicators** and the operators `+ − × ÷` — up to machines inside
machines — to turn the input digit into every target number.

Menus & flow: **main menu** (Continue / Play + Restart game), **in-game menu** (Resume / Restart
level / Main menu), and a **LEVEL COMPLETE** screen that counts up every collected number with
confetti and waits for **OK**.

---

## Run it

**Play online (phone friendly):** https://simonberinglarsen.github.io/numberworks/ — hosted on
GitHub Pages from the `gh-pages` branch (see “Published build” below).

Or run it locally:

```
godot --path C:\code\mathgame
```
(or open the folder in Godot 4.8 and press F5). Desktop mouse works; on a phone, touches are
converted to mouse events (`emulate_mouse_from_touch`), so the same input code drives both.

## How to play

| action | how |
|---|---|
| goal | collect `need` blocks of each bucket's target number (the bucket crate shows `count/need`, e.g. `7/20`). All buckets reaching their goal → **LEVEL COMPLETE** → tap **OK** for the next level |
| main menu | **Night Shift Arcade** animated background (retro sunset sun with scrolling stripes, flanking factory gears, sweeping stage beams, perspective neon grid, pulsing spectrum wall, chasing marquee bulbs, beat-synced confetti and a glowing conveyor roller-coaster carrying numbered blocks in a loop around the panel), then a minimal panel: **PLAY** (or **CONTINUE · LV n** when there is progress) as the primary gold button, **RESTART** and **SETTINGS** as secondary teal buttons, and a single footer line (`100 LEVELS`). **CONTINUE resumes the current level exactly as it was left** (belts, machines, interiors, ticks, even the open floor) — only **RESTART** (main menu: restart game; in-game menu: restart level) rebuilds and cleans the level. Reloading the app later starts the saved level fresh (only the level number is persisted). Music starts on the first tap (browser autoplay rule). Progress is saved automatically in `user://numberworks.cfg` |
| in-game menu | top-right burger icon (three bars, `src/ui/burger_icon.gd`) pauses and opens **RESUME / RESTART / MAIN MENU / SETTINGS** — MAIN MENU keeps the level in memory so CONTINUE brings it back untouched |
| settings | sheet with **MUSIC ON/OFF** toggle + a percentage and slider, **SFX ON/OFF** toggle + a percentage and slider (chunky touch sliders, live preview blip on the SFX slider) and **BACK**. Saved in the same save file (`music_on`, `sfx_on`, `music_vol`, `sfx_vol`) |
| speed | top-right `1×` cycles 1× 2× 4× |
| lay belt | with **BELT** selected: drag from the pool / pin / belt across tiles. Belt tiles point along your drag; the last dragged cell stays an empty "loose end" |
| branch | start a drag **on an existing belt** → the belt gets a second output (yellow arrow). Blocks alternate between the two arms (round-robin = half pace each) |
| add machine | **MACHINE** → pick `m1` (1→1), `m2` (1→2), `m3` (2→4) or `m4` (2→1) → tap an empty floor spot (machine is 3 tiles wide, body centred on the tapped column, top at the tapped row; height = max(in,out,2), so 3×2 for m1/m2/m4 and 3×4 for m3) |
| go inside | with **BELT** selected: tap a machine. Title bar shows `LV n · HOME` on the world floor, then `LV n · HOME > John` inside John, `LV n · HOME > John > Betty` nested (shrinks its font on deep nesting); `UP` goes back one level |
| move machine | with **BELT** selected: press on a machine's body and drag it to another spot, release to drop. The machine moves whole (its built interior and buffers come along). Belts under the new footprint are deleted — an orange X on the drag ghost warns you — so you have to rebuild them. Everything else (pools, buckets, operators, `d1`, pins, other machines) can never be overwritten: the ghost turns red and the drop is refused. Dragging from a pin still lays belts |
| inside a machine | input pins are **sources** on the left edge, labelled **`i1, i2, …`**, output pins are **sinks** on the right edge, labelled **`o1, o2, …`** (same labels on the machine frame pins), vertically **centred** on the 16-row floor: 1 pin → row 7, 2 pins → rows 7–8, 4 pins → rows 6–9. Tools: belts, unlocked operators (tap to place), `d1`, and nested machines (L1 only → L2) |
| duplicator `d1` | tap to place (any floor). 1 in → 2 out: copies every block to both outputs at full pace (needs two outgoing belts to actually double) |
| erase | **ERASE** → tap or **drag across tiles** to wipe everything along the drag (a machine is removed whole as soon as the drag touches any of its cells, with a footprint-sized explosion; pools/buckets/pins stay) |
| bottom toolbar | icon-only game buttons (drawn in code by `src/ui/tool_icon.gd`: glossy face, thick bottom lip, pressed/hover/active states): belt tube with a `5` block, tilted eraser, operator tiles `+ - × ÷`, `d1` fork icon (1 in → 2 out), mini machine frame. Active tool is the raised gold button with a sparkle |

## Levels & progression (100 deterministic draft levels)

Definitions live in `src/sim/levels.gd` (`Levels.get_level(n)` for n = 1..100; fixed seeds, so
every level is identical every run). Full table: [`LEVELS.md`](LEVELS.md).

- **Input**: one infinite pool at (0,0). Levels **1–5 → 4**; levels **6–100 → random around the
  level number**: `clamp(level + rng(-5..+5), 1, 99)` (grows with the level, with ±5 jitter).
- **Output buckets**: 1 for levels **1–5** (col 5), 2 for **6–14** (cols 3, 6), 3 for **15–19**
  (cols 1, 4, 7), 4 for **20–100** (cols 1, 3, 5, 7). (The overlapping boundaries from the
  brief are resolved as 1–5 / 6–14 / 15–19 / 20–100.)
- **Targets**: random **0..99**, all distinct within a level; every level 2–100 has **1 or 2
  prime** targets. Level 1 is the belt-only tutorial (`4 → 4`, need 10); level 100 is the
  classic finale `51, 79, 0, 99` (one prime: 79). `51 / 79 / 0 / 99` keep their iconic
  RED/YEL/WHT/BLK colours; other targets take the next free distinct colour.
- **Needs**: main bucket climbs 10 → 72 with the level (+15 on every 9th level, capped 90);
  other buckets scale ×0.65 / ×0.5 / ×0.4; clamped 3..99 (max 99 everywhere).

Tools unlock step by step (`Levels.unlock_for(n)`):

| level | unlocks |
|---|---|
| 1 | belt + erase only — **FIRST RUN**: input 4, collect `10 × 4` with a plain belt |
| 2 | + MACHINE tool and **all 4 operators** (`+ − × ÷`) — single prime target from input 4 |
| 3 | + duplicator `d1` |
| 6 | + nested machines (machine inside machine) — same level where inputs start varying and outputs become 2 |

Level **100** is **GRAND FINALE** (`51 RED ×30, 79 YEL ×20, 0 WHT ×20, 99 BLK ×15`, random
input near 100); clearing it shows **ALL 100 LEVELS CLEAR!** and OK returns to the main menu.

Handy math with any input `N`: `0 = N−N`, `1 = N÷N`, `N+1 = N + N÷N`, `2N = N+N`,
`N² = N×N`; double copies with `d1` / `m2` (1→2) and combine them — every target and need is
capped at 99.

### Implemented rules

- **Tick = 0.5 s** (2 Hz) with smooth glide between tiles. One item per belt tile; every floor
  (world + every machine interior, recursively) ticks every tick, whichever floor is shown.
- **Follow-the-leader belts**: a packed belt advances 1 tile/tick; max throughput 1 block/tick.
- **Branch** = round-robin split that consumes nothing: 1 in → exactly 1 out (never 2).
  While both arms can accept, item 1 goes the main way, item 2 the branch, item 3 main… so each
  arm carries **half** as many items per tick as the incoming belt. If the arm whose turn it is
  is **stuck** (blocked downstream or not connected yet), that arm stays stuck but the block
  takes the **other, open arm** instead — the open arm keeps delivering (at full pace when the
  other is stuck; back to half/half as soon as the stuck arm frees up, because the turn token
  still flips). Only if *both* arms refuse does the block wait at the branch. Branches show
  yellow edge chevrons that stay visible above numbered blocks. Dragging from a belt along its
  own direction just continues it.
- **Operators** have one input slot **per side** (N/E/S/W) and one output slot:
  - A belt delivers into the operator only through its own side's slot. If that slot already
    holds a block, the belt is refused → the block stays on the belt and the whole line behind
    it stops (backpressure).
  - An operator fires only when **every side fed by a belt** holds its block (minimum 2 blocks)
    and its output slot is free. Then it consumes all of those blocks and emits exactly one
    result onto an adjacent belt that isn't pointing into the operator.
  - Same numbers on two belts always give the same result (1s from the west + 4s from the north
    = 5, never 4+4), even when the two feeds run at different paces: the fast side simply waits.
  - `+` = sum of all inputs (2–4), `×` = product of all inputs (2–4). `−` (`|a−b|`) and
    `÷` are binary only: with 3+ connected belts they hold everything and never fire. A single
    connected belt also waits (needs at least 2 inputs).
  - `÷` is **integer division rounded down** of larger ÷ smaller: `24 ÷ 4 = 6`, `23 ÷ 2 = 11`
    (and `2 ÷ 23 = 11`, it's order-independent); the result is always a whole number. Only
    dividing by zero holds the inputs.
  - Operator lights along the bottom of the tile: 4 input lights in N, E, S, W order, then the
    output light — faint = no belt on that side, dark ring = waiting for that belt's block,
    yellow = slot filled.
- **Buckets** accept their target number **forever** and count it: +1 for every matching block
  delivered. The crate pill shows `count/need`; any other number is refused and backs the line
  up (no trash can). When **every** bucket has `count >= need` the level is complete: the sim
  pauses, confetti pops, and the LEVEL COMPLETE overlay collects the numbers.
- **Machines**: input pin takes 1 block (inbox), interior pin tile pushes it into the interior
  belts; interior output sink fills the outbox, the parent output pin pushes it onto parent belts.
  Max depth: L0 world → L1 inside machine → L2 inside nested machine (no machines at L2).
  Belts connect **flat** (no rounded cap) into and out of every machine pin, on every level.
  Machines can be dragged to a new spot: belts under the new footprint are removed, fixed
  sources/sinks (pools, buckets, pins, other machines, operators, `d1`) are never overwritten.
- **Machine names**: every placed machine gets a short name from a 100-name list (50 male +
  50 female, in `src/sim/machine.gd`: `MALE_NAMES`, `FEMALE_NAMES`), alternating by placement
  order: #1 John (m), #2 Betty (f), #3 Mike (m), #4 Mary (f), ... wrapping after 100. The name
  sits on the machine's badge (yellow = male, pink = female) with a small `m1..m4` kind tag
  underneath, and the breadcrumb shows the names as you descend (`HOME > John > Betty`).
- **Juice / FX (phone-aware)**: pools pulse + pop sparks on every emit, operators fire a warm
  glow/ray/ring/spark burst and float the result number up, `d1` copies burst pastel stars,
  machine out pins flash orange when they push, buckets rain colour confetti + `+1`, belt drags
  sparkle along the path, machine place/drop kicks the screen with rings, rays, dust and teal
  belt shards, **erasing a machine blasts a footprint-sized explosion** (warm glow + rays, double
  ring, dust across the footprint, stars, teal/badge/pin shards, floating `POOF!`; m3 bursts
  about twice as big as m1/m2/m4), LEVEL CLEAR is a confetti storm. All particles are
  lightweight vector primitives (no textures/shaders) with a hard budget: 640 desktop, 420 on
  phones with 68% burst counts, and the view auto-thins particles further if frames drop below
  ~37 fps. Board rendering pauses while a menu / overlay fully covers it.
- **Comic sound words**: floating text popups are **white with a thick black outline + hard black
  drop shadow**, pop in oversized then settle, tilt at a random angle and wobble while rising;
  comic words are scaled up ~1.4× (and the border scales with the font size).
  Random pools: machine erase `POOF! / POW! / BAM! / ZAP! / BOOM! / BONK! / KA-POW! / WHOOSH! /
  KABLAM!`, machine place `TA-DA! / ZAP! / BOOM! / POP! / CLUNK! / BAM! / SHABANG!`, machine
  drop `WHAM! / CLUNK! / THUD! / BONK! / BAM! / PLOP! / BOOF!`, bucket accept `+1` (mostly) or
  `YUM! / NOM! / GULP! / MUNCH!`, d1 `ZIP! / ZAP! / TWIN! / COPY!`, pool `BLIP! / BLOOP! /
  POP! / ZAP!`; operator results and `+1` tilt gently, comic words tilt harder.
- **Number blocks**: every number gets its own consistent look derived from its value — a
  regular polygon with **3–6 edges** (twist + pastel hue from a hash of the number), so the
  same number always looks the same and different numbers look different. `0 / 51 / 79 / 99`
  keep their iconic white / red / yellow / dark-slate bucket colours. Shapes are drawn with
  chunky dark outline, inner gloss, shine dot and drop shadow.
- **Font**: the whole UI uses **Lilita One** (Google Fonts, SIL Open Font License — license in
  `assets/fonts/LilitaOne-OFL.txt`), a chunky playful cartoon font, including all custom-drawn
  numbers, comic words and labels.
- **Unified, minimal menus + animated main menu**: every menu sheet (main menu, PAUSED in-game
  menu, SETTINGS, ADD MACHINE palette) uses the same design system with deliberately little
  copy so text can be large — all buttons are **80 px tall, radius 18, 24 px Lilita One**, in
  only two flavours: **primary = gold** (main action: PLAY/CONTINUE, RESUME, CANCEL, active
  toggles) and **secondary = teal** (RESTART, SETTINGS, MAIN MENU, frame choices, BACK). Titles
  are 46 px gold with a dark shadow, and the few remaining captions/labels/footers (subtitle,
  percentage, `100 LEVELS`) are 24 px. Palette buttons are just `m1  1 > 1` etc., SETTINGS shows
  only the toggles, percentages and sliders, the PAUSED menu has no subtitle, and the complete
  overlay drops its hint line (OK is obvious). The main menu sits on
  `src/ui/menu_bg.gd` — **Night Shift Arcade**: deep-space sunset sky, a big glowing retro sun
  with scrolling cut-out stripes, meshing gold/teal gears (extra set-dressing gears appear on
  wide screens), sweeping stadium spotlights, a retro perspective floor grid, floating math
  glyphs, rising embers, a 27-bar equalizer wall, a border of chasing marquee bulbs, and a
  glowing conveyor roller-coaster looping around the panel carrying numbered blocks in the same
  per-number shapes/colours as in-game. Everything breathes at **85 BPM** (the tempo of the
  Title Screen tune): bulbs
  chase, blocks hop, the sun flares and a confetti burst pops from the sun and bottom belt every
  two bars (36 pieces, capped by lifetime). Wide screens get extra side gears; all primitives
  are lightweight vector draws + cached gradient textures, and the animation pauses while the
  menu is hidden.
- **Audio (see `assets/audio/CREDITS.md`)**: the main-menu and in-game tunes are **"Title
  Screen"** (#5, 11.3 s, 16 beats ≈ 85 BPM) and **"Level 2"** (#3, 72.8 s, ≈ 105 BPM) from
  **"5 Chiptunes (Action)" by Juhani Junkala** (CC0, https://opengameart.org/content/5-chiptunes-action),
  converted WAV→stereo Ogg Vorbis and looped. The level-complete tune **"Factory Hero Fanfare"**
  (E major, 144 BPM, 26.7 s) is original, synthesized from scratch by
  `tools/audio/compose_soundtrack.py` (regenerate only that one with `--only complete`).
  Tracks switch automatically with the screen (menu ↔ game ↔ complete; OK on the results
  screen brings the game theme back). Music is ON by default and starts as soon as the main
  menu appears (desktop immediately; browsers may hold the first `play()` until the first
  tap/click/key, where `_input` retries the current theme). 17 realistic
  SFX from rubberduck's *100 CC0 SFX* / *#2* packs (real switch clicks, paper flips, wood/metal
  hits, explosion + debris, plop, tools) plus Kenney's coin clink and low explosion boom, played
  from an 8-player round-robin pool with slight random pitch. **SETTINGS** (main menu + in-game
  menu) toggles music and SFX independently and sets each volume 0–100%: music maps linearly to
  −34…−2 dB (70% default), SFX volume trims every effect by 0…−22 dB, per-effect gains balance
  the raw recordings; toggling off / sliding to 0 mutes that channel. Settings persist in
  `user://numberworks.cfg`. Pool / pin-out ticks stay silent so the coin + clink rhythm isn't
  drowned out, and sim-fx blips are rate-limited to ~11 `play()` calls/s. Regenerate the
  original level-complete tune with
  `python tools/audio/compose_soundtrack.py --only complete [--report]`
  (needs numpy, scipy and ffmpeg; deterministic).
  **Web audio playback type**: `project.godot` sets `audio/general/default_playback_type.web=0`
  (Stream instead of the web default `1` = Sample). Godot's Sample playback creates a Web Audio
  source per `AudioStreamPlayer.play()`; on iPhone WebKit that leaks and reloads/crashes the page
  after minutes of frequent plays (godotengine/godot#116750, still open; Stream mixes inside
  Godot and feeds one output). Verified on the live build (`web_pb=0`, wasm heap dropped
  115 → 80 MB because streams aren't decoded up front) — note this alone did NOT stop the
  periodic iOS page kill (see diagnostics section), the kill persisted after ~6–7 min of play.
- **LEVEL COMPLETE overlay** (`src/ui/complete_overlay.gd`): dim + looping confetti rain, one
  chunky card per bucket in its colour that pops in with overshoot, counts `0 → need`, gets a
  green check + sparkle ring, and an **OK** button that fades in once the cards have landed.
  Final level shows `ALL 100 LEVELS CLEAR!`; OK then returns to the main menu.

Known shortcuts: a maxed-out machine's leftover belt paths are not auto-cleaned; a branch
pointing at an erased tile jams that belt (erase/re-route); `−` and `÷` are order-independent
(`|a−b|`, bigger ÷ smaller rounded down); `m1` can only currently be used as a pass-through buffer
(pin in → belt → pin out) since there are no unary operators yet.

## Dev loop (fast)

- **Desktop test (no export):** `godot --path C:\code\mathgame` — or keep the project open in the
  Godot editor and press F5 after changes. Runs the code straight from `src/`, starts in ~1 s.
- **Phone test (web):** one export command (~2–4 s; only `index.pck` is repacked, the 31 MB wasm
  is reused): `godot --headless --path C:\code\mathgame --export-release "Web" build\web\index.html`,
  then reload the page on the phone (hard refresh if the old build is cached).
- **Logic checks (sub-second):** see Tests below. I run those on every change before handing over.

## Tests

```
# lean sim smoke suite (72 checks, ~0.9 s): belts/branches/conservation/rib clock, operator rules,
# machine throughput (incl. nested L0>L1>L2), machine moving (wipe belts under, sources block), buckets,
# frames (m1..m4)/depth/erase, centred interior pins, name list (100 unique, alternating male/female),
# 100 draft levels (inputs 4 for L1-5 then level+-5; targets 0..99 distinct with 1-2 primes; bucket bands
# 1-5 / 6-14 / 15-19 / 20-100; deterministic), unlocks (L1 belt -> L2 machine+ops -> L3 d1 -> L6 nesting), level 1 belt-only win
godot --headless --path C:\code\mathgame -s res://tests/sim_smoke.gd

# lean UI smoke (40 checks, ~5 s): synthetic mouse drags/clicks drive the real scene:
# main menu -> SETTINGS (music/sfx toggles, volume slider, BACK) -> PLAY -> level 1 tool gating -> belt drag -> clear + LEVEL COMPLETE overlay -> OK -> level 2,
# level 12 tools -> belt drag, branch, drag-erase, palette -> place m3 -> enter (LV 12 · HOME > John) -> place op + belt -> UP,
# drag machine, erase machine, burger menu -> SETTINGS (open/BACK) -> RESTART LEVEL / MAIN MENU / CONTINUE, sim keeps ticking
godot --headless --path C:\code\mathgame -- --uitest
```

Kept deliberately small — detailed behaviour is verified by playing the game; the suites only
guard the core rules, progression data and the input/menu wiring against regressions.

Dev helpers (in `src/main.gd`):

```
# main menu screenshot
godot --path C:\code\mathgame -- --shot=C:\temp\menu.png
# jump straight into any level (1..100) and screenshot it
godot --path C:\code\mathgame -- --level=25 --shot=C:\temp\lv25.png
# build a demo factory on the final level (input pool -> d1 -> m3(-) -> 0s -> bucket 0 WHT) and save 3 screenshots
godot --path C:\code\mathgame -- --demo --shot=C:\temp\shot.png
# (writes shot.png, shot_inside.png, shot_palette.png)
```

Dev/test runs (`--demo`, `--shot`, `--uitest`) never read or write the player save.

## Web export (phone)

Export preset **Web** is already in `export_presets.cfg` (single-threaded → no special
COOP/COEP headers needed on any host; 720×1280 portrait, canvas resize adaptive).

```
godot --headless --path C:\code\mathgame --export-release "Web" build\web\index.html
```

Then either serve locally and open on the phone (same Wi-Fi):

```
python -m http.server 8000 --directory C:\code\mathgame\build\web
# phone browser: http://<your-pc-ip>:8000
```

### Published build (GitHub Pages)

Live at **https://simonberinglarsen.github.io/numberworks/** — served from the repo's orphan
**`gh-pages`** branch (contains only the exported `build/web` files + `.nojekyll`; the main
branch stays source-only).

Publish a new build with the local script:

```
.\publish.ps1
.\publish.ps1 -Message "Tweak level 42"      # optional commit message
.\publish.ps1 -Godot "C:\path\to\godot_console.exe"
```

`publish.ps1` exports the Web preset, syncs `build/web` into a temp checkout of `gh-pages`
(`%TEMP%\numberworks-gh-pages`), commits and pushes; GitHub Pages rebuilds in ~30–60 s
(progress: `gh api repos/simonberinglarsen/numberworks/pages/builds/latest --jq .status`).
Only `index.pck` changes on most updates, so the 31 MB `index.wasm` is committed once and git
deduplicates it. Pages settings: deploy from branch `gh-pages`, folder `/`.

**Install as an app (PWA)**: the site is a full Progressive Web App — `web/manifest.webmanifest`
(name/short name `Numberworks`, `display: standalone`, `display_override: fullscreen`, portrait,
theme `#0b242c`, 192/512/maskable icons), a custom app icon (`web/icon-*.png`,
`apple-touch-icon.png`, `favicon.png`, generated from the teal `4` crate icon), and `web/sw.js`
(offline shell cache; `publish.ps1` stamps a fresh cache version per publish, network-first for
`index.html`/`index.pck` so updates show up immediately). `html/head_include` in
`export_presets.cfg` injects the manifest link, iOS standalone meta tags
(`apple-mobile-web-app-capable`, `apple-mobile-web-app-status-bar-style=black`, title) and a
small `beforeinstallprompt` bridge.

- **Android Chrome / desktop Chrome / Edge**: the main menu shows an **INSTALL** button once the
  browser reports the app is installable; tapping it opens the native install dialog. Installed
  app gets the Numberworks icon on the home screen / app list and runs standalone (fullscreen,
  no browser bars).
- **iPhone / iPad (Safari *and* Chrome — every iOS browser uses WebKit)**: Apple allows no
  install prompt / `beforeinstallprompt` on iOS at all, so no popup can be fired. Instead the
  game shows a 3-step sheet automatically once per session: `1 Tap Share`, `2 Add to Home
  Screen`, `3 Tap Add`, with a **GOT IT** button; the main menu also keeps an **ADD TO HOME**
  button that reopens the sheet. In Chrome on iPhone the Share icon is to the right of the
  address bar (`Share → Add to Home Screen → Add`); on Safari it's the Share icon in the
  toolbar. Since iOS 16.4 Chrome can add web apps too; the game then launches from the
  home-screen icon in fullscreen standalone mode (portrait, black status bar).
- The install button hides automatically when already running standalone or when the browser
  can't install (Firefox desktop, plain LAN http, desktop app). The service worker only
  registers on HTTPS / localhost (GitHub Pages is HTTPS).

### On-device diagnostics log (troubleshooting crashes/restarts)

The web build keeps a persistent ring-buffer log in `localStorage` (`nw_log_v1`, last 600
lines), written by both the page (`web/head_include.html`) and the game (`main.gd` `_log`):

- **Boot**: session id, URL, standalone mode, DPR, screen/window size, JS heap, full user agent;
  if the previous session ended **without** a `pagehide` event (crash / OS kill / force reload)
  the next boot logs `WARNING previous session ended WITHOUT pagehide ... last entry: ...`.
- **Lifecycle**: `visibilitychange`, `pagehide`, `pageshow`, `beforeunload`, `freeze`, `resume`.
- **Errors**: JS `error` / `unhandledrejection` (message, file, line, stack), captured
  `webglcontextlost` / `webglcontextrestored`, console output mirrored into the log (Godot
  engine banner incl. WebGL renderer line, warnings/errors), service-worker + install prompt
  events.
- **Game**: boot info (engine, view/window size, memory), `floor_changed` (breadcrumb), level
  start/resume/complete/win, menu/settings/install clicks, `flash:` messages (errors/goals).
- **Heartbeat every 3 s**: screen, level, depth, path size, tick count, win flag, speed, FPS,
  live particle count, cell size, items/machines on the active floor, **wasm linear heap MB**
  (`engine.rtenv.HEAPU8.length/1MB` — works on iOS Safari where `performance.memory` doesn't
  exist; JS heap MB is added on Chromium), Godot node count, orphan nodes, object count,
  resource count, draw calls, primitives, texture memory (`RENDER_TEXTURE_MEM_USED`), buffer
  memory (`RENDER_BUFFER_MEM_USED`) and total video memory (`RENDER_VIDEO_MEM_USED`).
- **Findings on the iPhone page-kill hunt**: glyph atlases (fixed font sizes) brought
  `texmem` from 116.7 MB → 21.9 MB and `wasm` from 227.8 → 79.8 MB; with Stream audio the wasm
  heap stays flat at 79.8 MB and `bufmem`/`vidmem`/`nodes`/`objs` are flat too — yet WebKit
  still kills the standalone web-app page after ~6–7 min of heavy play with no JS error, no
  `webglcontextlost` and no `pagehide` (crash lengths: 2:46 → 3:10 → 6:25 → 6:51). This matches
  open engine/OS-level reports (godotengine/godot#110187, #116750) rather than a game-state
  leak. `src/ui/floor_view.gd` caches its `StyleBoxFlat` rounded rects (`_sb_cache`, bounded)
  instead of allocating hundreds per frame, and `FactoryFloor.dispose()` breaks the
  floor↔machine RefCounted cycles so old levels / erased machines are freed (was ~300 leaked
  objects per level start).
- **Memory snapshot on events**: boot, menu, floor changes, level start (`level_ready`), WIN,
  level complete and pause menu lines also end with `| wasm=… nodes=… orphan=… objs=… texmem=…`
  so a crash right after an event still has numbers. Tool picks, palette picks, belt paths,
  operator/duplicator/machine placements, erases, machine moves and speed toggles are logged too.
- **Glyph-atlas discipline**: Godot allocates a glyph atlas texture per (font, size) and each
  atlas page costs several MB on the web, so nothing animates the font size any more. Pop-in
  effects (comic text popups in `floor_view.gd`, the LEVEL COMPLETE title/card numbers/counter in
  `complete_overlay.gd`) use a FIXED size snapped to a short palette (`FS_PALETTE` / `_snap_fs`)
  and scale via `draw_set_transform`; menu background glyphs use three fixed sizes. Before this,
  animating sizes through every integer had cached ~40 sizes → `texmem` 116.7 MB on iPhone
  (now ~12-20 MB) and pushed the wasm heap to 228 MB.
- **High-DPR cap (phones)**: `head_include.html` caps `window.devicePixelRatio` at 2 before Godot
  boots (iPhone 3x → 2x), cutting the WebGL backing store from ~1170×2391 to ~780×1594
  (2.25× fewer pixels to shade, less canvas/GPU memory) while keeping the CSS layout identical;
  the boot log shows `dpr=2 (native 3)`.

**Which build am I running?** `publish.ps1` stamps each export with a build id
(`yyyyMMdd-HHmmss`, e.g. `20261229-001531`) that is baked into `index.html` (`window.nwBuild`),
written to `version.txt`, shown in the **main-menu footer** (`100 LEVELS · BUILD …`), shown in
**SETTINGS** under the BACK button (`BUILD …`), and recorded as the first `[boot] build=…` log
line. Reload the page and compare the footer with the latest build id in the chat; if it still
shows an older id, the browser served a cached copy of `index.html` — reload again (the service
worker is network-first for `index.html`, so a normal reload gets the new build on the second try
at worst).

**How to get the log from the phone**: open **SETTINGS** → tap **VIEW LOG** (web-only button).
An HTML panel opens above the game showing the whole log (scrollable, newest at the bottom, live
updating) with two big buttons: **COPY LOG** (runs inside the real DOM tap so iOS allows the
clipboard; shows `COPIED!`, or `COPY FAILED - SELECT TEXT` if the browser refuses — then
long-press the text to select/copy) and **CLOSE**. Paste the clipboard into the chat. In a
desktop browser console you can also run `nwGetLog()` / `nwClearLog()`. The log survives the
crash/reload, so the boot line right after the restart still contains the previous session's
final entries.

The same `build/web/` folder can also be served locally (`python -m http.server`) or dropped on
Netlify / itch.io / Cloudflare Pages. Nothing else is required (single-threaded → no COOP/COEP
headers, GDScript only, Compatibility renderer).

Note: `build/web/index.wasm` is ~31 MB (Godot runtime), `index.pck` is ~3 MB (code + CC0 SFX +
music loops) — first load takes a few seconds on Wi-Fi/4G, then the browser caches it. The game requests the menu theme as soon as the
main menu appears; if the browser blocks that first `play()`, the first tap/click/key retries it
(and desktop starts immediately). `--mute-audio` / headless runs stay error-free.
UI text sticks to ASCII / Latin-1 glyphs (`· × ÷`) because symbols like `→` or `−` are missing
from the built-in font and render as boxes in the web export (no OS font fallback there).
Player progress is saved through `user://` (ConfigFile), which Godot's web runtime persists in
IndexedDB.

## Layout

```
project.godot               720x1280 portrait, canvas_items/expand, Compatibility, autoload Sim
export_presets.cfg          Web preset (single-threaded)
assets/audio/               music_menu.ogg + music_game.ogg (Juhani Junkala, CC0) + music_complete.ogg (original), 17 CC0 SFX, licenses/, CREDITS.md
tools/audio/                compose_soundtrack.py — deterministic synth/composer/mastering script for the 3 music loops
assets/fonts/               LilitaOne-Regular.ttf (SIL OFL) + LilitaOne-OFL.txt
assets/icon.png             app icon source (also exported to web icons)
web/                        PWA extras copied into build/web: manifest, sw.js, icons, head_include.html, .gdignore
publish.ps1                 export web build + push it to the gh-pages branch (GitHub Pages)
src/
  main.tscn / main.gd       UI controller: main menu, top bar, floor view host, toolbar, hint line,
                            palette sheet, in-game menu, LEVEL COMPLETE flow, demo/shot hooks
  ui/menu_bg.gd             "Night Shift Arcade" animated main-menu background (sun, gears, beams, grid, spectrum, conveyor loop, confetti, bulbs)
  ui/floor_view.gd          custom _draw of the active floor + pointer handling, shadows, particles, screen shake
  ui/tool_icon.gd           vector icons + game-style button faces for the bottom toolbar
  ui/sound_slider.gd        chunky touch volume slider used by the SETTINGS sheet
  ui/complete_overlay.gd    LEVEL COMPLETE screen: confetti, popping bucket cards, count-up, OK button
  sim/sim.gd                autoload "Sim": level building, tick timer, active-floor stack, editing ops, gating, save/load
  sim/levels.gd             100 level definitions, bucket slots/colours, tool unlock schedule
  sim/floor.gd              grid, tick (belts -> sources -> ops), path rules, operator math
  sim/machine.gd            MachineData: frame counts, pins, inbox/outbox, interior floor, name lists
  sim/grid_cell.gd          cell data (belt, pool, bucket, trash, op, dup, machine pins)
tests/
  sim_smoke.gd              headless sim + progression tests (-s)
  ui_smoke.gd               synthetic mouse UI/menu test (--uitest)
```

## Not in this POC (next steps)

- Level select / level map screen, star ratings, machine library shared across levels.
- Sounds, haptics, a voiced/step-by-step tutorial (currently goal flash + hint line).
- Pixel Studio / paint rewards for collected numbers.
- Bigger floors with pan/zoom (current floor is a fixed 10×16 grid sized for thumbs, no zoom needed).
- Unary operators for `m1`, custom HTML shell tweaks if Safari page gestures need suppressing.
