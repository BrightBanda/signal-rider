extends Resource
class_name WaveformData

# ---------------------------------------------------------------------------
# Signal Rider — Waveform Data Resource
# ---------------------------------------------------------------------------
# Stores pre-computed peak amplitude data for waveform visualization.
# Generated offline by WaveformAnalyzer.
# ---------------------------------------------------------------------------

## Peak amplitudes per time window (normalized 0.0-1.0)
@export var peaks: PackedFloat32Array
## Window size in seconds per peak sample
@export var window_size_sec: float = 0.1
## Total duration in seconds
@export var duration_sec: float = 0.0
## Sample rate of source audio
@export var sample_rate: int = 44100

func _init() -> void:
	peaks = PackedFloat32Array()

## Get peak at a specific time (interpolated)
func get_peak_at_time(time_sec: float) -> float:
	if peaks.is_empty() or window_size_sec <= 0.0:
		return 0.0
	
	var index = time_sec / window_size_sec
	var i = int(floor(index))
	var frac = index - i
	
	if i >= peaks.size() - 1:
		return peaks[peaks.size() - 1]
	if i < 0:
		return peaks[0]
	
	return lerp(peaks[i], peaks[i + 1], frac)

## Get peaks in a time range (for rendering)
func get_peaks_in_range(start_sec: float, end_sec: float) -> Array[float]:
	if peaks.is_empty() or window_size_sec <= 0.0:
		return []
	
	var start_idx = max(0, int(floor(start_sec / window_size_sec)))
	var end_idx = min(peaks.size() - 1, int(ceil(end_sec / window_size_sec)))
	
	var result: Array[float] = []
	for i in range(start_idx, end_idx + 1):
		result.append(peaks[i])
	return result