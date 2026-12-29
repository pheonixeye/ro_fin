import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:record/record.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'assistant_settings.dart';
import 'tinyasr_ffi.dart';

class VoiceTranscriptionResult {
  const VoiceTranscriptionResult({required this.text, required this.duration});

  final String text;
  final Duration duration;
}

class VoiceSttException implements Exception {
  const VoiceSttException(this.code, [this.details]);

  final VoiceSttErrorCode code;
  final String? details;

  @override
  String toString() => 'VoiceSttException($code, $details)';
}

enum VoiceSttErrorCode {
  permissionDenied,
  modelNotConfigured,
  modelLoadFailed,
  recordingTooShort,
  transcriptionFailed,
}

abstract class VoiceSttBackend {
  Stream<double> get amplitudeStream;

  Future<bool> hasPermission();
  Future<void> prepareModel(AssistantConfig config);
  Future<void> startRecording();
  Future<VoiceTranscriptionResult> stopAndTranscribe(AssistantConfig config);
  Future<void> cancelRecording();
  Future<void> dispose();
}

/// Embedded 100% offline speech-to-text backend powered by `record` (16kHz PCM)
/// and `sherpa_onnx` running in a dedicated background isolate.
class SherpaOnnxVoiceBackend implements VoiceSttBackend {
  SherpaOnnxVoiceBackend();

  final AudioRecorder _recorder = AudioRecorder();
  final StreamController<double> _amplitudeController =
      StreamController<double>.broadcast();

  StreamSubscription<Uint8List>? _audioSub;
  StreamSubscription<Amplitude>? _ampSub;
  BytesBuilder? _pcmBuffer;
  DateTime? _startedAt;

  _SttWorker? _worker;
  String? _loadedSignature;

  @override
  Stream<double> get amplitudeStream => _amplitudeController.stream;

  @override
  Future<bool> hasPermission() => _recorder.hasPermission();

  @override
  Future<void> prepareModel(AssistantConfig config) async {
    if (!config.hasConfiguredSttFiles) {
      throw const VoiceSttException(VoiceSttErrorCode.modelNotConfigured);
    }
    if (_worker != null && _loadedSignature == config.sttSignature) {
      return;
    }
    await _releaseWorker();

    try {
      if (config.sttModelType == OfflineSttModelType.tinyAsr) {
        _worker = await _TinyAsrWorker.spawn(
          asrPath: config.sttSingleModelPath,
          vadPath: config.sttVadPath,
          language: config.sttLanguage,
        );
      } else {
        final recognizerConfig = _buildRecognizerConfig(config);
        _worker = await _SherpaWorker.spawn(recognizerConfig);
      }
      _loadedSignature = config.sttSignature;
    } catch (error) {
      _loadedSignature = null;
      throw VoiceSttException(
        VoiceSttErrorCode.modelLoadFailed,
        error.toString(),
      );
    }
  }

  @override
  Future<void> startRecording() async {
    final granted = await _recorder.hasPermission();
    if (!granted) {
      throw const VoiceSttException(VoiceSttErrorCode.permissionDenied);
    }

    await _cleanupRecordingSubscriptions();
    _pcmBuffer = BytesBuilder(copy: false);
    _startedAt = DateTime.now();

    const recordConfig = RecordConfig(
      encoder: AudioEncoder.pcm16bits,
      sampleRate: 16000,
      numChannels: 1,
      // Raw speech is more accurate for Whisper than processed audio. The
      // built-in AGC/NS/AEC effects can distort or suppress short commands.
      autoGain: false,
      noiseSuppress: false,
      echoCancel: false,
      androidConfig: AndroidRecordConfig(
        audioSource: AndroidAudioSource.voiceRecognition,
        manageBluetooth: false,
      ),
    );

    final stream = await _recorder.startStream(recordConfig);
    _audioSub = stream.listen((chunk) {
      _pcmBuffer?.add(chunk);
    }, onError: (_) {});

    _ampSub = _recorder
        .onAmplitudeChanged(const Duration(milliseconds: 90))
        .listen((amp) {
          // Normalize dBFS (-60..0) to 0..1 for UI level meter.
          final level = ((amp.current + 60.0) / 60.0).clamp(0.0, 1.0);
          if (!_amplitudeController.isClosed) {
            _amplitudeController.add(level);
          }
        });
  }

