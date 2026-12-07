import 'dart:io';

/// Whether the native fllama backend can run on this platform.
bool get isNativeLlmRuntimeSupported =>
    Platform.isAndroid ||
    Platform.isIOS ||
    Platform.isLinux ||
    Platform.isMacOS ||
    Platform.isWindows;

/// Synchronous existence check for a user-imported model file.
bool modelFileExists(String path) => File(path).existsSync();

/// Current resident set size of the process, in bytes, when available.
int? currentRssBytes() => ProcessInfo.currentRss;

/// Peak resident set size of the process, in bytes, when available.
int? maxRssBytes() => ProcessInfo.maxRss;
