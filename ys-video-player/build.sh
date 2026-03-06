#!/usr/bin/env bash
# build.sh — 编译 scraper 二进制并打包天空岛档案 macOS App Bundle
#
# 用法：
#   bash build.sh           # Release 构建
#   bash build.sh --debug   # Debug 构建（跳过 scraper 编译，Debug 构建可更快）
#
# 产物：
#   dist/天空岛档案.app

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLAYER_DIR="$REPO_ROOT/ys-video-player"
SCRAPER_DIR="$REPO_ROOT/ys-video-scraper"
DIST_DIR="$PLAYER_DIR/dist"
APP_NAME="天空岛档案"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
EXECUTABLE="YSVideoPlayer"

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
echo "  🏗  天空岛档案 — App Bundle 构建脚本"
echo "  配置: $BUILD_CONFIG"
echo "═══════════════════════════════════════════════"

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
echo ">>> [2/3] 构建 YSVideoPlayer ($BUILD_CONFIG)..."
cd "$PLAYER_DIR"

CONFIG_FLAG=""
if [ "$BUILD_CONFIG" = "release" ]; then
    CONFIG_FLAG="-c release"
fi

# shellcheck disable=SC2086
swift build $CONFIG_FLAG --product YSVideoPlayer
echo "    ✓ Swift 构建完成"

# ── 3. 组装 App Bundle ───────────────────────────────────────────────────────
echo ""
echo ">>> [3/3] 组装 App Bundle..."

# 清理旧 bundle
rm -rf "$APP_BUNDLE"

# 创建目录结构
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

# 拷贝主可执行文件
BUILT_EXEC="$PLAYER_DIR/.build/$BUILD_CONFIG/$EXECUTABLE"
cp "$BUILT_EXEC" "$APP_BUNDLE/Contents/MacOS/$EXECUTABLE"
echo "    ✓ 主程序: Contents/MacOS/$EXECUTABLE"

# 嵌入 scraper 二进制到 MacOS 目录（程序查找路径之一）
cp "$SCRAPER_BIN" "$APP_BUNDLE/Contents/MacOS/scraper"
chmod +x "$APP_BUNDLE/Contents/MacOS/scraper"
echo "    ✓ scraper:  Contents/MacOS/scraper"

# 拷贝 Info.plist
cp "$PLAYER_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
echo "    ✓ Info.plist"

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
