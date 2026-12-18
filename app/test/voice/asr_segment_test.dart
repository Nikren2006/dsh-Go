// The offline models' segment ends: trailing silence after speech, or the cap.

import 'dart:typed_data';

import 'package:dsh_app/voice/asr_segment.dart';
import 'package:flutter_test/flutter_test.dart';

/// One 20 ms frame at 16 kHz, every sample at [amplitude] (its RMS).
Float32List _frame(double amplitude) => Float32List(320)..fillRange(0, 320, amplitude);

void main() {
  test('stays open while speech keeps coming', () {
    final segment = AsrSegmentBuffer();
    for (var i = 0; i < 50; i++) {
      segment.add(_frame(0.1));
    }
    expect(segment.ended, isFalse);
    expect(segment.hasSpeech, isTrue);
  });

  test('ends after trailing silence once speech was heard', () {
    final segment = AsrSegmentBuffer();
    segment.add(_frame(0.1));
    segment.add(_frame(0.1));
    expect(segment.ended, isFalse);
    for (var i = 0; i < 39; i++) {
      segment.add(_frame(0.0));
    }
    expect(segment.ended, isFalse);
    segment.add(_frame(0.0)); // the 40th silence frame: 800 ms.
    expect(segment.ended, isTrue);
  });

  test('never ends on silence alone', () {
    final segment = AsrSegmentBuffer();
    for (var i = 0; i < 100; i++) {
      segment.add(_frame(0.0));
    }
    expect(segment.ended, isFalse);
    expect(segment.hasSpeech, isFalse);
  });

  test('ends at the length cap even when silence never settles', () {
    final segment = AsrSegmentBuffer();
    var frames = 0;
    while (!segment.ended && frames < 2000) {
      // Speech, then 400 ms of silence: the 800 ms rule never fires alone.
      segment.add(_frame(0.1));
      for (var i = 0; i < 20; i++) {
        segment.add(_frame(0.0));
      }
      frames += 21;
    }
    expect(segment.ended, isTrue);
    expect(frames * 20, greaterThanOrEqualTo(30000));
  });

  test('samples concatenate the frames and reset clears them', () {
    final segment = AsrSegmentBuffer();
    segment.add(_frame(0.5));
    segment.add(_frame(0.25));
    expect(segment.samples, hasLength(640));
    expect(segment.samples[0], 0.5);
    expect(segment.samples[320], 0.25);
    segment.reset();
    expect(segment.ended, isFalse);
    expect(segment.hasSpeech, isFalse);
    expect(segment.samples, isEmpty);
  });

  test('the silence and cap thresholds are configurable', () {
    final segment = AsrSegmentBuffer(silenceMs: 40, maxMs: 100);
    segment.add(_frame(0.1));
    segment.add(_frame(0.0));
    segment.add(_frame(0.0)); // 40 ms of silence after speech.
    expect(segment.ended, isTrue);
    final capped = AsrSegmentBuffer(silenceMs: 10000, maxMs: 60);
    capped.add(_frame(0.0));
    capped.add(_frame(0.0));
    capped.add(_frame(0.0));
    expect(capped.ended, isTrue); // 60 ms in all.
  });
}