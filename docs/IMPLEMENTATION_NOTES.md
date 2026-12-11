# Signal Rider — Implementation Notes (Phases 1–3)

**Project:** Signal Rider
**Engine:** Godot 4.6.1 (stable, Fedora build) — GDScript
**Physics:** Jolt Physics
**Renderer:** GL Compatibility
**Last updated:** 2026-12-11

This document records **what has been implemented**, **how each problem was
solved**, and **how the work was verified**, so the project can be continued
(Phase 3 onward) without re-deriving decisions.

The authoritative feature spec is
[`Signal_Rider_Core_Mechanics_Implementation_Plan.txt`](Signal_Rider_Core_Mechanics_Implementation_Plan.txt).
This file is the engineering log for it.

---

## 1. Project Structure

The layout mirrors the reference project (`iron-sky`): gameplay code lives under
`src/`, test tooling under `tools/`.

```
signal-rider/
├── project.godot                 # main scene, input map, physics/render settings
├── docs/
│   ├── Signal_Rider_Core_Mechanics_Implementation_Plan.txt
│   └── IMPLEMENTATION_NOTES.md    # this file
├── src/
│   ├── main.tscn                  # Main scene: lighting, track, bike, GameManager, conductor
│   ├── core/
│   │   ├── game_manager.gd        # game-state owner (placeholder)
│   │   ├── chase_camera.gd        # third-person chase camera
│   │   ├── music_conductor.gd     # music playback + audio-clock beat timing
│   │   └── rhythm_judge.gd        # pedal press → beat comparison (Phase 3 foundation)
│   └── player/
│       ├── bike.tscn              # Bike scene (model + collision + pedal + camera)
│       ├── bike.gd                # bicycle movement/steering + momentum
│       └── pedal_input.gd         # pedal tap/hold input, decoupled from movement
└── tools/
    ├── phase1_test.gd             # movement/steering test (run manually)
    ├── phase2_test.gd             # pedal/momentum test (run manually)
    └── phase3_test.gd             # music timing/buffer/calibration test (run manually)
```

### Scene tree (`src/main.tscn`)

```
Main (Node3D)
├── WorldEnvironment        # procedural sky + ambient light
├── Sun (DirectionalLight3D)# points down, casts shadows
├── Track (StaticBody3D)
│   ├── TrackMesh (MeshInstance3D)   # 100×100 ground plane
│   └── TrackCollision (CollisionShape3D)
├── Bike (instance of src/player/bike.tscn)  # at y = 0.52
├── GameManager (Node)
├── MusicConductor (AudioStreamPlayer)  # generated placeholder loop + beat clock
├── RhythmJudge (Node)                  # connects PedalInput to the beat clock
└── Obstacles (Node3D)                  # user-authored CSG obstacle boxes
```

### Bike scene tree (`src/player/bike.tscn`)

```
Bike (CharacterBody3D, group "bike")
├── CollisionShape3D        # BoxShape3D (0.5, 1.05, 1.8) at y = 0.53
├── PedalInput (Node)       # pedal tap/hold tracking (group "pedal_input")
├── BikeModel (Node3D)      # visual model; rolled (Z) when leaning
│   ├── FrontWheel / RearWheel
│   ├── Frame / SeatTube / Seat / Stem / Handlebars
└── Camera3D                # chase camera (chase_camera.gd)
```

---

## 2. Phase 1 Status — Exit Criteria

| Requirement | Status | Notes |
|---|---|---|
| Project opens and runs | ✅ | Clean headless + windowed startup |
| Test track is available | ✅ | 100×100 ground plane with collision |
| Bike scene exists | ✅ | `src/player/bike.tscn` |
| Chase camera follows the bicycle | ✅ | Child of bike, smooth lag, auto-follows heading |
| Keyboard inputs mapped correctly | ✅ | A/D/P/Space/L/R (see §4) |
| Controller mappings without changing logic | ✅ | Controller events bound in Input Map + runtime fallback |
| Bicycle moves forward | ✅ | Automatic, driven by `speed` |
| Responds to left/right steering | ✅ | A = left, D = right (verified) |
| Leans when steering | ✅ | Sideways roll into the turn |
| Camera follows from behind | ✅ | Centered on X, raised, tilted down |
| Camera needs no manual control | ✅ | Fully automatic |
| Movement stable while steering | ✅ | `move_and_slide()`, speed clamped |
| Bike follows track without getting stuck | ✅ | Box collision footprint matches bike |

---

## 2b. Phase 2 Status — Exit Criteria

