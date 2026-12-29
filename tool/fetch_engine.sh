#!/bin/bash
# Fetches the speech engine, which is not in git:
#   ios/TinyAsr/libtinyasr.a + tinyasr.h + tinylid.h   tinyasr (GPL-3.0-or-later + app-store exception), built from
#                                                      github.com/dkaraush/tinyasr at $COMMIT for aarch64-apple-ios
#   ios/Runner/Models/tinyasr/                         the bundled packs (vi, en-ru-uk), tinylid.bin (language ID) and
#                                                      silero_vad.onnx (MIT), from our mirror's release, checked by SHA-256
# Needs rustup (brew install rustup; rustup default stable; rustup target add aarch64-apple-ios).
set -euo pipefail
cd "$(dirname "$0")/.."
COMMIT=8bdecc4d2bdd3eb53f3c7961372f8b102ea86dd0
REL=https://github.com/pbcquoc/tinyasr-models/releases/download/v1-8bdecc4
export PATH="/opt/homebrew/opt/rustup/bin:$HOME/.cargo/bin:$PATH"
if [ ! -f ios/TinyAsr/libtinyasr.a ]; then
  tmp=$(mktemp -d)
  git clone -q https://github.com/dkaraush/tinyasr.git "$tmp/t"
  (cd "$tmp/t" && git checkout -q $COMMIT && cargo build -q --release --features c-api --target aarch64-apple-ios)
  mkdir -p ios/TinyAsr
  cp "$tmp/t/target/aarch64-apple-ios/release/libtinyasr.a" "$tmp/t/include/tinyasr.h" "$tmp/t/include/tinylid.h" ios/TinyAsr/
  rm -rf "$tmp"
fi
M=ios/Runner/Models/tinyasr
mkdir -p $M
get() {  # name sha256-of-gz
  [ -f "$M/$1" ] && return
  curl -sfL -o "$M/$1.gz" "$REL/$1.gz"
  echo "$2  $M/$1.gz" | shasum -a 256 -c --quiet
  gunzip -f "$M/$1.gz"
}
get vi.tzf 3181dd5e2382c447fb09e204b90dd43f5cf93d44dab32ee20bb2b162cee139bb
get en-ru-uk.tzf 5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53
get tinylid.bin 3c5a84e8ef21c8245f07a9fe1f3ea2c0bf1366b2a2db7ecc26668d491ecf8e79
get silero_vad.onnx 4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13
ls -la $M ios/TinyAsr
