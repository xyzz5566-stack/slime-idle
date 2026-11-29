#!/usr/bin/env bash
# 啟動網頁版預覽（本機 port 3002 → 外部代理 /_debug/3002/）
# 用法： ./serve_web.sh
set -euo pipefail
cd "$(dirname "$0")/build/web"
exec python3 -m http.server 3002 --bind 0.0.0.0