  @override
  Future<VoiceTranscriptionResult> stopAndTranscribe(
    AssistantConfig config,
  ) async {
    final startedAt = _startedAt ?? DateTime.now();
    final duration = DateTime.now().difference(startedAt);

    await _cleanupRecordingSubscriptions();
    try {
      if (await _recorder.isRecording()) {
        await _recorder.stop();
      }
    } catch (_) {}

    final rawBytes = _pcmBuffer?.takeBytes() ?? Uint8List(0);
    _pcmBuffer = null;
    _startedAt = null;
    if (!_amplitudeController.isClosed) {
      _amplitudeController.add(0.0);
    }

    // Require at least ~0.25s of 16kHz 16-bit mono PCM (8000 bytes).
    if (rawBytes.length < 8000) {
      throw const VoiceSttException(VoiceSttErrorCode.recordingTooShort);
    }

    await prepareModel(config);
    final worker = _worker;
    if (worker == null) {
      throw const VoiceSttException(VoiceSttErrorCode.modelLoadFailed);
    }

    final samples = normalizePcmSamples(pcm16ToFloat32(rawBytes));

    try {
      final transcript = await worker.transcribe(samples, 16000);
      return VoiceTranscriptionResult(
        text: transcript.trim(),
        duration: duration,
      );
    } catch (error) {
      throw VoiceSttException(
        VoiceSttErrorCode.transcriptionFailed,
        error.toString(),
      );
    } finally {
      // Release the STT model before the assistant invokes the local LLM;
      // this keeps peak RAM lower on 2–3 GB phones.
      await _releaseWorker();
    }
  }

  @override
  Future<void> cancelRecording() async {
    await _cleanupRecordingSubscriptions();
    await _releaseWorker();
    _pcmBuffer = null;
    _startedAt = null;
    try {
      if (await _recorder.isRecording()) {
        await _recorder.stop();
      }
    } catch (_) {}
    if (!_amplitudeController.isClosed) {
      _amplitudeController.add(0.0);
    }
  }

  @override
  Future<void> dispose() async {
    await cancelRecording();
    await _releaseWorker();
    await _recorder.dispose();
    await _amplitudeController.close();
  }

  Future<void> _cleanupRecordingSubscriptions() async {
    await _audioSub?.cancel();
    _audioSub = null;
    await _ampSub?.cancel();
    _ampSub = null;
  }

  Future<void> _releaseWorker() async {
    await _worker?.dispose();
    _worker = null;
    _loadedSignature = null;
  }

  sherpa.OfflineRecognizerConfig _buildRecognizerConfig(
    AssistantConfig config,
  ) {
    final modelConfig = switch (config.sttModelType) {
      OfflineSttModelType.whisper => sherpa.OfflineModelConfig(
        whisper: sherpa.OfflineWhisperModelConfig(
          encoder: config.sttEncoderPath,
          decoder: config.sttDecoderPath,
          language: config.sttLanguage,
          task: 'transcribe',
        ),
        tokens: config.sttTokensPath,
        modelType: 'whisper',
        numThreads: 2,
        debug: false,
      ),
      OfflineSttModelType.senseVoice => sherpa.OfflineModelConfig(
        senseVoice: sherpa.OfflineSenseVoiceModelConfig(
          model: config.sttSingleModelPath,
          language: config.sttLanguage.isEmpty ? 'auto' : config.sttLanguage,
          useInverseTextNormalization: true,
        ),
        tokens: config.sttTokensPath,
        numThreads: 2,
        debug: false,
      ),
      OfflineSttModelType.paraformer => sherpa.OfflineModelConfig(
        paraformer: sherpa.OfflineParaformerModelConfig(
          model: config.sttSingleModelPath,
        ),
        tokens: config.sttTokensPath,
        modelType: 'paraformer',
        numThreads: 2,
        debug: false,
      ),
      OfflineSttModelType.tinyAsr => throw UnsupportedError(
        'TinyASR uses its own native worker',
      ),
    };

    return sherpa.OfflineRecognizerConfig(model: modelConfig);
  }
}

