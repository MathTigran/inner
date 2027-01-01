#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
url=http://127.0.0.1:8765/
if curl -fsS "${url}preview-status" 2>/dev/null | grep -q inner-showcase; then
  open "$url"
  exit 0
fi
if [[ ! -x .inner-pilot/webtests/bin/python ]]; then
  python3 -m venv .inner-pilot/webtests
  .inner-pilot/webtests/bin/python -m pip install -r Backend/requirements.txt
fi
.inner-pilot/webtests/bin/python -B Scripts/preview.py &
server=$!
trap 'kill "$server" 2>/dev/null || true' EXIT
for i in {1..60}; do
  if curl -fsS "${url}preview-status" 2>/dev/null | grep -q inner-showcase; then
    open "$url"
    break
  fi
  sleep 0.25
done
wait "$server"
