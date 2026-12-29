import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'ai_models.dart';
import 'assistant_settings.dart';
import 'llm/runtime_platform.dart';

class ModelDiscoveryResult {
  const ModelDiscoveryResult({
    this.modelType,
    this.encoderPath = '',
    this.decoderPath = '',
    this.singleModelPath = '',
    this.tokensPath = '',
  });

  final OfflineSttModelType? modelType;
  final String encoderPath;
  final String decoderPath;
  final String singleModelPath;
  final String tokensPath;

  bool get isValid {
    if (modelType == null) {
      return false;
    }
    return switch (modelType!) {
      OfflineSttModelType.whisper =>
        tokensPath.isNotEmpty &&
            encoderPath.isNotEmpty &&
            decoderPath.isNotEmpty,
      OfflineSttModelType.senseVoice || OfflineSttModelType.paraformer =>
        tokensPath.isNotEmpty && singleModelPath.isNotEmpty,
      OfflineSttModelType.tinyAsr => singleModelPath.isNotEmpty,
    };
  }
}

/// Manages 100% offline speech & local LLM model files stored inside the
/// app's private documents directory or bundled in `assets/models/stt/`.
abstract final class LocalModelManager {
  static Future<Directory> sttDirectory() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'rofin_models', 'stt'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  static const String tinyAsrVadAsset = 'assets/models/tinyasr/silero_vad.onnx';

  /// Copies the bundled Silero VAD helper required by TinyASR into app storage.
  static Future<String> ensureTinyAsrVadAsset([Directory? directory]) async {
    final dir = directory ?? await sttDirectory();
    final dest = File(p.join(dir.path, 'silero_vad.onnx'));
    if (await dest.exists() && await dest.length() > 0) {
      return dest.path;
    }
    final data = await rootBundle.load(tinyAsrVadAsset);
    await dest.writeAsBytes(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      flush: true,
    );
    return dest.path;
  }

