#!/usr/bin/env bash
set -euo pipefail

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "未检测到 xcodegen，请先安装："
  echo "  brew install xcodegen"
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

cd "${ROOT_DIR}"
xcodegen generate
echo "已生成 DialMind.xcodeproj，可执行 open DialMind.xcodeproj 打开。"
