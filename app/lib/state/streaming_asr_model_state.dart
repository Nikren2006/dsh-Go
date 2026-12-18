import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../voice/native_trial.dart';
import '../voice/streaming_asr_catalog.dart';
import '../voice/streaming_asr_download.dart';
import '../voice/streaming_asr_import.dart';
import '../voice/streaming_asr_model.dart';
import 'streaming_asr_state.dart';
import 'streaming_pcm_state.dart';

enum StreamingAsrModelStatus { checking, absent, downloading, verifying, ready, cancelling, deleting, failed }

class StreamingAsrModelState {
  const StreamingAsrModelState({
    this.status = StreamingAsrModelStatus.checking,
    this.doneBytes = 0,
    this.totalBytes = streamingAsrDefaultBytes,
    this.model,
    this.error,
    this.blocked = false,
  });

  final StreamingAsrModelStatus status;

  /// Ready, but it once crashed the app on this phone: live words stay off.
  final bool blocked;
  final int doneBytes;
  final int totalBytes;
  final StreamingAsrModel? model;
  final Object? error;
  double get fraction => totalBytes == 0 ? 0 : (doneBytes / totalBytes).clamp(0, 1);
  bool get busy => switch (status) {
    StreamingAsrModelStatus.absent || StreamingAsrModelStatus.ready || StreamingAsrModelStatus.failed => false,
    _ => true,
  };
}

/// One row of the model picker: a catalog model or one imported from files.
class StreamingAsrModelEntry {
  const StreamingAsrModelEntry({
    required this.id,
    required this.name,
    required this.languages,
    required this.kind,
    required this.totalBytes,
    required this.state,
    this.isCustom = false,
  });

  final String id;
  final String name;
  final String languages;
  final AsrModelKind kind;
  final int totalBytes;
  final bool isCustom;
  final StreamingAsrModelState state;
}

class StreamingAsrModelsState {
  const StreamingAsrModelsState({required this.selectedId, required this.entries});

  final String selectedId;
  final List<StreamingAsrModelEntry> entries;

  StreamingAsrModelEntry? get selected {
    for (final entry in entries) {
      if (entry.id == selectedId) return entry;
    }
    return null;
  }
}

/// What an imported model was, as it is kept between runs.
class _CustomModel {
  const _CustomModel({required this.id, required this.name, required this.kind, required this.files});

  factory _CustomModel.fromImported(ImportedAsrModel imported) =>
      _CustomModel(id: imported.id, name: imported.name, kind: imported.kind, files: imported.files);

  final String id;
  final String name;
  final AsrModelKind kind;
  final List<StreamingAsrFile> files;

  int get bytes => files.fold(0, (sum, file) => sum + file.bytes);

  /// Its files are already on disk: no hosts to fetch from.
  StreamingAsrModelManifest manifest() =>
      StreamingAsrModelManifest(hosts: const [], repository: '', revision: '', kind: kind, files: files);

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'kind': kind.name,
    'files': [
      for (final file in files) {'role': file.role, 'name': file.name, 'bytes': file.bytes, 'sha256': file.sha256},
    ],
  };

  static _CustomModel fromJson(Map<String, dynamic> json) => _CustomModel(
    id: json['id'] as String,
    name: json['name'] as String,
    kind: AsrModelKind.values.firstWhere((kind) => kind.name == json['kind']),
    files: [
      for (final file in json['files'] as List)
        StreamingAsrFile(
          file['name'] as String,
          file['bytes'] as int,
          file['sha256'] as String,
          role: file['role'] as String,
        ),
    ],
  );
}

/// The picker's controller: one download state per entry, the chosen entry,
/// and the models imported from files. Stores live under the app's support
/// directory; the default model keeps its historic folder, so what was
/// downloaded before the catalog stays put.
class StreamingAsrModelController extends Notifier<StreamingAsrModelsState> {
  static const selectionKey = 'streaming_asr_model_id';
  static const customKey = 'streaming_asr_custom_models';

  final _stores = <String, StreamingAsrModelStore>{};
  final _generations = <String, int>{};
  Future<void>? _loaded;
  List<_CustomModel> _custom = const [];
  Directory? _speechDirectory;

  @override
  StreamingAsrModelsState build() {
    _loaded = _load();
    return _checking();
  }

  /// Resolves when the stored selection and imports are on screen.
  Future<void> get loaded => _loaded ??= Future.value();

  static StreamingAsrModelsState _checking() => StreamingAsrModelsState(
    selectedId: streamingAsrDefaultEntryId,
    entries: [
      for (final entry in streamingAsrCatalog)
        StreamingAsrModelEntry(
          id: entry.id,
          name: entry.name,
          languages: entry.languages,
          kind: entry.kind,
          totalBytes: entry.bytes,
          state: const StreamingAsrModelState(),
        ),
    ],
  );

