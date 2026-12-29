import 'dart:io';

import 'package:hive_ce/hive.dart';

import '../utils/map_utils.dart';
import 'ai_models.dart';
import 'llm/runtime_platform.dart';

enum OfflineSttModelType {
  whisper('whisper'),
  senseVoice('sense_voice'),
  paraformer('paraformer'),
  tinyAsr('tiny_asr');

  const OfflineSttModelType(this.code);

  final String code;

  static OfflineSttModelType fromCode(String? code) {
    return values.firstWhere(
      (value) => value.code == code,
      orElse: () => OfflineSttModelType.whisper,
    );
  }
}

class AssistantConfig {
  const AssistantConfig({
    this.engineMode = AiEngineMode.builtInNlu,
    this.sttModelType = OfflineSttModelType.whisper,
    this.sttEncoderPath = '',
    this.sttDecoderPath = '',
    this.sttSingleModelPath = '',
    this.sttTokensPath = '',
    this.sttVadPath = '',
    this.sttLanguage = '',
    this.localLlmModelPath = '',
    this.floatingAssistantEnabled = false,
  });

  final AiEngineMode engineMode;
  final OfflineSttModelType sttModelType;
  final String sttEncoderPath;
  final String sttDecoderPath;
  final String sttSingleModelPath;
  final String sttTokensPath;
  final String sttVadPath;
  final String sttLanguage;
  final String localLlmModelPath;
  final bool floatingAssistantEnabled;

  bool get hasConfiguredSttFiles {
    return switch (sttModelType) {
      OfflineSttModelType.whisper =>
        sttTokensPath.isNotEmpty &&
            File(sttTokensPath).existsSync() &&
            sttEncoderPath.isNotEmpty &&
            sttDecoderPath.isNotEmpty &&
            File(sttEncoderPath).existsSync() &&
            File(sttDecoderPath).existsSync(),
      OfflineSttModelType.senseVoice || OfflineSttModelType.paraformer =>
        sttTokensPath.isNotEmpty &&
            File(sttTokensPath).existsSync() &&
            sttSingleModelPath.isNotEmpty &&
            File(sttSingleModelPath).existsSync(),
      OfflineSttModelType.tinyAsr =>
        sttSingleModelPath.isNotEmpty &&
            File(sttSingleModelPath).existsSync() &&
            sttVadPath.isNotEmpty &&
            File(sttVadPath).existsSync(),
    };
  }

  bool get hasConfiguredLlmFile =>
      localLlmModelPath.isNotEmpty && isValidGgufModelFile(localLlmModelPath);

  String get sttSignature => [
    sttModelType.code,
    sttEncoderPath,
    sttDecoderPath,
    sttSingleModelPath,
    sttTokensPath,
    sttVadPath,
    sttLanguage,
  ].join('|');

  Map<String, dynamic> toMap() => <String, dynamic>{
    'engineMode': engineMode.code,
    'sttModelType': sttModelType.code,
    'sttEncoderPath': sttEncoderPath,
    'sttDecoderPath': sttDecoderPath,
    'sttSingleModelPath': sttSingleModelPath,
    'sttTokensPath': sttTokensPath,
    'sttVadPath': sttVadPath,
    'sttLanguage': sttLanguage,
    'localLlmModelPath': localLlmModelPath,
    'floatingAssistantEnabled': floatingAssistantEnabled,
  };

  factory AssistantConfig.fromMap(Map<String, dynamic> map) {
    return AssistantConfig(
      engineMode: AiEngineMode.fromCode(readString(map, 'engineMode')),
      sttModelType: OfflineSttModelType.fromCode(
        readString(map, 'sttModelType'),
      ),
      sttEncoderPath: readString(map, 'sttEncoderPath'),
      sttDecoderPath: readString(map, 'sttDecoderPath'),
      sttSingleModelPath: readString(map, 'sttSingleModelPath'),
      sttTokensPath: readString(map, 'sttTokensPath'),
      sttVadPath: readString(map, 'sttVadPath'),
      sttLanguage: readString(map, 'sttLanguage'),
      localLlmModelPath: readString(map, 'localLlmModelPath'),
      floatingAssistantEnabled: readBool(
        map,
        'floatingAssistantEnabled',
        false,
      ),
    );
  }

  AssistantConfig copyWith({
    AiEngineMode? engineMode,
    OfflineSttModelType? sttModelType,
    String? sttEncoderPath,
    String? sttDecoderPath,
    String? sttSingleModelPath,
    String? sttTokensPath,
    String? sttVadPath,
    String? sttLanguage,
    String? localLlmModelPath,
    bool? floatingAssistantEnabled,
  }) {
    return AssistantConfig(
      engineMode: engineMode ?? this.engineMode,
      sttModelType: sttModelType ?? this.sttModelType,
      sttEncoderPath: sttEncoderPath ?? this.sttEncoderPath,
      sttDecoderPath: sttDecoderPath ?? this.sttDecoderPath,
      sttSingleModelPath: sttSingleModelPath ?? this.sttSingleModelPath,
      sttTokensPath: sttTokensPath ?? this.sttTokensPath,
      sttVadPath: sttVadPath ?? this.sttVadPath,
      sttLanguage: sttLanguage ?? this.sttLanguage,
      localLlmModelPath: localLlmModelPath ?? this.localLlmModelPath,
      floatingAssistantEnabled:
          floatingAssistantEnabled ?? this.floatingAssistantEnabled,
    );
  }
}

class AssistantConfigRepository {
  AssistantConfigRepository(this.box);

  static const String configKey = 'assistant_config';

  final Box<dynamic> box;

  AssistantConfig load() {
    final raw = box.get(configKey);
    if (raw == null) {
      return const AssistantConfig();
    }
    try {
      return AssistantConfig.fromMap(normalizeMap(raw));
    } catch (_) {
      return const AssistantConfig();
    }
  }

  Future<void> save(AssistantConfig config) {
    return box.put(configKey, config.toMap());
  }
}
