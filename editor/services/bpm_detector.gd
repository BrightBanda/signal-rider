extends RefCounted
class_name BPMDetector

# ---------------------------------------------------------------------------
# Signal Rider — BPM Detector
# ---------------------------------------------------------------------------
# Provides tap tempo and automatic BPM detection from audio.
# ---------------------------------------------------------------------------

signal bpm_detected(bpm: float, confidence: float)
signal tap_received(current_bpm: float)

var _tap_times: Array[int] = []
const MAX_TAPS: int = 8
const TAP_TIMEOUT_MSEC: int = 3000  # Reset tap sequence after 3 seconds

## Record a tap (call on user input)
func tap() -> void:
	var now = Time.get_ticks_msec()
	
	# Remove old taps
	_tap_times = _tap_times.filter(func(t): return now - t < TAP_TIMEOUT_MSEC)
	
	_tap_times.append(now)
	
	if _tap_times.size() > MAX_TAPS:
		_tap_times.remove_at(0)
	
	var bpm = _calculate_tap_bpm()
	if bpm > 0.0:
		tap_received.emit(bpm)

## Get current tap tempo BPM
func get_tap_bpm() -> float:
	return _calculate_tap_bpm()

## Reset tap sequence
func reset_tap() -> void:
	_tap_times.clear()

## Calculate BPM from tap intervals
func _calculate_tap_bpm() -> float:
	if _tap_times.size() < 2:
		return 0.0
	
	var intervals: Array[float] = []
	for i in range(1, _tap_times.size()):
		var interval_ms = _tap_times[i] - _tap_times[i - 1]
		intervals.append(interval_ms / 1000.0)  # Convert to seconds
	
	# Filter unreasonable intervals (too fast or too slow)
	var valid_intervals = intervals.filter(func(ival): return ival >= 0.3 and ival <= 2.0)
	if valid_intervals.is_empty():
		return 0.0
	
	# Use median for robustness
	valid_intervals.sort()
	var median_interval = valid_intervals[valid_intervals.size() / 2]
	
	return 60.0 / median_interval

# ---------------------------------------------------------------------------
# Automatic BPM Detection (Offline Analysis)
# ---------------------------------------------------------------------------
# Note: Real-time detection requires audio analysis. This provides a framework
# for offline analysis using pre-computed onset data.

## Analyze audio file for BPM candidates (offline)
## Returns array of {bpm: float, confidence: float} sorted by confidence
static func analyze_audio_file(file_path: String) -> Array[Dictionary]:
	# This is a placeholder for actual audio analysis.
	# In practice, you would:
	# 1. Load the audio file
	# 2. Run onset detection (e.g., using spectral flux)
	# 3. Find periodicities in onset intervals
	# 4. Return candidate BPMs with confidence scores
	
	push_warning("Automatic BPM detection not yet implemented. Requires offline audio analysis.")
	return []

## Detect BPM from onset timestamps (in seconds)
static func detect_bpm_from_onsets(onsets: Array[float], min_bpm: float = 60.0, max_bpm: float = 200.0) -> Array[Dictionary]:
	if onsets.size() < 4:
		return []
	
	# Calculate all intervals between onsets
	var intervals: Array[float] = []
	for i in range(1, onsets.size()):
		var ival = onsets[i] - onsets[i - 1]
		if ival > 0.0:
			intervals.append(ival)
	
	if intervals.is_empty():
		return []
	
	# Build histogram of intervals
	var candidates: Dictionary = {}
	var bin_size = 0.01  # 10ms bins
	
	for ival in intervals:
		# Look for intervals corresponding to beat, half-beat, 2 beats
		for mult in [0.5, 1.0, 2.0]:
			var beat_ival = ival * mult
			var bpm = 60.0 / beat_ival
			if bpm >= min_bpm and bpm <= max_bpm:
				var bin = int(bpm / bin_size) * bin_size
				candidates[bin] = candidates.get(bin, 0) + 1
	
	# Convert to sorted array
	var results: Array[Dictionary] = []
	for bpm_key in candidates:
		results.append({
			"bpm": bpm_key,
			"confidence": candidates[bpm_key] / float(intervals.size()),
			"count": candidates[bpm_key],
		})
	
	results.sort_custom(func(a, b): return -1 if a.confidence > b.confidence else 1)
	
	# Merge close candidates (within 1 BPM)
	var merged: Array[Dictionary] = []
	for c in results:
		var found = false
		for m in merged:
			if abs(m.bpm - c.bpm) < 1.0:
				# Weighted average
				var total = m.confidence + c.confidence
				m.bpm = (m.bpm * m.confidence + c.bpm * c.confidence) / total
				m.confidence = total
				m.count += c.count
				found = true
				break
		if not found:
			merged.append(c)
	
	return merged

## Normalize BPM to reasonable range (handle half/double time)
static func normalize_bpm(bpm: float, target_min: float = 70.0, target_max: float = 160.0) -> float:
	while bpm < target_min:
		bpm *= 2.0
	while bpm > target_max:
		bpm /= 2.0
	return bpm

## Get common BPM values for a genre (for suggestions)
static func get_common_bpms() -> Array[float]:
	return [60, 70, 80, 90, 100, 110, 120, 128, 130, 140, 150, 160, 170, 180]