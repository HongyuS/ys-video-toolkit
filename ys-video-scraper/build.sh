#!/usr/bin/env bash
# 使用 Nuitka 将 main.py 编译为独立的单文件二进制
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

OUTPUT_DIR="dist"
OUTPUT_FILENAME="scraper"
VENV_PYTHON="$SCRIPT_DIR/.venv/bin/python"
FORCE_REBUILD=0

FINGERPRINT_INPUTS=(
    "$SCRIPT_DIR/build.sh"
    "$SCRIPT_DIR/.python-version"
    "$SCRIPT_DIR/main.py"
    "$SCRIPT_DIR/cli.py"
    "$SCRIPT_DIR/scraper.py"
    "$SCRIPT_DIR/cover_enrichment.py"
    "$SCRIPT_DIR/official_cover.py"
    "$SCRIPT_DIR/storage.py"
    "$SCRIPT_DIR/models.py"
    "$SCRIPT_DIR/pyproject.toml"
    "$SCRIPT_DIR/uv.lock"
)

fingerprint_inputs() {
    local file

    {
        printf 'arch=%s\n' "${NATIVE_ARCH_ACTUAL:-${NATIVE_ARCH:-$(uname -m)}}"
        printf 'output-filename=%s\n' "$OUTPUT_FILENAME"

        for file in "${FINGERPRINT_INPUTS[@]}"; do
            /usr/bin/shasum -a 256 "$file"
        done
    } | /usr/bin/shasum -a 256 | /usr/bin/awk '{print $1}'
}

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
    --force)
        FORCE_REBUILD=1
        shift
        ;;
    -h | --help)
        echo "用法: bash build.sh [--output-dir DIR] [--output-filename NAME] [--force]"
        exit 0
        ;;
    *)
        echo "错误: 未知参数 $1" >&2
        exit 1
        ;;
    esac
done

mkdir -p "$OUTPUT_DIR"

OUTPUT_PATH="$OUTPUT_DIR/$OUTPUT_FILENAME"
STAMP_PATH="$OUTPUT_DIR/$OUTPUT_FILENAME.build-fingerprint"
CURRENT_FINGERPRINT="$(fingerprint_inputs)"

if [[ "$FORCE_REBUILD" -eq 0 && -x "$OUTPUT_PATH" && -f "$STAMP_PATH" ]]; then
    CACHED_FINGERPRINT="$(tr -d '\n' <"$STAMP_PATH")"

    if [[ "$CACHED_FINGERPRINT" == "$CURRENT_FINGERPRINT" ]]; then
        echo ">>> 检测到 scraper 输入未变化，跳过 Nuitka 编译"
        echo ">>> 复用现有产物: $OUTPUT_PATH"
        exit 0
    fi
fi

echo ">>> 编译 scraper 二进制..."
echo ">>> 输出目录: $OUTPUT_DIR"
echo ">>> 输出文件: $OUTPUT_FILENAME"

if [[ "$FORCE_REBUILD" -eq 1 ]]; then
    echo ">>> 已启用强制重编，忽略现有缓存"
elif [[ -e "$OUTPUT_PATH" ]]; then
    echo ">>> 检测到 scraper 输入变化，重新编译现有产物"
fi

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

printf '%s\n' "$CURRENT_FINGERPRINT" >"$STAMP_PATH"

echo ">>> 完成：$OUTPUT_PATH"
echo ">>> 指纹文件：$STAMP_PATH"
echo ">>> 用法示例："
echo "    ./$OUTPUT_DIR/$OUTPUT_FILENAME sync --help"
echo "    ./$OUTPUT_DIR/$OUTPUT_FILENAME sync --pages 1 --json-summary"
echo "    ./$OUTPUT_DIR/$OUTPUT_FILENAME export --stdout | python3 -m json.tool | head -50"
