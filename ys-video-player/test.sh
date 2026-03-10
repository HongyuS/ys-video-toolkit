#!/usr/bin/env bash
# test.sh — 统一的 ys-video-player 测试入口
#
# 用法：
#   bash test.sh                     # 并行运行全部测试
#   bash test.sh --coverage          # 并行运行测试并生成覆盖率数据
#   bash test.sh --filter ImageCache # 运行匹配过滤器的测试

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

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

CMD=(swift test --parallel)

if [[ "$ENABLE_COVERAGE" == true ]]; then
    CMD+=(--enable-code-coverage)
fi

if [[ -n "$FILTER" ]]; then
    CMD+=(--filter "$FILTER")
fi

echo ">>> 运行测试: ${CMD[*]}"
"${CMD[@]}"

if [[ "$ENABLE_COVERAGE" == true ]]; then
    COVERAGE_PATH="$(find "$SCRIPT_DIR/.build" \( -path '*/codecov/default.profdata' -o -name 'default.profdata' \) -print 2>/dev/null | head -n 1 || true)"
    if [[ -n "$COVERAGE_PATH" ]]; then
        echo ">>> 覆盖率数据: $COVERAGE_PATH"
    else
        echo ">>> 已启用覆盖率，但未自动定位到 default.profdata；可在 .build/ 内继续查找"
    fi
fi
