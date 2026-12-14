# Signal Rider — Implementation Notes (Phases 1–6)

**Project:** Signal Rider
**Engine:** Godot 4.6.1 (stable, Fedora build) — GDScript
**Physics:** Jolt Physics
**Renderer:** GL Compatibility
**Last updated:** 2026-12-13

This document records **what has been implemented**, **how each problem was
solved**, and **how the work was verified**, so the project can be continued
(Phase 7 onward) without re-deriving decisions.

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
│   ├── main.tscn                  # Main scene: lighting, track, bike, HUD, conductor
│   ├── core/
│   │   ├── game_manager.gd        # high-level state + Phase 6 run-end flow
│   │   ├── chase_camera.gd        # third-person chase camera
│   │   ├── music_conductor.gd     # music playback + audio-clock beat timing
│   │   ├── beat_chart.gd          # repeating short/long/double/rest chart
│   │   ├── rhythm_judge.gd        # note scheduling + input judgement
│   │   ├── rhythm_rewards.gd      # Phase 5 judge-result -> bike speed bridge
│   │   └── signal_system.gd       # Phase 6 Orb health/drain/refills/death
│   ├── tracks/
│   │   ├── grade_test_track.gd    # visible downhill/uphill test lane
│   │   └── track_test.gd          # 1/2/3 selector + course/obstacle test
│   ├── ui/
│   │   └── beat_circle.gd         # Beat Circle drawing (dots, tails, feedback)
│   ├── world/
│   │   ├── signal_orb_view.gd     # tether, orb colour/pulse/trail/shatter
│   │   └── signal_fragment.gd     # purple +10% repair pickup
│   └── player/
│       ├── bike.tscn              # Bike scene (model + collision + pedal + camera)
│       ├── bike.gd                # bicycle movement/three-lane steering + momentum + crash
│       └── pedal_input.gd         # pedal tap/hold input, decoupled from movement
└── tools/
    ├── phase1_test.gd             # movement/three-lane steering test (run manually)
    ├── phase2_test.gd             # pedal/momentum test (run manually)
    ├── phase3_test.gd             # music timing/buffer/calibration test (run manually)
    ├── phase4_test.gd             # Beat Circle note/judgement test (run manually)
    ├── phase5_test.gd             # rhythm reward/speed integration test (run manually)
    ├── phase5_live_check.gd       # real-audio-clock reward check (run manually)
    ├── phase6_test.gd             # Signal Orb drain/crash/refill/death test
    ├── phase6_visual_check.gd     # rendered Orb state + shatter captures
    ├── timing_live_check.gd       # real-audio-clock 150/80ms window check (run manually)
    ├── track_test.gd              # selector + speed/course/obstacle test
    └── track_visual_check.gd      # rendered screenshots of the three lanes
```

### Scene tree (`src/main.tscn`)

```
Main (Node3D)
├── WorldEnvironment        # procedural sky + ambient light
├── Sun (DirectionalLight3D)# points down, casts shadows
├── Track (StaticBody3D)                # flat gameplay track
│   ├── TrackMesh (MeshInstance3D)      # 100×100 ground plane
│   ├── TrackCollision (CollisionShape3D)
│   └── LaneGuides (Node3D)             # thin lines at x = ±1.7 (three lanes)
├── DownhillTrack (Node3D)              # visible grade test lane, x = +16
├── UphillTrack (Node3D)                # visible grade test lane, x = -16
├── Bike (instance of src/player/bike.tscn)  # at y = 0.52
├── GameManager (Node)
├── MusicConductor (AudioStreamPlayer)  # generated placeholder loop + beat clock
├── RhythmJudge (Node)                  # note scheduling + input judgement
├── RhythmRewards (Node)                # judge results -> accuracy stroke bonus/orb deltas
├── SignalSystem (Node)                 # Signal Orb health/drain/refills/death
├── SignalOrbView (Node3D)              # orb, tether, trail, shatter visuals
├── TrackTest (Node)                    # 1/2/3 selector; state used by tests
├── Obstacles (Node3D)                  # user-authored collidable CSG hazard boxes
├── Pickups (Node3D)                    # five purple SignalFragment areas
└── HUD (CanvasLayer, hud.tscn instance)
    └── BottomCenter/BeatCircle (Control)  # compact near-centre rhythm guide
    # The game-over window is instantiated by hud.gd at run end.
```

### Bike scene tree (`src/player/bike.tscn`)

```
Bike (CharacterBody3D, group "bike")
├── CollisionShape3D        # BoxShape3D (0.5, 1.05, 1.8) at y = 0.53
├── PedalInput (Node)       # press/release tracking for strokes + long notes
├── NearMissSystem (Node)   # lane-dodge near-miss detector (Phase 7)
├── BikeModel (Node3D)      # visual model; yawed (Y) and rolled (Z) in lane changes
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
| Chase camera follows the bicycle | ✅ | Child of bike; follows the animated lane position |
| Keyboard inputs mapped correctly | ✅ | A/D/P/Space/L/R (see §4) |
| Controller mappings without changing logic | ✅ | Controller events bound in Input Map + runtime fallback |
| Bicycle moves forward | ✅ | Automatic, driven by `speed` |
| Shifts between three lanes | ✅ | A/D requests one lane per press; no continuous manual steering |
| Lane change is animated | ✅ | 0.18 s smoothstep slide, ±13° model yaw and lean |
| Leans during a lane change | ✅ | Sideways roll into the turn |
| Camera follows from behind | ✅ | Centered on X, raised, tilted down |
| Camera needs no manual control | ✅ | Fully automatic |
| Movement stable while changing lanes | ✅ | Body stays track-aligned; `move_and_slide()`, speed clamped |
| Lane boundaries enforced | ✅ | Edge requests are ignored; bike cannot leave the three lanes |
| Bike follows track without getting stuck | ✅ | Box collision footprint matches bike |

---

## 2b. Phase 2 Status — Exit Criteria

| Requirement | Status | Notes |
|---|---|---|
| Tap P produces a pedal action | ✅ | `pedal_pressed` fires on press |
| One press adds one stroke | ✅ | `Bike._on_pedal_pressed()` adds `stroke_impulse` (4.0 in the scene) |
| Hold P sustains the input state | ✅ | `is_held()` stays true for long notes/feedback; it does **not** add continuous power |
| Controller X supports the same behaviour | ✅ | `pedal` bound to X |
| Repeated strokes build momentum | ✅ | Each press adds a discrete impulse; coasting is gradual |
| Releasing causes coasting/deceleration | ✅ | Coasts toward `min_speed` |
| Repeated stroke test | ✅ | 10 → 11.75 after one beat; 15.25 after three beats |
| Coast-down ≈ 4.0 s | ✅ | Measured 4.00 s at the scene tuning |
| Maximum speed enforced | ✅ | Clamped to `max_speed` (32 in the current scene; script default 18) |
| Uphill/downhill modifiers can be applied | ✅ | `set_grade(-1…+1)`; uphill adds drain, downhill adds free speed |
| Visible downhill/uphill test tracks | ✅ | Press `1` flat, `2` downhill, `3` uphill; grade ±1; 300-unit lanes |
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
| 150 ms input buffer supported | ✅ | `input_buffer_ms` (150 ms shipped, GDD 100 ms, configurable) |
| Calibration offset configurable within ±200 ms | ✅ | `calibration_offset_ms`, clamped |
| Timing stable on target hardware | ✅ | Verified on this machine over multiple loops |

---

## 2d. Phase 4 Status — Exit Criteria

| Requirement | Status | Notes |
|---|---|---|
| Beat dots spawn and move toward the target | ✅ | Horizontal left/right lanes at the target's height, 2 s travel |
| Target circle is compact and near centre | ✅ | `HUD/BeatCircle`, x = 50%, y = 58%, ~20.5 px radius at 960×540 |
| Short notes can be tapped | ✅ | ±150 ms outer window, ±80 ms perfect (playtest-tuned) |
| Notes just outside the target ring count | ✅ | 150 ms window maps to an invisible **~34.8 px capture zone** at the 2 s approach (960×540) |
| Long notes held for the correct duration | ✅ | 1–2 beat tails; complete or early-release |
| Double notes require two taps | ✅ | Two short notes 0.5 beat apart |
| Rest periods require no input | ✅ | No dots; stray taps are ignored |
| ±150 ms timing window applied | ✅ | Conductor `input_buffer_ms`, restored as a scene override and Inspector-tunable |
| Early, late, perfect and missed distinguishable | ✅ | Result strings + colour-coded feedback |
| Perfect hits show expanding rings from the target | ✅ | Two short green ripples (`perfect_ripple_*`) |
| Missed notes grey out without target feedback | ✅ | Only after the dot passes the **~67.3 px miss radius**; dot then fades grey, target ring stays neutral |
| Beat Circle stays readable during gameplay | ✅ | CanvasLayer, dark backing, high contrast |
| Visual note timing synchronized with music | ✅ | Dot positions come from the audio beat clock |

---

## 2e. Phase 5 Status — Exit Criteria

| Requirement | Status | Notes |
|---|---|---|
| Pedal strokes still work independently of rhythm evaluation | ✅ | `Bike` adds the base stroke; the bridge only listens to note results |
| Rhythm results affect bicycle speed | ✅ | `RhythmRewards` adds its accuracy bonus through `Bike.apply_speed_percent()` |
| Short notes make the stroke stronger | ✅ | Perfect +8%, early/late +2% of `cruise_speed` on top of the base stroke; miss 0% speed, all careless input costs orb |
| Long notes strengthen the completion stroke | ✅ | Complete +20%, broken −5% of `cruise_speed` |
| Missed and broken notes have documented outcomes | ✅ | Miss: 0% speed/−5% orb; broken long: −5% speed/−3% orb; spam: −2% orb |
| Music, Beat Circle and pedal input remain synchronized | ✅ | Bridge consumes the judge's audio-clock results; no timing code duplicated |
| Player can ride/pedal without controller depending on UI | ✅ | Bike never references the Beat Circle or judge; bridge is a separate node |
| Core bicycle-and-rhythm loop is enjoyable | ✅ | Live audio-clock run: perfect shorts + longs boost speed; tuning exposed |

### Phase 5 reward table

| Result | Speed | Orb request | Notes |
|---|---|---|---|
| Perfect short | **+8%** of `cruise_speed` | **+2%** | Common reward; accumulates across consecutive hits |
| Early/late short | **+2%** | **−3%** | Outside the perfect band; the stroke still lands |
| Miss | **0%** | **−5%** | The note passed unanswered |
| Unmatched/spam press | **0%** | **−2%** | The base stroke still happens, but careless tapping costs signal |
| Completed long | **+20%** | **+8%** | Paid once, on completion |
| Broken long (early release) | **−5%** | **−3%** | Penalty for releasing early |

The stroke revision **supersedes the old "hold to cruise / +15% vs mashing"
target**. The bike no longer has a hold-to-cruise baseline. Mashing still
produces base strokes, but it is no longer free: unmatched presses cost
**−2% orb**, early/late hits **−3%**, and misses **−5%**. The meaningful
comparison is accuracy within the same number of strokes: five perfect strokes
one beat apart finish at **26.75 u/s**, while five early strokes finish at
**20.75 u/s** from the same 10 u/s start (verified). The Phase 5 speed
percentages (+8/+2/+20/−5) still supply the accuracy bonus on top of
`stroke_impulse`.

---

## 2f. Pacing, Stroke Mechanic & Chart Readability — 2026-12-12

Playtest feedback asked for a faster, longer obstacle course **and** a change
from continuous pedalling to individual pedal strokes. This pass keeps the
80 BPM chart, the 150/80/150 ms timing windows and the Phase 5 percentage
rewards, but changes the movement model and the Beat Circle presentation. Phase
6 is still not started.

