#!/usr/bin/env bash
# test.sh — 基于 XcodeGen + xcodebuild 的统一测试入口
#
# 用法：
#   bash test.sh                     # 并行运行全部测试
#   bash test.sh --coverage          # 并行运行测试并生成覆盖率数据
#   bash test.sh --filter YSVideoPlayerTests/imageCacheClearSucceeds # 运行指定测试

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/scripts/app_bundle_metadata.sh"
load_xcode_project_metadata "$SCRIPT_DIR"

cd "$REPO_ROOT"

ENABLE_COVERAGE=false
FILTER=""

while [[ $# -gt 0 ]]; do
    case "$1" in
    --coverage)
        ENABLE_COVERAGE=true
        shift
        ;;
    --filter)
        if [[ $# -lt 2 ]]; then
            echo "错误: --filter 需要一个测试过滤字符串"
            exit 1
        fi
        FILTER="$2"
        shift 2
        ;;
    -h | --help)
        sed -n '1,8p' "$0"
        exit 0
        ;;
    *)
        echo "错误: 未知参数 $1"
        exit 1
        ;;
    esac
done

generate_xcode_project
DERIVED_DATA_DIR="$(derived_data_dir_for_config "Debug")"

CMD=(
    xcodebuild
    -project "$PROJECT"
    -scheme "$SCHEME"
    -configuration Debug
    -destination "platform=macOS"
    -parallel-testing-enabled YES
)

if [[ "$ENABLE_COVERAGE" == true ]]; then
    CMD+=(-enableCodeCoverage YES)
fi

if [[ -n "$FILTER" ]]; then
    if [[ "$FILTER" != */* ]]; then
        FILTER="YSVideoPlayerTests/$FILTER"
    fi
    CMD+=("-only-testing:$FILTER")
fi

CMD+=(
    test
    CODE_SIGN_IDENTITY="-"
    CODE_SIGNING_REQUIRED=NO
)

echo ">>> 运行测试: ${CMD[*]}"
"${CMD[@]}"

if [[ "$ENABLE_COVERAGE" == true ]]; then
    COVERAGE_PATH="$(find "$DERIVED_DATA_DIR" -name 'default.profdata' -print 2>/dev/null | head -n 1 || true)"
    if [[ -n "$COVERAGE_PATH" ]]; then
        echo ">>> 覆盖率数据: $COVERAGE_PATH"
    else
        echo ">>> 已启用覆盖率，但未自动定位到 default.profdata；可在 .xcodebuild/ 内继续查找"
    fi
fi
