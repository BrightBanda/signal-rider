# Gameplay Events Plan — Phase 1: the two clocks

Plan: `signal_rider_gameplay_events_level_editor_plan.txt` (Steps 1–2).
Test: `godot --headless --path . -s tools/clock_test.gd` (12/12 pass).

## Audit result

### Music time — `MusicConductor` (`src/core/music_conductor.gd`)
- **Authoritative source:** `AudioStreamPlayer.get_playback_position()` plus
  `AudioServer.get_time_since_last_mix()` minus `get_output_latency()`. No frame delta.
- **Interface (read-only for everyone else):**
  - `get_absolute_song_position()` — seconds, monotonic across loops
  - `get_song_position()` — seconds within the current loop
  - `get_beat_position()` — fractional beat `(pos - chart_offset_sec) * bpm / 60`
  - `bpm`, `chart_offset_sec`, signals `beat(i)`, `bar(i)`, `clip_ended`
- **Consumers (all read the conductor, none keep their own timer):**
  `RhythmJudge` (`schedule_at`, `judge_press_at`, `judge_release_at`) and
  `BeatCircle` (`get_beat_position()`). Nothing else reads song time.
- The only wall clock in the conductor is a 1.5 s start-up sanity clamp
  (`_clock_anchor_msec`); it can only lower a bogus position, never drive timing.

### World movement — `Bike` (`src/player/bike.gd`)
- **Speed:** `speed` (clamped `min_speed..max_speed`); written by
  `_update_speed` (coast/grade), `apply_speed_impulse` (pedal stroke),
  `apply_speed_percent` (rhythm reward), `set_speed/add_speed`.
- **Collisions:** `_check_crash()` emits `crashed(collider)`; `SignalSystem`
  applies orb damage and `stun()`. Neither touches the music.
- **Distance:** `get_distance()` — now measured from the body's *real* forward
  displacement after `move_and_slide()` (was `speed * delta`, which kept counting
  while blocked by an obstacle). **New:** `get_track_position()` — forward world
  coordinate (`-global_position.z`); world-position events should compare to this.

### The rule, as implemented
Rhythm code never reads `Bike`, and `Bike` never reads the conductor
(`RhythmRewards` is the one-way bridge: judge result → bike speed). Misses,
collisions and speed changes only change bike/orb state.

## Fixes made in this phase
1. `MusicConductor.cut_for()` (the "music cuts on crash" hook, currently unused)
   set `stream_paused = true`, which freezes the audio clock and would desync the
   chart. It now **mutes** the stream for the duration; the clock keeps running.
2. `Bike.get_distance()` now reflects actual movement (see above), and
   `get_track_position()` was added.

## Acceptance tests (`tools/clock_test.gd`)
| Plan test | Result |
|---|---|
| Miss several notes → song + chart stay in sync | song clock 1.000× wall time with no pedalling; all spawned notes on authored chart beats |
| Hit an obstacle → still in sync | crash + stun + `cut_for` → 0.996×, stream not paused, still playing |
| Change speed significantly → timing unchanged | min speed 1.000×, max speed 0.998× |
| No second authoritative timer | grep: only the conductor reads the audio clock; BPM and chart data unchanged after the run |
| Distance is a measured world value | distance equals displacement (44.85 vs 44.85) |

## Hand-off to Phase 2 (world-position events)
- Physical events should key off `Bike.get_track_position()` / `get_distance()`.
- Music-timed events should key off `MusicConductor.get_beat_position()`.
- `RhythmJudge` still loops the default pattern when no authored chart is loaded;
  Sprint Jump will need an explicit "suppress judgement while active" switch there
  (Phase 4 of the plan), not a change to chart data.
