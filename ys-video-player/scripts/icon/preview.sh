#!/usr/bin/env bash
# Regenerate the icon layers and render previews with Icon Composer's ictool.
#   ./preview.sh                 -> Default Dark TintedLight ClearLight
#   ./preview.sh Default Dark    -> only the listed renditions
# Output: $CELESTIA_PREVIEW_DIR/<Rendition>.png (default: a temp dir outside the repo)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ICON="$SCRIPT_DIR/../../Resources/Celestia.icon"
OUT="${CELESTIA_PREVIEW_DIR:-${TMPDIR:-/tmp}/celestia-icon-preview}"
ICTOOL="$(xcode-select -p)/../Applications/Icon Composer.app/Contents/Executables/ictool"

if [ ! -x "$ICTOOL" ]; then
    echo "错误: 找不到 ictool（需要 Xcode 26 及以上，自带 Icon Composer）: $ICTOOL" >&2
    exit 1
fi

cd "$SCRIPT_DIR"
uv run generate_icon.py --out "$ICON/Assets"
mkdir -p "$OUT"

renditions=("$@")
[ ${#renditions[@]} -eq 0 ] && renditions=(Default Dark TintedLight ClearLight)
for r in "${renditions[@]}"; do
    "$ICTOOL" "$ICON" --export-image --output-file "$OUT/$r.png" --platform macOS \
        --rendition "$r" --width 1024 --height 1024 --scale 1 >/dev/null
    echo "$OUT/$r.png"
done
