/// Availability of the optional local LLM runtime.
enum LocalLlmAvailability {
  disabledByBuild,
  unsupportedDevice,
  noModel,
  missingModel,
  invalidModel,
  lowMemory,
  insufficientStorage,
  ready,
}

class LlmCapabilityInfo {
  const LlmCapabilityInfo({
    required this.status,
    this.modelPath = '',
    this.modelFileBytes,
    this.requiredMemoryBytes,
    this.availableMemoryBytes,
    this.totalMemoryBytes,
    this.freeStorageBytes,
    this.requiredStorageBytes,
    this.abiName = '',
  });

  final LocalLlmAvailability status;
  final String modelPath;
  final int? modelFileBytes;
  final int? requiredMemoryBytes;
  final int? availableMemoryBytes;
  final int? totalMemoryBytes;
  final int? freeStorageBytes;
  final int? requiredStorageBytes;
  final String abiName;

  bool get isReady => status == LocalLlmAvailability.ready;
}

/// Estimates the memory a GGUF model needs: weights + KV/cache/runtime headroom.
/// The estimate is intentionally conservative for low-memory phones.
int requiredLlmMemoryBytes(int modelFileBytes) {
  // ~1.6x weights for loader/context/runtime buffers + 96 MiB safety margin.
  return (modelFileBytes * 1.6).round() + (96 * 1024 * 1024);
}

/// Free space that must remain available after the model is already imported.
/// The model itself is memory-mapped from app storage, but Android needs
/// headroom for page cache, logs, and app data while inference runs.
int requiredLlmStorageBytes(int modelFileBytes) => 128 * 1024 * 1024;

/// Pure capability gate used by providers and tests.
LlmCapabilityInfo evaluateLocalLlmCapability({
  required bool runtimeEnabledByBuild,
  required bool nativeRuntimeSupported,
  required String modelPath,
  required bool modelFileExists,
  required bool validGgufFile,
  required int? modelFileBytes,
  required int? availableMemoryBytes,
  required int? totalMemoryBytes,
  bool hostAbiSupported = true,
  String abiName = '',
  int? freeStorageBytes,
}) {
  if (!runtimeEnabledByBuild) {
    return const LlmCapabilityInfo(
      status: LocalLlmAvailability.disabledByBuild,
    );
  }
  if (!nativeRuntimeSupported || !hostAbiSupported) {
    return LlmCapabilityInfo(
      status: LocalLlmAvailability.unsupportedDevice,
      abiName: abiName,
    );
  }
  if (modelPath.trim().isEmpty) {
    return LlmCapabilityInfo(
      status: LocalLlmAvailability.noModel,
      abiName: abiName,
    );
  }
  if (!modelFileExists || modelFileBytes == null) {
    return LlmCapabilityInfo(
      status: LocalLlmAvailability.missingModel,
      modelPath: modelPath,
      abiName: abiName,
    );
  }
  if (!validGgufFile) {
    return LlmCapabilityInfo(
      status: LocalLlmAvailability.invalidModel,
      modelPath: modelPath,
      modelFileBytes: modelFileBytes,
      availableMemoryBytes: availableMemoryBytes,
      totalMemoryBytes: totalMemoryBytes,
      abiName: abiName,
    );
  }
  final required = requiredLlmMemoryBytes(modelFileBytes);
  if (availableMemoryBytes != null &&
      availableMemoryBytes > 0 &&
      availableMemoryBytes < required) {
    return LlmCapabilityInfo(
      status: LocalLlmAvailability.lowMemory,
      modelPath: modelPath,
      modelFileBytes: modelFileBytes,
      requiredMemoryBytes: required,
      availableMemoryBytes: availableMemoryBytes,
      totalMemoryBytes: totalMemoryBytes,
      abiName: abiName,
    );
  }
  final requiredStorage = requiredLlmStorageBytes(modelFileBytes);
  if (freeStorageBytes != null && freeStorageBytes < requiredStorage) {
    return LlmCapabilityInfo(
      status: LocalLlmAvailability.insufficientStorage,
      modelPath: modelPath,
      modelFileBytes: modelFileBytes,
      requiredMemoryBytes: required,
      availableMemoryBytes: availableMemoryBytes,
      totalMemoryBytes: totalMemoryBytes,
      freeStorageBytes: freeStorageBytes,
      requiredStorageBytes: requiredStorage,
      abiName: abiName,
    );
  }
  return LlmCapabilityInfo(
    status: LocalLlmAvailability.ready,
    modelPath: modelPath,
    modelFileBytes: modelFileBytes,
    requiredMemoryBytes: required,
    availableMemoryBytes: availableMemoryBytes,
    totalMemoryBytes: totalMemoryBytes,
    freeStorageBytes: freeStorageBytes,
    requiredStorageBytes: requiredStorage,
    abiName: abiName,
  );
}
