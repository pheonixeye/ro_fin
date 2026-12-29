import 'dart:async';
import 'dart:convert';

import 'package:fllama_cpp/fllama_cpp.dart';
import 'package:flutter/foundation.dart';

import '../local_llm_adapter.dart';
import 'runtime_platform.dart';

/// Compile-time switch for the Phase 1 local-LLM spike.
///
/// The runtime is available by default when a local GGUF model is attached
/// and hybrid mode is selected. It can be disabled at build time with
/// `--dart-define=ROFIN_ENABLE_LLM_RUNTIME=false`.
const bool kEnableFllamaRuntime = bool.fromEnvironment(
  'ROFIN_ENABLE_LLM_RUNTIME',
  defaultValue: true,
);

/// JSON schema for the bilingual assistant command.
///
/// This mirrors [LocalLlmSchema.parseJsonResponse]. The schema is passed to
/// llama.cpp as an OpenAI `response_format` so even a 350M model can only emit
/// a structurally valid command.
const String kRofinCommandJsonSchema = r'''
{
  "type": "object",
  "additionalProperties": false,
  "required": [
    "intent",
    "type",
    "amount",
    "spaceId",
    "accountId",
    "toAccountId",
    "categoryId",
    "dateKey",
    "note",
    "metric",
    "groupBy",
    "startDateKey",
    "endDateKey",
    "latestOnly"
  ],
  "properties": {
    "intent": {
      "type": "string",
      "enum": ["add", "remove", "aggregate", "report", "help"]
    },
    "type": {
      "anyOf": [
        {"type": "string", "enum": ["expense", "income", "transfer"]},
        {"type": "null"}
      ]
    },
    "amount": {
      "anyOf": [{"type": "number"}, {"type": "null"}]
    },
    "spaceId": {
      "anyOf": [{"type": "string"}, {"type": "null"}]
    },
    "accountId": {
      "anyOf": [{"type": "string"}, {"type": "null"}]
    },
    "toAccountId": {
      "anyOf": [{"type": "string"}, {"type": "null"}]
    },
    "categoryId": {
      "anyOf": [{"type": "string"}, {"type": "null"}]
    },
    "dateKey": {
      "anyOf": [{"type": "string"}, {"type": "null"}]
    },
    "note": {"type": "string"},
    "metric": {
      "anyOf": [
        {
          "type": "string",
          "enum": [
            "sum",
            "count",
            "average",
            "max",
            "min",
            "net",
            "balance",
            "compare",
            "list"
          ]
        },
        {"type": "null"}
      ]
    },
    "groupBy": {
      "type": "string",
      "enum": ["none", "category", "space", "account", "month", "day"]
    },
    "startDateKey": {
      "anyOf": [{"type": "string"}, {"type": "null"}]
    },
    "endDateKey": {
      "anyOf": [{"type": "string"}, {"type": "null"}]
    },
    "latestOnly": {"type": "boolean"},
    "period": {
      "anyOf": [
        {
          "type": "string",
          "enum": [
            "today", "yesterday", "this_week", "last_week",
            "this_month", "last_month", "this_quarter", "last_quarter",
            "this_year", "last_year", "last_7_days", "last_30_days",
            "all_time", "custom"
          ]
        },
        {"type": "null"}
      ]
    },
    "comparePreviousPeriod": {"type": "boolean"},
    "compareSpaces": {"type": "boolean"},
    "comparisonStartDateKey": {
      "anyOf": [{"type": "string"}, {"type": "null"}]
    },
    "comparisonEndDateKey": {
      "anyOf": [{"type": "string"}, {"type": "null"}]
    },
    "minAmount": {
      "anyOf": [{"type": "number"}, {"type": "null"}]
    },
    "maxAmount": {
      "anyOf": [{"type": "number"}, {"type": "null"}]
    },
    "noteQuery": {
      "anyOf": [{"type": "string"}, {"type": "null"}]
    },
    "includeComparison": {"type": "boolean"},
    "includeBudgets": {"type": "boolean"}
  }
}
''';

