# Signal Rider — Chart Editor

Visual chart editor for creating rhythm game charts in Godot 4.x.

## Quick Start

1. **Open the Editor**: Open `res://editor/chart_editor.tscn` in Godot and run it (F6)
2. **Load Audio**: Click "Load Audio" and select a WAV/OGG file (waveforms for OGG/MP3 are decoded with `ffmpeg` if installed)
3. **Set BPM**: Enter the song's BPM in the BPM field, or use Tap Tempo
4. **Create Notes**:
   - **P**: tap = short note at the playhead; hold = long note (release ends it, snapped to the grid)
   - `1` / `2` / `3` add short / long / double at the playhead; double-click the lane to add a short note
5. **Edit Notes**: Drag a note to move it, drag the end of a gold tail to resize, right-click or Delete to remove; the Note Inspector edits beat, type and length
6. **Save**: Click "Save" or "Save As" to save the chart as JSON

## Keyboard Shortcuts

| Key | Action |
|-----|--------|
| Space | Play/Pause |
| Esc | Stop |
| P | Tap: short note · Hold: long note |
| 1 | Add short note at playhead |
| 2 | Add long note at playhead |
| 3 | Add double note at playhead |
| Delete | Delete selected note(s) |
| [ / ] | Set clip start / end at the playhead |
| Ctrl+Z | Undo |
| Ctrl+Y | Redo |
| Ctrl+S | Save chart |
| Ctrl+D | Duplicate selected note(s) |
| Ctrl+A | Select all notes |

## Chart Format (JSON)

```json
{
  "version": 1,
  "song": "example_song.ogg",
  "song_path": "res://assets/music/example_song.ogg",
  "song_length_sec": 120.0,
  "song_length_beats": 240.0,
  "bpm": 120.0,
  "time_signature": [4, 4],
  "offset_sec": 0.0,
  "notes": [
    { "id": 4000, "beat": 4.0, "type": "short" },
    { "id": 6000, "beat": 6.0, "type": "long", "duration": 2.0 },
    { "id": 9500, "beat": 9.5, "type": "double", "spacing": 0.5 }
  ]
}
```

## Note Types

- **Short**: Single tap note (beat position only)
- **Long**: Hold note (beat + duration in beats)
- **Double**: Two rapid taps (beat + spacing in beats)

## Waveform Generation

For waveform visualization, run the import script:

1. Place audio files in `res://assets/music/`
2. Open `tools/waveform_import.gd` in Godot script editor
3. Click **Run** (Ctrl+Shift+X)
4. `.waveform.tres` files will be generated alongside audio files

## Preview in Game

1. Save your chart
2. Click **Preview** button (saves to temp file)
3. Run the main game scene (`res://src/main.tscn`)
4. The game will load the preview chart (integration TODO)

## Directory Structure

```
res://
├── editor/
│   ├── chart_editor.tscn         # Main editor scene
│   ├── chart_editor.gd           # Root controller
│   ├── components/               # UI components
│   ├── services/                 # Backend services
│   └── models/                   # Data models
├── charts/                       # User charts (.json)
├── assets/music/                 # Audio files + .waveform.tres
└── tools/
    └── waveform_import.gd        # EditorScript for waveform gen
```

## Architecture

- **ChartEditor** (root): Coordinates all components
- **EditorAudioPlayer**: Audio playback, seeking, speed control
- **ChartData/ChartNote**: Data models with JSON serialization
- **ChartSerializer**: Save/load charts
- **BPMDetector**: Tap tempo + auto-detection framework
- **WaveformAnalyzer**: Offline audio analysis
- **ChartEditorState**: Undo/redo, selection, snap, viewport
- **Timeline**: Custom canvas for waveform, grid, notes, interaction

## Integration with Gameplay

The chart format is designed to work with existing gameplay systems:

- `MusicConductor` provides audio-clock timing
- `RhythmJudge` consumes note data (needs linear mode support for non-repeating charts)
- `RhythmRewards` handles scoring

Charts use **absolute beat positions** (linear, non-repeating) with BPM-independent timing.

### Preview Workflow (Editor Side)

1. Click **Preview** in the toolbar
2. Chart is validated and saved to a temp file
3. Chart path is written to `OS.get_cache_dir()/signal_rider_editor/preview_chart_path.txt`
4. Gameplay scene (`res://src/main.tscn`) is launched
5. Unsaved editor changes are preserved (dirty state maintained)

### Gameplay Side Requirements (to be implemented by gameplay team)

The gameplay scene needs to:

1. Read chart path from `preview_chart_path.txt`
2. Load chart using `ChartSerializer.load_chart()`
3. Load the referenced audio file (`song_path`)
4. Initialize `MusicConductor` with chart BPM and offset
5. Load chart notes into `RhythmJudge` (requires `linear_mode` support — see below)
6. Provide "Return to Editor" to change scene back to `res://editor/chart_editor.tscn`

### RhythmJudge Linear Mode Support

The existing `RhythmJudge` uses a repeating 16-beat pattern (`PATTERN_BEATS = 16.0`) with `_next_occurrence()` wrapping. The editor produces linear charts. To support preview, `RhythmJudge` needs a `linear_mode` flag that:

- Disables pattern wrapping (`_next_occurrence()` returns the note beat as-is)
- Spawns each note exactly once at its absolute beat position
- Treats `song_length_beats` as the chart end

## Customization

- **Snap divisions**: 1/1, 1/2, 1/4, 1/8, 1/16, 1/32, or Free
- **Time signatures**: Configurable per chart
- **Audio offset**: Compensates for lead-in silence
- **Theme**: Dark theme optimized for extended editing sessions

## TODO / Known Issues

- [ ] RhythmJudge linear mode support for non-repeating charts (gameplay side)
- [ ] OGG waveform analysis (currently WAV only — run waveform_import.gd tool)
- [ ] Multi-select and box selection improvements
- [ ] Copy/paste notes
- [ ] Tempo changes / time signature changes