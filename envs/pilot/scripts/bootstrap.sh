#!/bin/bash
# Runs once as root when NCP creates the VM. Progress: /var/log/ncloud-init.log
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive
# Wait for first-boot unattended upgrades instead of failing on the dpkg lock.
APT_GET=(apt-get -o DPkg::Lock::Timeout=600)

timedatectl set-timezone Asia/Seoul

# Write the daemon config first so Docker starts with log rotation.
install -d -m 0755 /etc/docker
cat > /etc/docker/daemon.json <<'JSON'
{
  "log-driver": "json-file",
  "log-opts": {
    "max-size": "10m",
    "max-file": "5"
  }
}
JSON

# Docker Engine and the Compose plugin from Docker's apt repository.
"${APT_GET[@]}" update
"${APT_GET[@]}" install -y ca-certificates curl jq
install -d -m 0755 /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" \
  > /etc/apt/sources.list.d/docker.list
"${APT_GET[@]}" update
"${APT_GET[@]}" install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
systemctl enable --now docker

install -d -m 0755 /opt/mormi/models

echo "mormi bootstrap finished: $(date --iso-8601=seconds)"
