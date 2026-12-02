import 'package:flutter_portfolio/view/media_tool/video_editor/application/project_preflight.dart';
import 'package:flutter_portfolio/view/media_tool/video_editor/application/render_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const report = ProjectPreflight(
    inputBytes: 1,
    renderFrames: 1,
    estimatedWorkingBytes: 1,
    issues: [],
    recommendedShortSide: 1080,
  );

  test('local renderer remains private default', () {
    final routes = const RenderPolicy().routes(report);
    expect(routes.first.engine, RenderEngine.localWasm);
    expect(routes.first.available, isTrue);
    expect(routes.last.available, isFalse);
  });

  test('remote worker is opt-in build configuration', () {
    final routes = const RenderPolicy(remoteEndpoint: 'https://render.test')
        .routes(report);
    expect(routes.last.engine, RenderEngine.remoteWorker);
    expect(routes.last.available, isTrue);
  });
}
