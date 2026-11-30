import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'audio_waveform.dart';

AudioWaveform createAudioWaveform() => _WebAudioWaveform();

class _WebAudioWaveform implements AudioWaveform {
  @override
  Future<List<double>> extract(Uint8List bytes, {int bins = 240}) async {
    if (bytes.isEmpty || bins <= 0) return const [];
    final context = web.AudioContext();
    try {
      final buffer = await context.decodeAudioData(bytes.buffer.toJS).toDart;
      if (buffer.numberOfChannels == 0 || buffer.length == 0) return const [];
      final samples = buffer.getChannelData(0).toDart;
      final result = List<double>.filled(bins, 0);
      final stride = (samples.length / bins).ceil().clamp(1, samples.length);
      for (var bin = 0; bin < bins; bin++) {
        final start = bin * stride;
        if (start >= samples.length) break;
        final end = (start + stride).clamp(0, samples.length);
        var peak = 0.0;
        // Sample at most 256 points per bin so long tracks stay responsive.
        final step = ((end - start) / 256).ceil().clamp(1, end - start);
        for (var i = start; i < end; i += step) {
          final value = samples[i].abs();
          if (value > peak) peak = value;
        }
        result[bin] = peak.clamp(0.02, 1.0);
      }
      return result;
    } finally {
      await context.close().toDart;
    }
  }
}
