#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
TINYASR_DIR="${TINYASR_DIR:-$(cd "$ROOT_DIR/.." && pwd)/tinyasr}"

if [[ ! -d "$TINYASR_DIR" ]]; then
  echo "Cloning dkaraush/tinyasr into $TINYASR_DIR..."
  git clone https://github.com/dkaraush/tinyasr.git "$TINYASR_DIR"
fi

if [[ ! -f "$TINYASR_DIR/target/release/libtinyasr.a" ]]; then
  echo "Building libtinyasr.a..."
  (cd "$TINYASR_DIR" && cargo build --release --features c-api)
fi

mkdir -p "$TINYASR_DIR/models-unpacked"
for f in en-ru-uk.tzf silero_vad.onnx tinypar.tpar tinylid.bin; do
  if [[ ! -f "$TINYASR_DIR/models-unpacked/$f" && -f "$TINYASR_DIR/models/${f}.gz" ]]; then
    echo "Unpacking $f..."
    gunzip -kc "$TINYASR_DIR/models/${f}.gz" > "$TINYASR_DIR/models-unpacked/$f"
  fi
done

echo "Setup complete! tinyasr ready at: $TINYASR_DIR"
