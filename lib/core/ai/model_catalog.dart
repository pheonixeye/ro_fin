import 'assistant_settings.dart';

enum ModelCatalogKind { whisper, senseVoice, tinyAsr, localLlm }

/// A curated, read-only pointer to a model's download page.
///
/// The catalog only stores descriptive text and a page URL. Rofin never
/// downloads anything itself: the page is opened in the device browser and
/// the user imports the downloaded file(s) through the system file picker.
class ModelCatalogEntry {
  const ModelCatalogEntry({
    required this.id,
    required this.kind,
    required this.name,
    required this.descriptionEn,
    required this.descriptionAr,
    required this.sizeLabel,
    required this.languagesEn,
    required this.languagesAr,
    required this.licenseLabel,
    required this.downloadUrl,
    required this.files,
    this.recommended = false,
  });

  final String id;
  final ModelCatalogKind kind;
  final String name;
  final String descriptionEn;
  final String descriptionAr;
  final String sizeLabel;
  final String languagesEn;
  final String languagesAr;
  final String licenseLabel;
  final String downloadUrl;
  final List<String> files;
  final bool recommended;

  bool get isLlm => kind == ModelCatalogKind.localLlm;

  OfflineSttModelType? get sttModelType => switch (kind) {
    ModelCatalogKind.whisper => OfflineSttModelType.whisper,
    ModelCatalogKind.senseVoice => OfflineSttModelType.senseVoice,
    ModelCatalogKind.tinyAsr => OfflineSttModelType.tinyAsr,
    ModelCatalogKind.localLlm => null,
  };

  String description(String locale) =>
      locale == 'ar' ? descriptionAr : descriptionEn;

  String languages(String locale) => locale == 'ar' ? languagesAr : languagesEn;
}

/// Bilingual model download links embedded in Rofin's AI settings.
///
/// Every link points to a model page (Hugging Face), never to a direct binary
/// download. File names match what the offline importer expects to detect.
abstract final class ModelCatalog {
  static const String _whisperBaseUrl =
      'https://huggingface.co/csukuangfj/sherpa-onnx-whisper-base';
  static const String _whisperTinyUrl =
      'https://huggingface.co/csukuangfj/sherpa-onnx-whisper-tiny';
  static const String _whisperSmallUrl =
      'https://huggingface.co/csukuangfj/sherpa-onnx-whisper-small';
  static const String _senseVoiceUrl =
      'https://huggingface.co/csukuangfj/sherpa-onnx-sense-voice-zh-en-ja-ko-yue-2024-07-17';
  static const String _tinyAsrArUrl =
      'https://huggingface.co/TelegramMessenger/TinyASR/blob/main/models/ar.tzf.gz';
  static const String _tinyAsrEnUrl =
      'https://huggingface.co/TelegramMessenger/TinyASR/blob/main/models/en-ru-uk.tzf.gz';
  static const String _lfmUrl =
      'https://huggingface.co/LiquidAI/LFM2.5-350M-GGUF';
  static const String _qwenUrl =
      'https://huggingface.co/unsloth/Qwen3-0.6B-GGUF';