| Area | Before | Now | Why |
|---|---|---|---|
| Pedal model | Hold accelerates toward `cruise_speed` | **One press = one impulse; hold adds no power** | Makes rhythm strokes tactile and prevents hold-to-win |
| Stroke impulse | n/a | **4.0 u/s** (`stroke_impulse`) | Small enough that repeated presses build momentum |
| Max speed | 22 | **32** | Headroom for repeated perfect strokes and downhill |
| Coast floor | 6 | **8** | Keeps the fast pace from collapsing completely |
| Coast-down | 1.5 s (hold model) | **4.0 s** (`spin_down_time`) | Releasing should lose momentum gradually |
| Uphill drain | 12 u/s² with a 14 u/s pedal target | **4 u/s² extra coast drain** | A perfect stroke just about holds speed on a climb; early strokes lose ground |
| Steering model | Continuous yaw at 1.6 rad/s | **Three-lane, 0.18 s animated slide** | Subway-surfers-style dodging; no manual steering |
| Lane layout | n/a | **3.4-unit lane spacing, ±3.4 centres** | Keeps dodges readable and obstacles lane-sized |
| Flat course | 8.8 × 343 visual; 258 collision | **12 × 680 visual; 14 × 680 collision** | Longer run and fairer dodge windows |
| Grade lanes | 150 units | **300 units** | Longer uphill/downhill comparison runs |
| Obstacles | 9 visual-only CSG boxes | **23 collidable red CSG hazards** | Notes + dodging can actually be tested |
| Beat Circle target | bottom-centre, y ≈ 460 | **centre-ish, y = 58%, ~20.5 px radius** | Read upcoming beats without staring at the HUD |
| Visual noise | hit arcs, hold pulse, auto target flash, debug label | **small target + notes + colour flash; perfect-hit ripples** | One strong cue; less attention stolen from the track |

**Stroke model:** `PedalInput` still reports press/release. `Bike` listens to
`pedal_pressed`, adds `stroke_impulse`, then always coasts. Holding the key does
not re-fire or add continuous power. `RhythmRewards` adds the timing-dependent
speed percentage when the same press resolves a note, so a perfect stroke is
stronger than an early/late one. Long-note holds still exist for the chart, but
power is paid only by the initial stroke and the completion reward.

**Obstacle course:** the original nine boxes remain (start slalom, center
blocks, long walls), followed by a second section of left/right slalom blocks
and three two-block gates. All 23 use `use_collision = true`; the first hazard
stops the bike in the automated test. The red hazard material separates
obstacles from the green road.

**Measured pace:** from the 20 u/s start, one stroke then 0.8 s of coast gives
flat **21.6**, downhill **29.6**, uphill **18.2** in the rendered check.
Deterministic repeated-stroke runs over five beats reach flat **28.75**,
downhill **32.00** (clamped), uphill **13.75**. Five perfect strokes one beat
apart finish at **26.75** vs **20.75** for five early strokes. The rendered
course frames show hazards from the start line through z = −415.

---

## 2g. Phase 6 Status — Signal Orb: Living Health Bar

The Signal Orb is now the only health bar. `SignalSystem` owns the value and
`SignalOrbView` is a read-only 3D visual behind/right of the rider.

| Requirement | Status | Notes |
|---|---|---|
| Orb is the only health bar | ✅ | No traditional HP bar; the HUD game-over window appears only at 0% |
| Orb floats behind rider, tethered | ✅ | `SignalOrbView`, thin emissive beam |
| Constant drain | ✅ | `base_drain_per_second = 1.5` at cruise |
| Slow/stopped movement drains faster | ✅ | Speed multiplier `2.5×` at the coast floor; `5×` stopped |
| Fast movement slows drain | ✅ | `0.55×` at `max_speed` |
| Rhythm results feed the orb | ✅ | Perfect +2%, completed long +8%, broken −3%, early/late −3%, miss −5%, spam −2% via `orb_reward_requested` |
| Near-miss refill +15% | ✅ | `NearMissSystem` detects a just-in-time lane dodge, then calls `register_near_miss()` |
| Signal fragment pickup +10% | ✅ | Five purple `SignalFragment` areas on the course |
| Crash damage −25% | ✅ | Existing obstacle collisions emit `Bike.crashed` and damage the orb |
| Crash stun 0.5 s | ✅ | `Bike.stun()` locks lane/pedal input; movement/collision continue |
| Crash drain grace 1.5 s | ✅ | Drain pauses, reward/refill still applies |
| Critical warning at 10% | ✅ visual | Red flicker, short trail, faster pulse; audio heartbeat is Phase 9 |
| Death at 0% | ✅ | Shatter fragments, music stops, bike physics off, restart prompt |
| Orb states | ✅ | Healthy white-gold, Stable gold, Low orange, Critical red, Dead dark |
| Trail length / pulse | ✅ | 4 / 3 / 2 / 1 trail puffs by state; faster pulse and flicker when low |
| Speed and rhythm/reward decoupling | ✅ | Bike does not know the orb; view does not mutate gameplay state |

### Phase 6 tuning

| Setting | Value | Location |
|---|---:|---|
| Starting / max signal | **100** | `SignalSystem` |
| Base drain | **1.5 %/s** | `SignalSystem.base_drain_per_second` |
| Fast / slow / stopped drain multipliers | **0.55 / 2.5 / 5.0** | `SignalSystem` |
| Crash damage / stun / grace | **25 / 0.5 s / 1.5 s** | `SignalSystem` |
| Near-miss / pickup refill | **15 / 10** | `SignalSystem` |
| Rhythm orb deltas | Perfect **+2**, complete **+8**, broken **−3**, early/late **−3**, miss **−5**, spam **−2** | `RhythmRewards` |
| State thresholds | Healthy ≥70, Stable 40–70, Low 10–40, Critical ≤10 | `SignalSystem.get_state()` |
| Orb offset | behind **1.25**, side **0.75**, height **1.65**, radius **0.18** | `SignalOrbView` |
| Trail | 4 puffs healthy → 1 critical | `SignalOrbView` |
| Fragments | **5** purple pickups at z = −20, −115, −180, −250, −330 | `main.tscn/Pickups` |

The follow position is rigid on the bike's forward/height axes and only smooths
sideways. A lagging orb would get dragged towards the chase camera at speed and
become huge; this was caught in the rendered check and fixed. The final offset
keeps the orb visually attached to the bike (short tether, roughly 35 px core at
960×540) so it does not compete with the Beat Circle for attention.

---

## 3. What Is Implemented

### 3.1 Bicycle controller — `src/player/bike.gd`

`class_name Bike extends CharacterBody3D`

**Exported tuning values** (Inspector → *Movement* / *Lane Steering* / *Pedal & Momentum* groups):

| Export | Default | Meaning |
|---|---|---|
| `speed` | `8.0` | Current forward speed (units/s) |
| `max_speed` | `18.0` | Upper clamp |
| `min_speed` | `1.0` | Lower clamp / coast floor |
| `lane_count` | `3` | Number of lane centres |
| `lane_width` | `3.4` | Horizontal spacing between lane centres |
| `lane_switch_time` | `0.18` | Seconds for the smoothstep slide to the next lane |
| `lane_turn_angle` | `13.0` | Peak visual model yaw during a lane change (degrees) |
| `lane_origin_x` | `0.0` | Middle-lane world X; the debug grade lanes shift this |
| `max_lean` | `18.0` | Max roll angle (degrees) |
| `lean_return_speed` | `6.0` | How fast lean returns to centre |
| `cruise_speed` | `12.0` | Rhythm-reward reference and selector/start speed; not a hold target |
| `stroke_impulse` | `4.0` | Speed added by one pedal press before the accuracy bonus |
| `spin_down_time` | `4.0` | Seconds to coast from `cruise_speed` to the floor |
| `uphill_drain` | `4.0` | Extra deceleration at full uphill |
| `downhill_boost` | `10.0` | Extra acceleration at full downhill |
| `crash_cooldown_seconds` | `1.0` | Minimum time between obstacle crash signals |
| `pedal_bob_height` | `0.05` | Temporary press feedback (model bob, units) |
| `pedal_bob_return` | `14.0` | How fast the press bob settles |

The table lists **script defaults**. The current `main.tscn` tunes
`speed = 20.0`, `max_speed = 32.0`, `min_speed = 8.0`, `cruise_speed = 20.0`,
`stroke_impulse = 4.0`, `spin_down_time = 4.0`, `uphill_drain = 4.0`,
`lane_count = 3`, `lane_width = 3.4`, `lane_switch_time = 0.18`,
`lane_turn_angle = 13.0`, and `max_lean = 14.0`; the tests read these
configured values, so scene tuning does not create false failures.

**Per-frame pipeline** (`_physics_process` → `move_and_slide()`):

1. `_update_lane_input()` — edge-triggered `steer_left`/`steer_right`; one press requests one lane. A second press during the 0.18 s tween retargets immediately from the bike's current X; only stun blocks input.
2. `_update_lane_motion(delta)` — smoothstep travel from the old lane X to the new lane X over `lane_switch_time`; the body stays track-aligned.
3. `_apply_lean(delta)` — rolls the *visual* model: `bike_model.rotation.z`; `steer_input` acts as the during-turn animation signal and the model also yaws by up to `lane_turn_angle`.
4. `_update_speed(delta)` — coasts, applies uphill/downhill grade effects, clamps limits. Press impulses arrive separately through the `pedal_pressed` signal.
5. `_apply_movement(delta)` — `velocity = -global_transform.basis.z * speed` (always straight down the track); lane motion owns X. Preserves vertical velocity for jumps.
6. `_check_crash()` — after `move_and_slide()`, emits `crashed(collider)` on a wall hit (with a cooldown). `SignalSystem` consumes it as −25%, stun and grace. During the 0.5 s stun, lane and pedal presses are ignored but movement/collision still run.

**Public API** (used by track/terrain and the Phase 5 reward bridge):

| Method | Purpose |
|---|---|
| `get_speed() -> float` | Current speed |
| `set_speed(value)` | Set speed, clamped to `[min_speed, max_speed]` |
| `add_speed(delta)` | Add/subtract speed, clamped |
| `apply_speed_impulse(impulse)` | Add one discrete stroke impulse; the base press path uses this |
| `apply_speed_percent(percent, reference = -1)` | Add `reference × percent/100`; the rhythm bridge passes `cruise_speed` |
| `is_moving() -> bool` | `speed > min_speed` |
| `request_lane_shift(direction)` | Animated one-lane move; returns false mid-turn, stunned or at an edge |
| `set_lane(index, instant)` | Place the bike in a lane; tests/track resets use instant mode |
| `get_lane_center_x(index = -1)` | World X of a lane centre (current lane by default) |
| `set_lane_origin_x(value, instant)` | Shift the three-lane layout for a debug track |
| `is_lane_switching() -> bool` | True while a lane slide/yaw is running |
| `set_grade(value)` | Slope: `+1` uphill, `0` flat, `-1` downhill |
| `get_grade() -> float` | Current slope |
| `stun(seconds)` | Phase 6 crash control lock; keeps physics/collision active |
| `is_stunned() -> bool` | True while the control lock is active |
| `get_stun_remaining() -> float` | Remaining stun seconds |
| `crashed(collider)` | Signal emitted after a wall/obstacle collision |
| `lane_shift_started(from, to)` | Signal emitted when a lane change begins or retargets; consumed by `NearMissSystem` |

**Architecture rule honoured:** speed/movement is owned here. Pedal *input* is
read from the separate `PedalInput` node, and the controller never evaluates
rhythm timing. Phase 5 rewards enter through the generic
`apply_speed_percent()` API from `RhythmRewards`; `bike.gd` never references
the judge, the Beat Circle or note dictionaries. The track drives slope via
`set_grade()`.

**Restart:** `_input()` reloads the current scene on the `restart` action.