/// Runtime options tuned for devices with 3 GB RAM or less.
class FllamaRuntimeOptions {
  const FllamaRuntimeOptions({
    this.contextSize = 1024,
    this.maxTokens = 192,
    this.numGpuLayers = 0,
    this.temperature = 0.1,
    this.topP = 0.9,
    this.repeatPenalty = 1.1,
    this.enableThinking,
    this.requestTimeout = const Duration(seconds: 60),
  });

  /// Small context keeps the KV cache inside the low-memory budget.
  final int contextSize;

  /// Commands are short JSON objects; 192 tokens is generous headroom.
  final int maxTokens;

  /// 0 keeps inference on the CPU, which is the safe default on Android.
  final int numGpuLayers;

  final double temperature;
  final double topP;
  final double repeatPenalty;

  /// `false` disables thinking on templates that support it (e.g. Qwen3).
  /// `null` leaves the model/template default untouched.
  final bool? enableThinking;

  /// Cancels the request and returns `null` instead of blocking the UI.
  final Duration requestTimeout;
}

/// Measurements recorded for one cold or warm inference run.
class LlmRuntimeMetrics {
  const LlmRuntimeMetrics({
    this.timeToFirstToken,
    this.totalTime,
    this.promptTokens,
    this.completionTokens,
    this.tokensPerSecond,
    this.rssBeforeBytes,
    this.rssAfterBytes,
    this.maxRssBytes,
    this.error,
    this.gpuLayers = 0,
    this.recordedAt,
  });

  /// Time until the first streamed token. On a cold run this includes the
  /// model load and prompt prefill.
  final Duration? timeToFirstToken;

  final Duration? totalTime;
  final int? promptTokens;
  final int? completionTokens;
  final double? tokensPerSecond;
  final int? rssBeforeBytes;
  final int? rssAfterBytes;
  final int? maxRssBytes;
  final String? error;
  final int gpuLayers;
  final DateTime? recordedAt;

  Map<String, Object?> toMap() => <String, Object?>{
    'timeToFirstTokenMs': timeToFirstToken?.inMilliseconds,
    'totalMs': totalTime?.inMilliseconds,
    'promptTokens': promptTokens,
    'completionTokens': completionTokens,
    'tokensPerSecond': tokensPerSecond,
    'rssBeforeBytes': rssBeforeBytes,
    'rssAfterBytes': rssAfterBytes,
    'maxRssBytes': maxRssBytes,
    'error': error,
    'gpuLayers': gpuLayers,
    'recordedAt': recordedAt?.toIso8601String(),
  };

  static LlmRuntimeMetrics? fromMap(Map<String, dynamic> map) {
    int? readIntValue(String key) {
      final value = map[key];
      return value is num ? value.toInt() : null;
    }

    double? readDoubleValue(String key) {
      final value = map[key];
      return value is num ? value.toDouble() : null;
    }

    int? readMs(String key) => readIntValue(key);

    final recordedRaw = map['recordedAt'];
    final recordedAt = recordedRaw is String
        ? DateTime.tryParse(recordedRaw)
        : null;
    final maxRss = readIntValue('maxRssBytes');
    final rssBefore = readIntValue('rssBeforeBytes');
    final rssAfter = readIntValue('rssAfterBytes');
    final promptTokens = readIntValue('promptTokens');
    final completionTokens = readIntValue('completionTokens');
    final tps = readDoubleValue('tokensPerSecond');
    final error = map['error'] is String ? map['error'] as String : null;
    if (maxRss == null &&
        rssBefore == null &&
        rssAfter == null &&
        promptTokens == null &&
        completionTokens == null &&
        tps == null &&
        error == null) {
      return null;
    }
    return LlmRuntimeMetrics(
      timeToFirstToken: readMs('timeToFirstTokenMs') == null
          ? null
          : Duration(milliseconds: readMs('timeToFirstTokenMs')!),
      totalTime: readMs('totalMs') == null
          ? null
          : Duration(milliseconds: readMs('totalMs')!),
      promptTokens: promptTokens,
      completionTokens: completionTokens,
      tokensPerSecond: tps,
      rssBeforeBytes: rssBefore,
      rssAfterBytes: rssAfter,
      maxRssBytes: maxRss,
      error: error,
      gpuLayers: readIntValue('gpuLayers') ?? 0,
      recordedAt: recordedAt,
    );
  }

