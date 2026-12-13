extends RefCounted
class_name WaveformAnalyzer

# ---------------------------------------------------------------------------
# Signal Rider — Waveform Analyzer
# ---------------------------------------------------------------------------
# Offline audio analysis for waveform visualization.
# Generates peak amplitude data for efficient timeline rendering.
# Run as an EditorScript or import plugin.
# ---------------------------------------------------------------------------

class_name WaveformData extends Resource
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

# ---------------------------------------------------------------------------
# Analysis Functions
# ---------------------------------------------------------------------------

## Analyze an AudioStreamWAV and generate WaveformData
static func analyze_wav_stream(stream: AudioStreamWAV, window_size_sec: float = 0.1) -> WaveformData:
	if stream == null:
		push_error("Invalid stream")
		return WaveformData.new()
	
	var data = stream.data
	if data.is_empty():
		push_error("Stream has no data")
		return WaveformData.new()
	
	var format = stream.format
	var mix_rate = stream.mix_rate
	var stereo = stream.stereo
	
	# Convert to float samples (-1.0 to 1.0)
	var samples = _decode_wav_data(data, format, stereo)
	if samples.is_empty():
		return WaveformData.new()
	
	# Calculate peaks
	var peaks = _calculate_peaks(samples, mix_rate, window_size_sec, stereo)
	
	var wfd = WaveformData.new()
	wfd.peaks = peaks
	wfd.window_size_sec = window_size_sec
	wfd.duration_sec = stream.get_length()
	wfd.sample_rate = mix_rate
	
	return wfd

## Decode WAV data to float array (mono, interleaved if stereo)
static func _decode_wav_data(data: PackedByteArray, format: int, stereo: bool) -> PackedFloat32Array:
	var samples = PackedFloat32Array()
	var bytes_per_sample = 2  # Assume 16-bit for now
	
	if format == AudioStreamWAV.FORMAT_8_BITS:
		bytes_per_sample = 1
	elif format == AudioStreamWAV.FORMAT_16_BITS:
		bytes_per_sample = 2
	elif format == AudioStreamWAV.FORMAT_24_BITS:
		bytes_per_sample = 3
	elif format == AudioStreamWAV.FORMAT_32_BITS:
		bytes_per_sample = 4
	else:
		push_error("Unsupported WAV format: %d" % format)
		return samples
	
	var channels = 2 if stereo else 1
	var total_samples = data.size() / (bytes_per_sample * channels)
	samples.resize(total_samples)
	
	var idx = 0
	var pos = 0
	
	for i in range(total_samples):
		var sum = 0.0
		for c in range(channels):
			var sample = 0.0
			if format == AudioStreamWAV.FORMAT_8_BITS:
				sample = (data[pos] - 128) / 128.0
				pos += 1
			elif format == AudioStreamWAV.FORMAT_16_BITS:
				sample = data.decode_s16(pos) / 32768.0
				pos += 2
			elif format == AudioStreamWAV.FORMAT_24_BITS:
				# 24-bit is trickier, read 3 bytes
				var b1 = data[pos]
				var b2 = data[pos + 1]
				var b3 = data[pos + 2]
				var val = (b3 << 16) | (b2 << 8) | b1
				if val & 0x800000:
					val |= 0xFF000000
				sample = val / 8388608.0
				pos += 3
			elif format == AudioStreamWAV.FORMAT_32_BITS:
				sample = data.decode_s32(pos) / 2147483648.0
				pos += 4
			sum += sample
		samples[idx] = sum / channels  # Mono mix
		idx += 1
	
	return samples

## Calculate peak amplitudes per time window
static func _calculate_peaks(samples: PackedFloat32Array, sample_rate: int, window_size_sec: float, stereo: bool) -> PackedFloat32Array:
	var samples_per_window = int(window_size_sec * sample_rate)
	if samples_per_window <= 0:
		samples_per_window = 1
	
	var num_windows = (samples.size() + samples_per_window - 1) / samples_per_window
	var peaks = PackedFloat32Array()
	peaks.resize(num_windows)
	
	for w in range(num_windows):
		var start = w * samples_per_window
		var end = min(start + samples_per_window, samples.size())
		
		var max_peak = 0.0
		for i in range(start, end):
			var abs_val = abs(samples[i])
			if abs_val > max_peak:
				max_peak = abs_val
		
		peaks[w] = max_peak
	
	return peaks

## Save WaveformData as a .tres resource
static func save_waveform_data(waveform: WaveformData, file_path: String) -> Error:
	if not file_path.ends_with(".tres"):
		file_path += ".tres"
	
	var dir = file_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		var da = DirAccess.create_for_path(dir)
		if da:
			da.make_dir_recursive_absolute(dir)
	
	return ResourceSaver.save(waveform, file_path)

## Load WaveformData from a .tres resource
static func load_waveform_data(file_path: String) -> WaveformData:
	return ResourceLoader.load(file_path) as WaveformData

# ---------------------------------------------------------------------------
# EditorScript for Batch Processing
# ---------------------------------------------------------------------------
# Run this in the Godot editor Script tab to generate waveforms for all audio files

# @tool
# extends EditorScript
# 
# func _run() -> void:
# 	var analyzer = WaveformAnalyzer.new()
# 	var audio_dir = "res://assets/music/"
# 	var da = DirAccess.open(audio_dir)
# 	if da == null:
# 		print("Audio directory not found")
# 		return
# 	
# 	da.list_dir_begin()
# 	var file = da.get_next()
# 	while file != "":
# 		if not da.current_is_dir() and (file.ends_with(".wav") or file.ends_with(".ogg")):
# 			var path = audio_dir.path_join(file)
# 			var stream = ResourceLoader.load(path)
# 			if stream is AudioStreamWAV:
# 				print("Analyzing: %s" % file)
# 				var waveform = analyzer.analyze_wav_stream(stream)
# 				var out_path = path.get_basename_dir().path_join(path.get_file().get_basename() + ".waveform.tres")
# 				analyzer.save_waveform_data(waveform, out_path)
# 				print("  Saved: %s" % out_path)
# 			elif stream is AudioStreamOGGVorbis:
# 				print("Skipping OGG (not directly analyzable): %s" % file)
# 		file = da.get_next()
# 	da.list_dir_end()
# 	print("Waveform analysis complete")