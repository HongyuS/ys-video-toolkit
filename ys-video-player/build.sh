#!/usr/bin/env bash
# build.sh — 通过 Xcode 构建天空岛档案 App Bundle（含内嵌 scraper）
#
# 用法：
#   bash build.sh           # Release 构建
#   bash build.sh --debug   # Debug 构建
#
# 产物：
#   DerivedData/.../Build/Products/<config>/YSVideoPlayer.app
#
# 说明：构建使用 xcodebuild 调用 XcodeGen 生成的 .xcodeproj。
#   scraper 二进制由 Xcode Build Phase 自动检测并编译（如不存在）。

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT="$REPO_ROOT/YSVideoPlayer.xcodeproj"
SCHEME="YSVideoPlayerApp"

# ── 参数解析 ──────────────────────────────────────────────────────────────────
BUILD_CONFIG="Release"
for arg in "$@"; do
    case "$arg" in
    --debug) BUILD_CONFIG="Debug" ;;
    esac
done

# ── 确保 .xcodeproj 存在 ─────────────────────────────────────────────────────
if [ ! -d "$PROJECT" ]; then
    echo "错误: 找不到 $PROJECT"
    echo "请先运行: cd $REPO_ROOT && xcodegen generate"
    exit 1
fi

echo "═══════════════════════════════════════════════"
echo "  天空岛档案 — Xcode Build"
echo "  配置: $BUILD_CONFIG"
echo "═══════════════════════════════════════════════"

# ── 构建 ──────────────────────────────────────────────────────────────────────
cd "$REPO_ROOT"
xcodebuild \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -configuration "$BUILD_CONFIG" \
    build \
    CODE_SIGN_IDENTITY="-" \
    CODE_SIGNING_REQUIRED=NO

echo ""
echo "═══════════════════════════════════════════════"
echo "  构建成功"
echo "═══════════════════════════════════════════════"