  @override
  String toString() => 'LlmRuntimeMetrics(${jsonEncode(toMap())})';
}

/// Phase 1 llama.cpp runtime.
///
/// Model loading is performed lazily by llama.cpp on the first chat request, so
/// [timeToFirstToken] on a cold run is the real load + prefill cost. There is
/// no explicit unload in the fllama API today; the model stays in native
/// memory for the process lifetime. [dispose] only cancels an in-flight
/// request.
class FllamaLocalLlmRuntime implements LocalLlmRuntime {
  FllamaLocalLlmRuntime({
    required this.modelPath,
    this.options = const FllamaRuntimeOptions(),
    this.onMetrics,
  });

  final String modelPath;
  final FllamaRuntimeOptions options;
  final void Function(LlmRuntimeMetrics metrics)? onMetrics;

  bool _inFlight = false;
  int? _requestId;
  LlmRuntimeMetrics? _lastMetrics;

  /// True when the model file is present and the native backend can run.
  ///
  /// This intentionally does not require the model to be loaded yet: the
  /// hybrid engine checks [isReady] before deciding to escalate, and the
  /// actual load happens lazily inside [completeJson].
  @override
  bool get isReady =>
      modelPath.isNotEmpty &&
      isNativeLlmRuntimeSupported &&
      isValidGgufModelFile(modelPath);

  @override
  String? get loadedModelPath => modelPath.isEmpty ? null : modelPath;

  LlmRuntimeMetrics? get lastMetrics => _lastMetrics;

  @override
  Future<String?> completeJson({
    required String systemPrompt,
    required String userInput,
  }) async {
    if (!isReady || _inFlight) {
      return null;
    }

    _inFlight = true;
    final stopwatch = Stopwatch()..start();
    final rssBefore = currentRssBytes();
    final completer = Completer<String?>();

    String responseText = '';
    int? firstTokenMs;
    int? promptTokens;
    int? completionTokens;
    double? tokensPerSecond;
    String? errorText;
    int? requestId;

    try {
      final request = OpenAiRequest(
        messages: <Message>[
          Message(Role.system, systemPrompt),
          Message(Role.user, userInput),
        ],
        modelPath: modelPath,
        jsonSchema: kRofinCommandJsonSchema,
        contextSize: options.contextSize,
        maxTokens: options.maxTokens,
        numGpuLayers: options.numGpuLayers,
        temperature: options.temperature,
        topP: options.topP,
        repeatPenalty: options.repeatPenalty,
        enableThinking: options.enableThinking,
        logger: kDebugMode ? (line) => debugPrint('[fllama] $line') : null,
      );

      requestId = await fllamaChat(request, (
        response,
        responseJson,
        done,
        inferenceError,
      ) {
        if (response.isNotEmpty) {
          responseText = response;
          firstTokenMs ??= stopwatch.elapsedMilliseconds;
        }

        final timings = _readTimings(responseJson);
        promptTokens = timings.promptTokens ?? promptTokens;
        completionTokens = timings.completionTokens ?? completionTokens;
        tokensPerSecond = timings.tokensPerSecond ?? tokensPerSecond;

        if (!done) {
          return;
        }

        if (inferenceError != null) {
          errorText = inferenceError.message;
          if (!completer.isCompleted) {
            completer.complete(null);
          }
        } else if (!completer.isCompleted) {
          completer.complete(responseText.isEmpty ? null : responseText);
        }
      });
      _requestId = requestId;

      final result = await completer.future.timeout(
        options.requestTimeout,
        onTimeout: () {
          final id = _requestId ?? requestId;
          if (id != null) {
            fllamaCancelInference(id);
          }
          errorText = 'timed out after ${options.requestTimeout.inSeconds}s';
          return null;
        },
      );

      final elapsed = stopwatch.elapsed;
      final derivedTokensPerSecond =
          tokensPerSecond ??
          _estimateTokensPerSecond(
            completionTokens: completionTokens,
            firstTokenMs: firstTokenMs,
            totalMs: elapsed.inMilliseconds,
          );

      final metrics = LlmRuntimeMetrics(
        timeToFirstToken: firstTokenMs == null
            ? null
            : Duration(milliseconds: firstTokenMs!),
        totalTime: elapsed,
        promptTokens: promptTokens,
        completionTokens: completionTokens,
        tokensPerSecond: derivedTokensPerSecond,
        rssBeforeBytes: rssBefore,
        rssAfterBytes: currentRssBytes(),
        maxRssBytes: maxRssBytes(),
        error: errorText,
        gpuLayers: options.numGpuLayers,
        recordedAt: DateTime.now(),
      );
      _lastMetrics = metrics;
      onMetrics?.call(metrics);
      debugPrint('[fllama] $metrics');

      return result;
    } catch (error) {
      final elapsed = stopwatch.elapsed;
      final metrics = LlmRuntimeMetrics(
        timeToFirstToken: firstTokenMs == null
            ? null
            : Duration(milliseconds: firstTokenMs!),
        totalTime: elapsed,
        promptTokens: promptTokens,
        completionTokens: completionTokens,
        tokensPerSecond: tokensPerSecond,
        rssBeforeBytes: rssBefore,
        rssAfterBytes: currentRssBytes(),
        maxRssBytes: maxRssBytes(),
        error: error.toString(),
        gpuLayers: options.numGpuLayers,
        recordedAt: DateTime.now(),
      );
      _lastMetrics = metrics;
      onMetrics?.call(metrics);
      debugPrint('[fllama] inference failed: $error');
      return null;
    } finally {
      _inFlight = false;
      _requestId = null;
    }
  }

