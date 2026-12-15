extends Node
class_name BPMDetector

# ---------------------------------------------------------------------------
# Signal Rider — BPM Detector
# ---------------------------------------------------------------------------
# Provides tap tempo and automatic BPM detection from audio onset analysis.
# ---------------------------------------------------------------------------

signal bpm_detected(bpm: float, confidence: float)
signal tap_received(current_bpm: float)
signal tap_sequence_reset

var _tap_times: Array[int] = []
const MAX_TAPS: int = 8
const TAP_TIMEOUT_MSEC: int = 3000  # Reset tap sequence after 3 seconds

## Record a tap (call on user input)
func tap() -> void:
	var now = Time.get_ticks_msec()
	
	# Remove old taps outside the timeout window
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
	tap_sequence_reset.emit()

## Calculate BPM from tap intervals
func _calculate_tap_bpm() -> float:
	if _tap_times.size() < 2:
		return 0.0
	
	var intervals: Array[float] = []
	for i in range(1, _tap_times.size()):
		var interval_ms = _tap_times[i] - _tap_times[i - 1]
		intervals.append(interval_ms / 1000.0)  # Convert to seconds
	
	# Filter unreasonable intervals (too fast < 30 BPM or too slow > 240 BPM)
	var valid_intervals = intervals.filter(func(ival): return ival >= 0.25 and ival <= 2.0)
	if valid_intervals.is_empty():
		return 0.0
	
	# Use median for robustness against outlier taps
	valid_intervals.sort()
	var median_interval = valid_intervals[valid_intervals.size() / 2]
	
	var bpm = 60.0 / median_interval
	return clampf(bpm, 30.0, 240.0)

## Get tap count for UI feedback
func get_tap_count() -> int:
	return _tap_times.size()

# ---------------------------------------------------------------------------
# Automatic BPM Detection (Onset-Based Analysis)
# ---------------------------------------------------------------------------
# Analyzes audio peak data to detect onsets and estimate rhythmic periodicity.
# Works with pre-computed waveform data from WaveformAnalyzer.

## Detect BPM candidates from waveform peak data
## Returns array of {bpm: float, confidence: float} sorted by confidence
func detect_bpm_from_waveform(peaks: PackedFloat32Array, window_size_sec: float, duration_sec: float, min_bpm: float = 60.0, max_bpm: float = 200.0) -> Array[Dictionary]:
	if peaks.is_empty() or window_size_sec <= 0.0:
		return []
	
	# Step 1: Detect onsets (significant increases in amplitude)
	var onsets: Array[float] = []
	var threshold = _calculate_onset_threshold(peaks)
	
	var prev_peak = 0.0
	for i in range(peaks.size()):
		var peak = peaks[i]
		# Onset: significant increase from previous sample
		if peak > threshold and peak > prev_peak * 1.3:
			var time_sec = i * window_size_sec
			onsets.append(time_sec)
		prev_peak = peak
	
	if onsets.size() < 4:
		return []
	
	# Step 2: Calculate all intervals between onsets
	var intervals: Array[float] = []
	for i in range(1, onsets.size()):
		var ival = onsets[i] - onsets[i - 1]
		if ival > 0.0:
			intervals.append(ival)
	
	if intervals.is_empty():
		return []
	
	# Step 3: Build histogram of candidate BPMs
	# For each interval, consider it as beat, half-beat, 2-beats, 4-beats
	var candidates: Dictionary = {}
	var bin_size = 0.5  # 0.5 BPM bins
	
	var multipliers = [0.25, 0.5, 1.0, 2.0, 4.0]  # Account for half/double time
	
	for ival in intervals:
		for mult in multipliers:
			var beat_ival = ival * mult
			if beat_ival <= 0.0:
				continue
			var bpm = 60.0 / beat_ival
			if bpm >= min_bpm and bpm <= max_bpm:
				var bin = int(bpm / bin_size) * bin_size
				candidates[bin] = candidates.get(bin, 0) + 1
	
	# Step 4: Convert to sorted array with confidence scores
	var results: Array[Dictionary] = []
	var total_intervals = intervals.size()
	
	for bpm_key in candidates:
		var count = candidates[bpm_key]
		var confidence = count / total_intervals
		results.append({
			"bpm": bpm_key,
			"confidence": confidence,
			"count": count,
		})
	
	# Sort by confidence descending
	results.sort_custom(func(a, b): return -1 if a.confidence > b.confidence else 1)
	
	# Step 5: Merge close candidates (within 2 BPM)
	var merged: Array[Dictionary] = []
	for c in results:
		var found = false
		for m in merged:
			if abs(m.bpm - c.bpm) < 2.0:
				# Weighted average
				var total_conf = m.confidence + c.confidence
				m.bpm = (m.bpm * m.confidence + c.bpm * c.confidence) / total_conf
				m.confidence = total_conf
				m.count += c.count
				found = true
				break
		if not found:
			merged.append(c)
	
	# Normalize confidence to 0-1 range
	var max_conf = 0.0
	for m in merged:
		if m.confidence > max_conf:
			max_conf = m.confidence
	
	if max_conf > 0.0:
		for m in merged:
			m.confidence = m.confidence / max_conf
	
	return merged

## Calculate adaptive onset threshold from peak data
func _calculate_onset_threshold(peaks: PackedFloat32Array) -> float:
	if peaks.is_empty():
		return 0.0
	
	# Use mean + standard deviation as threshold
	var sum = 0.0
	for p in peaks:
		sum += p
	var mean = sum / peaks.size()
	
	var var_sum = 0.0
	for p in peaks:
		var_sum += pow(p - mean, 2)
	var std_dev = sqrt(var_sum / peaks.size())
	
	# Threshold: mean + 0.5 * std_dev, clamped to reasonable range
	var threshold = mean + 0.5 * std_dev
	return clampf(threshold, 0.1, 0.9)

## Normalize BPM to reasonable range (handle half/double time)
static func normalize_bpm(bpm: float, target_min: float = 70.0, target_max: float = 160.0) -> float:
	if bpm <= 0.0 or target_min <= 0.0 or target_max < target_min:
		return 0.0 if bpm <= 0.0 else bpm
	while bpm < target_min:
		bpm *= 2.0
	while bpm > target_max:
		bpm /= 2.0
	return bpm

## Get common BPM values for suggestions
static func get_common_bpms() -> Array[float]:
	return [60, 70, 80, 90, 100, 110, 120, 128, 130, 140, 150, 160, 170, 180]

## Find the closest common BPM to a given value
static func suggest_common_bpm(bpm: float) -> float:
	var common = get_common_bpms()
	var closest = common[0]
	var min_diff = abs(bpm - closest)
	
	for c in common:
		var diff = abs(bpm - c)
		if diff < min_diff:
			min_diff = diff
			closest = c
	
	return closest