| Requirement | Status | Notes |
|---|---|---|
| Tap P produces a pedal action | ✅ | `pedal_pressed` fires on press |
| Hold P sustains pedalling | ✅ | `is_held()` stays true |
| Controller X supports the same behaviour | ✅ | `pedal` bound to X |
| Pedalling accelerates gradually | ✅ | `_update_speed()` ramps toward `cruise_speed` |
| Releasing causes coasting/deceleration | ✅ | Coasts toward `min_speed` |
| Spin-up ≈ 0.5 s | ✅ | Measured 0.50 s |
| Spin-down ≈ 1.5 s | ✅ | Measured 1.50 s |
| Maximum speed enforced | ✅ | Clamped to `max_speed` (18) |
| Uphill/downhill modifiers can be applied | ✅ | `set_grade(-1…+1)` |
| Pedal input exposed independently | ✅ | `PedalInput` node, signals + getters |
| Feels responsive without music | ✅ | Real-time loop verified |

---

## 2c. Phase 3 Status — Exit Criteria

| Requirement | Status | Notes |
|---|---|---|
| Music plays reliably | ✅ | Loop starts automatically, survives loop wraps |
| Beat timing derived from audio DSP time | ✅ | `get_playback_position()` + `get_time_since_last_mix()` |
| Beat timing does not drift with frame rate | ✅ | Beat *position* is audio-derived; signals only frame-quantised |
| Pedal timestamps comparable with beat times | ✅ | `RhythmJudge` samples the clock on `pedal_pressed` |
| 100 ms input buffer supported | ✅ | `input_buffer_ms` (configurable) |
| Calibration offset configurable within ±200 ms | ✅ | `calibration_offset_ms`, clamped |
| Timing stable on target hardware | ✅ | Verified on this machine over multiple loops |

---

## 3. What Is Implemented

### 3.1 Bicycle controller — `src/player/bike.gd`

`class_name Bike extends CharacterBody3D`

**Exported tuning values** (Inspector → *Movement* / *Steering* / *Pedal & Momentum* groups):

| Export | Default | Meaning |
|---|---|---|
| `speed` | `8.0` | Current forward speed (units/s) |
| `max_speed` | `18.0` | Upper clamp |
| `min_speed` | `1.0` | Lower clamp / coast floor |
| `steer_rate` | `2.0` | Yaw rate at full steer (rad/s) |
| `max_lean` | `18.0` | Max roll angle (degrees) |
| `lean_return_speed` | `6.0` | How fast lean returns to centre |
| `cruise_speed` | `12.0` | Speed the bike settles at while pedalling |
| `spin_up_time` | `0.5` | Seconds from coast floor to cruise (GDD target) |
| `spin_down_time` | `1.5` | Seconds from cruise to coast floor (GDD target) |
| `uphill_drain` | `12.0` | Extra deceleration at full uphill |
| `downhill_boost` | `10.0` | Extra acceleration at full downhill |
| `pedal_bob_height` | `0.05` | Temporary press feedback (model bob, units) |
| `pedal_bob_return` | `14.0` | How fast the press bob settles |

**Per-frame pipeline** (`_physics_process` → `move_and_slide()`):