/// Boosts quiet recordings up to [maxGain] so Whisper receives a healthy
/// signal level, without attenuating or clipping loud speech.
Float32List normalizePcmSamples(
  Float32List samples, {
  double targetPeak = 0.9,
  double maxGain = 4.0,
}) {
  if (samples.isEmpty) {
    return samples;
  }
  var peak = 0.0;
  for (final sample in samples) {
    final magnitude = sample.abs();
    if (magnitude > peak) {
      peak = magnitude;
    }
  }
  if (peak <= 0.0001 || peak >= targetPeak) {
    return samples;
  }
  final gain = (targetPeak / peak).clamp(1.0, maxGain).toDouble();
  if (gain <= 1.001) {
    return samples;
  }
  for (var i = 0; i < samples.length; i++) {
    samples[i] = (samples[i] * gain).clamp(-1.0, 1.0);
  }
  return samples;
}

/// Converts raw little-endian 16-bit signed PCM bytes into normalized
/// `[-1.0, 1.0]` mono [Float32List] samples expected by `sherpa_onnx`.
Float32List pcm16ToFloat32(Uint8List bytes) {
  final sampleCount = bytes.length ~/ 2;
  final out = Float32List(sampleCount);
  final data = ByteData.sublistView(bytes);
  for (var i = 0; i < sampleCount; i++) {
    final sample = data.getInt16(i * 2, Endian.little);
    out[i] = sample / 32768.0;
  }
  return out;
}

abstract class _SttWorker {
  Future<String> transcribe(Float32List samples, int sampleRate);
  Future<void> dispose();
}

class _SherpaWorker implements _SttWorker {
  _SherpaWorker._(this._isolate, this._sendPort);

  final Isolate _isolate;
  final SendPort _sendPort;

  static Future<_SherpaWorker> spawn(
    sherpa.OfflineRecognizerConfig config,
  ) async {
    final readyPort = ReceivePort();
    final isolate = await Isolate.spawn(_workerEntry, (
      readyPort.sendPort,
      config,
    ));
    final firstMsg = await readyPort.first;
    readyPort.close();

    if (firstMsg is SendPort) {
      return _SherpaWorker._(isolate, firstMsg);
    }
    isolate.kill(priority: Isolate.immediate);
    throw StateError(firstMsg?.toString() ?? 'Failed to start STT worker');
  }

  @override
  Future<String> transcribe(Float32List samples, int sampleRate) async {
    final replyPort = ReceivePort();
    _sendPort.send(('transcribe', samples, sampleRate, replyPort.sendPort));
    final result = await replyPort.first;
    replyPort.close();
    if (result is String) {
      return result;
    }
    throw StateError(result?.toString() ?? 'Transcription error');
  }

  @override
  Future<void> dispose() async {
    final replyPort = ReceivePort();
    _sendPort.send(('dispose', replyPort.sendPort));
    await replyPort.first.timeout(
      const Duration(seconds: 2),
      onTimeout: () => null,
    );
    replyPort.close();
    _isolate.kill(priority: Isolate.immediate);
  }