  static const List<ModelCatalogEntry> entries = <ModelCatalogEntry>[
    ModelCatalogEntry(
      id: 'whisper_base',
      kind: ModelCatalogKind.whisper,
      name: 'Whisper Base',
      descriptionEn: 'Lighter and faster, but less accurate for Arabic speech. Use Whisper Small for better results.',
      descriptionAr: 'أخف وأسرع لكنه أقل دقة في الكلام العربي. استخدم Whisper Small للحصول على نتائج أفضل.',
      sizeLabel: '~153 MB (int8)',
      languagesEn: 'Arabic, English + multilingual',
      languagesAr: 'العربية والإنجليزية ولغات أخرى',
      licenseLabel: 'MIT (Whisper)',
      downloadUrl: _whisperBaseUrl,
      files: <String>[
        'base-encoder.int8.onnx',
        'base-decoder.int8.onnx',
        'base-tokens.txt',
      ],
    ),
    ModelCatalogEntry(
      id: 'whisper_tiny',
      kind: ModelCatalogKind.whisper,
      name: 'Whisper Tiny',
      descriptionEn: 'Fastest and smallest speech model; best for low-memory phones or short notes.',
      descriptionAr: 'أسرع نموذج صوتي وأصغرها حجماً؛ مناسب للهواتف محدودة الذاكرة أو الملاحظات القصيرة.',
      sizeLabel: '~99 MB (int8)',
      languagesEn: 'Arabic, English + multilingual',
      languagesAr: 'العربية والإنجليزية ولغات أخرى',
      licenseLabel: 'MIT (Whisper)',
      downloadUrl: _whisperTinyUrl,
      files: <String>[
        'tiny-encoder.int8.onnx',
        'tiny-decoder.int8.onnx',
        'tiny-tokens.txt',
      ],
    ),
    ModelCatalogEntry(
      id: 'whisper_small',
      kind: ModelCatalogKind.whisper,
      name: 'Whisper Small',
      descriptionEn:
          'High-accuracy multilingual model; large download and memory use.',
      descriptionAr:
          'نموذج متعدد اللغات عالي الدقة؛ حجم التنزيل واستهلاك الذاكرة أكبر.',
      sizeLabel: '~358 MB (int8)',
      languagesEn: 'Arabic, English + multilingual',
      languagesAr: 'العربية والإنجليزية ولغات أخرى',
      licenseLabel: 'MIT (Whisper)',
      downloadUrl: _whisperSmallUrl,
      files: <String>[
        'small-encoder.int8.onnx',
        'small-decoder.int8.onnx',
        'small-tokens.txt',
      ],
      recommended: true,
    ),
    ModelCatalogEntry(
      id: 'sensevoice_int8',
      kind: ModelCatalogKind.senseVoice,
      name: 'SenseVoice Small',
      descriptionEn: 'Fast Chinese, English, Japanese, Korean and Cantonese recognition. Does not support Arabic.',
      descriptionAr: 'تعرف سريع على الصينية والإنجليزية واليابانية والكورية والكانتونية. لا يدعم العربية.',
      sizeLabel: '~229 MB (int8)',
      languagesEn: 'Chinese, English, Japanese, Korean, Cantonese',
      languagesAr: 'الصينية والإنجليزية واليابانية والكورية والكانتونية',
      licenseLabel: 'See model page',
      downloadUrl: _senseVoiceUrl,
      files: <String>['model.int8.onnx', 'tokens.txt'],
    ),
    ModelCatalogEntry(
      id: 'tinyasr_ar',
      kind: ModelCatalogKind.tinyAsr,
      name: 'TinyASR Arabic (INT4)',
      descriptionEn: 'Very small, fast, low-memory Arabic model. Needs an explicit language selection; the VAD helper is bundled.',
      descriptionAr: 'نموذج عربي صغير وسريع ومنخفض الذاكرة. يحتاج اختيار اللغة صراحةً؛ ملف VAD مضمّن في التطبيق.',
      sizeLabel: '~30 MB (gzip)',
      languagesEn: 'Arabic (MSA + dialects)',
      languagesAr: 'العربية (الفصحى واللهجات)',
      licenseLabel: 'Apache-2.0',
      downloadUrl: _tinyAsrArUrl,
      files: <String>['ar.tzf.gz'],
      recommended: true,
    ),
    ModelCatalogEntry(
      id: 'tinyasr_en',
      kind: ModelCatalogKind.tinyAsr,
      name: 'TinyASR English (INT4)',
      descriptionEn: 'Very small, fast English pack (also contains Russian and Ukrainian). Needs an explicit language selection; the VAD helper is bundled.',
      descriptionAr: 'حزمة إنجليزية صغيرة وسريعة (تحتوي أيضاً على الروسية والأوكرانية). تحتاج اختيار اللغة صراحةً؛ ملف VAD مضمّن في التطبيق.',
      sizeLabel: '~32 MB (gzip)',
      languagesEn: 'English, Russian, Ukrainian',
      languagesAr: 'الإنجليزية والروسية والأوكرانية',
      licenseLabel: 'Apache-2.0',
      downloadUrl: _tinyAsrEnUrl,
      files: <String>['en-ru-uk.tzf.gz'],
    ),
    ModelCatalogEntry(
      id: 'lfm25_350m_q4',
      kind: ModelCatalogKind.localLlm,
      name: 'LFM2.5 350M (Q4_0)',
      descriptionEn: 'Smallest hybrid-mode model with good Arabic and English support and the lowest memory use.',
      descriptionAr: 'أصغر نموذج للوضع الهجين بدعم جيد للعربية والإنجليزية وأقل استهلاك للذاكرة.',
      sizeLabel: '~209 MB',
      languagesEn: 'Arabic, English + multilingual',
      languagesAr: 'العربية والإنجليزية ولغات أخرى',
      licenseLabel: 'LFM Open License v1.0',
      downloadUrl: _lfmUrl,
      files: <String>['LFM2.5-350M-Q4_0.gguf'],
      recommended: true,
    ),
    ModelCatalogEntry(
      id: 'qwen3_06b_q4',
      kind: ModelCatalogKind.localLlm,
      name: 'Qwen3 0.6B (Q4_K_M)',
      descriptionEn: 'Apache-2.0 alternative GGUF model with a larger download and memory footprint.',
      descriptionAr:
          'نموذج GGUF بديل برخصة Apache-2.0 مع حجم تنزيل واستهلاك ذاكرة أكبر.',
      sizeLabel: '~378 MB',
      languagesEn: 'Arabic, English + multilingual',
      languagesAr: 'العربية والإنجليزية ولغات أخرى',
      licenseLabel: 'Apache-2.0',
      downloadUrl: _qwenUrl,
      files: <String>['Qwen3-0.6B-Q4_K_M.gguf'],
    ),
  ];

  static List<ModelCatalogEntry> get sttModels =>
      entries.where((entry) => !entry.isLlm).toList(growable: false);

  static List<ModelCatalogEntry> get llmModels =>
      entries.where((entry) => entry.isLlm).toList(growable: false);

  static ModelCatalogEntry? byId(String id) {
    for (final entry in entries) {
      if (entry.id == id) {
        return entry;
      }
    }
    return null;
  }
}
