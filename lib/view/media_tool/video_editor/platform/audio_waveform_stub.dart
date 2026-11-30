import 'dart:typed_data';

import 'audio_waveform.dart';

AudioWaveform createAudioWaveform() => _StubAudioWaveform();

class _StubAudioWaveform implements AudioWaveform {
  @override
  Future<List<double>> extract(Uint8List bytes, {int bins = 240}) async =>
      const [];
}
