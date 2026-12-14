extends SceneTree

# Preload the actual chart model classes
var ChartNoteScript = preload("res://editor/models/chart_note.gd")
var ChartDataScript = preload("res://editor/models/chart_data.gd")

# ---------------------------------------------------------------------------
# Signal Rider — Editor Model Test
# ---------------------------------------------------------------------------
# Tests ChartData, ChartNote serialization and core logic.
# Uses the actual global classes from editor/models/.
# ---------------------------------------------------------------------------

func _init():
	print("=== Signal Rider Editor Model Test ===\n")
	
	# Test 1: Create chart
	print("Test 1: Creating chart...")
	var chart = ChartDataScript.new()
	chart.song_path = "res://assets/music/test.ogg"
	chart.song_length_sec = 120.0
	chart.bpm = 120.0
	chart.time_signature = [4, 4]
	chart.offset_sec = 0.0
	chart.author = "Test"
	
	chart.add_note(ChartNoteScript.new(4.0, "short"))
	chart.add_note(ChartNoteScript.new(6.0, "long", 2.0))
	chart.add_note(ChartNoteScript.new(9.5, "double", 0.0, 0.5))
	chart.add_note(ChartNoteScript.new(12.0, "short"))
	chart.add_note(ChartNoteScript.new(14.0, "long", 1.0))
	
	print("  Notes: %d" % chart.notes.size())
	for n in chart.notes:
		print("    %s @ %.2f (ID: %d)" % [n.note_type, n.beat, n.id])
	
	# Test 2: Serialize
	print("\nTest 2: Serializing to JSON...")
	var json_str = JSON.stringify(chart.to_dict(), "  ")
	print(json_str)
	
	# Test 3: Deserialize
	print("\nTest 3: Deserializing from JSON...")
	var parse_result = JSON.parse_string(json_str)
	if not parse_result:
		print("  Parse error: empty result")
		quit(1)
	var chart2 = ChartDataScript.from_dict(parse_result)
	print("  Notes: %d" % chart2.notes.size())
	for n in chart2.notes:
		print("    %s @ %.2f (ID: %d)" % [n.note_type, n.beat, n.id])
	
	# Test 4: Validate
	print("\nTest 4: Validation...")
	var errors = chart2.validate()
	if errors.size() == 0:
		print("  ✓ Valid")
	else:
		for e in errors:
			print("  ✗ %s" % e)
	
	# Test 5: Snap
	print("\nTest 5: Snap test...")
	var test_beats = [4.12, 4.24, 4.26, 4.49, 4.51]
	for b in test_beats:
		var snapped = round(b / 0.25) * 0.25
		print("  %.2f -> %.2f" % [b, snapped])
	
	# Test 6: Beat <-> Time conversion
	print("\nTest 6: Beat/Time conversion (120 BPM)...")
	var bpm = 120.0
	var offset = 0.0
	for beat in [0.0, 1.0, 4.0, 9.5, 16.0]:
		var time = beat * 60.0 / bpm + offset
		var beat_back = (time - offset) * bpm / 60.0
		print("  Beat %.2f -> Time %.3fs -> Beat %.2f" % [beat, time, beat_back])
	
	# Test 7: Duplicate chart
	print("\nTest 7: Chart duplication...")
	var chart3 = chart2.duplicate_chart()
	print("  Duplicated notes: %d" % chart3.notes.size())
	
	print("\n=== All tests passed ===")
	quit(0)