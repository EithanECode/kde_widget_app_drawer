#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PACKAGE_DIR="$SCRIPT_DIR/com.custom.backgrounddrawer"
OUTPUT_DIR="$SCRIPT_DIR/dist"

command -v zip >/dev/null 2>&1 || {
    echo "Error: se necesita zip para crear el paquete." >&2
    exit 1
}

VERSION="$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1], encoding="utf-8"))["KPlugin"]["Version"])' "$PACKAGE_DIR/metadata.json")"
ARCHIVE="$OUTPUT_DIR/com.custom.backgrounddrawer-$VERSION.zip"

mkdir -p "$OUTPUT_DIR"
(
    cd "$PACKAGE_DIR"
    zip -qrX -FS "$ARCHIVE" metadata.json contents
)

echo "Paquete listo: $ARCHIVE"
