#!/usr/bin/env bash
# EC2 user data for Amazon Linux 2023. Paste into "User data" when launching.
set -euxo pipefail
dnf update -y
dnf install -y docker awscli cronie
systemctl enable --now docker crond

# docker compose v2 plugin
mkdir -p /usr/local/lib/docker/cli-plugins
curl -fsSL "https://github.com/docker/compose/releases/download/v2.39.4/docker-compose-linux-$(uname -m)" \
  -o /usr/local/lib/docker/cli-plugins/docker-compose
chmod +x /usr/local/lib/docker/cli-plugins/docker-compose

# 2 GB swap: the JVM + Next.js + two Python services are tight on 4 GB
fallocate -l 2G /swapfile && chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile
echo '/swapfile none swap sw 0 0' >> /etc/fstab

mkdir -p /opt/medicare/backups
# The SSM agent is preinstalled on Amazon Linux 2023.
