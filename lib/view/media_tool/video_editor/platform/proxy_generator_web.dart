import 'dart:async';
import 'dart:typed_data';

import 'package:ffmpeg_wasm/ffmpeg_wasm.dart';

import '../../ffmpeg_manager.dart';
import 'proxy_generator.dart';

ProxyGenerator createProxyGenerator() => _WebProxyGenerator();

class _WebProxyGenerator implements ProxyGenerator {
  @override
  bool get supported => true;

  Future<void> _load(FfmpegManager manager) {
    if (manager.isLoaded) return Future.value();
    final done = Completer<void>();
    manager.loadFFmpeg(
      () => done.complete(),
      setLog: true,
      onFailed: done.completeError,
    );
    return done.future;
  }

  @override
  Future<Uint8List> generate(Uint8List source, ProxyProgress onProgress) async {
    final manager = FfmpegManager.instance;
    try {
      manager.ffmpeg?.exit();
    } catch (_) {}
    manager.reset();
    onProgress('Loading FFmpeg…');
    try {
      await _load(manager);
      final ffmpeg = manager.ffmpeg!;
      ffmpeg.writeFile('proxy_input.mp4', source);
      ffmpeg.setLogger((log) {
        if (log.message.contains('time=')) onProgress('Encoding 540p proxy…');
      });
      String? error;
      final ok = await manager.runCommand([
        '-i',
        'proxy_input.mp4',
        '-vf',
        'scale=540:-2',
        '-c:v',
        'libx264',
        '-preset',
        'ultrafast',
        '-crf',
        '30',
        '-pix_fmt',
        'yuv420p',
        '-c:a',
        'aac',
        '-b:a',
        '64k',
        '-movflags',
        '+faststart',
        'proxy.mp4',
      ], onFailed: (message) => error = message);
      if (!ok) throw StateError(error ?? 'FFmpeg proxy generation failed');
      final result = Uint8List.fromList(ffmpeg.readFile('proxy.mp4'));
      if (result.isEmpty) throw StateError('FFmpeg produced an empty proxy');
      return result;
    } finally {
      try {
        manager.ffmpeg?.exit();
      } catch (_) {}
      manager.reset();
    }
  }
}
