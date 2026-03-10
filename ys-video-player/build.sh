#!/usr/bin/env bash
# build.sh — 编译 scraper 二进制并准备 macOS App Bundle
#
# 说明：这是 App Bundle 的唯一准备入口；`run.sh` 在需要构建时会复用本脚本。
#
# 用法：
#   bash build.sh           # Release 构建并同步 scraper 到 SwiftPM App Bundle
#   bash build.sh --debug   # Debug 构建并同步 scraper（默认跳过 scraper 编译，可更快）
#
# 产物：
#   .build/<config>/<CFBundleName>.app
#
# 说明：SwiftPM 仅生成可执行文件，不会直接产出 `.app`，此脚本会统一补齐 Bundle。
#   在 Apple Silicon 上，`.build/debug` / `.build/release` 通常是指向
#   `.build/arm64-apple-macosx/<config>` 的符号链接。

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLAYER_DIR="$REPO_ROOT/ys-video-player"
SCRAPER_DIR="$REPO_ROOT/ys-video-scraper"
source "$PLAYER_DIR/scripts/app_bundle_metadata.sh"
load_app_metadata "$PLAYER_DIR"

# ── 参数解析 ──────────────────────────────────────────────────────────────────
BUILD_CONFIG="release"
SKIP_SCRAPER=false
for arg in "$@"; do
    case "$arg" in
    --debug)
        BUILD_CONFIG="debug"
        SKIP_SCRAPER=true
        ;;
    --no-scraper) SKIP_SCRAPER=true ;;
    esac
done

echo "═══════════════════════════════════════════════"
echo "  🏗  $APP_DISPLAY_NAME — SwiftPM App Bundle 准备脚本"
echo "  配置: $BUILD_CONFIG"
echo "═══════════════════════════════════════════════"

app_bundle_path() {
    app_bundle_path_for_config "$PLAYER_DIR" "$BUILD_CONFIG"
}

binary_path() {
    echo "$PLAYER_DIR/.build/$BUILD_CONFIG/$EXECUTABLE"
}

prepare_app_bundle() {
    local bundle binary contents_dir macos_dir resources_dir
    bundle="$(app_bundle_path)"
    binary="$(binary_path)"

    if [ ! -f "$binary" ]; then
        echo "错误: 找不到 Swift 可执行文件: $binary"
        exit 1
    fi

    contents_dir="$bundle/Contents"
    macos_dir="$contents_dir/MacOS"
    resources_dir="$contents_dir/Resources"

    rm -rf "$bundle"
    mkdir -p "$macos_dir" "$resources_dir"

    cp "$binary" "$macos_dir/$EXECUTABLE"
    chmod +x "$macos_dir/$EXECUTABLE"
    cp "$INFO_PLIST" "$contents_dir/Info.plist"

    if [ -d "$PLAYER_DIR/Resources" ]; then
        ditto "$PLAYER_DIR/Resources" "$resources_dir"
        rm -f "$resources_dir/Info.plist"
    fi
}

sync_scraper_into_bundle() {
    local bundle target_path
    bundle="$(app_bundle_path)"
    target_path="$bundle/Contents/MacOS/scraper"
    cp "$SCRAPER_BIN" "$target_path"
    chmod +x "$target_path"
    echo "    ✓ scraper:  Contents/MacOS/scraper"
}

# ── 1. 编译 scraper 二进制 ────────────────────────────────────────────────────
if [ "$SKIP_SCRAPER" = true ]; then
    echo ""
    echo ">>> [1/3] 跳过 scraper 编译"
else
    echo ""
    echo ">>> [1/3] 编译 scraper 二进制 (Nuitka)..."
    cd "$SCRAPER_DIR"
    uv run python -m nuitka \
        --onefile \
        --output-filename=scraper \
        --output-dir=dist \
        --include-package=aiosqlite \
        --include-package=bs4 \
        --include-package=lxml \
        --include-package=httpx \
        --include-package=rich \
        --standalone \
        main.py
    echo "    ✓ scraper 编译完成: $SCRAPER_DIR/dist/scraper"
fi

SCRAPER_BIN="$SCRAPER_DIR/dist/scraper"
if [ ! -f "$SCRAPER_BIN" ]; then
    echo "错误: scraper 二进制不存在: $SCRAPER_BIN"
    echo "请先运行: bash $SCRAPER_DIR/build.sh"
    exit 1
fi

# ── 2. 构建 Swift App ─────────────────────────────────────────────────────────
echo ""
echo ">>> [2/3] 构建 $EXECUTABLE ($BUILD_CONFIG)..."
cd "$PLAYER_DIR"

CONFIG_FLAG=""
if [ "$BUILD_CONFIG" = "release" ]; then
    CONFIG_FLAG="-c release"
fi

# shellcheck disable=SC2086
swift build $CONFIG_FLAG --product "$EXECUTABLE"
echo "    ✓ Swift 构建完成"

echo "    ✓ 正在组装 App Bundle"
prepare_app_bundle

APP_BUNDLE="$(app_bundle_path)"
if [ ! -d "$APP_BUNDLE" ]; then
    echo "错误: App Bundle 准备失败: $APP_BUNDLE"
    exit 1
fi

# ── 3. 同步 scraper 到 SwiftPM App Bundle ────────────────────────────────────
echo ""
echo ">>> [3/3] 同步 scraper 到 SwiftPM App Bundle..."
sync_scraper_into_bundle
print_bundle_symlink_note "$APP_BUNDLE"

# ── 完成 ──────────────────────────────────────────────────────────────────────
echo ""
echo "═══════════════════════════════════════════════"
echo "  ✅ 构建成功"
echo "  产物: $APP_BUNDLE"
echo "═══════════════════════════════════════════════"
echo ""
echo "运行方式："
echo "  open '$APP_BUNDLE'"
echo "  或直接双击 Finder 中的 App"