  static void _workerEntry((SendPort, sherpa.OfflineRecognizerConfig) init) {
    final (callerPort, config) = init;
    sherpa.OfflineRecognizer? recognizer;
    try {
      sherpa.initBindings();
      recognizer = sherpa.OfflineRecognizer(config);
    } catch (error) {
      callerPort.send('init_error:$error');
      return;
    }

    final commandPort = ReceivePort();
    callerPort.send(commandPort.sendPort);

    commandPort.listen((message) {
      if (message is (String, SendPort) && message.$1 == 'dispose') {
        recognizer?.free();
        recognizer = null;
        commandPort.close();
        message.$2.send(true);
        return;
      }

      if (message is (String, Object?, Object?, Object?)) {
        final (op, arg1, arg2, arg3) = message;
        if (op == 'transcribe' &&
            arg1 is Float32List &&
            arg2 is int &&
            arg3 is SendPort) {
          final rec = recognizer;
          if (rec == null) {
            arg3.send(StateError('Recognizer already freed'));
            return;
          }
          sherpa.OfflineStream? stream;
          try {
            stream = rec.createStream();
            stream.acceptWaveform(samples: arg1, sampleRate: arg2);
            rec.decode(stream);
            final text = rec.getResult(stream).text;
            arg3.send(text);
          } catch (error) {
            arg3.send(StateError(error.toString()));
          } finally {
            stream?.free();
          }
        }
      }
    });
  }
}

class _TinyAsrWorker implements _SttWorker {
  _TinyAsrWorker._(this._isolate, this._sendPort);

  final Isolate _isolate;
  final SendPort _sendPort;

  static Future<_TinyAsrWorker> spawn({
    required String asrPath,
    required String vadPath,
    required String language,
  }) async {
    final readyPort = ReceivePort();
    final isolate = await Isolate.spawn(_workerEntry, (
      readyPort.sendPort,
      asrPath,
      vadPath,
      language,
    ));
    final firstMsg = await readyPort.first;
    readyPort.close();

    if (firstMsg is SendPort) {
      return _TinyAsrWorker._(isolate, firstMsg);
    }
    isolate.kill(priority: Isolate.immediate);
    final message = firstMsg?.toString() ?? 'Failed to start TinyASR worker';
    throw StateError(
      message.startsWith('init_error:')
          ? message.substring('init_error:'.length)
          : message,
    );
  }

  @override
  Future<String> transcribe(Float32List samples, int sampleRate) async {
    if (sampleRate != 16000) {
      throw StateError('TinyASR expects 16 kHz audio, got $sampleRate Hz');
    }
    final replyPort = ReceivePort();
    _sendPort.send(('transcribe', samples, replyPort.sendPort));
    final result = await replyPort.first.timeout(
      const Duration(seconds: 120),
      onTimeout: () => StateError('TinyASR transcription timed out'),
    );
    replyPort.close();
    if (result is String) {
      return result;
    }
    throw StateError(result?.toString() ?? 'TinyASR transcription error');
  }

  @override
  @override
  Future<void> dispose() async {
    final replyPort = ReceivePort();
    _sendPort.send(('dispose', replyPort.sendPort));
    await replyPort.first.timeout(
      const Duration(seconds: 2),
      onTimeout: () => null,
    );
    replyPort.close();
    _isolate.kill(priority: Isolate.immediate);
  }

  static void _workerEntry((SendPort, String, String, String) init) {
    final (callerPort, asrPath, vadPath, language) = init;
    TinyAsrModel? model;
    late final String resolvedLanguage;
    try {
      final bindings = TinyAsrBindings.open();
      model = bindings.loadModel(asrPath: asrPath, vadPath: vadPath);
      resolvedLanguage = model.resolveLanguage(language);
    } catch (error) {
      model?.dispose();
      callerPort.send('init_error:$error');
      return;
    }

    final commandPort = ReceivePort();
    callerPort.send(commandPort.sendPort);

    commandPort.listen((message) {
      if (message is (String, SendPort) && message.$1 == 'dispose') {
        model?.dispose();
        model = null;
        commandPort.close();
        message.$2.send(true);
        return;
      }
      if (message is (String, Object?, Object?)) {
        final (op, arg1, arg2) = message;
        if (op == 'transcribe' && arg1 is Float32List && arg2 is SendPort) {
          try {
            final text = model!.transcribeFile(
              language: resolvedLanguage,
              samples: arg1,
              beam: 4,
            );
            arg2.send(text);
          } catch (error) {
            arg2.send(StateError(error.toString()));
          }
        }
      }
    });
  }
}
