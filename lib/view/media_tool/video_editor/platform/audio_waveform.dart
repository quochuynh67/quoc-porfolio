import 'dart:typed_data';

import 'audio_waveform_stub.dart'
    if (dart.library.js_interop) 'audio_waveform_web.dart' as impl;

abstract class AudioWaveform {
  factory AudioWaveform() => impl.createAudioWaveform();
  Future<List<double>> extract(Uint8List bytes, {int bins = 240});
}