  static Future<Directory> llmDirectory() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'rofin_models', 'llm'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Checks if the app bundle already contains embedded offline STT models
  /// under `assets/models/stt/` and copies them to local storage if needed.
  static Future<AssistantConfig?> resolveBundledAssets(
    AssistantConfig current,
  ) async {
    if (current.hasConfiguredSttFiles) {
      return null;
    }
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      final sttAssets = manifest
          .listAssets()
          .where((key) => key.startsWith('assets/models/stt/'))
          .toList(growable: false);
      if (sttAssets.isEmpty) {
        return null;
      }

      final targetDir = await sttDirectory();
      final localFiles = <String>[];
      for (final assetKey in sttAssets) {
        final name = p.basename(assetKey);
        if (name.isEmpty) continue;
        final dest = File(p.join(targetDir.path, name));
        if (!await dest.exists()) {
          final data = await rootBundle.load(assetKey);
          await dest.writeAsBytes(
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
            flush: true,
          );
        }
        localFiles.add(dest.path);
      }

      final detected = detectSttFiles(localFiles);
      if (!detected.isValid) {
        return null;
      }

      return current.copyWith(
        sttModelType: detected.modelType,
        sttEncoderPath: detected.encoderPath,
        sttDecoderPath: detected.decoderPath,
        sttSingleModelPath: detected.singleModelPath,
        sttTokensPath: detected.tokensPath,
        sttVadPath: '',
      );
    } catch (_) {
      return null;
    }
  }

  /// Scans a user-picked local directory on the device, copies matching ONNX
  /// model & tokens files into Rofin's private directory, and returns the
  /// updated [AssistantConfig].
  static Future<AssistantConfig?> importSttDirectory({
    required String sourceDirectoryPath,
    required AssistantConfig current,
  }) async {
    final sourceDir = Directory(sourceDirectoryPath);
    if (!await sourceDir.exists()) {
      return null;
    }
    final entities = await sourceDir.list(followLinks: false).toList();
    final filePaths = entities
        .whereType<File>()
        .map((f) => f.path)
        .toList(growable: false);

    final detected = detectSttFiles(filePaths);
    if (!detected.isValid) {
      return null;
    }

    if (detected.modelType == OfflineSttModelType.tinyAsr) {
      return importTinyAsrFile(
        modelSourcePath: detected.singleModelPath,
        current: current,
      );
    }

    final destDir = await sttDirectory();
    await clearSttDirectory();

    Future<String> copyFile(String srcPath) async {
      if (srcPath.isEmpty) return '';
      final destPath = p.join(destDir.path, p.basename(srcPath));
      await File(srcPath).copy(destPath);
      return destPath;
    }

    final tokens = await copyFile(detected.tokensPath);
    final encoder = await copyFile(detected.encoderPath);
    final decoder = await copyFile(detected.decoderPath);
    final single = await copyFile(detected.singleModelPath);

    return current.copyWith(
      sttModelType: detected.modelType,
      sttEncoderPath: encoder,
      sttDecoderPath: decoder,
      sttSingleModelPath: single,
      sttTokensPath: tokens,
      sttVadPath: '',
    );
  }

  /// Imports individual Whisper files (`encoder`, `decoder`, `tokens.txt`).
  static Future<AssistantConfig> importWhisperFiles({
    required String encoderSourcePath,
    required String decoderSourcePath,
    required String tokensSourcePath,
    required AssistantConfig current,
  }) async {
    final destDir = await sttDirectory();
    await clearSttDirectory();

    final encoder = p.join(destDir.path, p.basename(encoderSourcePath));
    final decoder = p.join(destDir.path, p.basename(decoderSourcePath));
    final tokens = p.join(destDir.path, p.basename(tokensSourcePath));

    await File(encoderSourcePath).copy(encoder);
    await File(decoderSourcePath).copy(decoder);
    await File(tokensSourcePath).copy(tokens);

    return current.copyWith(
      sttModelType: OfflineSttModelType.whisper,
      sttEncoderPath: encoder,
      sttDecoderPath: decoder,
      sttSingleModelPath: '',
      sttTokensPath: tokens,
      sttVadPath: '',
    );
  }

  /// Imports a single-file ONNX model (`SenseVoice` or `Paraformer`) + `tokens.txt`.
  static Future<AssistantConfig> importSingleModelFiles({
    required OfflineSttModelType modelType,
    required String modelSourcePath,
    required String tokensSourcePath,
    required AssistantConfig current,
  }) async {
    final destDir = await sttDirectory();
    await clearSttDirectory();

    final model = p.join(destDir.path, p.basename(modelSourcePath));
    final tokens = p.join(destDir.path, p.basename(tokensSourcePath));

    await File(modelSourcePath).copy(model);
    await File(tokensSourcePath).copy(tokens);

    return current.copyWith(
      sttModelType: modelType,
      sttEncoderPath: '',
      sttDecoderPath: '',
      sttSingleModelPath: model,
      sttTokensPath: tokens,
      sttVadPath: '',
    );
  }

  /// Imports a TinyASR `.tzf` or `.tzf.gz` recognizer, decompressing gzip
  /// archives into app-private storage and attaching the bundled Silero VAD.
  static Future<AssistantConfig> importTinyAsrFile({
    required String modelSourcePath,
    required AssistantConfig current,
    Directory? directory,
  }) async {
    final source = File(modelSourcePath);
    if (!await source.exists()) {
      throw StateError('TinyASR model file does not exist');
    }
    final destDir = directory ?? await sttDirectory();
    if (directory == null) {
      await clearSttDirectory();
    } else {
      await destDir.create(recursive: true);
      for (final entity in destDir.listSync()) {
        if (entity is File) {
          await entity.delete();
        }
      }
    }

    final baseName = p.basename(modelSourcePath);
    final lower = baseName.toLowerCase();
    final uncompressedName = lower.endsWith('.gz')
        ? baseName.substring(0, baseName.length - 3)
        : baseName;
    final finalName = uncompressedName.toLowerCase().endsWith('.tzf')
        ? uncompressedName
        : '$uncompressedName.tzf';
    final destPath = p.join(destDir.path, finalName);
    if (lower.endsWith('.gz')) {
      final input = source.openRead();
      final output = File(destPath).openWrite();
      await input.transform(gzip.decoder).pipe(output);
    } else {
      await source.copy(destPath);
    }
    final raf = await File(destPath).open();
    final header = await raf.read(4);
    await raf.close();
    final magic = String.fromCharCodes(header);
    if (header.length < 4 ||
        !magic.startsWith('TZF') ||
        magic.codeUnitAt(3) < 0x31 ||
        magic.codeUnitAt(3) > 0x37) {
      await File(destPath).delete();
      throw StateError('Not a valid TinyASR .tzf model file');
    }
    final vadPath = await ensureTinyAsrVadAsset(destDir);
    final inferredLanguage = _inferTinyAsrLanguage(finalName);
    return current.copyWith(
      sttModelType: OfflineSttModelType.tinyAsr,
      sttEncoderPath: '',
      sttDecoderPath: '',
      sttSingleModelPath: destPath,
      sttTokensPath: '',
      sttVadPath: vadPath,
      sttLanguage: inferredLanguage.isEmpty
          ? current.sttLanguage
          : inferredLanguage,
    );
  }

  static String _inferTinyAsrLanguage(String fileName) {
    final name = p.basename(fileName).toLowerCase();
    if (RegExp(r'^ar(?![a-z])').hasMatch(name)) {
      return 'ar';
    }
    if (RegExp(r'^en(?![a-z])').hasMatch(name)) {
      return 'en';
    }
    return '';
  }

  /// Imports a local GGUF weight file from device storage.
  static Future<AssistantConfig> importLocalLlmFile({
    required String sourcePath,
    required AssistantConfig current,
  }) async {
    if (!isValidGgufModelFile(sourcePath)) {
      throw StateError('Selected file is not a valid GGUF model');
    }
    final destDir = await llmDirectory();
    if (await destDir.exists()) {
      for (final item in destDir.listSync()) {
        if (item is File) {
          await item.delete();
        }
      }
    }
    final destPath = p.join(destDir.path, p.basename(sourcePath));
    await File(sourcePath).copy(destPath);
    return current.copyWith(
      engineMode: AiEngineMode.hybridLocalLlm,
      localLlmModelPath: destPath,
    );
  }

  static Future<void> clearSttDirectory() async {
    final dir = await sttDirectory();
    if (!await dir.exists()) return;
    for (final entity in dir.listSync()) {
      if (entity is File) {
        await entity.delete();
      }
    }
  }

  static Future<void> clearLlmDirectory() async {
    final dir = await llmDirectory();
    if (!await dir.exists()) return;
    for (final entity in dir.listSync()) {
      if (entity is File) {
        await entity.delete();
      }
    }
  }

  static ModelDiscoveryResult detectSttFiles(List<String> filePaths) {
    String tokens = '';
    String tinyAsr = '';
    final encoders = <String>[];
    final decoders = <String>[];
    final singles = <String>[];

    for (final path in filePaths) {
      final name = p.basename(path).toLowerCase();
      if (name.endsWith('.tzf') || name.endsWith('.tzf.gz')) {
        tinyAsr = path;
      } else if (name.endsWith('tokens.txt')) {
        tokens = path;
      } else if (name.endsWith('.onnx')) {
        if (name.contains('encoder')) {
          encoders.add(path);
        } else if (name.contains('decoder')) {
          decoders.add(path);
        } else {
          singles.add(path);
        }
      }
    }

    String pickPreferred(List<String> list) {
      list.sort((a, b) {
        final aInt8 = p.basename(a).toLowerCase().contains('int8');
        final bInt8 = p.basename(b).toLowerCase().contains('int8');
        if (aInt8 != bInt8) return aInt8 ? -1 : 1;
        return a.compareTo(b);
      });
      return list.first;
    }

    if (tinyAsr.isNotEmpty) {
      return ModelDiscoveryResult(
        modelType: OfflineSttModelType.tinyAsr,
        singleModelPath: tinyAsr,
      );
    }

    if (tokens.isNotEmpty && encoders.isNotEmpty && decoders.isNotEmpty) {
      return ModelDiscoveryResult(
        modelType: OfflineSttModelType.whisper,
        encoderPath: pickPreferred(encoders),
        decoderPath: pickPreferred(decoders),
        tokensPath: tokens,
      );
    }

    if (tokens.isNotEmpty && singles.isNotEmpty) {
      final picked = pickPreferred(singles);
      final isParaformer = p
          .basename(picked)
          .toLowerCase()
          .contains('paraformer');
      return ModelDiscoveryResult(
        modelType: isParaformer
            ? OfflineSttModelType.paraformer
            : OfflineSttModelType.senseVoice,
        singleModelPath: picked,
        tokensPath: tokens,
      );
    }

    return const ModelDiscoveryResult();
  }
}
