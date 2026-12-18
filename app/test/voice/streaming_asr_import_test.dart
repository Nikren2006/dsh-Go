// Bringing a model of one's own: the kind is read from the file names, the
// files are copied with their SHA-256, and a bad pick fails clearly.

import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dsh_app/voice/streaming_asr_import.dart';
import 'package:dsh_app/voice/streaming_asr_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory base;
  late Directory picked;

  setUp(() async {
    base = await Directory.systemTemp.createTemp('asr-import-');
    picked = await Directory.systemTemp.createTemp('asr-picked-');
  });

  tearDown(() async {
    if (await base.exists()) await base.delete(recursive: true);
    if (await picked.exists()) await picked.delete(recursive: true);
  });

  Future<File> file(String name, String content) async {
    final created = File('${picked.path}/$name');
    await created.writeAsString(content);
    return created;
  }

  test('roleOfFileName reads what a file is by its name', () {
    expect(roleOfFileName('base-encoder.int8.onnx'), 'encoder');
    expect(roleOfFileName('joiner-epoch-99.onnx'), 'joiner');
    expect(roleOfFileName('tokens.txt'), 'tokens');
    expect(roleOfFileName('model.int8.onnx'), 'model');
    expect(roleOfFileName('README.md'), isNull);
  });

  test('a whisper import copies, hashes and reports the kind', () async {
    final imported = await importAsrModel(base, [
      await file('base-encoder.int8.onnx', 'encoder-bytes'),
      await file('base-decoder.int8.onnx', 'decoder-bytes'),
      await file('base-tokens.txt', 'tokens'),
    ]);
    expect(imported.kind, AsrModelKind.whisper);
    expect(imported.name, 'base-encoder');
    expect(imported.files.map((file) => file.role), ['encoder', 'decoder', 'tokens']);
    for (final file in imported.files) {
      final copy = File('${base.path}/${imported.id}/${file.name}');
      expect(await copy.exists(), isTrue);
      expect(await copy.length(), file.bytes);
      expect(file.sha256, sha256.convert(await copy.readAsBytes()).toString());
    }
  });

  test('a dolphin import is a model plus tokens', () async {
    final imported = await importAsrModel(base, [
      await file('model.int8.onnx', 'model-bytes'),
      await file('tokens.txt', 'tokens'),
    ]);
    expect(imported.kind, AsrModelKind.dolphin);
    expect(imported.name, 'model');
  });

  test('a joiner makes it a streaming transducer', () async {
    final imported = await importAsrModel(base, [
      await file('encoder.onnx', 'e'),
      await file('decoder.onnx', 'd'),
      await file('joiner.onnx', 'j'),
      await file('tokens.txt', 't'),
    ]);
    expect(imported.kind, AsrModelKind.zipformer);
  });

  test('a missing file fails the import', () async {
    await expectLater(
      importAsrModel(base, [await file('base-encoder.int8.onnx', 'e')]),
      throwsA(isA<ImportAsrFailure>()),
    );
  });

  test('picks that are no model at all fail clearly', () async {
    await expectLater(
      importAsrModel(base, [await file('README.md', 'x')]),
      throwsA(isA<ImportAsrFailure>()),
    );
  });

  test('two files of one role fail the import', () async {
    await expectLater(
      importAsrModel(base, [
        await file('encoder-a.onnx', 'a'),
        await file('encoder-b.onnx', 'b'),
        await file('decoder.onnx', 'd'),
        await file('tokens.txt', 't'),
      ]),
      throwsA(isA<ImportAsrFailure>()),
    );
  });
}