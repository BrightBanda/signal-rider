# Graph Report - signal-rider  (2026-12-16)

## Corpus Check
- 14 files · ~30,460 words
- Verdict: corpus is large enough that graph structure adds value.
- Unclassified: 284 file(s) not represented in the graph (top: .gd 107, .uid 107, .import 30)
- WARNING: 284 of 313 files seen (91%) have no supported extractor and are missing from this graph entirely. It may look complete while representing only part of the codebase.

## Summary
- 137 nodes · 135 edges · 11 communities (9 shown, 2 thin omitted)
- Extraction: 100% EXTRACTED · 0% INFERRED · 0% AMBIGUOUS
- Token cost: 0 input · 0 output

## Graph Freshness
- Built from commit: `2ebe9fe2`
- Run `git rev-parse HEAD` and compare to check if the graph is stale.
- Run `graphify update .` after code changes (no API cost).

## Community Hubs (Navigation)
- 5. Errors Encountered and How They Were Solved
- 6. Verification
- Signal Rider — Implementation Notes (Phases 1–6)
- Signal Rider — Chart Editor
- 3. What Is Implemented
- ws
- godot-mcp
- AGENTS.md
- codemap.py
- Gameplay Events Plan — Phase 1: the two clocks

## God Nodes (most connected - your core abstractions)
1. `5. Errors Encountered and How They Were Solved` - 28 edges
2. `6. Verification` - 24 edges
3. `Signal Rider — Implementation Notes (Phases 1–6)` - 16 edges
4. `3. What Is Implemented` - 15 edges
5. `Signal Rider — Chart Editor` - 12 edges
6. `main()` - 7 edges
7. `Gameplay Events Plan — Phase 1: the two clocks` - 5 edges
8. `Audit result` - 4 edges
9. `Integration with Gameplay` - 4 edges
10. `1. Project Structure` - 3 edges

## Surprising Connections (you probably didn't know these)
- None detected - all connections are within the same source files.

## Import Cycles
- None detected.

## Communities (11 total, 2 thin omitted)

### Community 0 - "5. Errors Encountered and How They Were Solved"
Cohesion: 0.07
Nodes (28): 5.10 Headless `parse_input_event` action did not register, 5.11 New `class_name PedalInput` not found at parse time, 5.12 Old Phase 1 test duplicated Input Map actions, 5.13 `max_lean` appeared to stop at 14° in the lean test, 5.14 Burst of beats at startup, then silence for the first loop, 5.15 Parse error inferring `next_beat`, 5.16 `ObjectDB instances leaked at exit` warning (audio), 5.17 Headless viewport is 64×64, so Beat Circle geometry looked wrong in tests (+20 more)

### Community 1 - "6. Verification"
Cohesion: 0.08
Nodes (24): 6.1 Functional test — `tools/phase1_test.gd`, 6.1b Phase 2 test — `tools/phase2_test.gd`, 6.1c Real-time pedal loop (historical), 6.1d Phase 3 test — `tools/phase3_test.gd`, 6.1e Real-audio beat timing (non-headless), 6.1f Rendered scene check, 6.1g Phase 4 test — `tools/phase4_test.gd`, 6.1h Real-audio chart cycle (non-headless) (+16 more)

### Community 2 - "Signal Rider — Implementation Notes (Phases 1–6)"
Cohesion: 0.11
Nodes (18): 1. Project Structure, 2. Phase 1 Status — Exit Criteria, 2b. Phase 2 Status — Exit Criteria, 2c. Phase 3 Status — Exit Criteria, 2d. Phase 4 Status — Exit Criteria, 2e. Phase 5 Status — Exit Criteria, 2f. Pacing, Stroke Mechanic & Chart Readability — 2026-12-12, 2g. Phase 6 Status — Signal Orb: Living Health Bar (+10 more)

### Community 3 - "Signal Rider — Chart Editor"
Cohesion: 0.12
Nodes (15): Architecture, Chart Format (JSON), Customization, Directory Structure, Gameplay Side Requirements (to be implemented by gameplay team), Integration with Gameplay, Keyboard Shortcuts, Note Types (+7 more)

### Community 4 - "3. What Is Implemented"
Cohesion: 0.13
Nodes (15): 3.10 Beat chart — `src/core/beat_chart.gd`, 3.11 Rhythm reward bridge — `src/core/rhythm_rewards.gd`, 3.12 Signal system — `src/core/signal_system.gd`, 3.13 Signal Orb view and fragments — `src/world/`, 3.14 Grade test tracks — `src/tracks/`, 3.1 Bicycle controller — `src/player/bike.gd`, 3.2 Chase camera — `src/core/chase_camera.gd`, 3.3 Pedal input — `src/player/pedal_input.gd` (+7 more)

### Community 5 - "ws"
Cohesion: 0.33
Nodes (5): dependencies, ws@^8.23.2, ws, WebSocket, ws

### Community 6 - "godot-mcp"
Cohesion: 0.50
Nodes (3): npx, godot-mcp, @satelliteoflove/godot-mcp

### Community 9 - "codemap.py"
Cohesion: 0.24
Nodes (4): files(), main(), rel(), strip_comments()

### Community 10 - "Gameplay Events Plan — Phase 1: the two clocks"
Cohesion: 0.22
Nodes (8): Acceptance tests (`tools/clock_test.gd`), Audit result, Fixes made in this phase, Gameplay Events Plan — Phase 1: the two clocks, Hand-off to Phase 2 (world-position events), Music time — `MusicConductor` (`src/core/music_conductor.gd`), The rule, as implemented, World movement — `Bike` (`src/player/bike.gd`)

## Knowledge Gaps
- **2 isolated node(s):** `npx`, `@satelliteoflove/godot-mcp`
  These have ≤1 connection - possible missing edges or undocumented components. (Counts symbols only; 112 node(s) total have ≤1 connection when file, concept and rationale nodes are included.)
- **2 thin communities (<3 nodes) omitted from report** — run `graphify query` to explore isolated nodes.

## Suggested Questions
_Questions this graph is uniquely positioned to answer:_

- **Why does `Signal Rider — Implementation Notes (Phases 1–6)` connect `Signal Rider — Implementation Notes (Phases 1–6)` to `5. Errors Encountered and How They Were Solved`, `6. Verification`, `3. What Is Implemented`?**
  _High betweenness centrality (0.306) - this node is a cross-community bridge._
- **What connects `npx`, `@satelliteoflove/godot-mcp` to the rest of the system?**
  _2 weakly-connected nodes found - possible documentation gaps or missing edges._
- **Should `5. Errors Encountered and How They Were Solved` be split into smaller, more focused modules?**
  _Cohesion score 0.07142857142857142 - nodes in this community are weakly interconnected._
- **Why does `5. Errors Encountered and How They Were Solved` connect `5. Errors Encountered and How They Were Solved` to `Signal Rider — Implementation Notes (Phases 1–6)`?**
  _High betweenness centrality (0.209) - this node is a cross-community bridge._
- **Should `6. Verification` be split into smaller, more focused modules?**
  _Cohesion score 0.08333333333333333 - nodes in this community are weakly interconnected._
- **Why does `6. Verification` connect `6. Verification` to `Signal Rider — Implementation Notes (Phases 1–6)`?**
  _High betweenness centrality (0.183) - this node is a cross-community bridge._
- **Should `Signal Rider — Implementation Notes (Phases 1–6)` be split into smaller, more focused modules?**
  _Cohesion score 0.10526315789473684 - nodes in this community are weakly interconnected._