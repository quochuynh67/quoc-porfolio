import 'package:flutter_portfolio/view/media_tool/video_editor/application/template_share.dart';
import 'package:flutter_portfolio/view/media_tool/video_editor/domain/editor_template.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('share links contain config but round trip without media', () {
    const template = EditorTemplate(
      id: 'demo',
      name: 'Demo',
      kind: EditorTemplateKind.project,
      data: {'aspect': 1.0, 'clips': []},
    );
    final url = templateShareUrl(
      template,
      base: Uri.parse('https://portfolio.test/media'),
    );
    final decoded = templateFromShareUri(Uri.parse(url));
    expect(decoded?.name, 'Demo');
    expect(decoded?.data['aspect'], 1.0);
    expect(url, isNot(contains('bytes')));
  });
}
