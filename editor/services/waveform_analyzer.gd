extends Node
class_name WaveformAnalyzer

# ---------------------------------------------------------------------------
# Signal Rider — Waveform Analyzer
# ---------------------------------------------------------------------------
# Offline audio analysis for waveform visualization.
# Generates peak amplitude data for efficient timeline rendering.
# Run as an EditorScript or import plugin.
# ---------------------------------------------------------------------------

const WaveformDataScript = preload("res://editor/models/waveform_data.gd")

## Analyze an AudioStreamWAV and generate WaveformData
static func analyze_wav_stream(stream: AudioStreamWAV, window_size_sec: float = 0.1) -> WaveformData:
	if stream == null:
		push_error("Invalid stream")
		return WaveformDataScript.new()
	
	var data = stream.data
	if data.is_empty():
		push_error("Stream has no data")
		return WaveformDataScript.new()
	
	var format = stream.format
	var mix_rate = stream.mix_rate
	var stereo = stream.stereo
	
	# Convert to float samples (-1.0 to 1.0)
	var samples = _decode_wav_data(data, format, stereo)
	if samples.is_empty():
		return WaveformDataScript.new()
	
	# Calculate peaks
	var peaks = _calculate_peaks(samples, mix_rate, window_size_sec, stereo)
	
	var wfd = WaveformDataScript.new()
	wfd.peaks = peaks
	wfd.window_size_sec = window_size_sec
	wfd.duration_sec = stream.get_length()
	wfd.sample_rate = mix_rate
	
	return wfd

## Decode WAV data to float array (mono, interleaved if stereo)
static func _decode_wav_data(data: PackedByteArray, format: int, stereo: bool) -> PackedFloat32Array:
	var samples = PackedFloat32Array()
	var bytes_per_sample = 2
	
	if format == AudioStreamWAV.FORMAT_8_BITS:
		bytes_per_sample = 1
	elif format == AudioStreamWAV.FORMAT_16_BITS:
		bytes_per_sample = 2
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
			sum += sample
		samples[idx] = sum / channels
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

## Decode any audio file (OGG/MP3/WAV) through the `ffmpeg` binary and build
## peak data. Returns null when ffmpeg is unavailable or fails.
static func analyze_with_ffmpeg(res_path: String, window_size_sec: float = 0.05) -> WaveformData:
	var abs_path := ProjectSettings.globalize_path(res_path)
	var rate := 8000
	var tmp := OS.get_cache_dir().path_join("signal_rider_wave_%d.raw" % Time.get_ticks_usec())
	var output: Array = []
	var code := OS.execute("ffmpeg", ["-v", "error", "-y", "-i", abs_path, "-ac", "1", "-ar", str(rate), "-f", "s16le", tmp], output)
	if code != 0 or not FileAccess.file_exists(tmp):
		return null
	var file := FileAccess.open(tmp, FileAccess.READ)
	if file == null:
		return null
	var bytes := file.get_buffer(file.get_length())
	file.close()
	DirAccess.remove_absolute(tmp)

	var sample_count := bytes.size() / 2
	var window := maxi(1, int(rate * window_size_sec))
	var window_count := int(ceil(float(sample_count) / window))
	if window_count <= 0:
		return null
	var peaks := PackedFloat32Array()
	peaks.resize(window_count)
	var global_max := 0.0
	for w in window_count:
		var peak := 0
		var start := w * window
		var end := mini(start + window, sample_count)
		for i in range(start, end):
			var v := absi(bytes.decode_s16(i * 2))
			if v > peak:
				peak = v
		peaks[w] = peak / 32768.0
		global_max = maxf(global_max, peaks[w])
	if global_max > 0.0:
		for w in window_count:
			peaks[w] = pow(peaks[w] / global_max, 0.75)
	var data := WaveformDataScript.new()
	data.peaks = peaks
	data.window_size_sec = window_size_sec
	data.duration_sec = float(sample_count) / rate
	data.sample_rate = rate
	return data

## Save WaveformData as a .tres resource
static func save_waveform_data(waveform: WaveformData, file_path: String) -> Error:
	if waveform == null:
		push_error("Cannot save null waveform data")
		return ERR_INVALID_PARAMETER
	if file_path.is_empty():
		return ERR_INVALID_PARAMETER
	if not file_path.ends_with(".tres"):
		file_path += ".tres"
	
	var dir = file_path.get_base_dir()
	DirAccess.make_dir_recursive_absolute(dir)
	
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