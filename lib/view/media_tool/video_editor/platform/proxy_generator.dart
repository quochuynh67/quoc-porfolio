import 'dart:typed_data';

import 'proxy_generator_stub.dart'
    if (dart.library.js_interop) 'proxy_generator_web.dart' as impl;

typedef ProxyProgress = void Function(String label);

abstract class ProxyGenerator {
  factory ProxyGenerator() => impl.createProxyGenerator();
  bool get supported;
  Future<Uint8List> generate(Uint8List source, ProxyProgress onProgress);
}
