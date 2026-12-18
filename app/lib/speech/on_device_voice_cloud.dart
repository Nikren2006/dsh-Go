// The phone's own transcription model as a call's recognizer: the utterance
// the capture hands over is decoded whole by the model chosen under 实时字幕,
// with nothing uploaded. It stands in for the cloud services (and for the
// engine's voice model) wherever a call needs one that takes a recording.

import 'dart:typed_data';

import '../voice/offline_transcribe.dart';
import '../voice/streaming_asr_model.dart';
import 'voice_cloud.dart';

class OnDeviceVoiceCloud implements VoiceCloud {
  OnDeviceVoiceCloud(this._model);

  final StreamingAsrModel _model;

  /// Long enough for a call's longest turn; the model decodes it in one go.
  @override
  int get maxSeconds => 120;

  @override
  Future<String> transcribe(Uint8List wav) => transcribeUtterance(_model, wav);
}