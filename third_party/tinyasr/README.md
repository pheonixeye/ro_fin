# TinyASR

- Source: https://github.com/dkaraush/tinyasr
- Pinned commit: `c2e03f26442ab2e4b9e14c3919a85eede2f86d84`
- License: Apache-2.0 (see `LICENSE` in this directory)
- Upstream models: https://huggingface.co/TelegramMessenger/TinyASR (Apache-2.0)

The prebuilt Android shared libraries in `android/app/src/main/jniLibs/<abi>/libtinyasr.so`
are built from the pinned upstream commit with the C API enabled and the Cargo
crate type changed from `staticlib` to `cdylib` for Dart FFI. Rebuild with
`tool/build_tinyasr_android.sh`.

The bundled `assets/models/tinyasr/silero_vad.onnx` is the Silero VAD helper
required by TinyASR. Silero VAD is MIT-licensed; see
`assets/models/tinyasr/SILERO_VAD_LICENSE.txt`.
