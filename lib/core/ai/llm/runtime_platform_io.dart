import 'dart:ffi';
import 'dart:io';

/// Whether the native fllama backend can run on this platform.
bool get isNativeLlmRuntimeSupported =>
    Platform.isAndroid ||
    Platform.isIOS ||
    Platform.isLinux ||
    Platform.isMacOS ||
    Platform.isWindows;

/// Whether the current process ABI has a bundled fllama native library.
String get hostAbiName {
  final abi = Abi.current();
  return switch (abi) {
    Abi.androidArm => 'armeabi-v7a',
    Abi.androidArm64 => 'arm64-v8a',
    Abi.androidX64 => 'x86_64',
    Abi.linuxX64 => 'linux-x64',
    Abi.linuxArm64 => 'linux-arm64',
    Abi.macosArm64 => 'macos-arm64',
    Abi.windowsX64 => 'windows-x64',
    _ => abi.toString(),
  };
}

bool get isSupportedHostAbi {
  final abi = Abi.current();
  return abi == Abi.androidArm ||
      abi == Abi.androidArm64 ||
      abi == Abi.androidX64 ||
      abi == Abi.linuxX64 ||
      abi == Abi.linuxArm64 ||
      abi == Abi.macosArm64 ||
      abi == Abi.windowsX64;
}

/// Synchronous existence check for a user-imported model file.
bool modelFileExists(String path) => File(path).existsSync();

/// Current resident set size of the process, in bytes, when available.
int? currentRssBytes() {
  try {
    final rss = ProcessInfo.currentRss;
    if (rss > 0) {
      return rss;
    }
  } catch (_) {
    // Fall through to /proc on platforms where dart:io cannot report it.
  }
  return _rssFromProcStatm();
}

/// Peak resident set size of the process, in bytes, when available.
int? maxRssBytes() {
  try {
    final rss = ProcessInfo.maxRss;
    if (rss > 0) {
      return rss;
    }
  } catch (_) {}
  if (!Platform.isLinux && !Platform.isAndroid) {
    return null;
  }
  try {
    final lines = File('/proc/self/status').readAsLinesSync();
    for (final line in lines) {
      if (line.startsWith('VmHWM:')) {
        final parts = line.split(RegExp(r'\s+'));
        if (parts.length >= 2) {
          final kb = int.tryParse(parts[1]);
          if (kb != null && kb > 0) {
            return kb * 1024;
          }
        }
      }
    }
  } catch (_) {}
  return null;
}

int? _rssFromProcStatm() {
  if (!Platform.isLinux && !Platform.isAndroid) {
    return null;
  }
  try {
    final parts = File('/proc/self/statm')
        .readAsStringSync()
        .trim()
        .split(RegExp(r'\s+'));
    if (parts.length < 2) {
      return null;
    }
    final residentPages = int.tryParse(parts[1]);
    if (residentPages == null) {
      return null;
    }
    return residentPages * 4096;
  } catch (_) {
    return null;
  }
}

/// Process CPU time in seconds (user + system) from /proc/self/stat.
double? readProcessCpuSeconds() {
  if (!Platform.isLinux && !Platform.isAndroid) {
    return null;
  }
  try {
    final stat = File('/proc/self/stat').readAsStringSync();
    final close = stat.lastIndexOf(')');
    if (close < 0) {
      return null;
    }
    final fields = stat.substring(close + 1).trim().split(RegExp(r'\s+'));
    // After comm, index 11 is utime (field 14) and 12 is stime (field 15).
    if (fields.length <= 12) {
      return null;
    }
    final utime = int.tryParse(fields[11]);
    final stime = int.tryParse(fields[12]);
    if (utime == null || stime == null) {
      return null;
    }
    // Linux/Android userspace clock tick is 100 Hz.
    return (utime + stime) / 100.0;
  } catch (_) {
    return null;
  }
}

int? totalSystemMemoryBytes() => _readMeminfoBytes('MemTotal:');

int? availableSystemMemoryBytes() =>
    _readMeminfoBytes('MemAvailable:') ?? _readMeminfoBytes('MemFree:');

int? _readMeminfoBytes(String key) {
  if (!Platform.isLinux && !Platform.isAndroid) {
    return null;
  }
  try {
    final lines = File('/proc/meminfo').readAsLinesSync();
    for (final line in lines) {
      if (line.startsWith(key)) {
        final parts = line.split(RegExp(r'\s+'));
        if (parts.length >= 2) {
          final kb = int.tryParse(parts[1]);
          if (kb != null && kb > 0) {
            return kb * 1024;
          }
        }
      }
    }
  } catch (_) {}
  return null;
}

/// Best-effort free space on the filesystem containing [path], in bytes.
/// Uses `df -k` on Android/Linux; null when the probe is unavailable.
int? freeStorageBytes(String path) {
  if (!Platform.isAndroid && !Platform.isLinux) {
    return null;
  }
  try {
    final result = Process.runSync('df', <String>['-k', path]);
    if (result.exitCode != 0) {
      return null;
    }
    final lines = (result.stdout as String)
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    if (lines.length < 2) {
      return null;
    }
    final parts = lines.last.split(RegExp(r'\s+'));
    // POSIX df: Filesystem 1024-blocks Used Available Capacity Mounted on
    if (parts.length < 4) {
      return null;
    }
    final availableKb = int.tryParse(parts[3]);
    if (availableKb == null || availableKb < 0) {
      return null;
    }
    return availableKb * 1024;
  } catch (_) {
    return null;
  }
}

/// Size of a model file in bytes, or null when it cannot be read.
int? modelFileSizeBytes(String path) {
  try {
    final file = File(path);
    if (!file.existsSync()) {
      return null;
    }
    return file.lengthSync();
  } catch (_) {
    return null;
  }
}

/// Validates GGUF magic bytes and a conservative minimum size. This prevents
/// accidentally attaching a text/JSON file or a truncated download as a model.
bool isValidGgufModelFile(String path) {
  const minimumBytes = 1024 * 1024;
  try {
    final file = File(path);
    if (!file.existsSync() || file.lengthSync() < minimumBytes) {
      return false;
    }
    final raf = file.openSync();
    try {
      final header = raf.readSync(4);
      return header.length == 4 &&
          header[0] == 0x47 &&
          header[1] == 0x47 &&
          header[2] == 0x55 &&
          header[3] == 0x46;
    } finally {
      raf.closeSync();
    }
  } catch (_) {
    return false;
  }
}
