/// Web has no native llama.cpp backend in this spike.
bool get isNativeLlmRuntimeSupported => false;

/// Web has no packaged ABI for the native runtime.
String get hostAbiName => '';

bool get isSupportedHostAbi => false;

/// Web cannot inspect the device filesystem.
bool modelFileExists(String path) => false;

int? freeStorageBytes(String path) => null;

int? currentRssBytes() => null;

int? maxRssBytes() => null;

double? readProcessCpuSeconds() => null;

int? totalSystemMemoryBytes() => null;

int? availableSystemMemoryBytes() => null;

int? modelFileSizeBytes(String path) => null;

bool isValidGgufModelFile(String path) => false;
