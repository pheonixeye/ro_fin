#!/usr/bin/env bash
# Rebuilds the bundled TinyASR native library for all Android ABIs.
#
# Requirements: Rust (stable, with Android targets), Android NDK r28+.
# Set ANDROID_NDK_HOME or ANDROID_HOME to point at the NDK installation.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TINYASR_COMMIT="c2e03f26442ab2e4b9e14c3919a85eede2f86d84"
MIN_SDK=24
WORK="${TMPDIR:-/tmp}/tinyasr-build-$$"

cleanup() { rm -rf "$WORK"; }
trap cleanup EXIT

if [[ -n "${ANDROID_NDK_HOME:-}" ]]; then
  NDK="$ANDROID_NDK_HOME"
elif [[ -n "${ANDROID_HOME:-}" && -d "$ANDROID_HOME/ndk" ]]; then
  NDK="$(ls -d "$ANDROID_HOME"/ndk/* | sort -V | tail -1)"
else
  NDK="$(ls -d /home/kz/Android/Sdk/ndk/* 2>/dev/null | sort -V | tail -1 || true)"
fi
if [[ -z "$NDK" || ! -d "$NDK" ]]; then
  echo "Android NDK not found. Set ANDROID_NDK_HOME." >&2
  exit 1
fi
HOST_TAG="linux-x86_64"
if [[ "$(uname -s)" == "Darwin" ]]; then HOST_TAG="darwin-x86_64"; fi
TOOLCHAIN="$NDK/toolchains/llvm/prebuilt/$HOST_TAG/bin"
STRIP="$TOOLCHAIN/llvm-strip"

echo "Using NDK: $NDK"
mkdir -p "$WORK"
cd "$WORK"
git init -q
git remote add origin https://github.com/dkaraush/tinyasr.git
git config core.sparseCheckout true
git sparse-checkout init --cone
git sparse-checkout set src include Cargo.toml LICENSE
git fetch --filter=blob:none --depth 1 origin "$TINYASR_COMMIT"
git checkout -q FETCH_HEAD
# Dart FFI loads a shared library, while the upstream Cargo.toml builds a staticlib.
python3 - <<'PY'
from pathlib import Path
p = Path('Cargo.toml')
s = p.read_text()
s = s.replace('crate-type = ["rlib", "staticlib"]', 'crate-type = ["cdylib"]')
p.write_text(s)
PY

build_one() {
  local abi="$1" triple="$2" cc_prefix="$3" extra_rustflags="$4" upper
  upper="$(echo "$triple" | tr '[:lower:]-' '[:upper:]_')"
  local cc="$TOOLCHAIN/${cc_prefix}${MIN_SDK}-clang"
  local ar="$TOOLCHAIN/llvm-ar"
  echo "Building $triple ($abi)..."
  env \
    "CC_${triple//-/_}=$cc" \
    "AR_${triple//-/_}=$ar" \
    "CARGO_TARGET_${upper}_LINKER=$cc" \
    "CARGO_TARGET_${upper}_RUSTFLAGS=-C link-arg=-Wl,-z,max-page-size=16384 -C link-arg=-Wl,-z,common-page-size=16384 $extra_rustflags" \
    cargo build --release --target "$triple" --features c-api
  local out="$ROOT/android/app/src/main/jniLibs/$abi/libtinyasr.so"
  mkdir -p "$(dirname "$out")"
  cp "target/$triple/release/libtinyasr.so" "$out"
  "$STRIP" --strip-unneeded "$out"
  echo "  -> $out"
}

build_one armeabi-v7a armv7-linux-androideabi "armv7a-linux-androideabi" "-C target-feature=+neon"
build_one arm64-v8a aarch64-linux-android "aarch64-linux-android" ""
build_one x86_64 x86_64-linux-android "x86_64-linux-android" ""

echo "Done. TinyASR $TINYASR_COMMIT"
