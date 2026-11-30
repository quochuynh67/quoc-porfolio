import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../application/project_codec.dart';
import '../domain/video_editor_project.dart';
import 'draft_store.dart';

DraftStore createDraftStore() => _IndexedDbDraftStore();

class _IndexedDbDraftStore implements DraftStore {
  static const _database = 'quoc_media_studio';
  static const _store = 'drafts';
  static const _key = 'latest';

  @override
  bool get supported => true;

  Future<web.IDBDatabase> _open() {
    final done = Completer<web.IDBDatabase>();
    final request = web.window.indexedDB.open(_database, 1);
    request.onupgradeneeded = ((web.Event _) {
      final db = request.result as web.IDBDatabase;
      if (!db.objectStoreNames.contains(_store)) db.createObjectStore(_store);
    }).toJS;
    request.onsuccess = ((web.Event _) {
      if (!done.isCompleted) done.complete(request.result as web.IDBDatabase);
    }).toJS;
    request.onerror = ((web.Event _) {
      if (!done.isCompleted) {
        done.completeError(StateError(request.error?.message ?? 'IndexedDB'));
      }
    }).toJS;
    return done.future;
  }

  Future<JSAny?> _request(web.IDBRequest request) {
    final done = Completer<JSAny?>();
    request.onsuccess = ((web.Event _) {
      if (!done.isCompleted) done.complete(request.result);
    }).toJS;
    request.onerror = ((web.Event _) {
      if (!done.isCompleted) {
        done.completeError(StateError(request.error?.message ?? 'IndexedDB'));
      }
    }).toJS;
    return done.future;
  }

  @override
  Future<void> save(VideoEditorProject project) async {
    final db = await _open();
    try {
      final encoded = jsonEncode({
        'savedAt': DateTime.now().toUtc().toIso8601String(),
        'project': encodeProject(project),
      });
      final transaction = db.transaction(_store.toJS, 'readwrite');
      await _request(
          transaction.objectStore(_store).put(encoded.toJS, _key.toJS));
    } finally {
      db.close();
    }
  }

  @override
  Future<StoredDraft?> load() async {
    final db = await _open();
    try {
      final transaction = db.transaction(_store.toJS, 'readonly');
      final result =
          await _request(transaction.objectStore(_store).get(_key.toJS));
      if (result == null) return null;
      final encoded = (result as JSString).toDart;
      final value = Map<String, dynamic>.from(jsonDecode(encoded) as Map);
      final projectSource = value['project'] as String;
      return StoredDraft(
        decodeProject(projectSource),
        DateTime.parse(value['savedAt'] as String).toLocal(),
        utf8.encode(encoded).length,
      );
    } finally {
      db.close();
    }
  }

  @override
  Future<void> clear() async {
    final db = await _open();
    try {
      final transaction = db.transaction(_store.toJS, 'readwrite');
      await _request(transaction.objectStore(_store).delete(_key.toJS));
    } finally {
      db.close();
    }
  }
}