  Future<void> _load() async {
    final support = await getApplicationSupportDirectory();
    _speechDirectory = Directory('${support.path}/speech');
    String? stored;
    var custom = const <_CustomModel>[];
    try {
      final prefs = await SharedPreferences.getInstance();
      stored = prefs.getString(selectionKey);
      custom = _readCustom(prefs);
    } catch (_) {
      // Unreadable preferences: the default model, no imports, for this run.
    }
    if (!ref.mounted) return;
    _custom = custom;
    final ids = _knownIds();
    state = StreamingAsrModelsState(
      selectedId: ids.contains(stored) ? stored! : streamingAsrDefaultEntryId,
      entries: [
        for (final entry in streamingAsrCatalog)
          StreamingAsrModelEntry(
            id: entry.id,
            name: entry.name,
            languages: entry.languages,
            kind: entry.kind,
            totalBytes: entry.bytes,
            state: const StreamingAsrModelState(),
          ),
        for (final model in _custom)
          StreamingAsrModelEntry(
            id: model.id,
            name: model.name,
            languages: _kindNames[model.kind]!,
            kind: model.kind,
            totalBytes: model.bytes,
            isCustom: true,
            state: const StreamingAsrModelState(),
          ),
      ],
    );
    // Every entry is looked at before [loaded] resolves: the picker and live
    // words read what is on disk, not what was last seen.
    await Future.wait([for (final id in ids) _refresh(id)]);
  }

  List<String> _knownIds() => [for (final entry in streamingAsrCatalog) entry.id, for (final model in _custom) model.id];

  bool _isCustomId(String id) => _custom.any((model) => model.id == id);

