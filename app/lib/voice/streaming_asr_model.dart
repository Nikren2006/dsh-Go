/// What the recognizer loads. [zipformer] is the online transducer with live
/// words; [whisper] and [dolphin] are offline models decoded per utterance.
enum AsrModelKind { zipformer, whisper, dolphin }

class StreamingAsrModel {
  const StreamingAsrModel({
    this.kind = AsrModelKind.zipformer,
    required this.encoder,
    required this.decoder,
    required this.joiner,
    required this.tokens,
    this.ctcModel = '',
  }) : isSystem = false;

  /// Explicit system backend selection, never an assertion that model files exist.
  const StreamingAsrModel.system()
    : kind = AsrModelKind.zipformer,
      encoder = '',
      decoder = '',
      joiner = '',
      tokens = '',
      ctcModel = '',
      isSystem = true;

  final bool isSystem;
  final AsrModelKind kind;

  /// The transducer's or Whisper's encoder; empty for [AsrModelKind.dolphin].
  final String encoder;
  final String decoder;

  /// Only the online transducer has one.
  final String joiner;
  final String tokens;

  /// The single CTC model file (Dolphin); empty for the others.
  final String ctcModel;

  /// The files that must exist, whatever the kind.
  Iterable<String> get files =>
      [encoder, decoder, joiner, tokens, ctcModel].where((path) => path.isNotEmpty);
}