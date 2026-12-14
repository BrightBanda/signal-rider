@tool
extends EditorScript

# ---------------------------------------------------------------------------
# Signal Rider — Waveform Import Script
# ---------------------------------------------------------------------------
# Run this script in the Godot editor (Script → Run) to generate waveform
# data (.tres files) for all audio files in assets/music/.
#
# Usage:
# 1. Place audio files (.wav, .ogg) in res://assets/music/
# 2. Open this script in the Script editor
# 3. Click "Run" (or press Ctrl+Shift+X)
# 4. Waveform .tres files will be created alongside audio files
# ---------------------------------------------------------------------------

const AUDIO_DIR: String = "res://assets/music/"
const WINDOW_SIZE_SEC: float = 0.05  # 50ms windows for good resolution

func _run() -> void:
	print("=== Signal Rider Waveform Generator ===")
	print("Scanning: %s" % AUDIO_DIR)
	
	var da = DirAccess.open(AUDIO_DIR)
	if da == null:
		printerr("Audio directory not found: %s" % AUDIO_DIR)
		return
	
	da.list_dir_begin()
	var file = da.get_next()
	var processed = 0
	var skipped = 0
	
	while file != "":
		if not da.current_is_dir() and (file.ends_with(".wav") or file.ends_with(".ogg")):
			var path = AUDIO_DIR.path_join(file)
			print("\nProcessing: %s" % file)
			
			var stream = ResourceLoader.load(path)
			if stream == null:
				printerr("  Failed to load: %s" % file)
				skipped += 1
				file = da.get_next()
				continue
			
			if stream is AudioStreamWAV:
				var waveform = _analyze_wav(stream)
				if waveform:
					var out_path = path.get_basename_dir().path_join(path.get_file().get_basename() + ".waveform.tres")
					var err = ResourceSaver.save(waveform, out_path)
					if err == OK:
						print("  ✓ Saved: %s (%d peaks, %.2fs)" % [out_path.get_file(), waveform.peaks.size(), waveform.duration_sec])
						processed += 1
					else:
						printerr("  ✗ Save failed: %s" % err)
				else:
					printerr("  ✗ Analysis failed")
					skipped += 1
			elif stream is AudioStreamOGGVorbis:
				print("  ⚠ OGG files not directly analyzable. Convert to WAV or use external tool.")
				skipped += 1
			else:
				printerr("  ✗ Unsupported format: %s" % stream.get_class())
				skipped += 1
		
		file = da.get_next()
	da.list_dir_end()
	
	print("\n=== Done ===")
	print("Processed: %d" % processed)
	print("Skipped: %d" % skipped)
	print("Waveform files ready for editor use.")

func _analyze_wav(stream: AudioStreamWAV) -> WaveformAnalyzer.WaveformData:
	var data = stream.data
	if data.is_empty():
		printerr("  Empty audio data")
		return null
	
	var format = stream.format
	var mix_rate = stream.mix_rate
	var stereo = stream.stereo
	
	# Decode to float samples
	var samples = _decode_wav_data(data, format, stereo)
	if samples.is_empty():
		return null
	
	# Calculate peaks
	var peaks = _calculate_peaks(samples, mix_rate, WINDOW_SIZE_SEC, stereo)
	
	var wfd = WaveformAnalyzer.WaveformData.new()
	wfd.peaks = peaks
	wfd.window_size_sec = WINDOW_SIZE_SEC
	wfd.duration_sec = stream.get_length()
	wfd.sample_rate = mix_rate
	
	return wfd

func _decode_wav_data(data: PackedByteArray, format: int, stereo: bool) -> PackedFloat32Array:
	var samples = PackedFloat32Array()
	var bytes_per_sample = 2
	
	match format:
		AudioStreamWAV.FORMAT_8_BITS:
			bytes_per_sample = 1
		AudioStreamWAV.FORMAT_16_BITS:
			bytes_per_sample = 2
		AudioStreamWAV.FORMAT_24_BITS:
			bytes_per_sample = 3
		AudioStreamWAV.FORMAT_32_BITS:
			bytes_per_sample = 4
		_:
			printerr("  Unsupported WAV format: %d" % format)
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
			match format:
				AudioStreamWAV.FORMAT_8_BITS:
					sample = (data[pos] - 128) / 128.0
					pos += 1
				AudioStreamWAV.FORMAT_16_BITS:
					sample = data.decode_s16(pos) / 32768.0
					pos += 2
				AudioStreamWAV.FORMAT_24_BITS:
					var b1 = data[pos]
					var b2 = data[pos + 1]
					var b3 = data[pos + 2]
					var val = (b3 << 16) | (b2 << 8) | b1
					if val & 0x800000:
						val |= 0xFF000000
					sample = val / 8388608.0
					pos += 3
				AudioStreamWAV.FORMAT_32_BITS:
					sample = data.decode_s32(pos) / 2147483648.0
					pos += 4
			sum += sample
		samples[idx] = sum / channels
		idx += 1
	
	return samples

func _calculate_peaks(samples: PackedFloat32Array, sample_rate: int, window_size_sec: float, stereo: bool) -> PackedFloat32Array:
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