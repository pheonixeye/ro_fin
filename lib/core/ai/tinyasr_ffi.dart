import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// Raised when TinyASR's native library rejects a model or transcription.
class TinyAsrException implements Exception {
  const TinyAsrException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Resolves the single language passed to TinyASR for a recognition.
///
/// TinyASR deliberately recognizes exactly one language per run. When the
/// user left the app setting on Auto, prefer the app's two primary languages
/// (Arabic, then English) and otherwise fall back to the model's first code.
String resolveTinyAsrLanguage({
  required List<String> supported,
  required String requested,
}) {
  if (supported.isEmpty) {
    throw const TinyAsrException('TinyASR model reports no languages.');
  }
  String normalize(String code) =>
      code.trim().toLowerCase().replaceAll('_', '-');
  final wanted = normalize(requested);
  if (wanted.isNotEmpty) {
    for (final code in supported) {
      if (normalize(code) == wanted) {
        return code;
      }
    }
    final wantedBase = wanted.split('-').first;
    for (final code in supported) {
      if (normalize(code).split('-').first == wantedBase) {
        return code;
      }
    }
    throw TinyAsrException(
      'This TinyASR model does not support language "$requested". '
      'Available: ${supported.join(', ')}.',
    );
  }
  for (final preferred in const <String>['ar', 'en']) {
    for (final code in supported) {
      if (normalize(code).split('-').first == preferred) {
        return code;
      }
    }
  }
  return supported.first;
}

typedef _LoadFileNative = Pointer<Void> Function(
  Pointer<Utf8> asrPath,
  Pointer<Utf8> vadPath,
  Pointer<Uint8> err,
  IntPtr errLen,
);
typedef _LoadFileDart = Pointer<Void> Function(
  Pointer<Utf8> asrPath,
  Pointer<Utf8> vadPath,
  Pointer<Uint8> err,
  int errLen,
);
typedef _FreeModelNative = Void Function(Pointer<Void> model);
typedef _FreeModelDart = void Function(Pointer<Void> model);
typedef _SetThreadsNative = Void Function(Pointer<Void> model, Uint32 threads);
typedef _SetThreadsDart = void Function(Pointer<Void> model, int threads);
typedef _LangCountNative = Uint32 Function(Pointer<Void> model);
typedef _LangCountDart = int Function(Pointer<Void> model);
typedef _LangNative = Pointer<Utf8> Function(Pointer<Void> model, Uint32 index);
typedef _LangDart = Pointer<Utf8> Function(Pointer<Void> model, int index);
typedef _FileNewNative = Pointer<Void> Function(
  Pointer<Void> model,
  Pointer<Utf8> language,
  Uint32 beam,
  Pointer<Uint8> err,
  IntPtr errLen,
);
typedef _FileNewDart = Pointer<Void> Function(
  Pointer<Void> model,
  Pointer<Utf8> language,
  int beam,
  Pointer<Uint8> err,
  int errLen,
);
typedef _FilePushNative = Void Function(
  Pointer<Void> file,
  Pointer<Float> pcm,
  IntPtr count,
);
typedef _FilePushDart = void Function(
  Pointer<Void> file,
  Pointer<Float> pcm,
  int count,
);
typedef _FileFinishNative = Void Function(Pointer<Void> file);
typedef _FileFinishDart = void Function(Pointer<Void> file);
typedef _FileNextNative = Pointer<Utf8> Function(Pointer<Void> file);
typedef _FileNextDart = Pointer<Utf8> Function(Pointer<Void> file);
typedef _FileFreeNative = Void Function(Pointer<Void> file);
typedef _FileFreeDart = void Function(Pointer<Void> file);
typedef _VersionNative = Uint32 Function();
typedef _VersionDart = int Function();

/// Raw Dart FFI binding to the tinyasr C API.
///
/// `libtinyasr.so` is built from the pinned tinyasr commit and packaged under
/// `android/app/src/main/jniLibs/`. The library needs no network or ONNX
/// runtime of its own.
class TinyAsrBindings {
  TinyAsrBindings._(DynamicLibrary library)
    : _loadFile = library.lookupFunction<_LoadFileNative, _LoadFileDart>(
        'tinyasr_load_file',
      ),
      _freeModel = library.lookupFunction<_FreeModelNative, _FreeModelDart>(
        'tinyasr_free',
      ),
      _setThreads = library.lookupFunction<_SetThreadsNative, _SetThreadsDart>(
        'tinyasr_set_threads',
      ),
      _langCount = library.lookupFunction<_LangCountNative, _LangCountDart>(
        'tinyasr_lang_count',
      ),
      _lang = library.lookupFunction<_LangNative, _LangDart>('tinyasr_lang'),
      _fileNew = library.lookupFunction<_FileNewNative, _FileNewDart>(
        'tinyasr_file_new',
      ),
      _filePush = library.lookupFunction<_FilePushNative, _FilePushDart>(
        'tinyasr_file_push',
      ),
      _fileFinish = library.lookupFunction<_FileFinishNative, _FileFinishDart>(
        'tinyasr_file_finish',
      ),
      _fileNext = library.lookupFunction<_FileNextNative, _FileNextDart>(
        'tinyasr_file_next',
      ),
      _fileFree = library.lookupFunction<_FileFreeNative, _FileFreeDart>(
        'tinyasr_file_free',
      ),
      _version = library.lookupFunction<_VersionNative, _VersionDart>(
        'tinyasr_version',
      );

