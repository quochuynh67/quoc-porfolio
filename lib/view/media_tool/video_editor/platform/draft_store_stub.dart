import '../domain/video_editor_project.dart';
import 'draft_store.dart';

DraftStore createDraftStore() => _UnsupportedDraftStore();

class _UnsupportedDraftStore implements DraftStore {
  @override
  bool get supported => false;
  @override
  Future<void> clear() async {}
  @override
  Future<StoredDraft?> load() async => null;
  @override
  Future<void> save(VideoEditorProject project) async {}
}
