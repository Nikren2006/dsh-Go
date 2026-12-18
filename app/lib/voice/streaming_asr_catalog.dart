// The transcription models the picker offers beyond the default streaming one:
// Whisper base and Dolphin small are offline sherpa-onnx models that cover
// Russian (Whisper: 96 languages, Dolphin: 40). Every file pins its SHA-256 as
// it lands, as the default manifest does. Names and language lists are the
// models' own, not translated.

import 'streaming_asr_download.dart';
import 'streaming_asr_model.dart';

class StreamingAsrCatalogEntry {
  const StreamingAsrCatalogEntry({
    required this.id,
    required this.name,
    required this.languages,
    required this.manifest,
  });

  final String id;

  /// The model's name as its authors write it.
  final String name;

  /// What it recognises, in the model's own terms.
  final String languages;
  final StreamingAsrModelManifest manifest;

  int get bytes => manifest.bytes;
  AsrModelKind get kind => manifest.kind;
}

/// The model that was the only one before the catalog: its folder stays put.
const streamingAsrDefaultEntryId = 'zipformer-zh-en';

const streamingAsrCatalog = <StreamingAsrCatalogEntry>[
  StreamingAsrCatalogEntry(
    id: streamingAsrDefaultEntryId,
    name: 'Zipformer bilingual',
    languages: '中文 · English',
    manifest: streamingAsrDefaultManifest,
  ),
  StreamingAsrCatalogEntry(
    id: 'whisper-base',
    name: 'Whisper base (int8)',
    languages: '96 languages · Русский',
    manifest: StreamingAsrModelManifest(
      hosts: ['https://huggingface.co', 'https://hf-mirror.com'],
      repository: 'csukuangfj/sherpa-onnx-whisper-base',
      revision: 'bb53ee204431c90d314c1cc08d28d23e5b7927cc',
      kind: AsrModelKind.whisper,
      files: [
        StreamingAsrFile(
          'base-encoder.int8.onnx',
          29120534,
          '0b8fb1304b6109976038efff5ace81720e00386f3ff6b54ee8c75291ca0a1e11',
          role: 'encoder',
        ),
        StreamingAsrFile(
          'base-decoder.int8.onnx',
          130672026,
          '9759d217388a01b3a4c7c15533201067b48ae819c4daafc8624e64b9409dc02d',
          role: 'decoder',
        ),
        StreamingAsrFile(
          'base-tokens.txt',
          816730,
          'b34b360dbb493e781e479794586d661700670d65564001f23024971d1f2fa126',
          role: 'tokens',
        ),
      ],
    ),
  ),
  StreamingAsrCatalogEntry(
    id: 'dolphin-small',
    name: 'Dolphin small (int8)',
    languages: '40 languages · Русский',
    manifest: StreamingAsrModelManifest(
      hosts: ['https://huggingface.co', 'https://hf-mirror.com'],
      repository: 'csukuangfj/sherpa-onnx-dolphin-small-ctc-multi-lang-int8-2025-04-02',
      revision: 'c8b6689509acfcd744c04e5e169164f9ac4cae32',
      kind: AsrModelKind.dolphin,
      files: [
        StreamingAsrFile(
          'model.int8.onnx',
          249658954,
          'c1afcb9265de0ebd853eb8f570b371f399a6f9b2b9af9a3cb17c2e509171e697',
          role: 'model',
        ),
        StreamingAsrFile(
          'tokens.txt',
          504662,
          'c3788261a51df1899ea4b210b552cd42139204de72c0ad60f6cebb199078872e',
          role: 'tokens',
        ),
      ],
    ),
  ),
];