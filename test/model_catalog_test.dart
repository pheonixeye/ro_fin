import 'package:flutter_test/flutter_test.dart';
import 'package:rofin/core/ai/assistant_settings.dart';
import 'package:rofin/core/ai/local_model_manager.dart';
import 'package:rofin/core/ai/model_catalog.dart';

void main() {
  test('model catalog entries are curated HTTPS download pages', () {
    expect(ModelCatalog.entries, isNotEmpty);
    final ids = <String>{};

    for (final entry in ModelCatalog.entries) {
      expect(ids.add(entry.id), isTrue, reason: 'duplicate id ${entry.id}');
      final uri = Uri.parse(entry.downloadUrl);
      expect(uri.scheme, 'https', reason: entry.id);
      expect(uri.host, isNotEmpty, reason: entry.id);
      expect(
        uri.pathSegments.length,
        greaterThanOrEqualTo(2),
        reason: entry.id,
      );
      expect(entry.files, isNotEmpty, reason: entry.id);
      expect(entry.name, isNotEmpty, reason: entry.id);
      expect(entry.sizeLabel, isNotEmpty, reason: entry.id);
      expect(entry.licenseLabel, isNotEmpty, reason: entry.id);
      expect(entry.description('en'), isNotEmpty, reason: entry.id);
      expect(entry.description('ar'), isNotEmpty, reason: entry.id);
      expect(entry.languages('en'), isNotEmpty, reason: entry.id);
      expect(entry.languages('ar'), isNotEmpty, reason: entry.id);
    }

    expect(ModelCatalog.sttModels, isNotEmpty);
    expect(ModelCatalog.llmModels, isNotEmpty);
    expect(
      ModelCatalog.sttModels.every((entry) => entry.sttModelType != null),
      isTrue,
    );
    expect(
      ModelCatalog.llmModels.every((entry) => entry.sttModelType == null),
      isTrue,
    );
    expect(ModelCatalog.byId('missing'), isNull);
  });

  test('recommended models cover Arabic voice and hybrid mode', () {
    final recommended = ModelCatalog.entries
        .where((entry) => entry.recommended)
        .toList();
    expect(
      recommended.map((entry) => entry.kind),
      containsAll(<ModelCatalogKind>[
        ModelCatalogKind.whisper,
        ModelCatalogKind.tinyAsr,
        ModelCatalogKind.localLlm,
      ]),
    );
    expect(
      ModelCatalog.byId('whisper_base')?.downloadUrl,
      'https://huggingface.co/csukuangfj/sherpa-onnx-whisper-base',
    );
    expect(
      ModelCatalog.byId('lfm25_350m_q4')?.downloadUrl,
      'https://huggingface.co/LiquidAI/LFM2.5-350M-GGUF',
    );
  });

  test('catalog file names match the offline STT import detection', () {
    for (final entry in ModelCatalog.sttModels) {
      final detected = LocalModelManager.detectSttFiles(<String>[
        for (final file in entry.files) '/storage/emulated/0/Download/$file',
      ]);
      expect(detected.isValid, isTrue, reason: entry.id);
      expect(detected.modelType, entry.sttModelType, reason: entry.id);
    }
  });

  test('local LLM entries point to a single GGUF file', () {
    for (final entry in ModelCatalog.llmModels) {
      expect(entry.files, hasLength(1), reason: entry.id);
      expect(entry.files.single.toLowerCase(), endsWith('.gguf'));
    }
  });

  test('SenseVoice catalog entry is labelled as not supporting Arabic', () {
    final senseVoice = ModelCatalog.byId('sensevoice_int8');
    expect(senseVoice, isNotNull);
    expect(senseVoice!.sttModelType, OfflineSttModelType.senseVoice);
    expect(senseVoice.description('en').toLowerCase(), contains('not'));
  });
}
