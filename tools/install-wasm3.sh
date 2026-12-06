#!/bin/sh
set -eu

VERSION="v0.9.0"
PREFIX="${PREFIX:-/usr/local}"
BIN_DIR="$PREFIX/bin"
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/ish-wasm3.XXXXXX")"

cleanup() {
    rm -rf "$WORK_DIR"
}
trap cleanup EXIT HUP INT TERM

if [ "$(id -u)" -ne 0 ]; then
    echo "Run this installer as root in iSH (for example: su -c 'sh tools/install-wasm3.sh')." >&2
    exit 1
fi

missing=""
command -v cc >/dev/null 2>&1 || missing="$missing build-base"
command -v git >/dev/null 2>&1 || missing="$missing git"
if [ -n "$missing" ]; then
    # Intentional word splitting: missing contains Alpine package names.
    apk add --no-cache $missing ca-certificates
fi

echo "Downloading Wasm3 $VERSION source..."
git -c advice.detachedHead=false clone --depth 1 --branch "$VERSION" \
    https://github.com/wasm3/wasm3.git "$WORK_DIR/source"

echo "Compiling the WebAssembly runtime for this iSH guest..."
cd "$WORK_DIR/source"
${CC:-cc} -O2 -g0 -s -Isource -Dd_m3HasWASI \
    source/*.c platforms/app/main.c -lm -o "$WORK_DIR/wasm3"

mkdir -p "$BIN_DIR"
install -m 755 "$WORK_DIR/wasm3" "$BIN_DIR/wasm3"
ln -sf wasm3 "$BIN_DIR/wasm"

echo "Installed:"
echo "  $BIN_DIR/wasm3"
echo "  $BIN_DIR/wasm"
echo
echo "Run a WebAssembly module with:"
echo "  wasm3 program.wasm"
echo "or:"
echo "  wasm program.wasm"
