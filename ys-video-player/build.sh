#!/usr/bin/env bash
# build.sh — 通过 XcodeGen + xcodebuild 构建天空岛档案 App Bundle（含内嵌 scraper）
#
# 用法：
#   bash build.sh           # Release 构建
#   bash build.sh --debug   # Debug 构建
#
# 产物：
#   ~/Library/Developer/Xcode/DerivedData/.../Build/Products/<config>/天空岛档案.app
#
# 说明：
#   - 每次构建前都通过 XcodeGen 重新生成 .xcodeproj
#   - 所有动作均基于 Xcode Project 工作流完成
#   - scraper 二进制由 Xcode Build Phase 自动检测并编译（如不存在）

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/scripts/app_bundle_metadata.sh"
load_app_metadata "$SCRIPT_DIR"
load_xcode_project_metadata "$SCRIPT_DIR"

# ── 参数解析 ──────────────────────────────────────────────────────────────────
BUILD_CONFIG="Release"
for arg in "$@"; do
    case "$arg" in
    --debug) BUILD_CONFIG="Debug" ;;
    esac
done

generate_xcode_project
resolve_xcode_build_metadata "$BUILD_CONFIG"
DERIVED_DATA_DIR="$(derived_data_dir_for_config "$BUILD_CONFIG")"

echo "═══════════════════════════════════════════════"
echo "  天空岛档案 — Xcode Build"
echo "  配置: $BUILD_CONFIG"
echo "  DerivedData: $DERIVED_DATA_DIR"
echo "═══════════════════════════════════════════════"

# ── 构建 ──────────────────────────────────────────────────────────────────────
cd "$REPO_ROOT"
# 保持与 Xcode GUI 一致的 build settings；否则在 CLI / IDE 间切换时，
# 自定义脚本阶段（尤其 scraper 预构建）会因为签名设置指纹不同而被重新执行。
xcodebuild \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -configuration "$BUILD_CONFIG" \
    -destination 'platform=macOS' \
    build \
    CODE_SIGN_IDENTITY="-"

APP_BUNDLE="$(app_bundle_path_for_config "$SCRIPT_DIR" "$BUILD_CONFIG")"

echo ""
echo "═══════════════════════════════════════════════"
echo "  构建成功"
echo "  App Bundle: $APP_BUNDLE"
echo "═══════════════════════════════════════════════"
