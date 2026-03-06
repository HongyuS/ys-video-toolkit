#!/usr/bin/env bash
# 使用 Nuitka 将 main.py 编译为独立的单文件二进制
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

echo ">>> 编译 scraper 二进制..."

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

echo ">>> 完成：dist/scraper"
echo ">>> 用法示例："
echo "    ./dist/scraper sync --help"
echo "    ./dist/scraper sync --pages 1 --json-summary"
echo "    ./dist/scraper export --stdout | python3 -m json.tool | head -50"