### 3.2 Chase camera — `src/core/chase_camera.gd`

`class_name ChaseCamera extends Camera3D`, attached to the bike's `Camera3D`
child. Because it is a child of the bike, it follows the bike's animated lane
position; the body itself stays pointed down the track during lane changes.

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
does no movement maths or rhythm evaluation (architecture rule). `Bike` listens
to `pedal_pressed` for its one discrete stroke impulse; `is_held()` exists for
long-note judging and visual feedback, not continuous power.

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

`_update_speed(delta)` implements the stroke model:

- **Press** (`pedal_pressed` signal) → `Bike._on_pedal_pressed()` adds
  `stroke_impulse` once, then sets the visual bob. Holding the key does **not**
  fire again and does not add power.
- **Every frame** → coast toward `min_speed` at
  `(cruise − min) / spin_down_time`.
- **Grade:** `grade > 0` (uphill) adds `uphill_drain × grade` to that drain;
  `grade < 0` (downhill) adds `downhill_boost × (−grade)` toward `max_speed`.
- Always clamped to `[min_speed, max_speed]`.

With the scene tuning, the coast rate is `(20 − 8) / 4 = 3 u/s²`: one beat at
80 BPM costs **2.25 u/s** if the player does not press. A perfect short stroke
adds `4.0` base + `1.6` accuracy (8% of cruise), so it nets about **+3.35 u/s**
per beat; an early stroke adds `4.0 + 0.4`, netting about **+2.15 u/s**. On a
full climb the extra `4 u/s²` drain costs another 3 u/s per beat, so a perfect
stroke roughly holds speed while an early one loses ground. The deterministic
tests cover both the one-stroke/coast behaviour and repeated-stroke grades.

The track/terrain system only needs to call `set_grade(-1…+1)`; it never touches
movement code.

**Temporary pedal feedback:** the `pedal_pressed` signal sets a small upward
`BikeModel` bob (`pedal_bob_height`) that decays in `_process()` — the minimum
mechanical feedback needed to test the pedal response. Audio/orb/speed-lines
feedback is deferred to later phases.

**Rhythm reward hook (Phase 5):** `apply_speed_percent(percent, reference_speed)`
adds `reference × percent/100` to the current speed. `RhythmRewards` passes
`cruise_speed` as the reference, so a perfect short is always +8% of the
reference even if the bike has coasted low. The bike clamps the result to
`[min_speed, max_speed]`. The bonus then decays at the normal coast rate because
there is no hold-to-cruise state any more.

### 3.5 Game manager — `src/core/game_manager.gd`

Phase 6 run-state owner. Finds the bike via `../Bike` (fallback group
`"bike"`), connects `SignalSystem.died` to `_on_signal_died()`, and emits
`game_over` when signal reaches zero. On death it stops the bike's physics and
the conductor; the HUD then opens its game-over window. `is_game_over()`
reports the state. `R` still reloads the scene through `Bike._input()`.
Run structure, segments and scoring remain future work (Phases 7–9).

### 3.6 Scene / lighting — `src/main.tscn`

- `WorldEnvironment` with `ProceduralSkyMaterial` + `Environment`
  (`ambient_light_source = 3` = sky) so the scene is never pitch black.
- `Sun` (`DirectionalLight3D`) rotated to point **downward**, energy `1.2`,
  shadows enabled.
- `Track`: 12-unit-wide, 680-unit-long flat test course (`PlaneMesh` scaled
  from 100×100) with a matching 14×680 `BoxShape3D` collision. The extra
  collision width keeps the faster bike over the visible road.
- `Obstacles`: 23 red CSG hazard boxes authored along the course, all with
  `use_collision = true`; they are static test hazards, not final level art.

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
| `input_buffer_ms` | `150.0` | Timing window for a press to count as on-beat (GDD 100 ms, widened after playtest) |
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

### 3.8 Rhythm judge / note system — `src/core/rhythm_judge.gd`

`extends Node`, added to `main.tscn` as `RhythmJudge`, group `"rhythm_judge"`.
It owns the note schedule and turns pedal input into note judgements. It does
not move the bike.

**Exports:**

| Export | Default | Meaning |
|---|---|---|
| `approach_seconds` | `2.0` | Dot travel time from edge to target |
| `perfect_window_ms` | `80.0` | Inner perfect window (outer hit window = 150 ms) |
| `miss_grace_ms` | `140.0` | Extra late travel after the hit window before an untouched note is missed |
| `long_release_tolerance_ms` | `150.0` | Grace on a long-note release |
| `debug_print` | `true` | Print spawn/hit/miss/hold events |

**Signals:**

| Signal | Payload | Purpose |
|---|---|---|
| `note_spawned(note)` | note dict | A dot entered the approach window |
| `note_hold_started(note)` | note dict | A long-note hold began |
| `note_resolved(note, result)` | note, result | `perfect` / `early` / `late` / `miss` / `complete` / `early_release` |
| `tap_ignored(now_beat)` | beat | A press matched no note (rest/off-beat) |
| `chart_reset()` | — | Tempo change/reset; clear visual notes |

**Scheduling:** every frame it reads `MusicConductor.get_beat_position()` (the
audio clock) and spawns notes when `target_beat - now <= approach_beats`. The
chart is a 16-beat pattern that repeats; occurrences are tracked by absolute beat
id so loop repeats do not double-spawn. An untouched note is missed only when
`now > target + hit_window + miss_grace_ms` (150 + 140 = **290 ms** shipped),
so it visibly travels through and beyond the target before disappearing. Long
notes auto-complete when the tail fully passes if still held, or complete/break
on release.

**Judgement:** presses are matched to the closest pending note within the
conductor's ±150 ms outer window. `perfect_window_ms` (80 ms) splits that into
perfect vs early/late. `calibration_offset_ms` is applied to the press beat.
Double notes are expanded into two short notes 0.5 beat apart, each with its own
window. The hit window is converted to an invisible screen-space capture zone
by `BeatCircle.get_hit_radius()`: at 960×540, a 2 s approach and 464 px travel,
the **150 ms zone is ~34.8 px** around the ~20.5 px target. The miss radius is
the same calculation using the 290 ms miss window (**~67.3 px**). Neither outer
circle is drawn during normal play.

**Public test hooks:** `schedule_at(beat)`, `judge_press_at(beat)`,
`judge_release_at(beat)`, `reset_notes()`, `get_active_notes()`,
`get_chart_entries()`, `get_pattern_beats()`, `get_hit_window_ms()`,
`get_miss_window_ms()`. The Phase 4 test uses these so results are
deterministic and independent of wall-clock audio.

`debug_print = true` prints events such as (the shipped scene sets it to
`false`; re-enable it in the Inspector when tuning):

```
NOTE short HIT beat=4.00 offset=+5.9ms
NOTE short MISS beat=5.00
NOTE long HOLD START beat=6.00 offset=-17.5ms
NOTE long RELEASE EARLY beat=6.00 offset=-943.7ms
```

The Phase 5 `RhythmRewards` bridge consumes `note_resolved`; the result strings
are the contract. The judge still has no reference to the bike or the bridge.

### 3.9 Beat Circle — `src/ui/beat_circle.gd`

`extends Control`, under `HUD` (a `CanvasLayer`) as `BeatCircle`, group
`"beat_circle"`. It is a pure view: it draws notes and feedback, never reads
input or scores.

**Layout:** target centre is horizontal centre, 58% of screen height
(`target_y_ratio = 0.58`); radius is clamped to 16–22 px
(`min(width, height) × 0.038`, currently ~20.5 px at 960×540). One dark backing
disc keeps it readable over the sky, track and obstacles. The outer capture
radius (~34.8 px with the shipped 150 ms window and 2 s approach) is an
invisible judgement zone; only the compact target ring is drawn during play.
`show_hit_radius` can enable a tuning-only dashed ring. The HUD is always on
top. The debug track label is hidden during play.

**Drawing:**
- **Short note:** white dot with a dark outline. The old extra ring was removed.
- **Long note:** gold head dot plus a narrow gold tail; the tail represents the
  note's duration and shrinks through the target as the hold progresses.
- **Double note:** two short dots from the same side, 0.5 beat apart.
- **Rest:** no dots; the target ring stays steady.
- **Approach:** notes alternate sides (even pattern indices from the left, odd
  from the right). Dots spawn at the left/right screen edge **level with the
  target** and travel horizontally inward over `approach_seconds` (2 s), driven
  by `MusicConductor.get_beat_position()`. After their beat, un-hit dots keep
  moving **through the target** and out toward the miss radius; a held long-note
  head stays parked on the target while its tail runs. Side selection lives in
  `_side_for_index()` if a one-sided layout is ever wanted.

**Feedback:**
- Perfect short hit: the target ring flashes green and **two short green rings
  expand outward from the target ring** (`perfect_ripple_duration = 0.34 s`,
  `perfect_ripple_expand = 22 px`, 0.075 s stagger).
- Complete long note: the target ring flashes green; no perfect ripple.
- Early/late or early long release: the target ring flashes red briefly.
- Miss: the target does **not** flash. The dot is only marked missed after it
  has passed the **~67 px miss radius**; it then turns grey, keeps drifting
  outward and fades (`miss_fade_duration`).
- The long-hold pulse ring and automatic white flash when a dot merely reaches
  the target stay removed. Perfect-hit ripples are the only expanding effect.

`layout_size_override` (default `(0,0)` = viewport) exists so the headless test
can exercise the geometry with a real 960×540 layout (headless uses a 64×64 root
viewport).

`get_target_center()`, `get_target_radius()`, `get_hit_radius()`,
`get_miss_radius()`, `get_note_position()` and `get_tail_position()` are public
for tests. The capture and miss rings are derived from the judge's configured
timing windows, so changing `input_buffer_ms` or `miss_grace_ms` changes both
the judgement and the visible radius together.

### 3.10 Beat chart — `src/core/beat_chart.gd`

Static data loaded with `preload` (no class-name cache dependency). The default
16-beat pattern starts with a four-beat lead-in so the first dot has a full 2 s
approach after the scene starts at 80 BPM:

| Beat | Type | Notes |
|---|---|---|
| 0–3 | rest | Lead-in |
| 4 | short | First note |
| 5 | short | |
| 6 | long (2 beats) | Ends at beat 8 |
| 8 | rest | |
| 9 | short | |
| 10 | double (10.0, 10.5) | Two taps |
| 11 | rest | |
| 12 | short | |
| 13 | long (1 beat) | Ends at beat 14 |
| 14.5 | short | |
| 15 | rest | |

The pattern repeats every 16 beats; notes that cross the loop boundary are
scheduled by absolute beat, not by pattern index, so nothing is dropped.

### 3.11 Rhythm reward bridge — `src/core/rhythm_rewards.gd`

`extends Node`, added to `main.tscn` as `RhythmRewards`, group
`"rhythm_rewards"`. It is the **only** layer that knows both the rhythm result
and the bike:

```
RhythmJudge.note_resolved(note, result)
        │
        ▼
RhythmRewards  (maps result -> % of cruise_speed)
        │
        ▼
Bike.apply_speed_percent(pct, cruise_speed)
```

This keeps the architecture rule intact: the bike never references the judge or
the Beat Circle, and the judge never touches movement. Pedal input still drives
acceleration independently through `PedalInput` and `Bike._update_speed()`; the
bridge only reacts after the judge resolves a note.

**Exports:**

