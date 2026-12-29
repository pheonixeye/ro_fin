import 'runtime_platform.dart';

/// A point-in-time process/device resource snapshot for the assistant UI.
class AiResourceSnapshot {
  const AiResourceSnapshot({
    required this.sampledAt,
    this.cpuPercent,
    this.rssBytes,
    this.maxRssBytes,
    this.availableMemoryBytes,
    this.totalMemoryBytes,
    this.gpuLayers = 0,
  });

  final DateTime sampledAt;

  /// Process CPU usage across all cores (100% = one fully used core).
  final double? cpuPercent;
  final int? rssBytes;
  final int? maxRssBytes;
  final int? availableMemoryBytes;
  final int? totalMemoryBytes;
  final int gpuLayers;

  bool get gpuOffloadEnabled => gpuLayers > 0;
}

/// Samples process CPU/RAM and device memory. CPU is derived from the delta
/// between consecutive samples, so the first sample has null CPU until a
/// second sample arrives.
class AiResourceSampler {
  AiResourceSampler({
    DateTime Function()? now,
    double? Function()? readCpuSeconds,
    int? Function()? readRssBytes,
    int? Function()? readMaxRssBytes,
    int? Function()? readAvailableMemoryBytes,
    int? Function()? readTotalMemoryBytes,
  }) : _now = now ?? DateTime.now,
       _readCpuSeconds = readCpuSeconds ?? readProcessCpuSeconds,
       _readRssBytes = readRssBytes ?? currentRssBytes,
       _readMaxRssBytes = readMaxRssBytes ?? maxRssBytes,
       _readAvailableMemoryBytes =
           readAvailableMemoryBytes ?? availableSystemMemoryBytes,
       _readTotalMemoryBytes = readTotalMemoryBytes ?? totalSystemMemoryBytes;

  final DateTime Function() _now;
  final double? Function() _readCpuSeconds;
  final int? Function() _readRssBytes;
  final int? Function() _readMaxRssBytes;
  final int? Function() _readAvailableMemoryBytes;
  final int? Function() _readTotalMemoryBytes;

  double? _lastCpuSeconds;
  DateTime? _lastSampleAt;

  AiResourceSnapshot sample({int gpuLayers = 0}) {
    final now = _now();
    final cpuSeconds = _readCpuSeconds();
    double? cpuPercent;
    if (cpuSeconds != null &&
        _lastCpuSeconds != null &&
        _lastSampleAt != null) {
      final elapsedMs = now.difference(_lastSampleAt!).inMicroseconds;
      if (elapsedMs > 0) {
        final deltaSeconds = cpuSeconds - _lastCpuSeconds!;
        if (deltaSeconds >= 0) {
          cpuPercent = (deltaSeconds * 1000000 / elapsedMs * 100).clamp(
            0.0,
            999.0,
          );
        }
      }
    }
    if (cpuSeconds != null) {
      _lastCpuSeconds = cpuSeconds;
      _lastSampleAt = now;
    }
    return AiResourceSnapshot(
      sampledAt: now,
      cpuPercent: cpuPercent,
      rssBytes: _readRssBytes(),
      maxRssBytes: _readMaxRssBytes(),
      availableMemoryBytes: _readAvailableMemoryBytes(),
      totalMemoryBytes: _readTotalMemoryBytes(),
      gpuLayers: gpuLayers,
    );
  }
}
