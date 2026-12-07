/// Web has no native llama.cpp backend in this spike.
bool get isNativeLlmRuntimeSupported => false;

/// Web cannot inspect the device filesystem.
bool modelFileExists(String path) => false;

int? currentRssBytes() => null;

int? maxRssBytes() => null;
