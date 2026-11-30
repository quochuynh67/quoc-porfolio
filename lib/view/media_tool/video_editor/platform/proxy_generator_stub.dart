import 'dart:typed_data';

import 'proxy_generator.dart';

ProxyGenerator createProxyGenerator() => _UnsupportedProxyGenerator();

class _UnsupportedProxyGenerator implements ProxyGenerator {
  @override
  bool get supported => false;
  @override
  Future<Uint8List> generate(
          Uint8List source, ProxyProgress onProgress) async =>
      throw UnsupportedError('Proxy generation is available on web.');
}