1. `_update_steer_input(delta)` — reads `steer_left`/`steer_right`, smooths into `steer_input` (−1…+1).
2. `_apply_steering(delta)` — yaws the body: `yaw_delta = -steer_input * steer_rate * delta`.
3. `_apply_lean(delta)` — rolls the *visual* model: `bike_model.rotation.z`.
4. `_update_speed(delta)` — applies pedal acceleration, coasting, limits and grade.
5. `_apply_movement(delta)` — `velocity = -global_transform.basis.z * speed` (the bike's own forward axis), preserving vertical velocity for future jumps.

**Public API** (used by track/terrain and future rhythm systems):

| Method | Purpose |
|---|---|
| `get_speed() -> float` | Current speed |
| `set_speed(value)` | Set speed, clamped to `[min_speed, max_speed]` |
| `add_speed(delta)` | Add/subtract speed, clamped |
| `is_moving() -> bool` | `speed > min_speed` |
| `set_grade(value)` | Slope: `+1` uphill, `0` flat, `-1` downhill |
| `get_grade() -> float` | Current slope |

**Architecture rule honoured:** speed/movement is owned here. Pedal *state* is
read from the separate `PedalInput` node, and the controller never evaluates
rhythm timing. The track drives slope via `set_grade()`.

**Restart:** `_input()` reloads the current scene on the `restart` action.

### 3.2 Chase camera — `src/core/chase_camera.gd`

`class_name ChaseCamera extends Camera3D`, attached to the bike's `Camera3D`
child. Because it is a child of the bike, it inherits the bike's yaw
automatically (auto-adjusts on curves).

**Exported tuning values** (all public in the Inspector):

| Group | Export | Default | Meaning |
|---|---|---|---|
| Position | `distance` | `5.0` | Distance behind the bike (+Z local) |
| Position | `height` | `3.5` | Height above the bike |
| Position | `side_offset` | `0.0` | 0 = centred on the bike's X axis |
| Position | `follow_speed` | `6.0` | Smoothing speed (higher = snappier) |
| Aim | `look_at_bike` | `true` | Aim ahead of the bike (vs. fixed pitch) |
| Aim | `look_ahead` | `10.0` | How far ahead the camera aims |
| Aim | `look_height` | `0.3` | Height of the aim point (lower = more downward tilt) |
| Aim | `pitch_degrees` | `-15.0` | Fixed downward tilt when `look_at_bike = false` |

The camera sits centred behind the rider and looks at a point ahead on the
trail, producing a **~12° downward pitch** so obstacles ahead are visible. Use
`Camera3D.fov` (built-in export) to widen the view.

### 3.3 Pedal input — `src/player/pedal_input.gd`

`class_name PedalInput extends Node`, a child node of the bike named
`PedalInput`, also in group `"pedal_input"`. It reports **only** pedal state and
does no movement maths or rhythm evaluation (architecture rule).

**Signals / API:**

| Member | Type | Purpose |
|---|---|---|
| `pedal_pressed` | signal | Fired on press (tap or hold start) |
| `pedal_released` | signal | Fired on release |
| `pedal_hold_changed(held)` | signal | Fired whenever held state changes |
| `is_held() -> bool` | method | True while pedal is down |
| `get_last_press_time_msec()` | method | Timestamp of last press |
| `get_last_release_time_msec()` | method | Timestamp of last release |
| `get_last_hold_duration()` | method | Duration of most recent press |
| `was_last_tap() -> bool` | method | True if last press < `tap_max_duration` |
| `tap_max_duration` | export | Tap threshold (`0.25 s`) |

Input is detected two ways: `_input()` for immediate edge detection (catches
taps shorter than a physics frame) and `_physics_process()` polls
`Input.is_action_pressed("pedal")` so programmatic `Input.action_press()` (tests,
AI) also works. Duplicate emission is prevented by the `held` guard.

Other systems can find it via `get_tree().get_first_node_in_group("pedal_input")`,
or from the bike's `pedal_input` reference.

### 3.4 Momentum model — `src/player/bike.gd`

`_update_speed(delta)` implements the GDD behaviour:

- **Pedalling** (`pedal_input.is_held()`):
  - below `cruise_speed` → accelerate at `(cruise − min) / spin_up_time`;
  - above `cruise_speed` (e.g. after a downhill) → ease back toward cruise.
- **Not pedalling** → coast toward `min_speed` at
  `(cruise − min) / spin_down_time`.
- **Grade:** `grade > 0` (uphill) drains at `uphill_drain × grade`;
  `grade < 0` (downhill) adds at `downhill_boost × (−grade)` toward `max_speed`.
- Always clamped to `[min_speed, max_speed]`.

With the defaults this gives a **0.50 s spin-up** and **1.50 s spin-down**,
verified by the test. The track/terrain system only needs to call
`set_grade(-1…+1)`; it never touches movement code.

**Temporary pedal feedback:** the `pedal_pressed` signal sets a small upward
`BikeModel` bob (`pedal_bob_height`) that decays in `_process()` — the minimum
mechanical feedback needed to test the pedal response. Audio/orb/speed-lines
feedback is deferred to later phases.

### 3.5 Game manager — `src/core/game_manager.gd`

Phase 1 placeholder. Finds the bike via `../Bike` (fallback: group `"bike"`),
prints the phase banner and control hint, exposes `bike` for future systems.
Will grow into run structure, segments, scoring and win/lose flow (Phases 6–9).

### 3.6 Scene / lighting — `src/main.tscn`

- `WorldEnvironment` with `ProceduralSkyMaterial` + `Environment`
  (`ambient_light_source = 3` = sky) so the scene is never pitch black.
- `Sun` (`DirectionalLight3D`) rotated to point **downward**, energy `1.2`,
  shadows enabled.
- `Track`: `PlaneMesh` 100×100 with a muted green material and a matching
  `BoxShape3D` collision.

### 3.7 Music conductor — `src/core/music_conductor.gd`

`class_name MusicConductor extends AudioStreamPlayer`, added to `main.tscn` as
`MusicConductor`. It owns music playback **and** turns the audio clock into beat
timing. It does not move the bike.

**Exported tuning values** (Inspector):

| Export | Default | Meaning |
---|---|---|
| `bpm` | `80.0` | Tempo (GDD: Village 80, Tea Fields 100, Summit 120) |
| `beats_per_bar` | `4` | Bar length for accents/`bar` signal |
| `calibration_offset_ms` | `0.0` | Audio/visual calibration, clamped to ±200 ms |
| `input_buffer_ms` | `100.0` | Timing window for a press to count as on-beat |
| `generated_volume_db` | `-8.0` | Volume of the placeholder track |
| `use_generated_track` | `true` | Build the placeholder loop at runtime |
| `generated_beats` | `8` | Beats per placeholder loop |
| `auto_start` | `true` | Start music when the scene loads |

**Audio clock (DSP time, never frame delta):**

```gdscript
var pos := get_playback_position()
pos += AudioServer.get_time_since_last_mix()
pos -= AudioServer.get_output_latency()
```

`get_song_position()` returns a position within one loop. A startup guard clamps
the first ~1.5 s against elapsed time because a freshly started stream can report
the loop end before the audio thread has mixed; this is a sanity bound only.
`get_absolute_song_position()` adds whole-loop offsets so **beat indices stay
continuous across loop repeats** (beat 8 at 6.0 s, beat 9 at 6.75 s, …).

**API / signals:**

| Member | Type | Purpose |
|---|---|---|
| `beat(beat_index)` | signal | Fired once per crossed beat |
| `bar(bar_index)` | signal | Fired at each bar boundary |
| `tap_evaluated(result)` | signal | Fired when a tap is evaluated |
| `get_song_position() -> float` | method | Wrapped audio position (seconds) |
| `get_absolute_song_position() -> float` | method | Monotonic position across loops |
| `get_beat_position(pos = -1) -> float` | method | Fractional beat at a time/now |
| `get_beat_time(beat) -> float` | method | Seconds at which beat `beat` occurs |
| `time_until_next_beat() -> float` | method | Seconds to the next beat |
| `evaluate_position(pos) -> Dictionary` | method | `hit`, `beat`, `offset_ms`, `abs_offset_ms`, `window_ms` |
| `register_tap() -> Dictionary` | method | Evaluate a press *now* (samples the clock) |
| `set_bpm(value)` | method | Change tempo, rebuild loop, restart |
| `cut_for(seconds)` | method | Duck music (e.g. crash) via `stream_paused` |
| `set_calibration_offset_ms(value)` | method | Set + clamp calibration |
| `set_input_buffer_ms(value)` | method | Set + clamp timing window |

**Placeholder track:** the node synthesises an `AudioStreamWAV` at runtime
(no asset import): a decaying kick on every beat, a short high tick for timing,
and a mbira-ish pluck on beats 1 and 3 of each bar. At 80/100/120 BPM the
samples-per-beat is a whole number, so the loop is an exact number of beats and
the grid never drifts across loop boundaries. Set `use_generated_track = false`
and assign a real `AudioStream` to use final music.

**Evaluation:** a positive `calibration_offset_ms` treats the press as later
(corrects a consistently-early player). A press is a `hit` when
`abs(offset_ms) <= input_buffer_ms`. This is deliberately kept out of `bike.gd`.

### 3.8 Rhythm judge — `src/core/rhythm_judge.gd`

`extends Node`, added to `main.tscn` as `RhythmJudge`, group `"rhythm_judge"`.
It connects `PedalInput.pedal_pressed` to `MusicConductor.register_tap()`, so a
press is compared with the beat grid at the moment it happens. It does not move
the bike and renders nothing.

`debug_print = true` currently prints each result:

```
TAP beat=12 offset=+18.3ms HIT (window 100ms)
```

This is the Phase 3 foundation; Phase 4's Beat Circle/scoring will consume the
same `tap_evaluated` result (and may set `debug_print = false`).

---

## 4. Controls / Input Map

Defined in `project.godot` → `[input]` (the correct Godot 4 section name).

| Action | Keyboard | Controller |
|---|---|---|
| `steer_left` | **A** | Left stick X− (axis 0) — runtime fallback also binds LT (axis 4) |
| `steer_right` | **D** | Left stick X+ (axis 0) — runtime fallback also binds RT (axis 5) |
| `pedal` | **P** | X (button 2) |
| `jump` | **Space** | A (button 0) |
| `brake` | **L** | B (button 1) |
| `restart` | **R** | Start (button 6) |

> The implementation plan names LT/RT for steering. The current `[input]`
> entries use the **left stick** for steering (the controller was re-mapped in
> the editor); the runtime fallback additionally binds LT/RT, so both work.
> Swap/remove either in *Project Settings → Input Map* as desired.

**Runtime fallback (`bike.gd _ready`):** every action is ensured to exist and is
given its keyboard + controller event *only if that exact event is missing*.
This means:
- explicit Input Map bindings take precedence,
- controls still work if the Input Map is empty or an action has no event,
- extra fallback bindings (e.g. LT/RT) may also be present.

This fallback exists because the Input Map is edited live and has been reset
more than once. It is a safety net, not a replacement for the Input Map.

**Pedal is now active (Phase 2):** holding **P / X** accelerates toward
`cruise_speed`; releasing coasts down toward `min_speed` (see §3.3–3.4).

---

## 5. Errors Encountered and How They Were Solved

### 5.1 The scene rendered almost black
- **Cause:** the `DirectionalLight3D` was rotated so it pointed *upward*, and
  there was no `WorldEnvironment`, so there was no sky or ambient light.
- **Fix:** added a `WorldEnvironment` with a procedural sky and ambient light,
  re-oriented the sun to shine downward, enabled shadows, and gave the ground a
  visible material.

### 5.2 The bike was invisible
- **Cause:** `bike.tscn` contained `#` comment lines. Godot's `.tscn` parser
  does not support `#` comments there and silently dropped every node after
  them, so no meshes were loaded.
- **Fix:** removed all `#` comment lines from `.tscn` files.
  **Rule for this project: never put `#` comments inside a `.tscn`.**

### 5.3 The bike moved backward / ignored steering
- **Cause:** movement used `-Vector3.FORWARD`. In Godot `Vector3.FORWARD` is
  already `(0, 0, -1)`, so negating it moved the bike toward `+Z` (backward).
  Movement also used a fixed direction instead of the body's facing.
- **Fix:** `velocity = -global_transform.basis.z * speed` — the bike's own
  forward axis — so travel follows the yawed heading. Vertical velocity is
  preserved for future jumps.

### 5.4 Steering was inverted
- **Cause:** a positive Y-rotation turns the `-Z` forward axis toward `-X`
  (i.e. **left**). The code added `+steer_input`, so pressing **D** turned left.
- **Fix:** negate the yaw:
  `yaw_delta = -steer_input * steer_rate * delta`.
  Also reduced `steer_rate` from `3.5` → `2.0` rad/s: the original produced a
  ~130° turn in 0.7 s (a twitchy near-U-turn).

### 5.5 The bike pitched up/down instead of leaning
- **Cause:** lean was written to `bike_model.rotation.x` (pitch =
  nose up/down).
- **Fix:** write lean to `bike_model.rotation.z` (**roll**). The sign
  `target_lean = -steer_input * max_lean` makes the bike bank *into* the turn
  (right turn → lean right, left turn → lean left). Verified: roll ≈ −18°,
  pitch = 0° for a full right turn.

### 5.6 Collision did not match the bike
- **Cause:** a tall vertical `CapsuleShape3D` (radius 0.4, height 1.4) was used.
- **Fix:** a `BoxShape3D` sized `(0.5, 1.05, 1.8)` centred at `y = 0.53`,
  matching the bike's width / height / length footprint (long axis along Z).

### 5.7 Camera framing (centred, raised, looking down)
- **Change:** `side_offset = 0` (centre on X), `height = 3.5`,
  `distance = 5.0`, aim `10` units ahead at `look_height = 0.3`.
- **Result:** measured global pitch `-12.04°`, long stretch of trail visible.
- All camera values exported with sensible ranges → tweakable in the Inspector
  by opening `src/player/bike.tscn` and selecting the `Camera3D` node.

### 5.8 Input actions did not match the spec / invalid section
- **Cause:** `project.godot` contained an invalid `[input_map]` section
  (Godot 4 uses `[input]`) plus ad-hoc actions (`turn left`, `turn right`,
  `pedle`, `break`) that the code and plan do not use.
- **Fix:** the six canonical actions (`steer_left`, `steer_right`, `pedal`,
  `jump`, `brake`, `restart`) live in `[input]`; `[input_map]` is removed; the
  runtime fallback keeps controls working regardless.
- **Caveat (live editor):** while this work was done the Godot editor was open
  and re-saved `project.godot`, reintroducing `[input_map]` and the old action
  names. The file was cleaned again, but the editor holds the old settings in
  memory. **Restart the editor** to load the cleaned Input Map; saving project
  settings from the old session would overwrite it.

### 5.9 Test / screenshot scripts must not stay autoloaded
- **Cause:** temporary autoloads used for testing/screenshots (`ScreenshotTest`,
  `Phase1Test`, `ShotSteer`, …) were left pointing at scripts, some of which
  were deleted, causing startup errors and unwanted prints/quits.
- **Fix:** removed all temporary autoloads. `tools/phase1_test.gd` is run by
  adding it as an autoload *temporarily* (see §6), then removing it.

### 5.10 Headless `parse_input_event` limitation
- **Symptom:** the test line
  `FAIL: Input action not detected after parse_input_event`.
- **Cause:** `Input.parse_input_event()` does not reliably drive action state in
  headless mode. This is a test-harness limitation, not a gameplay bug.
- **Confirmation:** real (non-headless) input works — steering was verified by
  driving the game with `Input.action_press("steer_left")` and rendering frames.

### 5.11 New `class_name PedalInput` not found at parse time
- **Symptom:** `SCRIPT ERROR: Parse Error: Could not find type "PedalInput"`
  and a follow-on inference error when `bike.gd` declared
  `@onready var pedal_input: PedalInput`.
- **Cause:** the open editor had not reimported the project, so the new global
  class was not yet in Godot's script-class cache.
- **Fix:** `bike.gd` references the node untyped
  (`@onready var pedal_input = get_node_or_null("PedalInput")`) and uses duck
  typing (`pedal_input.is_held()`), with an explicit `var pedaling: bool`. The
  `class_name PedalInput` is kept for editor use; gameplay does not depend on the
  cache being warm.

### 5.12 Old Phase 1 test duplicated Input Map actions
- **Symptom:** `ERROR: InputMap already has action "steer_left"` (etc.) during
  the test, after `project.godot` began owning the actions.
- **Cause:** `phase1_test.gd` unconditionally called `InputMap.add_action(...)`.
- **Fix:** the test now only *checks* that the six actions exist and reports
  missing ones; registration belongs to `project.godot` / the `bike.gd` fallback.

### 5.13 `max_lean` appeared to stop at 14° in the lean test
- **Symptom:** the Phase 1 lean test reported `roll=-14.0` instead of `-18.0`.
- **Cause:** not a bug — the `Bike` instance in `main.tscn` stores
  `max_lean = 14.0` (an Inspector override made while tuning). The script default
  is `18.0`.
- **Resolution:** documented; the test still passes (roll < −1°, pitch = 0°).
  Change `max_lean` on the `Bike` node in `main.tscn` to tune the bank angle.

### 5.14 Burst of beats at startup, then silence for the first loop
- **Symptom:** on the first frames the conductor emitted beats 0–7 at once, then
  emitted nothing until 6 s.
- **Cause:** immediately after `play()`, a looping `AudioStreamWAV` can report a
  playback position near the loop end (~5.99 s at 80 BPM). After subtracting
  output latency this looked like the last beat, so `_beat_emitted` jumped to 7
  and every real beat (0–7) was considered already emitted.
- **Fix:** (1) clamp the first ~1.5 s of reported position to elapsed time since
  playback started (a sanity bound, not the timing source); (2) track a
  **monotonic absolute position** with a loop index so beat indices continue
  across wraps (beat 8 at 6.0 s) instead of resetting to 0. Verified: beat 0 at
  0 s, beats every ~0.75 s, beat 8 at 6.014 s with absolute position 6.000.

### 5.15 Parse error inferring `next_beat`
- **Symptom:** `Cannot infer the type of "next_beat" variable because the value
  doesn't have a set type.`
- **Cause:** `floor()` is untyped in this context, so `:= floor(...) + 1.0`
  could not infer.
- **Fix:** annotated it: `var next_beat: float = floor(beat_pos) + 1.0`.

### 5.16 `ObjectDB instances leaked at exit` warning (audio)
- **Symptom:** after `get_tree().quit()` (test) or `--quit-after` (smoke run),
  Godot prints `WARNING: ObjectDB instances leaked at exit`. `--verbose` names
  `AudioStreamWAV` and `AudioStreamPlaybackWAV`.
- **Cause:** the audio server still holds the stream/playback reference during
  teardown while the conductor is playing.
- **Mitigation:** `MusicConductor._exit_tree()` calls `stop()` and (for the
  generated track) clears `stream`; Godot's audio thread can still retain the
  playback until its own cleanup, so the warning may remain.
- **Impact:** none on gameplay; it is a shutdown-order warning, not a runtime
  error. All tests still pass.

---

## 6. Verification

### 6.1 Functional test — `tools/phase1_test.gd`

The test is **not** autoloaded. To run it, temporarily add it as an autoload,
run headless, then remove it:

```bash
# 1. add to project.godot:
#    [autoload]
#    Phase1Test="res://tools/phase1_test.gd"
# 2. run:
cd /run/media/brightbanda/HINOKAMI/GodotProjects/signal-rider
/usr/bin/godot --headless --path . --quit-after 1
# 3. remove the autoload again
```

Latest result (all pass except the known headless-only check):

```
PASS: Bike node found
PASS: Bike.get_speed() = 8.000000
PASS: Bike is moving forward
PASS: Bike.set_speed(15.0) works
PASS: Speed clamped to max: 18.000000
PASS: Speed clamped to min: 1.000000
PASS: Bike.is_moving() returns true
PASS: Bike.add_speed(5.0) increased speed: 8.000000 -> 13.000000
PASS: add_speed respects max_speed: 18.000000
PASS: Bike rotates when steering: 0.000000 -> -0.032000
PASS: Steering right turns right (forward.x=0.199)
PASS: Steering left turns left (forward.x=-0.199)
PASS: Movement follows facing (straight=(0.0, 0.0, -18.0) turned=(-18.0, 0.0, 0.000001))
PASS: Lean is a sideways roll into the turn (roll=-14.0 deg, pitch=0.0 deg)  # max_lean=14 on the Main instance
PASS: All input actions registered
FAIL: Input action not detected after parse_input_event   # known headless limitation
```

### 6.1b Phase 2 test — `tools/phase2_test.gd`

Run the same way (temporary autoload, headless; it quits itself):

```bash
#    [autoload]
#    Phase2Test="res://tools/phase2_test.gd"
/usr/bin/godot --headless --path .
# then remove the autoload
```

The test disables the bike's/pedal's own physics processing and steps
`_update_speed(1/60)` deterministically, so timing results do not depend on
wall-clock speed. Latest result:

```
PASS: PedalInput exposed via group 'pedal_input'
PASS: PedalInput exposes pedal_pressed / pedal_released signals
PASS: Bike reads pedal input via its own reference (decoupled)
PASS: Tap produces a pedal action (held=true, presses=1)
PASS: Hold sustains pedalling (held=true, presses=1)
PASS: Release ends pedalling (held=false, releases=1)
PASS: Pedal press triggers mechanical feedback (bob 0.000 -> 0.050)
PASS: Acceleration is gradual (after 0.1s speed=3.20, cruise=12.00)
PASS: Spin-up ~0.50s (target 0.50s)
PASS: Spin-down ~1.50s (target 1.50s)
PASS: Max speed enforced (18.00 <= 18.00)
PASS: Uphill drains speed faster (flat=6.33, uphill=1.00)
PASS: Downhill gives free speed (start=10.00, downhill=11.33)
PASS: Movement API exposes speed + grade hooks
```

### 6.1c Real-time pedal loop (non-headless physics)

Temporary autoload driving real input over real time:

```
coast@0.4s speed=4.94
pedal@0.6s speed=12.00 held=true
released@1.6s speed=1.00 held=false
```

Confirms coast → accelerate to cruise → coast to floor with actual `delta`.

### 6.1d Phase 3 test — `tools/phase3_test.gd`

Run the same way (temporary autoload, headless; it quits itself):

```bash
#    [autoload]
#    Phase3Test="res://tools/phase3_test.gd"
/usr/bin/godot --headless --path .
# then remove the autoload
```

The test uses synthetic positions for the beat maths, so its results do not
depend on wall-clock or frame rate. Latest result (all pass):

```
PASS: MusicConductor exists
PASS: Stream assigned
PASS: Playback started
PASS: BPM default is 80 (bpm=80.0)
PASS: Loop length is a whole number of beats (length=6.000s expected=6.000s)
PASS: Beat 1 occurs at 0.75s (80 BPM) (0.750s)
PASS: On-beat press is a hit (offset=0.0ms)
PASS: 50ms late press is a hit (offset=+50.0ms)
PASS: 100ms late press is inside the buffer (offset=+100.0ms window=100ms)
PASS: 200ms late press misses (offset=+200.0ms)
PASS: 50ms early press matches beat 1 (beat=1 offset=-50.0ms)
PASS: Calibration -50ms corrects a 50ms-late press (offset=+0.0ms)
PASS: Calibration clamps to +200ms (200.0ms)
PASS: Calibration clamps to -200ms (-200.0ms)
PASS: 60ms miss with a 50ms window (offset=+60.0ms window=50ms)
PASS: Beat signals emitted for crossed beats (count=3 last=2)
PASS: Bar signal emitted at bar boundary (bars=1)
PASS: set_bpm(120) rebuilds a 4s loop (length=4.000s)
PASS: RhythmJudge present and in group
PASS: Pedal press has a comparable timestamp and evaluation (t_ms=798 offset=+63.6ms)
```

### 6.1e Real-audio beat timing (non-headless)

Temporary autoload printing each `beat` signal with the audio position:

```
BEAT 0  real_t=0.001s  pos=0.000s abs=0.000s
BEAT 1  real_t=0.792s  pos=0.760s abs=0.760s
BEAT 2  real_t=1.540s  pos=1.504s abs=1.504s
BEAT 3  real_t=2.291s  pos=2.251s abs=2.251s
BEAT 4  real_t=3.039s  pos=3.007s abs=3.007s
BEAT 5  real_t=3.809s  pos=3.778s abs=3.778s
BEAT 6  real_t=4.561s  pos=4.509s abs=4.509s
BEAT 7  real_t=5.280s  pos=5.251s abs=5.251s
BEAT 8  real_t=6.014s  pos=0.000s abs=6.000s   # loop wrap: indices continue
BEAT 9  real_t=6.800s  pos=0.751s abs=6.751s
BEAT 10 real_t=7.552s  pos=1.502s abs=7.502s
```

- Spacing ≈ 0.75 s (80 BPM), stable across the 6 s loop boundary.
- Beat *position* is audio-derived; the ±20–30 ms variation in `real_t` is
  frame polling, not clock drift. Phase 4 can use `get_beat_position()` for
  frame-precise visual placement.

### 6.1f Rendered scene check

A temporary autoload captured the viewport at 960×540 with the conductor and
judge active: sky/ground/bike render normally and no script errors are logged.

### 6.2 Input Map dump (headless)

Temporary autoload that prints each action's events produced:

```
steer_left -> key:65, axis:0
steer_right -> key:68, axis:0
pedal -> key:80, btn:2
jump -> key:32, btn:0
brake -> key:76, btn:1
restart -> key:82, btn:6
CAM side_offset=0.00 height=3.50 distance=5.00 look_ahead=10.00 look_height=0.30 pitch=-15.0
```

### 6.3 Visual verification (real rendering, not `--headless`)

Technique used: a temporary autoload that waits a few frames, optionally drives
input (`Input.action_press("steer_left")`), then saves the viewport:

```gdscript
await RenderingServer.frame_post_draw
get_viewport().get_texture().get_image().save_png("/tmp/shot.png")
```

Run with a display:
```bash
DISPLAY=:0 /usr/bin/godot --path . --resolution 960x540
```

Confirmed:
- bike visible and recognisable (wheels / red frame / seat / handlebars),
- lighting correct (sky, ambient, downward sun),
- holding **left** turns the bike **left** (yaw +1.03 rad; global x moved negative),
- the model **rolls sideways** into the turn (roll +17°, pitch 0°),
- camera **centred on X**, raised, pitched **down ~12°**, with trail visible ahead,
- bike stays on the ground (`y` locked at 0.52).

### 6.4 Clean startup

```bash
/usr/bin/godot --headless --path . --quit-after 2
# → no ERROR / SCRIPT ERROR / missing-resource messages
```

---

## 7. Running the Project

```bash
cd /run/media/brightbanda/HINOKAMI/GodotProjects/signal-rider

# Play (needs a display):
/usr/bin/godot --path .

# Headless smoke test:
/usr/bin/godot --headless --path . --quit-after 2
```

Open the editor:
```bash
/usr/bin/godot --path . --editor
```

Tests are run by temporarily adding them as autoloads (see §6.1 / §6.1b), then
removing the autoload entry. They are intentionally **not** autoloaded in the
shipped project.

---

## 8. Known Limitations & Phase 4 Hooks

- **Pedalling and music timing are implemented (Phases 2–3)** but the feel is
  still being tuned; movement and timing values are all Inspector-exposed.
- **No Beat Circle / scoring yet.** `MusicConductor` reports the nearest beat and
  the signed millisecond offset for every press, and `RhythmJudge` prints it.
  Phase 4 will turn those into visuals/judgement.
- **Placeholder music.** The track is synthesised in code (kick + tick + mbira
  pluck) so timing can be tested without assets. Replace it by assigning a real
  `AudioStream` and setting `use_generated_track = false`.
- **Music-direction features are not wired yet**: intensity reacting to the
  Signal Orb, building during long-note holds, silence before long notes, and
  the 0.5 s crash cut (`cut_for()` is available as a hook).
- **No obstacles / jump / brake logic yet** — inputs exist and are bound, but
  gameplay behaviour for `jump` and `brake` is not active (the plan defers
  them).
- **Grade is a manual hook.** Nothing drives `set_grade()` yet; the track is
  flat. A terrain/slope system can call it later.
- **`GameManager` is still a placeholder.**
- **The track is a flat 100×100 plane**, not a winding path yet.
- **Bike model is a simple primitive assembly**, not final art.
- **Pedal feedback is temporary** (a small model bob). Audio click, drum hit,
  orb pulse and speed lines are deferred.
- **Live-editor conflict:** if the editor was open during these changes, restart
  it before saving project settings so the cleaned `[input]` map is kept.

### Suggested Phase 4 entry points
- Read `MusicConductor.beat` / `get_beat_position()` to spawn and animate the
  Beat Circle; do not add a second clock.
- Consume `MusicConductor.tap_evaluated` (or `register_tap()` results) for
  hit/miss scoring; keep scoring out of `bike.gd`.
- Use `get_beat_time(beat)` / `time_until_next_beat()` for look-ahead; format
  timing feedback from `offset_ms` (hit windows can be widened/narrowed there).
- Keep the ±200 ms calibration exposed in the pause/settings menu and persist
  it per player.


---

## 9. Quick Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| Scene black | light pointing up / no `WorldEnvironment` | check `Sun` rotation and `WorldEnvironment` |
| Meshes missing | `#` comments in `.tscn` | remove comments from `.tscn` |
| Bike drives backward | forward-axis sign error | use `-global_transform.basis.z` |
| Steering reversed | yaw sign | negate yaw (`-steer_input`) |
| Bike tilts nose up/down when turning | lean on X | apply lean to `rotation.z` |
| Controls dead | Input Map empty/wrong names | keep runtime fallback in `bike.gd _ready` |
| `[input_map]` keeps reappearing | live editor re-saving old settings | restart editor; remove section |
| Test autoload prints every run | a `*_test.gd` left in `[autoload]` | remove the autoload entry |
| Bike barely accelerates / crawls | pedal not held (coasting) | hold P / X; tune `cruise_speed` |
| Speed drops too fast/slow | friction tuning | adjust `spin_down_time` / `spin_up_time` |
| `Could not find type "PedalInput"` | new `class_name` not cached | use duck typing (already done) or reimport the project |
| Beat burst at startup / no beats for first loop | stale pre-mix audio position | guard/clamp in `get_song_position()` (already done) |
| No music | stream not assigned / `auto_start` off | enable `use_generated_track` or assign an `AudioStream` |
| Taps feel early/late consistently | calibration | adjust `calibration_offset_ms` (±200 ms) |
| Taps register outside the intended window | buffer | adjust `input_buffer_ms` (default 100 ms) |
