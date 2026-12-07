import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rofin/core/ai/ai_models.dart';
import 'package:rofin/core/ai/llm/fllama_local_llm_runtime.dart';
import 'package:rofin/core/ai/local_llm_adapter.dart';
import 'package:rofin/core/database/seed_service.dart';

/// Desktop/VM smoke test for the Phase 1 runtime.
///
/// It is skipped unless a model path is supplied:
///
/// ```sh
/// LD_LIBRARY_PATH=build/native_assets/linux \
/// fvm flutter test test/llm_runtime_smoke_test.dart \
///   --dart-define=ROFIN_LLM_MODEL_PATH=/path/to/model.gguf
/// ```
///
/// The `LD_LIBRARY_PATH` entry is only needed for `flutter test` on desktop;
/// Android loads the native asset from the app bundle.
void main() {
  const modelPath = String.fromEnvironment('ROFIN_LLM_MODEL_PATH');

  test('local LLM runtime returns schema-valid commands', () async {
    if (modelPath.isEmpty) {
      markTestSkipped(
        'Set --dart-define=ROFIN_LLM_MODEL_PATH=/path/to/model.gguf',
      );
      return;
    }

    final context = AiContext(
      spaces: SeedService.defaultSpaces(),
      accounts: SeedService.defaultAccounts('EGP'),
      categories: SeedService.defaultCategories(),
      activeSpaceId: 'space_personal',
      currencyCode: 'EGP',
      locale: 'ar',
      now: DateTime.now(),
    );

    final runtime = FllamaLocalLlmRuntime(
      modelPath: modelPath,
      onMetrics: (metrics) => debugPrint('[spike] $metrics'),
    );
    addTearDown(runtime.dispose);

    const commands = <String>[
      'أضف 250 جنيه غداء اليوم',
      'spent 80 EGP on coffee today',
    ];

    for (var index = 0; index < commands.length; index++) {
      final input = commands[index];
      final raw = await runtime.completeJson(
        systemPrompt: LocalLlmSchema.buildSystemPrompt(context),
        userInput: input,
      );

      expect(raw, isNotNull, reason: 'No response for: $input');
      expect(jsonDecode(raw!), isA<Map<String, dynamic>>());
      debugPrint('[spike] ${index == 0 ? 'cold' : 'warm'} raw: $raw');

      final parsed = LocalLlmSchema.parseJsonResponse(
        jsonText: raw,
        rawInput: input,
        context: context,
        engineSource: 'local_llm',
      );
      expect(parsed, isNotNull, reason: 'Schema parser rejected: $raw');
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}
