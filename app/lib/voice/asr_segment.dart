// When an offline model's utterance ends. Offline recognizers (Whisper,
// Dolphin) take a whole segment at once, so the streaming PCM feed is buffered
// here and a run of trailing silence after speech — or the segment's length
// cap — ends it. Frames arrive as they are captured: 20 ms at 16 kHz mono.

import 'dart:math' as math;
import 'dart:typed_data';

class AsrSegmentBuffer {
  AsrSegmentBuffer({this.silenceMs = 800, this.maxMs = 30000});

  /// Trailing silence that ends a segment once speech has been heard.
  final int silenceMs;

  /// The longest a segment may grow; past it the segment ends anyway.
  final int maxMs;

  /// Below this RMS a frame counts as silence (normalized int16 samples).
  static const speechRms = 0.012;

  final _chunks = <Float32List>[];
  var _ms = 0;
  var _speechMs = 0;
  var _silenceMs = 0;
  var _ended = false;

  /// True once the latest [add] ended the segment; stays until [reset].
  bool get ended => _ended;

  /// Some speech was heard in this segment: [finish] should decode it.
  bool get hasSpeech => _speechMs > 0;

  Float32List get samples {
    final all = Float32List(_chunks.fold(0, (sum, chunk) => sum + chunk.length));
    var at = 0;
    for (final chunk in _chunks) {
      all.setAll(at, chunk);
      at += chunk.length;
    }
    return all;
  }

  void add(Float32List frame) {
    if (_ended || frame.isEmpty) return;
    _chunks.add(frame);
    final frameMs = frame.length * 1000 ~/ 16000;
    _ms += frameMs;
    var sum = 0.0;
    for (final sample in frame) {
      sum += sample * sample;
    }
    if (math.sqrt(sum / frame.length) > speechRms) {
      _speechMs += frameMs;
      _silenceMs = 0;
    } else {
      _silenceMs += frameMs;
    }
    if ((_speechMs > 0 && _silenceMs >= silenceMs) || _ms >= maxMs) _ended = true;
  }

  void reset() {
    _chunks.clear();
    _ms = 0;
    _speechMs = 0;
    _silenceMs = 0;
    _ended = false;
  }
}