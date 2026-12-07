import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:rofin/core/ai/llm/fllama_local_llm_runtime.dart';

void main() {
  test('command schema is valid JSON and matches the parser fields', () {
    final decoded = jsonDecode(kRofinCommandJsonSchema);
    expect(decoded, isA<Map<String, dynamic>>());

    final schema = decoded as Map<String, dynamic>;
    expect(schema['type'], 'object');
    expect(schema['additionalProperties'], isFalse);

    final properties = schema['properties'] as Map<String, dynamic>;
    const parserFields = <String>[
      'intent',
      'type',
      'amount',
      'spaceId',
      'accountId',
      'toAccountId',
      'categoryId',
      'dateKey',
      'note',
      'metric',
      'groupBy',
      'startDateKey',
      'endDateKey',
      'latestOnly',
    ];

    expect(properties.keys, containsAll(parserFields));
    expect(schema['required'], containsAll(parserFields));
  });

  test('low-memory defaults stay inside the Phase 1 budget', () {
    const options = FllamaRuntimeOptions();
    expect(options.contextSize, lessThanOrEqualTo(1024));
    expect(options.maxTokens, lessThanOrEqualTo(192));
    expect(options.numGpuLayers, 0);
  });
}
