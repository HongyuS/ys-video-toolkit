#!/usr/bin/env bash
# run.sh — 开发期一键构建并运行天空岛档案（Debug 模式）
#
# 用法：
#   bash run.sh                 # 构建 + 运行 App
#   bash run.sh --no-build      # 直接运行上次构建的 App
#
# 前提条件：
#   - 已在 ys-video-scraper 目录运行过 bash build.sh（生成 dist/scraper）
#   - 已安装 Xcode 命令行工具（含 Swift 6.2 工具链）

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SCRAPER_BIN="$REPO_ROOT/ys-video-scraper/dist/scraper"

# 自动寻找 scraper
if [ -f "$SCRAPER_BIN" ] && [ -x "$SCRAPER_BIN" ]; then
    export SCRAPER_PATH="$SCRAPER_BIN"
    echo ">>> SCRAPER_PATH=$SCRAPER_PATH"
else
    echo "警告: 未找到 scraper 二进制 ($SCRAPER_BIN)"
    echo "      请先运行: cd ../ys-video-scraper && bash build.sh"
fi

APP_NAME="天空岛档案"
APP_BUNDLE="$SCRIPT_DIR/.build/debug/$APP_NAME.app"
EXECUTABLE="YSVideoPlayer"

cd "$SCRIPT_DIR"

SKIP_BUILD=false
for arg in "$@"; do
    [ "$arg" = "--no-build" ] && SKIP_BUILD=true
done

if [ "$SKIP_BUILD" = false ]; then
    echo ">>> 构建 YSVideoPlayer (debug)..."
    swift build --product YSVideoPlayer
    echo ">>> 构建完成"

    # 组装 App Bundle
    echo ">>> 组装 App Bundle..."
    rm -rf "$APP_BUNDLE"
    mkdir -p "$APP_BUNDLE/Contents/MacOS"
    mkdir -p "$APP_BUNDLE/Contents/Resources"
    cp ".build/debug/$EXECUTABLE" "$APP_BUNDLE/Contents/MacOS/$EXECUTABLE"
    cp "$SCRIPT_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"

    # 嵌入 scraper（可选）
    if [ -n "${SCRAPER_PATH:-}" ] && [ -f "$SCRAPER_PATH" ]; then
        cp "$SCRAPER_PATH" "$APP_BUNDLE/Contents/MacOS/scraper"
        chmod +x "$APP_BUNDLE/Contents/MacOS/scraper"
    fi
    echo ">>> App Bundle 组装完成: $APP_BUNDLE"
fi

if [ ! -d "$APP_BUNDLE" ]; then
    echo "错误: 找不到 App Bundle ${APP_BUNDLE}，请先构建"
    exit 1
fi

echo ">>> 启动 ${APP_NAME}（日志实时输出到终端）..."
echo "──────────────────────────────────────────"

# 杀掉可能残留的旧进程
pkill -x "$EXECUTABLE" 2>/dev/null || true
sleep 0.3

# 后台启动实时日志流（App 进程名过滤）
log stream --predicate "process == \"$EXECUTABLE\"" --level debug &
LOG_STREAM_PID=$!

# 退出时清理：停止日志流、关闭 App
trap 'kill "$LOG_STREAM_PID" 2>/dev/null; pkill -x "$EXECUTABLE" 2>/dev/null || true' EXIT

# 启动 App（阻塞直到窗口关闭）
open -W "$APP_BUNDLE"