| Export | Default | Meaning |
|---|---|---|
| `judge_path` | `../RhythmJudge` | Source of `note_resolved` |
| `bike_path` | `../Bike` | Target for `apply_speed_percent()` |
| `perfect_short_speed_pct` | `8.0` | Perfect short note speed reward |
| `early_late_short_speed_pct` | `2.0` | Early/late short note speed reward |
| `missed_note_speed_pct` | `0.0` | Miss speed reward |
| `long_complete_speed_pct` | `20.0` | Completed long note speed reward |
| `long_broken_speed_pct` | `-5.0` | Broken long note speed penalty |
| `perfect_short_orb_pct` | `2.0` | Orb request on a perfect short |
| `early_late_short_orb_pct` | `-3.0` | Orb penalty outside the perfect band |
| `missed_note_orb_pct` | `-5.0` | Orb penalty when a note passes unanswered |
| `tap_spam_orb_pct` | `-2.0` | Orb penalty for an unmatched pedal press |
| `long_complete_orb_pct` | `8.0` | Orb request on a completed long |
| `long_broken_orb_pct` | `-3.0` | Orb request on a broken long |
| `debug_print` | `false` | Print each applied reward |

**Signals:**

| Signal | Payload | Purpose |
|---|---|---|
| `speed_reward_applied(percent, result, note_type)` | percentages + result | Debug/HUD hook after the bike has changed speed |
| `orb_reward_requested(percent, result, note_type)` | percentages + result | Signal Orb consumes note and spam deltas |

**Behaviour:**

- On `note_resolved`, the result is mapped through `get_reward_table()`.
- Speed percentages are applied to the bike's `cruise_speed` (the stable
  reference), not to a momentarily low current speed. If the target node has no
  `cruise_speed`, the bridge falls back to a percentage of current speed.
- The bike clamps the result to `[min_speed, max_speed]`.
- A miss emits 0% speed / −5% orb — the unanswered note costs signal.
- An unmatched press emits 0% speed / −2% orb through `judge.tap_ignored`; this is the anti-spam cost.
- An early/late hit emits +2% speed / −3% orb; the stroke still lands, but accuracy matters.
- A broken long note emits −5% speed / −3% orb.
- Starting a long hold does **not** pay the completion reward; the judge emits
  `note_resolved` only on completion or early release.
- `get_reward_table()` and `get_last_reward()` are public for tests/tuning;
  `get_last_reward()` includes `speed_before`, `speed_after` and the
  `reference_speed` used.

**Balancing after the stroke revision:** the old "hold at cruise vs mash"
baseline and the `mashing_advantage_target_pct` tuning export were removed. The
base stroke is always applied by `Bike`; this bridge adds the accuracy bonus.
With five presses one beat apart from 10 u/s, perfect strokes finish at
**26.75 u/s** and early strokes at **20.75 u/s** (verified). The Phase 5 direct
speed values (+8/+2/+20/−5) remain the accuracy-bonus table; early/late and
missed notes now also cost orb signal, and unmatched presses are penalised.

**Orb status:** The bridge emits `orb_reward_requested(percent, result, note_type)` for note results and unmatched presses; Phase 6's `SignalSystem` is connected and applies the deltas. The bridge remains the only rhythm→gameplay adapter (and the only place that knows `tap_ignored`); the orb view only reads signal state.

### 3.12 Signal system — `src/core/signal_system.gd`

`class_name SignalSystem extends Node`, added to `main.tscn` as `SignalSystem`,
group `"signal_system"`. It owns the only health value in the game.

**Exports:**

| Group | Export | Default | Meaning |
|---|---|---|---|
| Signal | `max_signal` | `100.0` | Orb capacity |
| Signal | `starting_signal` | `100.0` | Scene starting value |
| Signal | `base_drain_per_second` | `1.5` | Drain at cruise speed |
| Signal | `fast_drain_multiplier` | `0.55` | Drain factor at max speed |
| Signal | `slow_drain_multiplier` | `2.5` | Drain factor at the coast floor |
| Signal | `stopped_drain_multiplier` | `5.0` | Extra drain when speed is ~0 |
| Crash | `crash_damage` | `25.0` | Damage per obstacle crash |
| Crash | `crash_stun_seconds` | `0.5` | Control lock |
| Crash | `crash_grace_seconds` | `1.5` | No-drain window after a crash |
| Refills | `near_miss_refill` | `15.0` | Phase 7 near-miss reward |
| Refills | `pickup_refill` | `10.0` | Signal fragment reward |
| References | `bike_path` | `../Bike` | Speed/crash source |
| References | `rhythm_rewards_path` | `../RhythmRewards` | Orb reward source |

**Signals / API:**

| Member | Purpose |
|---|---|
| `signal_changed(value, state)` | Every change; view/debug consumers |
| `state_changed(state)` | Healthy/Stable/Low/Critical/Dead transitions |
| `crashed`, `near_miss`, `picked_up`, `died` | Gameplay feedback hooks |
| `get_signal()`, `get_signal_percent()`, `get_state()` | Read-only queries |
| `get_drain_per_second()` | Current speed-adjusted drain |
| `get_grace_remaining()` | Remaining crash protection |
| `add_signal(percent, source)` | Generic delta, clamped and death-checked |
| `apply_crash()` | −25%, stun, 1.5 s grace |
| `register_near_miss()` | +15%; called by `NearMissSystem` after a lane-change dodge |
| `collect_fragment()` | +10%; called by purple pickups |
| `reset_signal(value)` | Test/restart helper |
| `set_drain_enabled(bool)` | Tuning/debug pause without killing the orb |

**Drain:** `base_drain × clamp(cruise / speed, 0.55, 2.5)`, or `5×` when speed
is effectively zero. At the scene's 20 u/s cruise, drain is **1.5/s**; at
32 u/s it is **0.9375/s**; at 8 u/s it is **3.75/s**. During crash grace the
drain is zero; refills and rhythm rewards still apply.

**Death:** at 0% the node clamps to zero, sets `alive = false`, emits `died`
once and stops processing. `GameManager` handles run end; `SignalOrbView`
handles the shatter.

### 3.13 Signal Orb view and fragments — `src/world/`

`SignalOrbView` (`Node3D`, group `"signal_orb_view"`) is built from code with no
imported art. It follows the bike at a **1.25-unit behind / 0.75-unit side /
1.65-unit height** offset. Forward and height are rigid; only the side offset
smooths, so the orb cannot be dragged into the chase camera at speed. A thin
emissive `BoxMesh` tether stretches from the orb to the bike.

The orb material, light and four trail puffs are driven by `SignalSystem` state:

| State | Colour | Trail | Motion |
|---|---|---:|---|
| Healthy | white-gold | 4 | steady pulse |
| Stable | gold | 3 | slight flicker |
| Low | orange | 2 | rapid flicker |
| Critical | red | 1 | fast flicker/pulse |
| Dead | dark red/hidden | 0 | 8 shard fragments |

On `died`, the orb, tether, trail and light hide and eight small shards spawn
with outward velocities/gravity, fading over **0.85 s**. The game-over overlay
is the HUD's run-end window; there is no HP bar.

`SignalFragment` (`Area3D`, group `"signal_fragment"`) builds a purple core,
translucent halo, glow and 0.65-radius pickup shape. On `body_entered` by the
bike it calls `SignalSystem.collect_fragment()` (+10%) and frees itself. Five
are placed on the centre line at z = −20, −115, −180, −250 and −330.

### 3.14 Grade test tracks — `src/tracks/`

Two visible debug lanes sit beside the flat gameplay track so uphill/downhill
speed behaviour can be compared without building a full terrain system:

| Lane | X | Grade | Visual slope | Start Z | Length | Start Y |
|---|---:|---:|---:|---:|---:|---:|
| Downhill | +16 | `-1.0` | `-3°` | 20 | **300** | 4.0 |
| Uphill | -16 | `+1.0` | `+3°` | 20 | **300** | 0.5 |

`src/tracks/grade_test_track.gd` builds a thin `BoxMesh` ramp (no collision),
finds the bike through the `"bike"` group, and while active:

- calls `bike.set_grade(grade)` (the normalized condition used by movement),
- pins `bike.global_position.y` to `surface_y(z) + 0.52` so the bike follows the
  visible slope,
- pitches `bike_model.rotation.x` to the lane's slope.

`src/tracks/track_test.gd` is the selector: **1 = flat, 2 = downhill,
3 = uphill**. It teleports the bike to the lane start, resets speed to
`cruise_speed`, aligns the lane origin/centre, clears lean, and tracks the
active track, grade and current speed. The keys are handled as raw debug input,
not as canonical gameplay actions. The old debug label was removed with the
HUD scene migration; tests read the selector state instead. Inactive lanes are hidden
(`Visual.visible = false`) so the flat gameplay view stays clean; only the
selected lane is shown.

The flat `Track` remains the gameplay route; these lanes are a test harness.
The flat course itself is now 12 × 680 units (14 × 680 collision) with 23
collidable red hazard boxes; see §2f.
They intentionally pin Y instead of simulating terrain collision, so the speed
effect is isolated. A real terrain/raycast system can later call `set_grade()`
from the actual floor normal.

---

## 4. Controls / Input Map

Defined in `project.godot` → `[input]` (the correct Godot 4 section name).

| Action | Keyboard | Controller |
|---|---|---|
| `steer_left` | **A** | Left stick X− (axis 0) — one lane left per press; runtime fallback also binds LT (axis 4) |
| `steer_right` | **D** | Left stick X+ (axis 0) — one lane right per press; runtime fallback also binds RT (axis 5) |
| `pedal` | **P** | X (button 2) |
| `jump` | **Space** | A (button 0) |
| `brake` | **L** | B (button 1) |
| `restart` | **R** | Start (button 6) |

> The implementation plan names LT/RT for lane switching. The current `[input]`
> entries use the **left stick** for lane input (the controller was re-mapped in
> the editor); the runtime fallback additionally binds LT/RT, so both work.
> Swap/remove either in *Project Settings → Input Map* as desired.
>
> Steering is now **edge-triggered lane switching**, not a held axis: one tap
> moves one lane, holding does not keep sliding, and a second request during
> a new press can retarget the turn immediately. The track has three lane centres at **−3.4 / 0 /
> +3.4** with thin guide lines at ±1.7.

**Runtime fallback (`bike.gd _ready`):** every action is ensured to exist and is
given its keyboard + controller event *only if that exact event is missing*.
This means:
- explicit Input Map bindings take precedence,
- controls still work if the Input Map is empty or an action has no event,
- extra fallback bindings (e.g. LT/RT) may also be present.

This fallback exists because the Input Map is edited live and has been reset
more than once. It is a safety net, not a replacement for the Input Map.

**Pedal is now active (Phase 2):** each **P / X** press adds one discrete
stroke (`stroke_impulse`); holding only sustains the long-note input state and
adds no power. Releasing/coasting loses speed gradually toward `min_speed` (see
§3.3–3.4).

**Debug track selector:** **1 / 2 / 3** switch between the flat gameplay track,
the downhill test lane and the uphill test lane. These are debug keys handled by
`src/tracks/track_test.gd`, not Input Map actions. The HUD readout shows the
active track, normalized grade and current speed.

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

> Historical note: §5.3–5.4 describe the earlier continuous-yaw steering.
> The current controller uses animated three-lane shifts instead (§6.1s).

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

### 5.10 Headless `parse_input_event` action did not register
- **Symptom:** the Phase 1 test line
  `FAIL: Input action not detected after parse_input_event`.
- **Cause:** the test created an `InputEventKey` with `keycode = 65`, but the
  Input Map binds `physical_keycode = 65` for `steer_left`; the action also needs
  one frame for the parsed event to flush into `Input.is_action_pressed()`.
- **Fix:** set `physical_keycode = 65` on the synthetic event and `await
  get_tree().process_frame` before checking. It now passes headless. Real input
  was already verified non-headless with `Input.action_press`.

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

### 5.17 Headless viewport is 64×64, so Beat Circle geometry looked wrong in tests
- **Symptom:** the Phase 4 test reported `target=(32, -46) screen=(64,64)` and
  `travel=0px`, and the target appeared off-screen.
