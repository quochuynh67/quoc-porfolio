class AudioRange {
  const AudioRange(this.start, this.end);
  final Duration start;
  final Duration end;
}

class AudioInsights {
  const AudioInsights({required this.beats, required this.silences});
  final List<Duration> beats;
  final List<AudioRange> silences;
}

/// Lightweight onset and silence detection over normalized waveform bins.
/// Decoding happens in Web Audio; this pure step is deterministic/testable.
AudioInsights analyzeWaveform(List<double> peaks, Duration duration) {
  if (peaks.length < 3 || duration <= Duration.zero) {
    return const AudioInsights(beats: [], silences: []);
  }
  final beatIndices = <int>[];
  var lastBeat = -99;
  for (var i = 1; i < peaks.length - 1; i++) {
    final local = (peaks[i - 1] + peaks[i + 1]) / 2;
    final onset = peaks[i] - local;
    if (peaks[i] > .34 && onset > .11 && i - lastBeat >= 3) {
      beatIndices.add(i);
      lastBeat = i;
    }
  }

  final silenceRanges = <AudioRange>[];
  int? start;
  for (var i = 0; i <= peaks.length; i++) {
    final silent = i < peaks.length && peaks[i] < .075;
    if (silent && start == null) start = i;
    if (!silent && start != null) {
      if (i - start >= 4) {
        silenceRanges.add(AudioRange(
          _at(start, peaks.length, duration),
          _at(i, peaks.length, duration),
        ));
      }
      start = null;
    }
  }

  return AudioInsights(
    beats: [for (final i in beatIndices) _at(i, peaks.length, duration)],
    silences: silenceRanges,
  );
}

Duration _at(int index, int bins, Duration duration) => Duration(
      microseconds: (duration.inMicroseconds * index / bins).round(),
    );
