#!/usr/bin/env bash
# 使用 Nuitka 将 main.py 编译为独立的单文件二进制
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

OUTPUT_DIR="dist"
OUTPUT_FILENAME="scraper"
VENV_PYTHON="$SCRIPT_DIR/.venv/bin/python"

while [[ $# -gt 0 ]]; do
    case "$1" in
    --output-dir)
        if [[ $# -lt 2 ]]; then
            echo "错误: --output-dir 需要一个路径参数" >&2
            exit 1
        fi
        OUTPUT_DIR="$2"
        shift 2
        ;;
    --output-filename)
        if [[ $# -lt 2 ]]; then
            echo "错误: --output-filename 需要一个文件名参数" >&2
            exit 1
        fi
        OUTPUT_FILENAME="$2"
        shift 2
        ;;
    -h | --help)
        echo "用法: bash build.sh [--output-dir DIR] [--output-filename NAME]"
        exit 0
        ;;
    *)
        echo "错误: 未知参数 $1" >&2
        exit 1
        ;;
    esac
done

mkdir -p "$OUTPUT_DIR"

echo ">>> 编译 scraper 二进制..."
echo ">>> 输出目录: $OUTPUT_DIR"
echo ">>> 输出文件: $OUTPUT_FILENAME"

if [[ -x "$VENV_PYTHON" ]]; then
    PYTHON_CMD=("$VENV_PYTHON")
    echo ">>> 使用项目虚拟环境: $VENV_PYTHON"
elif command -v uv >/dev/null 2>&1; then
    PYTHON_CMD=(uv run python)
    echo ">>> 未找到项目虚拟环境，回退到 uv run python"
else
    echo "错误: 未找到 $VENV_PYTHON，且 PATH 中也没有 uv。" >&2
    echo "请先在 ys-video-scraper 目录执行: uv sync --group dev" >&2
    exit 1
fi

if ! "${PYTHON_CMD[@]}" -m nuitka --version >/dev/null 2>&1; then
    echo "错误: 当前 Python 环境中缺少 nuitka。" >&2
    echo "请先在 ys-video-scraper 目录执行: uv sync --group dev" >&2
    exit 1
fi

"${PYTHON_CMD[@]}" -m nuitka \
    --onefile \
    --disable-cache=ccache \
    --output-filename="$OUTPUT_FILENAME" \
    --output-dir="$OUTPUT_DIR" \
    --include-package=aiosqlite \
    --include-package=bs4 \
    --include-package=lxml \
    --include-package=httpx \
    --include-package=PIL \
    --include-package=rich \
    --standalone \
    main.py

echo ">>> 完成：$OUTPUT_DIR/$OUTPUT_FILENAME"
echo ">>> 用法示例："
echo "    ./$OUTPUT_DIR/$OUTPUT_FILENAME sync --help"
echo "    ./$OUTPUT_DIR/$OUTPUT_FILENAME sync --pages 1 --json-summary"
echo "    ./$OUTPUT_DIR/$OUTPUT_FILENAME export --stdout | python3 -m json.tool | head -50"