- **Cause:** `--headless` uses a 64×64 root viewport (and `--resolution` does not
  change it), while a `Control` under `CanvasLayer` sizes itself to that
  viewport. The real windowed game is 960×540 or larger.
- **Fix:** `BeatCircle` computes layout from `get_viewport_rect().size` and has a
  `layout_size_override` used by the test with a virtual 960×540 screen. Gameplay
  uses the real viewport.

### 5.18 Timing window drifted in the live editor; 100 ms was too punishing
- **Symptom:** the Phase 4 test initially saw `window=200ms`, so a 112 ms press
  registered and miss detection did not fire at the expected beat. Later
  playtests found the original 100 ms outer window too tight while changing
  lanes and dodging obstacles.
- **Cause:** `main.tscn` repeatedly carried a live-editor `input_buffer_ms`
  override (200/220/300 ms) instead of the script value, and the GDD's 100 ms
  window predated obstacle lane-switching in the loop.
- **Fix:** the shipped defaults are now **150 ms outer / 80 ms perfect / 140 ms
  miss grace / 150 ms long-release grace**. The script defaults and
  `main.tscn` agree, and `phase3_test.gd` / `phase4_test.gd` set the values at
  startup so a stale editor override cannot invalidate the assertions. All
  four remain Inspector-tunable.
- **Playtest tuning (2026-12-12):** the user reported that 100 ms was too
  punishing because the player also has to dodge obstacles. 150/80 keeps taps
  forgiving while preserving a meaningful perfect band.
- **Still watch:** if the live editor saves an old value, re-check
  `input_buffer_ms` (150), `perfect_window_ms` (80), and
  `long_release_tolerance_ms` (150) in the Inspector, or reload the scene.

### 5.19 Notes arrived diagonally and misses flashed the target
- **Symptom:** dots spawned from a radial fan of upper/side angles, and a missed
  note produced a grey flash/burst on the target, which read like tap feedback.
- **Fix:** notes now alternate left/right and travel horizontally in at the
  target's Y (`get_edge_point(side)`), and misses no longer touch the target
  ring. The missed dot becomes a grey ghost that drifts past the circle and
  fades (`miss_fade_duration`, default 0.35 s).

### 5.20 Phase 5 test could not infer `last`
- **Symptom:** `Parse Error: Cannot infer the type of "last" variable because
  the value doesn't have a set type` at `var last := rewards.get_last_reward()`.
- **Cause:** `rewards` is intentionally untyped (duck-typed node), so the return
  type of `get_last_reward()` is unknown to static inference.
- **Fix:** declared it explicitly: `var last: Dictionary = rewards.get_last_reward()`.

### 5.21 Current-speed rewards became tiny after coasting
- **Symptom:** in the live audio-clock check, the beat-4 perfect short at speed
  `1.00` produced only `+0.08` (`+8%` of current speed). The reward was correct
  arithmetically but meaningless after the bike had coasted down.
- **Cause:** the bridge applied the percentage to the bike's *current* speed.
- **Fix:** `Bike.apply_speed_percent(percent, reference_speed)` now accepts a
  reference, and `RhythmRewards` passes `cruise_speed` (the mashing baseline).
  A perfect short is always +8% of cruise (`+1.60` at the current 20 u/s
  cruise), even at the coast floor;
  the fallback is still current speed if a target has no `cruise_speed`. This
  also makes the GDD's +15% comparison direct.

### 5.22 `signal` cannot be used as a variable name
- **Symptom:** `Parse Error: Expected variable name after "var"` in the new
  Signal Orb view and Phase 6 test.
- **Cause:** `signal` is a reserved GDScript keyword.
- **Fix:** the node references are named `signal_system`; the signal keyword is
  only used for declarations.

### 5.23 Orb became huge as the bike accelerated
- **Symptom:** in the first rendered Phase 6 check, the orb filled much of the
  lower-right screen and its beam crossed the track.
- **Cause:** smoothing the orb's full position made its longitudinal follow lag
  behind; at 20 u/s the lag pulled the orb toward the chase camera.
- **Fix:** keep the forward and height offsets rigid, smooth only the side
  offset. The orb now sits at a stable ~35 px core diameter at 960×540,
  close to the bike. A later playtest moved it from 2.3/1.25/2.25 to
  1.25/0.75/1.65 and reduced the radius from 0.22 to 0.18 so it reads as part
  of the rider rather than a second HUD element.

### 5.24 Phase 6 screenshots changed state while the bike moved
- **Symptom:** the "critical" frame showed orange/18% instead of red/8%.
- **Cause:** the bike drove through a +10% fragment pickup during the capture
  sequence.
- **Fix:** the rendered check freezes bike physics and speed after startup so
  state screenshots are deterministic.

### 5.25 The orb competed with the Beat Circle
- **Symptom:** at the original 2.3/1.25/2.25 offset, the orb read as a second
  HUD object and pulled attention away from the note target.
- **Fix:** moved it to **1.25 behind / 0.75 side / 1.65 high**, reduced the
  radius from **0.22 to 0.18** and the trail puffs from **0.13 to 0.105**. The
  rendered result keeps a short tether and a roughly 35 px core at 960×540.

### 5.26 Mashing was risk-free
- **Symptom:** the orb only drained over time, so rapid off-beat presses could
  build speed without a health consequence; missed notes also cost nothing.
- **Fix:** `RhythmRewards` now consumes `RhythmJudge.tap_ignored` and emits orb
  deltas for **unmatched presses (−2%)**, **early/late hits (−3%)** and
  **missed notes (−5%)**. The speed/base-stroke path is unchanged; the Signal
  Orb is now the limiter. Phase 5/6 tests cover the table, live bridge and
  SignalSystem chain.

### 5.27 Notes vanished on the target instead of leaving it
- **Symptom:** after a note's beat, the dot stayed clamped on the target and
  then disappeared at the edge of the timing window. It was hard to judge
  whether a press had just missed, and the configured input window was not
  visible in the scene.
- **Fix:** restored `input_buffer_ms = 150.0` as a scene override, added the
  **140 ms `miss_grace_ms`**, and let pending dots travel through and past the
  target. The invisible capture zone (~34.8 px) and miss radius (~67.3 px) are
  derived from the same timing values. The Phase 4 test verifies a press just
  outside the target ring still hits, that a note is not missed at the
  hit-window edge, and that the miss fires only after the dot leaves the miss
  radius. The outer circle is hidden in normal play (`show_hit_radius = false`,
  also set in `main.tscn`); it is only a tuning aid.
- **Watch:** the scene also carried stale `RhythmRewards` overrides
  (`perfect +4 / early_late +2 / broken +1`). They were reset to the current
  **+2 / −3 / −3** tuning; if the editor re-saves old values, reload the scene.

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
/usr/bin/godot --headless --path .
# 3. remove the autoload again
```

Latest result (all pass):

```
PASS: Bike node found
PASS: Bike.get_speed() = 20.000000
PASS: Bike is moving forward
PASS: Bike.set_speed(15.0) works
PASS: Speed clamped to max: 32.000000 (max=32.0)
PASS: Speed clamped to min: 8.000000 (min=8.0)
PASS: Bike.is_moving() returns true
PASS: Bike.add_speed(5.0) increased speed: 20.000000 -> 25.000000
PASS: add_speed respects max_speed: 32.000000 (max=32.0)
PASS: Three lanes centred at -3.4 / 0.0 / 3.4 (width 3.4)
PASS: Lane change starts a smooth move (x=0.88 of 3.40)
PASS: Lane change completes in the right lane (x=3.40)
PASS: Two quick lane taps retarget immediately (lane=2)
PASS: Chained lane tap crosses to the right lane (x=3.40)
PASS: Lane change completes in the left lane (x=-3.40)
PASS: Left boundary prevents leaving the three-lane track
PASS: Lane change animates a turn and lean (yaw=-12.8 roll=-13.6 pitch=0.0)
PASS: Movement remains forward during lane steering (velocity=(0.0, 0.0, -20.0))
PASS: All input actions registered
PASS: Input.parse_input_event registers key press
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
PASS: pedal_pressed is wired to the bike's stroke handler
PASS: Tap produces a pedal action (held=true, presses=1)
PASS: Hold sustains the pedal state (held=true, presses=1)
PASS: Release ends pedalling (held=false, releases=1)
PASS: Pedal press triggers mechanical feedback (bob 0.000 -> 0.050)
PASS: One press adds exactly one stroke impulse (10.00 -> 14.00, impulse=4.00)
PASS: Holding the pedal does not add continuous power (14.00 -> 12.50)
PASS: Repeated strokes build momentum (first=11.75 after three=15.25)
PASS: Releasing the pedal loses momentum gradually (20.00 -> 17.75)
PASS: Spin-down ~4.00s (target 4.00s)
PASS: Max speed enforced (32.00 <= 32.00)
PASS: Uphill drains speed faster (flat=18.50, uphill=16.50)
PASS: Downhill gives free speed (start=20.00, downhill=23.50)
PASS: Movement API exposes speed, stroke and grade hooks
```

### 6.1c Real-time pedal loop (historical)

The old live loop (`coast@0.4s speed=4.94`, `pedal@0.6s speed=12.00 held=true`,
`released@1.6s speed=1.00`) belonged to the hold-to-cruise model. It is
superseded by the discrete stroke test in §6.1b and the rendered one-stroke
captures in §6.1p.

### 6.1d Phase 3 test — `tools/phase3_test.gd`

Run the same way (temporary autoload, headless; it quits itself):

```bash
#    [autoload]
#    Phase3Test="res://tools/phase3_test.gd"
/usr/bin/godot --headless --path .
# then remove the autoload
```

The test uses synthetic positions for the beat maths, so its results do not
depend on wall-clock or frame rate. Latest result (21/21 pass):

```
PASS: MusicConductor exists
PASS: Input buffer is the shipped 150ms (window=150ms)
PASS: Stream assigned
PASS: Playback started
PASS: BPM default is 80 (bpm=80.0)
PASS: Loop length is a whole number of beats (length=6.000s expected=6.000s)
PASS: Beat 1 occurs at 0.75s (80 BPM) (0.750s)
PASS: On-beat press is a hit (offset=0.0ms)
PASS: 50ms late press is a hit (offset=+50.0ms)
PASS: 100ms late press is inside the buffer (offset=+100.0ms window=150ms)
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
PASS: Pedal press has a comparable timestamp and evaluation (t_ms=810 offset=+26.6ms)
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
  frame polling, not clock drift. The Beat Circle uses `get_beat_position()` for
  frame-precise visual placement.

### 6.1f Rendered scene check

A temporary autoload captured the viewport at 960×540 with the conductor and
judge active: sky/ground/bike render normally and no script errors are logged.

### 6.1g Phase 4 test — `tools/phase4_test.gd`

Run the same way (temporary autoload, headless; it quits itself):

```bash
#    [autoload]
#    Phase4Test="res://tools/phase4_test.gd"
/usr/bin/godot --headless --path .
# then remove the autoload
```

The test drives explicit beat positions and uses a 960×540 virtual layout, so
it is independent of wall-clock audio and the 64×64 headless viewport. Latest
result (44/44 pass):

