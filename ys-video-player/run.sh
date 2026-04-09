#!/usr/bin/env bash
# run.sh — 开发期一键准备并运行 macOS App（Debug 模式）
#
# 用法：
#   bash run.sh                 # 准备 Debug App Bundle + 运行 App
#   bash run.sh --build-only    # 仅准备 Debug App Bundle，不启动
#   bash run.sh --no-build      # 直接运行上次构建的 App
#
# 前提条件：
#   - 已安装 Xcode 命令行工具（含 Swift 6.2 工具链）
#   - 已安装 XcodeGen（脚本会自动生成 Xcode Project）

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/scripts/app_bundle_metadata.sh"
load_app_metadata "$SCRIPT_DIR"
load_xcode_project_metadata "$SCRIPT_DIR"

cd "$SCRIPT_DIR"

SKIP_BUILD=false
BUILD_ONLY=false
for arg in "$@"; do
    case "$arg" in
    --no-build) SKIP_BUILD=true ;;
    --build-only) BUILD_ONLY=true ;;
    esac
done

if [ "$SKIP_BUILD" = false ]; then
    echo ">>> 准备 $APP_DISPLAY_NAME 的 Debug App Bundle..."
    bash "$SCRIPT_DIR/build.sh" --debug
else
    generate_xcode_project
fi

resolve_xcode_build_metadata "Debug"
APP_BUNDLE="$(app_bundle_path_for_config "$SCRIPT_DIR" "Debug")"

if [ ! -d "$APP_BUNDLE" ]; then
    echo "错误: 找不到 App Bundle ${APP_BUNDLE}，请先构建"
    exit 1
fi

print_bundle_symlink_note "$APP_BUNDLE"

if [ "$BUILD_ONLY" = true ]; then
    echo ">>> 已完成 Debug App Bundle 准备，按要求不启动 App"
    exit 0
fi

echo ">>> 启动 ${APP_DISPLAY_NAME}（日志实时输出到终端）..."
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
