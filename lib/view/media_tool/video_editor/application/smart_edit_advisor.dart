import '../domain/video_editor_project.dart';

enum EditSuggestionKind { pacing, transition, audio, captions, performance }

class EditSuggestion {
  const EditSuggestion({
    required this.kind,
    required this.title,
    required this.detail,
    required this.action,
  });

  final EditSuggestionKind kind;
  final String title;
  final String detail;
  final String action;
}

class SmartEditReport {
  const SmartEditReport({required this.score, required this.suggestions});

  final int score;
  final List<EditSuggestion> suggestions;
}

/// Fast, private editing advice derived locally from timeline metadata.
///
/// This intentionally makes no claim that media content was understood. It is
/// useful before a future transcript/vision service is connected because the
/// recommendations are deterministic, instant and never upload user media.
class SmartEditAdvisor {
  const SmartEditAdvisor();

  SmartEditReport inspect(VideoEditorProject project) {
    final suggestions = <EditSuggestion>[];
    if (project.clips.isEmpty) {
      return const SmartEditReport(score: 0, suggestions: []);
    }

    final long = project.clips.where((c) => c.duration.inSeconds > 6).length;
    if (long > 0) {
      suggestions.add(EditSuggestion(
        kind: EditSuggestionKind.pacing,
        title: '$long long shot${long == 1 ? '' : 's'}',
        detail: 'Shots over 6 seconds can feel slow in a short-form edit.',
        action: 'Split near a sentence, gesture or beat.',
      ));
    }

    final hardCuts = project.clips.skip(1).where((c) =>
        c.transition == EditorTransition.none ||
        c.transitionDuration == Duration.zero);
    if (hardCuts.isNotEmpty) {
      suggestions.add(EditSuggestion(
        kind: EditSuggestionKind.transition,
        title: '${hardCuts.length} hard cut${hardCuts.length == 1 ? '' : 's'}',
        detail:
            'A short dissolve or directional push can clarify scene changes.',
        action: 'Apply the balanced transition recipe.',
      ));
    }

    if (project.audioTracks.isNotEmpty &&
        project.audioTracks.every((track) => !track.autoDuck)) {
      suggestions.add(const EditSuggestion(
        kind: EditSuggestionKind.audio,
        title: 'Music may cover speech',
        detail: 'Background tracks are mixed at a fixed level.',
        action: 'Enable automatic ducking and short fades.',
      ));
    }

    final captions = project.overlays
        .where((overlay) => overlay.type == EditorOverlayType.text)
        .length;
    if (captions == 0) {
      suggestions.add(const EditSuggestion(
        kind: EditSuggestionKind.captions,
        title: 'No captions detected',
        detail: 'Captions improve silent viewing and accessibility.',
        action: 'Import an SRT or VTT file from the Text tool.',
      ));
    }

    final missingProxy = project.clips
        .where((clip) =>
            clip.type == EditorAssetType.video && clip.proxyBytes == null)
        .length;
    if (missingProxy > 0) {
      suggestions.add(EditSuggestion(
        kind: EditSuggestionKind.performance,
        title:
            '$missingProxy video${missingProxy == 1 ? '' : 's'} without proxy',
        detail: 'Large originals can make realtime playback drop frames.',
        action: 'Select each video and generate a 540p proxy.',
      ));
    }

    return SmartEditReport(
      score: (100 - suggestions.length * 12).clamp(20, 100),
      suggestions: suggestions,
    );
  }
}