```
PASS: MusicConductor present
PASS: RhythmJudge present and in group
PASS: BeatCircle present and in group
PASS: Chart defines short notes
PASS: Chart defines long notes
PASS: Chart defines double notes
PASS: Chart defines rests
PASS: Chart pattern is 16 beats (pattern=16.0)
PASS: Target circle sits near screen centre, not at the bottom (target=(480.0, 313.2) screen=(960.0, 540.0))
PASS: Target circle stays small (radius=20.5px)
PASS: Capture ring is wider than the target ring (target=20.5px hit=34.8px)
PASS: Miss radius sits beyond the capture ring (hit=34.8px miss=67.3px)
PASS: Timing window is the conductor's 150ms (window=150ms)
PASS: Capture ring follows the configurable input window (wide=46.4px normal=34.8px)
PASS: Perfect window is 80ms (perfect=80ms)
PASS: Long release tolerance is 150ms (grace=150ms)
PASS: Short note spawns inside the 2s approach window (active=1)
PASS: Short note targets beat 4
PASS: On-beat press is PERFECT (offset=+0.0ms)
PASS: Short note is removed after a hit
PASS: Perfect hit spawns expanding ripples from the target (ripples=2)
PASS: A press just outside the target ring is still inside the capture ring (distance=26.1px target=20.5px hit=34.8px)
PASS: 112ms late press is LATE (offset=+112.5ms)
PASS: Late hit does not spawn perfect ripples (ripples=0)
PASS: 90ms early press is EARLY (offset=-90.0ms)
PASS: 30ms press is still PERFECT
PASS: 180ms press is outside the +/-150ms window
PASS: A note is not missed while it is still inside the miss radius (result=)
PASS: Pending note travels past the capture ring before miss (distance=43.5px hit=34.8px)
PASS: Unpressed short note is MISSED after leaving the miss radius (result=miss)
PASS: Long note spawns with a 2-beat tail
PASS: Press on a long note starts the HOLD
PASS: Release 120ms before the tail end COMPLETES the long note (result=complete)
PASS: Early release BREAKS the long note (result=early_release)
PASS: Holding through the tail COMPLETES the long note (result=complete)
PASS: Unpressed long note is MISSED (result=miss)
PASS: Double note spawns two dots
PASS: Double note requires two taps
PASS: Lead-in rest spawns no dots
PASS: Tap during a rest is ignored
PASS: Dot travels from the edge to the target (travel=464.0px)
PASS: Long tail passes through the target (tail_start=348.0px tail_end=0.0px)
PASS: Notes run horizontally at the target's level (left_y=313.2 right_y=313.2 target_y=313.2)
PASS: Notes alternate from the left and right sides (left_x=16.0 right_x=944.0 target_x=480.0)
```

### 6.1h Real-audio chart cycle (non-headless)

Running the game with no input for ~14 s produced the full 16-beat chart with
misses only on note beats and silence during rests:

```
NOTE short MISS beat=4.00
NOTE short MISS beat=5.00
NOTE long  MISS beat=6.00
NOTE short MISS beat=9.00
NOTE short MISS beat=10.00
NOTE short MISS beat=10.50   # double = two separate notes
NOTE short MISS beat=12.00
NOTE long  MISS beat=13.00
NOTE short MISS beat=14.50
```

### 6.1i Rendered Beat Circle check (current layout)

The current rendered frames are the 960×540 captures in §6.1p:
`track_flat.png`, `track_downhill.png`, `track_uphill.png`, plus the three
mid-course frames. They show:

- the compact target at (480, 313) with a ~20.5 px ring instead of the old
  bottom-centre target;
- short dots entering horizontally from the left/right screen edges at the
  target's level;
- a gold long-note head and narrow horizontal tail;
- no debug label, long-hold pulse or automatic white target pulse;
- the target ring flashing green/red when a note is judged;
- on a perfect short hit, two short green rings expanding from the target
  (`/tmp/opencode/beat_circle_perfect_ripple.png`).

The older `phase4_*.png` frames predate this layout and the effect cleanup.

### 6.1j Phase 5 test — `tools/phase5_test.gd`

Run the same way (temporary autoload, headless; it quits itself):

```bash
#    [autoload]
#    Phase5Test="res://tools/phase5_test.gd"
/usr/bin/godot --headless --path .
# then remove the autoload
```

The test freezes movement/note scheduling and emits `note_resolved` directly, so
the reward table, cruise-speed reference, clamping, long-hold timing, discrete
stroke/hold behaviour and perfect-vs-early stroke strength are deterministic.
Latest result (27/27 pass):

```
PASS: MusicConductor, RhythmJudge, RhythmRewards, Bike and PedalInput present
PASS: RhythmRewards is in the rhythm_rewards group
PASS: RhythmRewards resolved the judge and bike references
PASS: RhythmRewards listens to judge.note_resolved
PASS: Bike exposes the generic apply_speed_percent() hook
PASS: Bike exposes the discrete stroke impulse hook
PASS: Bike has a positive base stroke impulse (impulse=4.00)
PASS: Reward table defines all six judgement results (keys=6)
PASS: Perfect short note: +8% speed, +2% orb
PASS: Early short note: +2% speed, -3% orb
PASS: Late short note: +2% speed, -3% orb
PASS: Missed note: 0% speed, -5% orb
PASS: Completed long note: +20% speed, +8% orb
PASS: Broken long note: -5% speed, -3% orb
PASS: Perfect short -> +8% of cruise, +8% signal, +2% orb (speed=11.60 (want 11.60) speed_sig=8.0 orb_sig=2.0)
PASS: Early short -> +2% of cruise, +2% signal, -3% orb (speed=10.40 (want 10.40) speed_sig=2.0 orb_sig=-3.0)
PASS: Late short -> +2% of cruise, +2% signal, -3% orb (speed=10.40 (want 10.40) speed_sig=2.0 orb_sig=-3.0)
PASS: Missed note -> no speed gain, -5% orb (speed=10.00 (want 10.00) speed_sig=0.0 orb_sig=-5.0)
PASS: Completed long -> +20% of cruise, +8% orb (speed=14.00 (want 14.00) speed_sig=20.0 orb_sig=8.0)
PASS: Broken long -> -5% of cruise, -3% orb (speed=9.00 (want 9.00) speed_sig=-5.0 orb_sig=-3.0)
PASS: Unmatched/spam press costs -2% orb without a speed reward (orb_sig=-2.0 speed_events=0)
PASS: Perfect reward is clamped to max_speed (speed=32.00 max=32.00)
PASS: Starting a long hold does not pay the completion reward (speed=10.00 events=0)
PASS: Completing the held long note then pays +20% (speed=14.00 want 14.00)
PASS: Pedal stroke adds one impulse; holding it then coasts (before=10.00 accelerated=14.00 coasted=13.700 impulse=4.00)
PASS: Five perfect strokes build more speed than five early strokes (perfect=26.75 early=20.75)
PASS: Repeated strokes build momentum above the starting speed (perfect=26.75 early=20.75)
```

### 6.1k Phase 5 live audio-clock check — `tools/phase5_live_check.gd`

Temporary autoload that waits on the real `MusicConductor.get_beat_position()`
and drives `Input.action_press("pedal")` / release at the chart beats:

```bash
#    [autoload]
#    Phase5Live="res://tools/phase5_live_check.gd"
/usr/bin/godot --headless --path . --quit-after 4000
# then remove the autoload
```

> Historical pre-pacing output (old cruise 12 / coast floor 6). The speed
> logic is unchanged; the logged miss orb values predate the anti-spam
> revision. See 6.1j for the current 20 u/s deterministic result and orb
> penalties (miss −5%, early/late −3%, spam −2%).

```
LIVE clock start=0.07 base=0.0 speed=7.02
RHYTHM short perfect: speed +8.0% of cruise 12.00 (1.00 -> 1.96) orb +2.0%
LIVE beat 4 done speed=1.96
RHYTHM short perfect: speed +8.0% of cruise 12.00 (1.00 -> 1.96) orb +2.0%
LIVE beat 5 done speed=1.96
RHYTHM long complete: speed +20.0% of cruise 12.00 (12.00 -> 14.40) orb +8.0%
LIVE long 6-8 done speed=13.64
RHYTHM short perfect: speed +8.0% of cruise 12.00 (9.12 -> 10.08) orb +2.0%
LIVE beat 9 done speed=9.96
RHYTHM short miss: speed +0.0% of cruise 12.00 (4.82 -> 4.82) orb +0.0%
RHYTHM short miss: speed +0.0% of cruise 12.00 (2.01 -> 2.01) orb +0.0%
RHYTHM short miss: speed +0.0% of cruise 12.00 (1.00 -> 1.00) orb +0.0%
RHYTHM long complete: speed +20.0% of cruise 12.00 (12.00 -> 14.40) orb +8.0%
LIVE long 13-14 done speed=13.64
LIVE non-miss rewards=5 long_completes=2 final_speed=13.64
LIVE PASS
```

Interpretation:

- The reward bridge is wired to the real audio clock, not a synthetic timer.
- Perfect shorts log **+8% of cruise** (at that old 12 u/s tune, `+0.96`), even from the coast floor.
- The long notes complete at cruise and apply **+20%** (`12.00 -> 14.40`).
- Missed notes emit **0% speed**; under the current tuning they also emit **−5% orb**.
- The live script only taps, so the bike coasts between notes; there is no
  hold-to-cruise state to keep the boost alive. Accuracy instead makes the
  press's own stroke stronger (five perfect strokes finish 26.75 vs 20.75 for
  five early strokes from the same start).

### 6.1l Regression suite after capture-ring/anti-spam, three-lane steering and Phase 6

All prior phases plus the Phase 6 Signal Orb and Phase 7 lane-change near miss were re-run on the current scene:

| Test | Result |
|---|---|
| Phase 1 — movement/three-lane steering | **20/20 pass** |
| Phase 2 — pedal strokes/momentum | **17/17 pass** |
| Phase 3 — music timing/buffer/calibration | **21/21 pass** |
| Phase 4 — Beat Circle/notes | **44/44 pass** |
| Phase 5 — rhythm rewards | **27/27 pass** |
| Phase 6 — Signal Orb health/refills/death | **38/38 pass** |
| Phase 7 — lane-change near miss | **8/8 pass** |
| Grade test track + obstacle course | **37/37 pass** |

**Total: 212/212 pass.** The Phase 3/4 counts include the playtest-tuned windows
(150 ms outer, 80 ms perfect, **140 ms miss grace**, 150 ms long-release
grace) and the capture/miss-ring tests. The grade-track test
is separate from the Phase 1–7 suite and runs on the same scene; it now checks
the 680-unit flat course length, 300-unit grade lanes, all 23 collidable hazards,
HUD presence and track-selector state, and single/repeated-stroke
uphill/downhill behaviour. The
Phase 6 test also confirms that an existing obstacle collision sends −25% to the
orb through `Bike.crashed`.

### 6.1m Rendered Phase 5 check (non-headless)

A temporary autoload waited for beat 4 on the real audio clock, tapped it
perfectly, and saved a 960×540 frame:

```
SHOT save=0 path=/tmp/opencode/phase5_hit.png speed 1.00 -> 2.33
SHOT last_reward={ "result": "perfect", "note_type": "short", "target_beat": 4.0, "duration_beats": 0.0, "speed_pct": 8.0, "orb_pct": 2.0, "reference_speed": 12.0, "speed_before": 1.0, "speed_after": 1.96 }
```

This frame predates both the pacing and stroke passes (`cruise 12`,
`max_speed 22`, bottom-centre target with hit bursts). The current scene uses
`cruise 20`, `min_speed 8`, `max_speed 32`, the compact centre-ish target, a
discrete base stroke and a single colour flash. The deterministic
`tools/phase5_test.gd` output in §6.1j is the current evidence; the old
`/tmp/opencode/phase5_hit.png` is kept only as historical context.

### 6.1n Playtest timing live check (non-headless)

A temporary autoload (`tools/timing_live_check.gd`) reads the actual shipped
scene, waits on the real audio clock, and taps late on purpose:

```
LIVE scene window=150ms perfect=80ms long=150ms
NOTE short HIT beat=4.00 offset=+89.2ms
LIVE beat 4 +~60ms target (frame-late) -> late (expected late)
NOTE short HIT beat=5.00 offset=+37.2ms
LIVE beat 5 +~15ms target (frame-late) -> perfect (expected perfect)
LIVE shot saved=/tmp/opencode/phase5_timing_live.png size=1152x648
LIVE PASS
```

