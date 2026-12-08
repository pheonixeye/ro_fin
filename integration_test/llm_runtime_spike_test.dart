import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:rofin/core/ai/ai_models.dart';
import 'package:rofin/core/ai/llm/fllama_local_llm_runtime.dart';
import 'package:rofin/core/ai/local_llm_adapter.dart';
import 'package:rofin/core/database/seed_service.dart';

/// On-device Phase 1 spike.
///
/// Run on a real low-memory Android device with an imported GGUF file:
///
/// ```sh
/// flutter test integration_test/llm_runtime_spike_test.dart \
///   -d <device-id> \
///   --dart-define=ROFIN_LLM_MODEL_PATH=/absolute/path/to/model.gguf
/// ```
///
/// The test prints cold and warm metrics (time to first token, total time,
/// tokens/second, RSS) and fails if the model cannot produce a command that
/// the existing [LocalLlmSchema] understands.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const modelPath = String.fromEnvironment('ROFIN_LLM_MODEL_PATH');

  testWidgets('local LLM returns a schema-valid bilingual command', (
    tester,
  ) async {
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
      options: const FllamaRuntimeOptions(),
      onMetrics: (metrics) => debugPrint('[spike] $metrics'),
    );

    addTearDown(runtime.dispose);

    expect(
      runtime.isReady,
      isTrue,
      reason: 'Model file not found at $modelPath',
    );

    const commands = <String>[
      'أضف 250 جنيه غداء اليوم',
      'spent 80 EGP on coffee today',
    ];

    for (var index = 0; index < commands.length; index++) {
      final input = commands[index];
      final raw = await runtime.completeJson(
        systemPrompt: LocalLlmSchema.buildSystemPrompt(
          context,
          userInput: input,
        ),
        userInput: input,
      );

      expect(raw, isNotNull, reason: 'No response for: $input');
      expect(
        jsonDecode(raw!),
        isA<Map<String, dynamic>>(),
        reason: 'Response was not a JSON object: $raw',
      );

      final parsed = LocalLlmSchema.parseJsonResponse(
        jsonText: raw,
        rawInput: input,
        context: context,
        engineSource: 'local_llm',
      );
      expect(parsed, isNotNull, reason: 'Schema parser rejected: $raw');

      debugPrint(
        '[spike] command $index (${index == 0 ? 'cold' : 'warm'}): $raw',
      );
    }
  });
}