  final _LoadFileDart _loadFile;
  final _FreeModelDart _freeModel;
  final _SetThreadsDart _setThreads;
  final _LangCountDart _langCount;
  final _LangDart _lang;
  final _FileNewDart _fileNew;
  final _FilePushDart _filePush;
  final _FileFinishDart _fileFinish;
  final _FileNextDart _fileNext;
  final _FileFreeDart _fileFree;
  final _VersionDart _version;

  static TinyAsrBindings open({String? libraryPath}) {
    final envPath = Platform.environment['ROFIN_TINYASR_LIB_PATH'];
    final path = libraryPath ?? (envPath?.isNotEmpty == true ? envPath : null);
    final library = path == null
        ? DynamicLibrary.open('libtinyasr.so')
        : DynamicLibrary.open(path);
    return TinyAsrBindings._(library);
  }

  int get version => _version();

  TinyAsrModel loadModel({
    required String asrPath,
    required String vadPath,
    int threads = 2,
  }) {
    final asrPtr = asrPath.toNativeUtf8();
    final vadPtr = vadPath.toNativeUtf8();
    final err = calloc<Uint8>(512);
    try {
      final model = _loadFile(asrPtr, vadPtr, err, 512);
      if (model == nullptr) {
        throw TinyAsrException(
          _readError(err, 'Could not load TinyASR model.'),
        );
      }
      try {
        final count = _langCount(model);
        final languages = <String>[];
        for (var i = 0; i < count; i++) {
          final ptr = _lang(model, i);
          if (ptr != nullptr) {
            languages.add(ptr.toDartString());
          }
        }
        if (threads > 1) {
          _setThreads(model, threads);
        }
        return TinyAsrModel._(this, model, languages);
      } catch (_) {
        _freeModel(model);
        rethrow;
      }
    } finally {
      calloc.free(asrPtr);
      calloc.free(vadPtr);
      calloc.free(err);
    }
  }

  void _disposeModel(Pointer<Void> model) => _freeModel(model);

  static String _readError(Pointer<Uint8> err, String fallback) {
    final text = err.cast<Utf8>().toDartString().trim();
    return text.isEmpty ? fallback : text;
  }
}

/// A loaded TinyASR recognizer. Use [dispose] when the model is no longer needed.
class TinyAsrModel {
  TinyAsrModel._(this._bindings, this._pointer, this.languages);

  final TinyAsrBindings _bindings;
  final Pointer<Void> _pointer;
  final List<String> languages;
  bool _disposed = false;

  String resolveLanguage(String requested) =>
      resolveTinyAsrLanguage(supported: languages, requested: requested);

  /// Transcribes one finished 16 kHz mono recording with the full-context pass.
  String transcribeFile({
    required String language,
    required Float32List samples,
    int beam = 4,
  }) {
    if (_disposed) {
      throw const TinyAsrException('TinyASR model was already released.');
    }
    final langPtr = language.toNativeUtf8();
    final err = calloc<Uint8>(512);
    Pointer<Void> file = nullptr;
    Pointer<Float> pcm = nullptr;
    try {
      file = _bindings._fileNew(_pointer, langPtr, beam, err, 512);
      if (file == nullptr) {
        throw TinyAsrException(
          TinyAsrBindings._readError(err, 'Could not start TinyASR file pass.'),
        );
      }
      if (samples.isNotEmpty) {
        pcm = calloc<Float>(samples.length);
        pcm.asTypedList(samples.length).setAll(0, samples);
        _bindings._filePush(file, pcm, samples.length);
      }
      final parts = <String>[];
      void drain() {
        while (true) {
          final next = _bindings._fileNext(file);
          if (next == nullptr) {
            break;
          }
          final raw = next.toDartString();
          final decoded = jsonDecode(raw);
          if (decoded is List) {
            for (final item in decoded) {
              if (item is Map && item['text'] is String) {
                final text = (item['text'] as String).trim();
                if (text.isNotEmpty) {
                  parts.add(text);
                }
              }
            }
          }
        }
      }

      drain();
      _bindings._fileFinish(file);
      drain();
      return parts.join(' ').trim();
    } on TinyAsrException {
      rethrow;
    } catch (error) {
      throw TinyAsrException('TinyASR transcription failed: $error');
    } finally {
      if (pcm != nullptr) {
        calloc.free(pcm);
      }
      if (file != nullptr) {
        _bindings._fileFree(file);
      }
      calloc.free(langPtr);
      calloc.free(err);
    }
  }

  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    _bindings._disposeModel(_pointer);
  }
}
