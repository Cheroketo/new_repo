#!/usr/bin/env bash
set -euo pipefail

playbook_dir="$(cd "$(dirname "$0")" && pwd)"
docker run --rm \
  --mount "type=bind,source=$playbook_dir,target=/work,readonly" \
  --mount "type=bind,source=/var/run/docker.sock,target=/var/run/docker.sock" \
  ansible-lab:7 ansible-playbook -i inventory.ini site-p14.yml "$@"
