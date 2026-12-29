import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rofin/core/ai/assistant_settings.dart';
import 'package:rofin/core/ai/local_model_manager.dart';
import 'package:rofin/core/ai/model_catalog.dart';
import 'package:rofin/core/ai/tinyasr_ffi.dart';

void main() {
  group('TinyASR language resolution', () {
    test('matches explicit language and dialect variants', () {
      const languages = <String>['ar', 'ar-EG', 'ar-Gulf'];
      expect(
        resolveTinyAsrLanguage(supported: languages, requested: 'ar'),
        'ar',
      );
      expect(
        resolveTinyAsrLanguage(supported: languages, requested: 'ar_eg'),
        'ar-EG',
      );
      const english = <String>['en', 'ru', 'uk'];
      expect(resolveTinyAsrLanguage(supported: english, requested: 'EN'), 'en');
    });

    test('Auto prefers Arabic then English then the first model language', () {
      expect(
        resolveTinyAsrLanguage(
          supported: const <String>['ru', 'uk', 'en'],
          requested: '',
        ),
        'en',
      );
      expect(
        resolveTinyAsrLanguage(
          supported: const <String>['ar-EG', 'ar'],
          requested: '',
        ),
        'ar-EG',
      );
      expect(
        resolveTinyAsrLanguage(
          supported: const <String>['ru', 'uk'],
          requested: '',
        ),
        'ru',
      );
    });

    test('rejects a language the model does not contain', () {
      expect(
        () => resolveTinyAsrLanguage(
          supported: const <String>['ar', 'ar-EG'],
          requested: 'en',
        ),
        throwsA(isA<TinyAsrException>()),
      );
    });
  });

  group('TinyASR configuration and discovery', () {
    test('config persists model type and VAD path', () {
      const config = AssistantConfig(
        sttModelType: OfflineSttModelType.tinyAsr,
        sttSingleModelPath: '/models/ar.tzf',
        sttVadPath: '/models/silero_vad.onnx',
        sttLanguage: 'ar',
      );
      final restored = AssistantConfig.fromMap(config.toMap());
      expect(restored.sttModelType, OfflineSttModelType.tinyAsr);
      expect(restored.sttSingleModelPath, '/models/ar.tzf');
      expect(restored.sttVadPath, '/models/silero_vad.onnx');
      expect(restored.sttLanguage, 'ar');
      expect(restored.sttSignature, config.sttSignature);
    });

    test('configured TinyASR requires both recognizer and VAD files', () async {
      final dir = await Directory.systemTemp.createTemp('tinyasr_cfg_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final model = File('${dir.path}/ar.tzf')..writeAsBytesSync(<int>[1]);
      final vad = File('${dir.path}/silero_vad.onnx')
        ..writeAsBytesSync(<int>[1]);
      final config = AssistantConfig(
        sttModelType: OfflineSttModelType.tinyAsr,
        sttSingleModelPath: model.path,
        sttVadPath: vad.path,
      );
      expect(config.hasConfiguredSttFiles, isTrue);
      await vad.delete();
      expect(config.hasConfiguredSttFiles, isFalse);
    });

    test('detectSttFiles recognizes .tzf and .tzf.gz TinyASR models', () {
      for (final name in const <String>[
        'ar.tzf',
        'ar.tzf.gz',
        'en-ru-uk.tzf.gz',
      ]) {
        final detected = LocalModelManager.detectSttFiles(<String>[
          '/storage/emulated/0/Download/$name',
        ]);
        expect(detected.isValid, isTrue, reason: name);
        expect(detected.modelType, OfflineSttModelType.tinyAsr, reason: name);
        expect(detected.singleModelPath, endsWith(name));
      }
    });

    test('imports a gzipped TZF model and attaches bundled VAD', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final dir = await Directory.systemTemp.createTemp('tinyasr_import_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final source = File('${dir.path}/ar.tzf.gz');
      final payload = <int>[0x54, 0x5a, 0x46, 0x37, ...List<int>.filled(64, 0)];
      await source.writeAsBytes(gzip.encode(payload));
      final target = Directory('${dir.path}/stt');
      final config = await LocalModelManager.importTinyAsrFile(
        modelSourcePath: source.path,
        current: const AssistantConfig(),
        directory: target,
      );
      expect(config.sttModelType, OfflineSttModelType.tinyAsr);
      expect(config.sttSingleModelPath, endsWith('ar.tzf'));
      expect(config.sttTokensPath, isEmpty);
      expect(config.sttLanguage, 'ar');
      expect(config.sttVadPath, endsWith('silero_vad.onnx'));
      expect(
        File(config.sttSingleModelPath).readAsBytesSync().sublist(0, 4),
        <int>[0x54, 0x5a, 0x46, 0x37],
      );
      expect(File(config.sttVadPath).lengthSync(), greaterThan(1000000));
      expect(config.hasConfiguredSttFiles, isTrue);
    });

    test('rejects a gzip file that is not a TZF model', () async {
      final dir = await Directory.systemTemp.createTemp('tinyasr_bad_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final source = File('${dir.path}/ar.tzf.gz');
      await source.writeAsBytes(gzip.encode(<int>[1, 2, 3, 4, 5, 6]));
      await expectLater(
        LocalModelManager.importTinyAsrFile(
          modelSourcePath: source.path,
          current: const AssistantConfig(),
          directory: Directory('${dir.path}/stt'),
        ),
        throwsStateError,
      );
    });

    test('catalog exposes Arabic and English TinyASR choices', () {
      for (final id in const <String>['tinyasr_ar', 'tinyasr_en']) {
        final entry = ModelCatalog.byId(id);
        expect(entry, isNotNull, reason: id);
        expect(entry!.kind, ModelCatalogKind.tinyAsr);
        expect(entry.sttModelType, OfflineSttModelType.tinyAsr);
        expect(entry.licenseLabel, 'Apache-2.0');
        expect(entry.files.single, endsWith('.tzf.gz'));
        final detected = LocalModelManager.detectSttFiles(<String>[
          '/storage/emulated/0/Download/${entry.files.single}',
        ]);
        expect(detected.modelType, OfflineSttModelType.tinyAsr, reason: id);
      }
      expect(ModelCatalog.byId('tinyasr_ar')!.recommended, isTrue);
    });
  });
}
