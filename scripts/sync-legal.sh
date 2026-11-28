#!/bin/bash
# 把 docs/legal 的两份法务文本同步到 rawfile（App 内随包渲染）。改完法务文本后执行。
set -euo pipefail
PROJ="$(cd "$(dirname "$0")/.." && pwd)"
DST="$PROJ/entry/src/main/resources/rawfile/legal"
mkdir -p "$DST"
cp "$PROJ/docs/legal/privacy-policy.md" "$DST/privacy.md"
cp "$PROJ/docs/legal/terms-of-service.md" "$DST/terms.md"
echo "synced → $DST"
