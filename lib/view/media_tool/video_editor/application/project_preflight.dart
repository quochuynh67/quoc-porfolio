import '../domain/video_editor_project.dart';
import 'export_plan.dart';

enum PreflightSeverity { info, warning, danger }

class PreflightIssue {
  const PreflightIssue(this.severity, this.title, this.detail);
  final PreflightSeverity severity;
  final String title;
  final String detail;
}

class ProjectPreflight {
  const ProjectPreflight({
    required this.inputBytes,
    required this.renderFrames,
    required this.estimatedWorkingBytes,
    required this.issues,
    required this.recommendedShortSide,
  });

  final int inputBytes;
  final int renderFrames;
  final int estimatedWorkingBytes;
  final List<PreflightIssue> issues;
  final int recommendedShortSide;

  bool get risky => issues.any((i) => i.severity == PreflightSeverity.danger);
}

ProjectPreflight inspectProject(VideoEditorProject project, int shortSide) {
  var inputBytes = 0;
  var renderFrames = 0;
  var animatedLayers = 0;

  for (final clip in project.clips) {
    inputBytes += clip.bytes.length;
    if (clip.fx?.video != null) {
      inputBytes += clip.fx!.video!.length;
    }
    if (clip.fx?.sprite?.bytes != null) {
      inputBytes += clip.fx!.sprite!.bytes!.length;
    }
  }
  for (final track in project.audioTracks) {
    inputBytes += track.bytes.length;
  }
  for (final overlay in project.overlays) {
    if (overlay.video != null) {
      inputBytes += overlay.video!.length;
    }
    if (overlay.sprite?.bytes != null) {
      inputBytes += overlay.sprite!.bytes!.length;
    }
    final animated = overlay.type == EditorOverlayType.video ||
        overlay.type == EditorOverlayType.sprite ||
        overlay.type == EditorOverlayType.particles ||
        overlay.enter != OverlayEnter.none ||
        overlay.exit != OverlayExit.none ||
        overlay.loop != OverlayLoop.none;
    if (animated) {
      animatedLayers++;
      renderFrames += (overlay.duration.inMilliseconds * 20 / 1000).ceil();
    } else {
      renderFrames++;
    }
  }
  for (var i = 1; i < project.clips.length; i++) {
    final clip = project.clips[i];
    if (clip.transition == EditorTransition.none) continue;
    final window = transitionWindowFor(project.clips, i);
    renderFrames += (window.inMilliseconds * 20 / 1000).ceil() + 1;
  }

  final (width, height) = exportSize(project.aspectRatio, shortSide);
  // Captured frames are PNG-compressed, but rasterization briefly holds RGBA
  // surfaces and FFmpeg keeps its own buffers. 1.35 is a conservative browser
  // overhead factor, not an output-size prediction.
  final frameBytes = width * height * 4;
  final workingBytes = inputBytes + (renderFrames * frameBytes * 1.35).round();
  final issues = <PreflightIssue>[];

  if (project.duration > const Duration(minutes: 10)) {
    issues.add(const PreflightIssue(
      PreflightSeverity.danger,
      'Long browser export',
      'Projects over 10 minutes can exceed WebAssembly memory. Split the '
          'timeline or export at 480p/720p.',
    ));
  }
  if (inputBytes > 700 * 1024 * 1024) {
    issues.add(const PreflightIssue(
      PreflightSeverity.danger,
      'Large source media',
      'More than 700 MB is loaded in this tab. Proxy media is recommended.',
    ));
  } else if (inputBytes > 250 * 1024 * 1024) {
    issues.add(const PreflightIssue(
      PreflightSeverity.warning,
      'Heavy source media',
      'Keep other tabs closed and use 720p unless Full HD is required.',
    ));
  }
  if (workingBytes > 1400 * 1024 * 1024) {
    issues.add(const PreflightIssue(
      PreflightSeverity.danger,
      'Memory pressure is very high',
      'Animated layers are rasterized before encoding. Lower output quality '
          'or shorten animated overlays.',
    ));
  } else if (workingBytes > 650 * 1024 * 1024) {
    issues.add(const PreflightIssue(
      PreflightSeverity.warning,
      'Memory pressure is elevated',
      'The export should work on a modern laptop, but 720p is safer.',
    ));
  }
  if (animatedLayers > 8) {
    issues.add(PreflightIssue(
      PreflightSeverity.warning,
      '$animatedLayers animated layers',
      'Consider baking or shortening effects that overlap on the timeline.',
    ));
  }
  if (project.clips.skip(1).where((c) => c.transition.isShader).length > 6 &&
      shortSide >= 1080) {
    issues.add(const PreflightIssue(
      PreflightSeverity.warning,
      'Many Full HD shader transitions',
      'GPU frame capture will be slow. Test a 480p draft first.',
    ));
  }
  if (issues.isEmpty) {
    issues.add(const PreflightIssue(
      PreflightSeverity.info,
      'Ready for local export',
      'This project is within the recommended browser workload.',
    ));
  }

  final recommended =
      inputBytes > 700 * 1024 * 1024 || workingBytes > 1400 * 1024 * 1024
          ? 480
          : inputBytes > 250 * 1024 * 1024 || workingBytes > 650 * 1024 * 1024
              ? 720
              : 1080;
  return ProjectPreflight(
    inputBytes: inputBytes,
    renderFrames: renderFrames,
    estimatedWorkingBytes: workingBytes,
    issues: issues,
    recommendedShortSide: recommended,
  );
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}
