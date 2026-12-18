// A model of one's own: the files a person picks from storage are copied next
// to the downloaded ones and listed as a custom entry. A sherpa-onnx model says
// what it is by its parts — a joiner makes it an online transducer, encoder
// plus decoder a Whisper, a lone model file a CTC one (Dolphin) — so the kind
// is read from the file names, and every copy is checked against its SHA-256
// once it has landed.

import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';

import 'streaming_asr_download.dart';
import 'streaming_asr_model.dart';

/// The roles each kind needs, in the order they are listed.
const _neededRoles = <AsrModelKind, List<String>>{
  AsrModelKind.zipformer: ['encoder', 'decoder', 'joiner', 'tokens'],
  AsrModelKind.whisper: ['encoder', 'decoder', 'tokens'],
  AsrModelKind.dolphin: ['model', 'tokens'],
};

/// What a file name says its role is, or null when it is none of them.
String? roleOfFileName(String name) {
  final lower = name.toLowerCase();
  if (lower.contains('joiner')) return 'joiner';
  if (lower.contains('encoder')) return 'encoder';
  if (lower.contains('decoder')) return 'decoder';
  if (lower.endsWith('.txt') && lower.contains('token')) return 'tokens';
  if (lower.endsWith('.onnx') && lower.contains('model')) return 'model';
  return null;
}

class ImportedAsrModel {
  const ImportedAsrModel({required this.id, required this.name, required this.kind, required this.files});

  final String id;

  /// The model's file name, as the person's files carry it.
  final String name;
  final AsrModelKind kind;
  final List<StreamingAsrFile> files;

  int get bytes => files.fold(0, (sum, file) => sum + file.bytes);
}

/// Why an import could not go through, in one line for the person to read.
class ImportAsrFailure implements Exception {
  const ImportAsrFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Copies the picked files into `[base]/<new id>/` and reports what landed.
/// [picked] must carry exactly the files [ImportedAsrModel.kind] needs.
Future<ImportedAsrModel> importAsrModel(Directory base, List<File> picked) async {
  final byRole = <String, File>{};
  for (final file in picked) {
    final name = file.uri.pathSegments.last;
    final role = roleOfFileName(name);
    if (role == null) continue;
    if (byRole.containsKey(role)) throw ImportAsrFailure('More than one $role file: $name');
    byRole[role] = file;
  }
  final AsrModelKind kind;
  if (byRole.containsKey('joiner')) {
    kind = AsrModelKind.zipformer;
  } else if (byRole.containsKey('encoder') && byRole.containsKey('decoder')) {
    kind = AsrModelKind.whisper;
  } else if (byRole.containsKey('model') && byRole.containsKey('tokens')) {
    kind = AsrModelKind.dolphin;
  } else {
    throw const ImportAsrFailure(
      'Not a recognized model: pick the encoder, decoder, joiner and tokens files '
      '(streaming), encoder, decoder and tokens (Whisper), or model and tokens (Dolphin)',
    );
  }
  for (final role in _neededRoles[kind]!) {
    if (!byRole.containsKey(role)) throw ImportAsrFailure('Missing the $role file');
  }
  final id = 'custom-${DateTime.now().millisecondsSinceEpoch}';
  final directory = Directory('${base.path}/$id');
  await directory.create(recursive: true);
  final files = <StreamingAsrFile>[];
  String? name;
  for (final entry in byRole.entries) {
    final fileName = entry.value.uri.pathSegments.last;
    final target = File('${directory.path}/$fileName');
    await entry.value.copy(target.path);
    final digest = await Isolate.run(() async => (await sha256.bind(target.openRead()).first).toString());
    files.add(StreamingAsrFile(fileName, await target.length(), digest, role: entry.key));
    if (name == null && fileName.toLowerCase().endsWith('.onnx')) {
      name = fileName.replaceAll(RegExp(r'(\.int8)?\.onnx$'), '');
    }
  }
  files.sort((a, b) => _neededRoles[kind]!.indexOf(a.role).compareTo(_neededRoles[kind]!.indexOf(b.role)));
  return ImportedAsrModel(id: id, name: name ?? id, kind: kind, files: files);
}