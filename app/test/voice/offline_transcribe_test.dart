// The call's recordings arrive as RIFF waves; the on-device recognizer takes
// their data chunk. Parsing is pure, so it is tested without the native side.

import 'dart:convert';
import 'dart:typed_data';

import 'package:dsh_app/voice/offline_transcribe.dart';
import 'package:flutter_test/flutter_test.dart';

void _chunk(BytesBuilder into, String id, List<int> data) {
  into
    ..add(utf8.encode(id))
    ..add(List<int>.generate(4, (i) => (data.length >> (8 * i)) & 0xff))
    ..add(data);
  if (data.length.isOdd) into.addByte(0); // chunks pad to even sizes
}

BytesBuilder _riffHeader() =>
    BytesBuilder()
      ..add(utf8.encode('RIFF'))
      ..add(List<int>.filled(4, 0)) // the parser reads chunk sizes, not this one
      ..add(utf8.encode('WAVE'));

Uint8List _wav(List<int> pcm, {List<(String, List<int>)> before = const []}) {
  final chunks = BytesBuilder();
  for (final (id, data) in before) {
    _chunk(chunks, id, data);
  }
  _chunk(chunks, 'data', pcm);
  return Uint8List.fromList([..._riffHeader().toBytes(), ...chunks.toBytes()]);
}

void main() {
  test('reads the data chunk of a wave', () {
    final pcm = [10, 20, 30, 40];
    final wav = _wav(pcm, before: [('fmt ', [1, 2, 3, 4])]);
    expect(pcmFromWav(wav), pcm);
  });

  test('skips chunks padded to odd sizes', () {
    final pcm = [7, 8];
    final wav = _wav(pcm, before: [('LIST', [1, 2, 3]), ('fmt ', [4, 5])]);
    expect(pcmFromWav(wav), pcm);
  });

  test('rejects what is not a wave', () {
    final raw = Uint8List.fromList(utf8.encode('RAW DATA!!xxxx'));
    expect(() => pcmFromWav(raw), throwsA(isA<FormatException>()));
  });

  test('rejects a wave without a data chunk', () {
    final chunks = BytesBuilder();
    _chunk(chunks, 'fmt ', [1, 2]);
    final wav = Uint8List.fromList([..._riffHeader().toBytes(), ...chunks.toBytes()]);
    expect(() => pcmFromWav(wav), throwsA(isA<FormatException>()));
  });

  test('rejects a truncated data chunk', () {
    final full = _wav([1, 2, 3, 4]);
    final truncated = Uint8List.sublistView(full, 0, full.length - 2);
    expect(() => pcmFromWav(truncated), throwsA(isA<FormatException>()));
  });
}