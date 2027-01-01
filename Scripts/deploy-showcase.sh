#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
host=${1:?Usage: bash Scripts/deploy-showcase.sh user@server}
[[ "$host" =~ ^[a-zA-Z0-9][a-zA-Z0-9_.@-]*$ ]] || exit 2
if [[ "${2:-}" == "--install-docker" ]]; then
  ssh "$host" 'bash -s' < Scripts/prepare-showcase-server.sh
fi
ssh "$host" 'docker compose version && mkdir -p ~/theinner-showcase'
COPYFILE_DISABLE=1 tar --exclude .DS_Store -cf - docs -C deploy/showcase Dockerfile Caddyfile compose.yaml -C ../../Backend requirements.txt -C app feedback.py community.py comment_safety.py review.py | ssh "$host" 'cd ~/theinner-showcase && tar xf - && docker compose up --build -d && docker compose ps'
