#!/bin/bash
set -euo pipefail
if docker compose version >/dev/null 2>&1; then exit 0; fi
. /etc/os-release
case "${ID:-}" in
  ubuntu|debian) ;;
  *) echo "Unsupported automatic setup: ${PRETTY_NAME:-unknown OS}. Install Docker Engine and Compose for this distribution."; exit 1 ;;
esac
test "$(id -u)" = 0 || { echo 'Run server setup as root.'; exit 1; }
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install --no-remove -y ca-certificates curl
install -d -m 0755 /etc/apt/keyrings
curl -fsSL "https://download.docker.com/linux/$ID/gpg" -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc
cat > /etc/apt/sources.list.d/docker.sources <<SOURCES
Types: deb
URIs: https://download.docker.com/linux/$ID
Suites: ${VERSION_CODENAME:?Missing release codename}
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/docker.asc
SOURCES
apt-get update
apt-get install --no-remove -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
systemctl enable --now docker
docker compose version