  /// Cancels a running request. Does not free the native model.
  @override
  void dispose() {
    final id = _requestId;
    if (id != null) {
      fllamaCancelInference(id);
    }
    _requestId = null;
  }
}

double? _estimateTokensPerSecond({
  required int? completionTokens,
  required int? firstTokenMs,
  required int totalMs,
}) {
  if (completionTokens == null || completionTokens <= 0) {
    return null;
  }
  final generationMs = totalMs - (firstTokenMs ?? 0);
  if (generationMs <= 0) {
    return null;
  }
  return completionTokens * 1000 / generationMs;
}

({int? promptTokens, int? completionTokens, double? tokensPerSecond})
_readTimings(String payload) {
  if (payload.isEmpty) {
    return (promptTokens: null, completionTokens: null, tokensPerSecond: null);
  }

  int? promptTokens;
  int? completionTokens;
  double? tokensPerSecond;

  try {
    final decoded = jsonDecode(payload);
    final chunks = decoded is List ? decoded : <dynamic>[decoded];
    for (final chunk in chunks) {
      if (chunk is! Map) {
        continue;
      }
      final timings = <dynamic>[
        chunk['timings'],
        if (chunk['usage'] is Map) (chunk['usage'] as Map)['timings'],
      ];
      for (final timing in timings) {
        if (timing is! Map) {
          continue;
        }
        promptTokens = _asInt(timing['prompt_n']) ?? promptTokens;
        completionTokens = _asInt(timing['predicted_n']) ?? completionTokens;
        final rate = timing['predicted_per_second'];
        if (rate is num) {
          tokensPerSecond = rate.toDouble();
        }
      }

      final usage = chunk['usage'];
      if (usage is Map) {
        promptTokens = _asInt(usage['prompt_tokens']) ?? promptTokens;
        completionTokens =
            _asInt(usage['completion_tokens']) ?? completionTokens;
      }
    }
  } catch (_) {
    // A malformed status chunk is not fatal; the text stream is the source of
    // truth for the command.
  }

  return (
    promptTokens: promptTokens,
    completionTokens: completionTokens,
    tokensPerSecond: tokensPerSecond,
  );
}

int? _asInt(Object? value) => value is num ? value.toInt() : null;