- The scripted targets sit below the real intended offset because input sampling
  is frame-quantised; the observed offsets are what matter (+89.2 ms late,
  +37.2 ms perfect). On a software-rendered 1152×648 run the frame lag can be
  large, so the deterministic Phase 4 test remains authoritative for exact
  window edges.
- This confirms the scene overrides are live (`150/80/150`), not just the test
  setters. The +89.2 ms tap would have been a **miss** under the old 100 ms
  window; the +37.2 ms tap would have been **late** under the old 50 ms perfect
  band. Both now behave as intended.
- Saved frame: `/tmp/opencode/phase5_timing_live.png`. The outer capture zone is
  invisible in normal play; only the small target ring and green perfect-hit
  ripple are drawn.

### 6.1o Grade track test — `tools/track_test.gd`

Run the same way (temporary autoload, headless; it quits itself). The test
freezes the bike/pedal/rails, selects each lane, checks the visible mesh against
the lane surface, checks the 680-unit course and all 23 collidable hazards,
compares speed after the same pedal time, and verifies sustained pedalling
does not erase the grade difference:

```
PASS: All three track selectors and grade lanes exist
PASS: Flat track is the longer test course (>= 600 units) (collision_length=680.0)
PASS: Both grade lanes are at least 300 units long (down=300.0 up=300.0)
PASS: Obstacle course has at least 15 collidable hazard boxes (count=23 all_collidable=true)
PASS: Downhill lane exports a -1 grade and a negative slope (grade=-1.0 slope=-3.0)
PASS: Uphill lane exports a +1 grade and a positive slope (grade=+1.0 slope=+3.0)
PASS: Lanes are separated from the flat track (down_x=16.0 up_x=-16.0)
PASS: Flat selection starts on the gameplay lane
PASS: Flat track is active at x=0 with grade 0 (x=0.0 grade=+0.00)
PASS: HUD shows the flat track ([1] Flat   [2] Downhill   [3] Uphill | Track: Flat   grade +0.00   speed 20.0)
PASS: Flat hides both grade lanes
PASS: Downhill selection succeeds
PASS: Downhill track becomes active and uphill becomes inactive
PASS: Downhill applies grade -1 and moves to its own lane (x=16.0 grade=-1.00)
PASS: Bike sits on the downhill lane surface (y=4.00 surface=3.48)
PASS: Bike model pitches down with the downhill lane (pitch=-3.0 deg)
PASS: Downhill lane has a visible sloped mesh (mesh=true)
PASS: HUD shows the downhill track ([1] Flat   [2] Downhill   [3] Uphill | Track: Downhill   grade -1.00   speed 20.0)
PASS: Downhill only shows its own lane
PASS: Uphill selection succeeds
PASS: Uphill track becomes active and downhill becomes inactive
PASS: Uphill applies grade +1 and moves to its own lane (x=-16.0 grade=+1.00)
PASS: Bike sits on the uphill lane surface (y=1.54 surface=1.02)
PASS: Bike model pitches up with the uphill lane (pitch=3.0 deg)
PASS: Uphill lane has a visible sloped mesh (mesh=true)
PASS: HUD shows the uphill track ([1] Flat   [2] Downhill   [3] Uphill | Track: Uphill   grade +1.00   speed 20.0)
PASS: Uphill only shows its own lane
PASS: A flat stroke pushes speed above cruise (flat=22.50 cruise=20.00)
PASS: Downhill speed exceeds the flat stroke (flat=22.50 downhill=27.50)
PASS: Uphill speed drains below the flat stroke (flat=22.50 uphill=20.50)
PASS: Downhill > flat > uphill after the same stroke time (down=27.50 flat=22.50 up=20.50)
PASS: Repeated strokes uphill settle below flat (flat=28.75 uphill=13.75)
PASS: Repeated strokes downhill stay above flat (flat=28.75 downhill=32.00)
PASS: Repeated strokes keep downhill > flat > uphill (down=32.00 flat=28.75 up=13.75)
PASS: Collidable obstacle stops the bike (bike_z=-13.60 wall_z=-15.00 on_wall=true)
PASS: Selector returns to flat and clears the grade
=== Grade Track Test Complete: 37 passed, 0 failed ===
```

### 6.1p Rendered grade lanes (non-headless)

`tools/track_visual_check.gd` taps the pedal once, selects each lane, waits
0.8 s, and saves a 960×540 frame. It also freezes the bike at three mid-course
positions to show the obstacle section:

```
VISUAL flat track=Flat speed=21.60 grade=+0.00 y=0.52 shot=/tmp/opencode/track_flat.png
VISUAL flat_course_150 track=Flat z=-150.0 shot=/tmp/opencode/track_flat_course_150.png
VISUAL flat_course_290 track=Flat z=-290.0 shot=/tmp/opencode/track_flat_course_290.png
VISUAL flat_course_415 track=Flat z=-415.0 shot=/tmp/opencode/track_flat_course_415.png
VISUAL downhill track=Downhill speed=29.60 grade=-1.00 y=2.87 shot=/tmp/opencode/track_downhill.png
VISUAL uphill track=Uphill speed=18.17 grade=+1.00 y=2.46 shot=/tmp/opencode/track_uphill.png
VISUAL PASS
```

- One stroke from the 20 u/s start then 0.8 s of coast gives flat **~21.6**,
  downhill **~29.6**, and uphill **~18.2** in the latest rendered frame.
  Repeated perfect strokes reach 28.75 flat / 32.00 downhill / 13.75 uphill in
  the deterministic run.
- The red CSG hazards are visible from the start line and at the
  z = −150/−290/−415 course positions; the gates leave a clear center gap.
- The downhill lane is blue on the right; the uphill lane is orange on the left.
  Inactive lanes are hidden, so the flat view stays clean; the selected lane is
  centred under the chase camera.
- The compact chart target now sits at (480, 313) with a ~20.5 px radius. The
  debug label is hidden, so no update line appears during play. A forced perfect
  hit is captured in `/tmp/opencode/beat_circle_perfect_ripple.png` with the two
  expanding green rings.
- Frames: `/tmp/opencode/track_flat.png`,
  `/tmp/opencode/track_flat_course_150.png`,
  `/tmp/opencode/track_flat_course_290.png`,
  `/tmp/opencode/track_flat_course_415.png`,
  `/tmp/opencode/track_downhill.png`, `/tmp/opencode/track_uphill.png`.

### 6.1q Phase 6 test — `tools/phase6_test.gd`

Run with a temporary autoload (it quits itself):

```bash
#    [autoload]
#    Phase6Test="res://tools/phase6_test.gd"
/usr/bin/godot --headless --path .
# then remove the autoload
```

It freezes the bike/orb/system and steps `SignalSystem._process(delta)` and
`Bike._physics_process(delta)` directly. Latest result (38/38 pass):

```
PASS: Signal Orb starts at full health and is alive
PASS: Starting state is Healthy
PASS: Signal fragments are placed on the course (count=5)
PASS: Orb floats behind and beside the rider
PASS: Fast movement drains slower than cruise (fast=0.938 cruise=1.500)
PASS: Slow movement drains faster than cruise (slow=3.750 cruise=1.500)
PASS: Stopping drains fastest (stopped=7.500 slow=3.750)
PASS: Ten seconds of cruise drain matches the tuning (after=85.00)
PASS: Ten seconds of fast drain matches the tuning (after=90.62)
PASS: Ten seconds of slow drain matches the tuning (after=62.50)
PASS: Ten seconds of stopped drain matches the tuning (after=25.00)
PASS: Crash removes 25% signal (signal=75.00)
PASS: Crash starts 1.5 s grace
PASS: Crash stuns the rider for 0.5 s
PASS: Grace blocks drain for its duration (signal=75.00 grace=0.50)
PASS: Grace is fully consumed after 1.5 s
PASS: Drain resumes immediately after grace (signal=73.50)
PASS: Stun expires after its duration
PASS: Near miss refills +15% (signal=65.00)
PASS: Pickup refills +10% (signal=75.00)
PASS: Signal fragment pickup refills +10% and consumes itself (signal=60.00 queued=true)
PASS: Refills clamp at maximum
PASS: Completed long-note reward reaches the orb (signal=58.00)
PASS: Broken long-note penalty reaches the orb (signal=55.00)
PASS: Perfect short-note reward reaches the orb (signal=57.00)
PASS: Existing obstacle collision sends crash damage to the orb (signal=75.00)
PASS: A missed note drains the orb (signal=45.00)
PASS: An unmatched spam press drains the orb (signal=48.00)
PASS: State thresholds match the orb states
PASS: Healthy orb is white-gold with a long trail (trail=4)
PASS: Critical orb is red with a short trail (trail=1)
PASS: Signal at zero ends the run
PASS: Death is emitted once
PASS: Run-end overlay becomes visible
PASS: GameManager records game over
PASS: Orb shatters into fragments (fragments=8)
PASS: Orb visual is hidden after shattering
=== Phase 6 Signal Orb Test Complete: 38 passed, 0 failed ===
```

### 6.1r Rendered Phase 6 check (non-headless)

`tools/phase6_visual_check.gd` freezes the bike, disables drain and captures
960×540 frames for each orb state and death:

```
VISUAL healthy state=healthy signal=100.0 shot=/tmp/opencode/signal_orb_healthy.png
VISUAL stable state=stable signal=55.0 shot=/tmp/opencode/signal_orb_stable.png
VISUAL low state=low signal=25.0 shot=/tmp/opencode/signal_orb_low.png
VISUAL critical state=critical signal=8.0 shot=/tmp/opencode/signal_orb_critical.png
SIGNAL LOST — run ended. Press R to restart.
VISUAL death state=dead shards=8 shot=/tmp/opencode/signal_orb_death.png
VISUAL PASS
```

The frame at 960×540 shows the orb close to the bike at roughly 35 px core
diameter with a short visible tether, four fading trail puffs when healthy, one
when critical, and the eight shards plus the **SIGNAL LOST / Press R to restart**
overlay on death. The orb does not cover the compact Beat Circle.

### 6.1s Rendered three-lane steering check (non-headless)

A temporary autoload pressed the real **D** key event, captured the bike
mid-turn and again after the transition settled:

```
LANE start x=0.00 lane=1
LANE mid x=0.79 lane=2 switching=true yaw=-10.8 lean=-3.7
LANE shot=/tmp/opencode/lane_mid.png size=1152x648
LANE end x=3.40 lane=2 switching=false yaw=0.0 lean=-1.4
LANE shot=/tmp/opencode/lane_end.png size=1152x648
```

The mid-turn frame shows the bike visibly yawed/leaning while still between
lane lines; the settled frame shows it centred in the right lane. The two thin
guide lines at x = ±1.7 divide the 12-unit track into the three 3.4-unit lanes.
The body never yaws away from the track, so forward travel stays straight.

### 6.1t Phase 7 near-miss test — `tools/phase7_test.gd`

The lane-change near miss is event-driven: `Bike.lane_shift_started` arms a
candidate when a collidable hazard is close in the lane being left and the
target lane is clear at that hazard. The candidate is awarded when the lane
tween settles without a crash; a second quick tap keeps the original candidate
if the new target is still clear.

```
PASS: NearMissSystem is attached to the bike
PASS: A lane change just before a hazard arms a near miss (gap=3.0 candidate=true)
PASS: The completed dodge refills the orb by +15% (signal=65.00)
PASS: The near miss emits exactly once (count=1)
PASS: A chained double-tap keeps the near miss (signal=65.00)
PASS: An early lane change is not a near miss (signal=50.00)
PASS: Switching into another hazard is not a near miss (signal=50.00)
PASS: A crash cancels the pending near-miss reward (signal=50.00)
```