  List<_CustomModel> _readCustom(SharedPreferences prefs) {
    final stored = prefs.getString(customKey);
    if (stored == null) return const [];
    try {
      return [
        for (final json in jsonDecode(stored) as List) _CustomModel.fromJson(json as Map<String, dynamic>),
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<void> _persistCustom() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(customKey, jsonEncode([for (final model in _custom) model.toJson()]));
  }

  Future<void> _saveSelection(String id) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(selectionKey, id);
  }

  /// The store of one entry; the default model keeps its historic folder.
  StreamingAsrModelStore storeFor(String id) {
    final store = _stores[id];
    if (store != null) return store;
    final speech = _speechDirectory!;
    final manifest = _manifestFor(id);
    final directory = id == streamingAsrDefaultEntryId
        ? Directory('${speech.path}/streaming-asr')
        : _isCustomId(id)
        ? Directory('${speech.path}/streaming-asr-custom/$id')
        : Directory('${speech.path}/streaming-asr/$id');
    return _stores[id] = StreamingAsrModelStore(directory, manifest: manifest);
  }

  /// The crash trial of one entry's recognizer; null until its store exists.
  NativeTrial? trialFor(String id) => _stores[id]?.trial;

  StreamingAsrModelManifest _manifestFor(String id) {
    for (final entry in streamingAsrCatalog) {
      if (entry.id == id) return entry.manifest;
    }
    for (final model in _custom) {
      if (model.id == id) return model.manifest();
    }
    throw StateError('Unknown ASR model: $id');
  }

  StreamingAsrModelEntry? _entry(String id) {
    for (final entry in state.entries) {
      if (entry.id == id) return entry;
    }
    return null;
  }

  int _nextGeneration(String id) {
    final generation = (_generations[id] ?? 0) + 1;
    _generations[id] = generation;
    return generation;
  }

  bool _alive(String id, int generation) => ref.mounted && _generations[id] == generation;

  void _setState(String id, StreamingAsrModelState Function(StreamingAsrModelState current) update) {
    state = StreamingAsrModelsState(
      selectedId: state.selectedId,
      entries: [
        for (final entry in state.entries)
          entry.id == id
              ? StreamingAsrModelEntry(
                  id: entry.id,
                  name: entry.name,
                  languages: entry.languages,
                  kind: entry.kind,
                  totalBytes: entry.totalBytes,
                  isCustom: entry.isCustom,
                  state: update(entry.state),
                )
              : entry,
      ],
    );
  }

  Future<void> _refresh(String id) async {
    final generation = _nextGeneration(id);
    try {
      final store = storeFor(id);
      final model = await store.installed();
      final done = model == null ? await store.downloadedBytes() : store.manifest.bytes;
      if (!_alive(id, generation)) return;
      _setState(
        id,
        (_) => StreamingAsrModelState(
          status: model == null ? StreamingAsrModelStatus.absent : StreamingAsrModelStatus.ready,
          doneBytes: done,
          totalBytes: store.manifest.bytes,
          model: model,
          blocked: model != null && store.trial.failed,
        ),
      );
    } catch (error) {
      if (_alive(id, generation)) {
        _setState(id, (current) => StreamingAsrModelState(status: StreamingAsrModelStatus.failed, totalBytes: current.totalBytes, error: error));
      }
    }
  }

  /// What is on disk may have changed since the controller last looked.
  Future<void> refresh() async {
    for (final entry in state.entries) {
      if (!entry.state.busy) unawaited(_refresh(entry.id));
    }
  }

  Future<void> select(String id) async {
    if (!_knownIds().contains(id)) return;
    state = StreamingAsrModelsState(selectedId: id, entries: state.entries);
    await _saveSelection(id);
  }

  Future<void> download(String id) async {
    await loaded;
    final entry = _entry(id);
    if (entry == null || entry.state.busy) return;
    final generation = _nextGeneration(id);
    _setState(id, (_) => StreamingAsrModelState(status: StreamingAsrModelStatus.downloading, totalBytes: entry.totalBytes));
    try {
      final store = storeFor(id);
      final model = await store.download(
        onProgress: (progress) {
          if (!_alive(id, generation)) return;
          _setState(
            id,
            (_) => StreamingAsrModelState(
              status: switch (progress.phase) {
                StreamingAsrDownloadPhase.downloading => StreamingAsrModelStatus.downloading,
                StreamingAsrDownloadPhase.verifying => StreamingAsrModelStatus.verifying,
              },
              doneBytes: progress.doneBytes,
              totalBytes: progress.totalBytes,
            ),
          );
        },
      );
      if (!_alive(id, generation)) return;
      _setState(
        id,
        (_) => StreamingAsrModelState(
          status: StreamingAsrModelStatus.ready,
          doneBytes: store.manifest.bytes,
          totalBytes: store.manifest.bytes,
          model: model,
          blocked: store.trial.failed,
        ),
      );
    } on StreamingAsrDownloadCancelled {
      if (_alive(id, generation)) await _refresh(id);
    } catch (error) {
      if (_alive(id, generation)) {
        _setState(
          id,
          (current) => StreamingAsrModelState(
            status: StreamingAsrModelStatus.failed,
            doneBytes: current.doneBytes,
            totalBytes: current.totalBytes,
            error: error,
          ),
        );
      }
    }
  }

  Future<void> cancel(String id) async {
    await loaded;
    final generation = _nextGeneration(id);
    _setState(id, (current) => StreamingAsrModelState(status: StreamingAsrModelStatus.cancelling, totalBytes: current.totalBytes));
    try {
      await storeFor(id).cancel();
      if (_alive(id, generation)) await _refresh(id);
    } catch (error) {
      if (ref.mounted) {
        _setState(id, (_) => StreamingAsrModelState(status: StreamingAsrModelStatus.failed, error: error));
      }
    }
  }

  Future<void> delete(String id) async {
    await loaded;
    final generation = _nextGeneration(id);
    _setState(id, (current) => StreamingAsrModelState(status: StreamingAsrModelStatus.deleting, totalBytes: current.totalBytes));
    try {
      await ref.read(streamingPcmCaptureProvider).stop();
      await ref.read(streamingAsrProvider).stop(finalize: false);
      final store = storeFor(id);
      await store.delete();
      final wasCustom = _isCustomId(id);
      if (wasCustom) {
        _custom = _custom.where((model) => model.id != id).toList();
        await _persistCustom();
      }
      if (!_alive(id, generation)) return;
      if (wasCustom) {
        final selectedId = state.selectedId == id ? streamingAsrDefaultEntryId : state.selectedId;
        if (selectedId != state.selectedId) await _saveSelection(selectedId);
        state = StreamingAsrModelsState(
          selectedId: selectedId,
          entries: [
            for (final entry in state.entries)
              if (entry.id != id) entry,
          ],
        );
      } else {
        _setState(id, (current) => StreamingAsrModelState(status: StreamingAsrModelStatus.absent, totalBytes: current.totalBytes));
      }
    } catch (error) {
      if (ref.mounted) {
        _setState(id, (_) => StreamingAsrModelState(status: StreamingAsrModelStatus.failed, error: error));
      }
    }
  }

  /// Brings models of one's own: copies the picked files, then lists and picks
  /// what landed. [ImportAsrFailure] (or IO errors) reach the caller to show.
  Future<void> importFiles(List<File> picked) async {
    await loaded;
    final imported = await importAsrModel(Directory('${_speechDirectory!.path}/streaming-asr-custom'), picked);
    final model = _CustomModel.fromImported(imported);
    _custom = [..._custom, model];
    await _persistCustom();
    if (!ref.mounted) return;
    state = StreamingAsrModelsState(
      selectedId: imported.id,
      entries: [
        ...state.entries,
        StreamingAsrModelEntry(
          id: model.id,
          name: model.name,
          languages: _kindNames[model.kind]!,
          kind: model.kind,
          totalBytes: model.bytes,
          isCustom: true,
          state: const StreamingAsrModelState(),
        ),
      ],
    );
    await _saveSelection(imported.id);
    unawaited(_refresh(imported.id));
  }
}

final streamingAsrModelProvider = NotifierProvider<StreamingAsrModelController, StreamingAsrModelsState>(
  StreamingAsrModelController.new,
);

/// What an imported model's kind is called in the picker's subtitle.
const _kindNames = <AsrModelKind, String>{
  AsrModelKind.zipformer: 'Zipformer',
  AsrModelKind.whisper: 'Whisper',
  AsrModelKind.dolphin: 'Dolphin',
};
