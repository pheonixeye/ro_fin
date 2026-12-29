import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:rofin/core/ai/tinyasr_ffi.dart';

/// Opt-in smoke test for the native TinyASR binding.
///
/// ```sh
/// fvm flutter test test/tinyasr_native_test.dart \
///   --dart-define=ROFIN_TINYASR_LIB_PATH=/path/to/libtinyasr.so \
///   --dart-define=ROFIN_TINYASR_MODEL=/path/to/ar.tzf \
///   --dart-define=ROFIN_TINYASR_VAD=/path/to/silero_vad.onnx
/// ```
///
/// Optionally pass `ROFIN_TINYASR_PCM_PATH` to a raw 16 kHz mono s16le file
/// and assert that it produces a non-empty transcript.
void main() {
  const libPath = String.fromEnvironment('ROFIN_TINYASR_LIB_PATH');
  const modelPath = String.fromEnvironment('ROFIN_TINYASR_MODEL');
  const vadPath = String.fromEnvironment('ROFIN_TINYASR_VAD');
  const pcmPath = String.fromEnvironment('ROFIN_TINYASR_PCM_PATH');

  test('native TinyASR loads and transcribes', () {
    if (libPath.isEmpty || modelPath.isEmpty || vadPath.isEmpty) {
      markTestSkipped(
        'Set ROFIN_TINYASR_LIB_PATH, ROFIN_TINYASR_MODEL and ROFIN_TINYASR_VAD',
      );
      return;
    }
    final bindings = TinyAsrBindings.open(libraryPath: libPath);
    expect(bindings.version, greaterThanOrEqualTo(10));
    final model = bindings.loadModel(asrPath: modelPath, vadPath: vadPath);
    addTearDown(model.dispose);
    expect(model.languages, isNotEmpty);
    final language = model.resolveLanguage('');
    expect(model.languages, contains(language));

    final silence = Float32List(16000 * 2);
    expect(model.transcribeFile(language: language, samples: silence), isEmpty);

    if (pcmPath.isNotEmpty) {
      final bytes = File(pcmPath).readAsBytesSync();
      final samples = Float32List(bytes.length ~/ 2);
      final data = ByteData.sublistView(bytes);
      for (var i = 0; i < samples.length; i++) {
        samples[i] = data.getInt16(i * 2, Endian.little) / 32768.0;
      }
      expect(
        model.transcribeFile(language: language, samples: samples),
        isNotEmpty,
      );
    }
  });
}
