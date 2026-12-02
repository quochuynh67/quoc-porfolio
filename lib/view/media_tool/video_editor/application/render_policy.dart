import 'project_preflight.dart';

enum RenderEngine { localWasm, remoteWorker }

class RenderRoute {
  const RenderRoute({
    required this.engine,
    required this.label,
    required this.reason,
    required this.available,
  });

  final RenderEngine engine;
  final String label;
  final String reason;
  final bool available;
}

/// Central routing policy between the private browser renderer and an optional
/// resumable backend. The endpoint is deliberately build-time configuration,
/// never a secret embedded in source code.
class RenderPolicy {
  const RenderPolicy(
      {this.remoteEndpoint = const String.fromEnvironment(
        'MEDIA_RENDER_ENDPOINT',
      )});

  final String remoteEndpoint;

  List<RenderRoute> routes(ProjectPreflight preflight) => [
        RenderRoute(
          engine: RenderEngine.localWasm,
          label: 'Local FFmpeg · private',
          reason: preflight.risky
              ? 'Available, but this project may exceed browser memory.'
              : 'Recommended. Media stays inside this browser tab.',
          available: true,
        ),
        RenderRoute(
          engine: RenderEngine.remoteWorker,
          label: 'Render worker · long jobs',
          reason: remoteEndpoint.isEmpty
              ? 'Architecture ready; set MEDIA_RENDER_ENDPOINT to connect a worker.'
              : 'Configured for resumable 1080p/4K jobs with explicit consent.',
          available: remoteEndpoint.isNotEmpty,
        ),
      ];
}
