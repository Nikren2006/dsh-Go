// One whole utterance through the phone's own recognizer: a call's recording
// decoded at once by the model the picker chose, in an isolate of its own.
// The streaming decoder's per-kind configs, minus the segmenting — a whole
// recording has no endpoints to wait for.

import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'streaming_asr_model.dart';

/// The PCM16 samples of [wav]'s data chunk, as the call's recordings arrive
/// (16 kHz mono). Throws when [wav] is not a RIFF wave.
Uint8List pcmFromWav(Uint8List wav) {
  String tag(int at) => String.fromCharCodes(wav.sublist(at, at + 4));
  if (wav.length < 12 || tag(0) != 'RIFF' || tag(8) != 'WAVE') {
    throw const FormatException('Not a RIFF wave');
  }
  final sizes = ByteData.sublistView(wav);
  var at = 12;
  while (at + 8 <= wav.length) {
    final id = tag(at);
    final size = sizes.getUint32(at + 4, Endian.little);
    if (id == 'data') {
      final end = at + 8 + size;
      if (end > wav.length) throw const FormatException('Truncated data chunk');
      return Uint8List.sublistView(wav, at + 8, end);
    }
    at += 8 + size + (size.isOdd ? 1 : 0);
  }
  throw const FormatException('No data chunk in wave');
}

/// Recognizes [wav] with [model]'s files, off the UI isolate. Throws when a
/// model file is missing or the recognizer fails.
Future<String> transcribeUtterance(StreamingAsrModel model, Uint8List wav) =>
    Isolate.run(() {
      for (final path in model.files) {
        final stat = File(path).statSync();
        if (stat.type != FileSystemEntityType.file || stat.size == 0) {
          throw FileSystemException('ASR model file is missing or empty', path);
        }
      }
      final pcm = pcmFromWav(wav);
      final data = ByteData.sublistView(pcm);
      final samples = Float32List(pcm.length ~/ 2);
      for (var i = 0; i < samples.length; i++) {
        samples[i] = data.getInt16(i * 2, Endian.little) / 32768.0;
      }
      sherpa.initBindings();
      return switch (model.kind) {
        AsrModelKind.zipformer => _online(model, samples),
        AsrModelKind.whisper || AsrModelKind.dolphin => _offline(model, samples),
      };
    });

String _online(StreamingAsrModel model, Float32List samples) {
  final recognizer = sherpa.OnlineRecognizer(
    sherpa.OnlineRecognizerConfig(
      model: sherpa.OnlineModelConfig(
        transducer: sherpa.OnlineTransducerModelConfig(
          encoder: model.encoder,
          decoder: model.decoder,
          joiner: model.joiner,
        ),
        tokens: model.tokens,
        modelType: 'zipformer',
        numThreads: 2,
        debug: false,
      ),
    ),
  );
  try {
    final stream = recognizer.createStream();
    try {
      stream.acceptWaveform(samples: samples, sampleRate: 16000);
      stream.inputFinished();
      while (recognizer.isReady(stream)) {
        recognizer.decode(stream);
      }
      return recognizer.getResult(stream).text.trim();
    } finally {
      stream.free();
    }
  } finally {
    recognizer.free();
  }
}

String _offline(StreamingAsrModel model, Float32List samples) {
  final recognizer = sherpa.OfflineRecognizer(
    sherpa.OfflineRecognizerConfig(
      feat: sherpa.FeatureConfig(sampleRate: 16000),
      model: switch (model.kind) {
        AsrModelKind.whisper => sherpa.OfflineModelConfig(
          tokens: model.tokens,
          numThreads: 2,
          debug: false,
          whisper: sherpa.OfflineWhisperModelConfig(
            encoder: model.encoder,
            decoder: model.decoder,
            task: 'transcribe',
          ),
        ),
        _ => sherpa.OfflineModelConfig(
          tokens: model.tokens,
          numThreads: 2,
          debug: false,
          dolphin: sherpa.OfflineDolphinModelConfig(model: model.ctcModel),
        ),
      },
    ),
  );
  try {
    final stream = recognizer.createStream();
    try {
      stream.acceptWaveform(samples: samples, sampleRate: 16000);
      recognizer.decode(stream);
      return recognizer.getResult(stream).text.trim();
    } finally {
      stream.free();
    }
  } finally {
    recognizer.free();
  }
}