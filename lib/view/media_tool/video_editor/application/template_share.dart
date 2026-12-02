import 'dart:convert';

import '../domain/editor_template.dart';

const templateQueryKey = 'mediaTemplate';

String templateShareUrl(EditorTemplate template, {Uri? base}) {
  final root = base ?? Uri.base;
  final payload =
      base64Url.encode(utf8.encode(template.encode())).replaceAll('=', '');
  return root.replace(queryParameters: {
    ...root.queryParameters,
    templateQueryKey: payload,
  }).toString();
}

EditorTemplate? templateFromShareUri(Uri uri) {
  final payload = uri.queryParameters[templateQueryKey];
  if (payload == null || payload.isEmpty) return null;
  try {
    final padded = payload.padRight((payload.length + 3) ~/ 4 * 4, '=');
    return EditorTemplate.tryDecode(utf8.decode(base64Url.decode(padded)));
  } catch (_) {
    return null;
  }
}
