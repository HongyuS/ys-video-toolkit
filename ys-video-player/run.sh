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

cd "$SCRIPT_DIR"

SKIP_BUILD=false
for arg in "$@"; do
    [ "$arg" = "--no-build" ] && SKIP_BUILD=true
done

if [ "$SKIP_BUILD" = false ]; then
    echo ">>> 构建 YSVideoPlayer (debug)..."
    swift build --product YSVideoPlayer
    echo ">>> 构建完成"
fi

EXEC=".build/debug/YSVideoPlayer"
if [ ! -f "$EXEC" ]; then
    echo "错误: 找不到可执行文件 $EXEC，请先构建"
    exit 1
fi

echo ">>> 启动 YSVideoPlayer..."
exec "$EXEC"
