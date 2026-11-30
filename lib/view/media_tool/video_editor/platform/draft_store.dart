import '../domain/video_editor_project.dart';
import 'draft_store_stub.dart'
    if (dart.library.js_interop) 'draft_store_web.dart' as impl;

class StoredDraft {
  const StoredDraft(this.project, this.savedAt, this.bytes);
  final VideoEditorProject project;
  final DateTime savedAt;
  final int bytes;
}

abstract class DraftStore {
  factory DraftStore() => impl.createDraftStore();
  bool get supported;
  Future<StoredDraft?> load();
  Future<void> save(VideoEditorProject project);
  Future<void> clear();
}