The detector uses a **0.24 s speed-scaled window** (clamped to 1.5–8.0 units),
a 0.25 horizontal edge margin, and only collidable boxes. The existing red CSG
hazards are the test input; a future manual track builder can point the
`NearMissSystem.obstacles_root_path` at its own obstacle root.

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
- pressing **D** starts a smooth move to the right lane (x = 0 → +3.40 over 0.18 s),
- the model **yaws and rolls** into the lane change, then settles upright,
- the root body stays track-aligned, so forward motion remains straight,
- camera **centred on X**, raised, pitched **down ~12°**, with trail visible ahead,
- bike stays on the ground (`y` locked at 0.52) and within the lane boundaries.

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

Tests are run by temporarily adding them as autoloads (see §6.1 / §6.1b),
then removing the autoload entry. They are intentionally **not** autoloaded in
the shipped project. Phase 5's deterministic test is §6.1j; the real-audio-clock
check is §6.1k. Phase 6's deterministic test is §6.1q and its rendered check is
§6.1r.

---

## 8. Known Limitations & Remaining Phase 7 Hooks

- **Pedalling, music timing, the Beat Circle and rhythm rewards are implemented
  (Phases 2–5)** but feel is still being tuned; movement, timing, reward and
  visual values are all Inspector-exposed.
- **Rhythm accuracy now strengthens strokes (Phase 5).** `Bike` adds the base
  `stroke_impulse`; `RhythmRewards` maps `perfect` / `early` / `late` / `miss` /
  `complete` / `early_release` to the documented speed percentages and calls
  `Bike.apply_speed_percent()`. The speed mapping lives outside `bike.gd` input
  handling.
- **The Signal Orb is applied and visual.** `SignalSystem` consumes
  `orb_reward_requested` (+2%/+8%/−3% plus early/late −3%, miss −5% and spam −2%), drains by speed, handles crash/refills
  and death, and `SignalOrbView` renders the states. No traditional HP bar
  exists.
- **Near-miss detection is lane-change based.** `NearMissSystem` arms when the
  player leaves a lane just before a hazard and the target lane is clear, then
  calls `register_near_miss()` for +15%. Distance-based 0.3–0.4 m proximity
  zones, chain multipliers and dodge scoring are not implemented yet.
- **Crash audio/heartbeat is not implemented.** Critical is currently a visual
  warning (red flicker, short trail, fast pulse); heartbeat, sputter and
  distortion audio belong to the feedback/audio phase.
- **Accuracy bonuses are relative to `cruise_speed`.** A perfect short adds
  +8% of the 20 u/s reference (`+1.60`) on top of the 4.0 base stroke, not 8% of
  a momentarily low current speed. Bonuses decay at the normal coast rate.
- **Mashing is mechanically possible but no longer free.** Extra off-beat
  presses still produce a base stroke, so rapid pressing can build speed, but
  every unmatched press costs **−2% orb** (misses −5%, early/late −3%). The
  Signal Orb, not an input lock, is the limiter. If mashing still dominates,
  lower `stroke_impulse` or raise the spam penalty in the next tuning pass.
- **No score/combo HUD yet.** Judgement drives the circle's visual feedback and
  the bike's speed; there is no numeric score or multiplier display.
- **The chart is a single hard-coded 16-beat pattern** in
  `src/core/beat_chart.gd`, repeated for the whole track. It exercises every
  note type; a real song will need a chart authoring format (JSON/resource) and
  section-aware patterns.
- **Placeholder music.** The track is synthesised in code (kick + tick + mbira
  pluck) so timing can be tested without assets. Replace it by assigning a real
  `AudioStream` and setting `use_generated_track = false`.
- **Music-direction features are not wired yet**: intensity reacting to the
  Signal Orb, building during long-note holds, silence before long notes, and
  the 0.5 s crash cut (`cut_for()` is available as a hook).
- **Obstacles are test hazards; jump/brake logic is not active.** The 23 red
  CSG boxes in `main.tscn` are static and collidable so note-pressing while
  dodging can be tested. Wall collisions now damage the orb (−25%), stun for
  0.5 s and start 1.5 s grace; signal reaching 0 ends the run. `jump` and
  `brake` are bound but intentionally deferred. There are no moving goats,
  automatic gap jumps, wind/tuck pushes, manual track authoring, lane-specific
  crash variants or dodge scoring yet. The next phase owns those.
- **Grade is a debug/test hook.** The flat gameplay track does not yet read
  terrain normals. Two visible test lanes (`DownhillTrack`, `UphillTrack`) call
  `set_grade()` and pin the bike to a sloped surface so speed behaviour can be
  compared with keys `1/2/3`. A real terrain/raycast system can replace them.
- **`GameManager` owns only Phase 6 run end.** It shows the signal-lost overlay
  and stops bike/music; progression, segments, scoring and win flow remain later
  phases.
- **The gameplay track is still a flat plane**, not a winding path yet. It is
  now a 12×680 test course (14×680 collision) with hazards; the two grade-test
  lanes are separate debug geometry beside it. If the bike runs past z=−600 it
  leaves the collision floor (no game-over/fall yet).
- **Bike model is a simple primitive assembly**, not final art.
- **Pedal feedback is temporary** (a small model bob). Audio click, drum hit,
  orb pulse and speed lines are deferred.
- **Live-editor conflict:** if the editor was open during these changes, restart
  it before saving project settings so the cleaned `[input]` map is kept.

### Suggested Phase 7 entry points
- The lane-change near miss is implemented in `NearMissSystem`; tune
  `window_seconds`, `edge_margin` and the 0.18 s lane tween together.
- Add the 3-second near-miss chain multiplier and score feedback; keep the
  signal refill itself in `SignalSystem`.
- Add dodge feedback and crash variants (goat flees, cart full stop, etc.)
  without moving signal maths into the obstacle scripts.
- Replace the static CSG test course with the planned manual track builder.
  Keep the near-miss detector pointed at the builder's authored obstacle root.
- Add automatic gap jumps, wind pushes that require tuck, and moving goats as
  authored/moving hazards. The current `jump` and `brake` actions are hooks.
- Keep `RhythmRewards` as the single rhythm→gameplay adapter; do not move
  scoring or speed maths into `bike.gd`.
- Add a small debug readout for speed and orb value while tuning, then hide it
  for the final look.
- Add combo/score later; the note dictionaries already carry `type`,
  `target_beat`, `duration_beats` and the judgement result.
- Keep the ±200 ms calibration exposed in a pause/settings menu and persist it
  per player.
- Add the critical heartbeat/sputter/distortion audio and crash cut in the
  feedback/audio pass; `MusicConductor.cut_for()` is already available.
- Tune `stroke_impulse`, `spin_down_time`, `uphill_drain`, `cruise_speed`,
  `base_drain_per_second` and the reward percentages in the Inspector. The old
  `above_cruise_decay`/`uphill_cruise_loss`/`spin_up_time` exports are gone.


---

## 9. Quick Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| Scene black | light pointing up / no `WorldEnvironment` | check `Sun` rotation and `WorldEnvironment` |
| Meshes missing | `#` comments in `.tscn` | remove comments from `.tscn` |
| Bike drives backward | forward-axis sign error | use `-global_transform.basis.z` |
| Lane input goes the wrong way | lane index step sign | swap the step in `request_lane_shift()` |
| Lane change teleports | `set_lane(..., true)` used in play | use `request_lane_shift()`; instant mode is for tests/resets |
| Bike snaps back to the centre after a track teleport | lane origin still at 0 | call `set_lane_origin_x()` before `set_lane()` |
| Bike tilts nose up/down when turning | lean on X | apply lean to `rotation.z` |
| Controls dead | Input Map empty/wrong names | keep runtime fallback in `bike.gd _ready` |
| `[input_map]` keeps reappearing | live editor re-saving old settings | restart editor; remove section |
| Test autoload prints every run | a `*_test.gd` left in `[autoload]` | remove the autoload entry |
| Bike barely accelerates / crawls | no strokes (only coasting) | tap P / X repeatedly; tune `stroke_impulse` |
| Speed drops too fast/slow | coast tuning | adjust `spin_down_time` |
| Holding P no longer accelerates | expected stroke model | press repeatedly; hold is only for long notes |
| `Could not find type "PedalInput"` | new `class_name` not cached | use duck typing (already done) or reimport the project |
| Beat burst at startup / no beats for first loop | stale pre-mix audio position | guard/clamp in `get_song_position()` (already done) |
| No music | stream not assigned / `auto_start` off | enable `use_generated_track` or assign an `AudioStream` |
| Taps feel early/late consistently | calibration | adjust `calibration_offset_ms` (±200 ms) |
| Taps register outside the intended window | buffer | adjust `input_buffer_ms` (default 150 ms) |
| Perfect hits feel too rare / too easy | inner perfect band | adjust `perfect_window_ms` (default 80 ms; outer window is 150 ms) |
| Beat dots not visible | `RhythmJudge`/`BeatCircle` path or `conductor` missing | check the warnings in the Output panel; paths are `../../MusicConductor` / `../../RhythmJudge` |
| Dots appear but do not move | conductor not playing / beat clock frozen | ensure music is playing (`play()`), check `use_generated_track` |
| Long note never completes | released too early, or hold not registered | keep the pedal down until the tail reaches the target; `long_release_tolerance_ms` (default 150 ms) |
| Double note only registers one tap | taps too close together / first tap early | tap twice in time with the two dots (0.5 beat apart at the chart BPM) |
| Beat Circle in the wrong place | HUD/Control anchors or `layout_size_override` | keep the Control full-rect under the CanvasLayer; leave the override at `(0,0)` in game |
| Headless geometry test off-screen | headless uses a 64×64 viewport | the test sets `layout_size_override`; do not judge layout from a headless screenshot |
| Note chart feels empty after a tempo change | judge resets notes on BPM change | expected: the pattern restarts with its lead-in |
| Rhythm hits do not change speed | `RhythmRewards` missing, bad paths, or not connected | add the node; check `judge_path`/`bike_path`; enable `debug_print` |
| Speed reward is tiny after coasting | reward applied to current speed instead of cruise | ensure `RhythmRewards` finds `cruise_speed`; inspect `reference_speed` in `get_last_reward()` |
| Rhythm accuracy seems too weak | base stroke dominates the +8%/+2% bonus | raise the reward percentages or lower `stroke_impulse` |
| Speed never exceeds the starting value | no strokes, or rewards not applied | tap repeatedly; check the `RHYTHM` debug prints; check `max_speed` |
| Signal Orb does not change | `SignalSystem` missing / reward path broken | check `SignalSystem` in the scene and `RhythmRewards.orb_reward_requested`; enable `debug_print` |
| Signal Orb drains too fast/slow | drain tuning or speed | adjust `base_drain_per_second` and the three speed multipliers; check `bike.get_speed()` |
| Signal Orb is huge / crosses the track | orb follow lag or offsets | keep forward/height rigid in `SignalOrbView`; inspect `behind_distance`, `side_offset`, `height_offset` |
| Crash does not damage signal | bike `crashed` signal not connected | check `SignalSystem` found `../Bike`; existing obstacle collision must trigger `Bike._check_crash()` |
| Signal reaches 0 but scene keeps moving | `GameManager` died connection missing | check `GameManager` found `../SignalSystem`; inspect the HUD game-over window |
| `input_buffer_ms` reads 220 again | live editor re-saved the scene | set it to `150.0` in `main.tscn`; also check `perfect_window_ms=80`, `miss_grace_ms=140` and `long_release_tolerance_ms=150`; restart the editor |
| Notes vanish the instant the hit window closes | miss grace too low | raise `miss_grace_ms` (default 140 ms); the dot should travel through the invisible capture zone first |
| Early/late hits give positive orb again | stale scene overrides on `RhythmRewards` | reset `perfect_short_orb_pct=2`, `early_late_short_orb_pct=-3`, `long_broken_orb_pct=-3`, or remove the overrides |
