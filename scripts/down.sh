#!/usr/bin/env bash
# Removes the cluster and the images that the lab built. Downloads stay in .run.
set -euo pipefail
cd "$(dirname "$0")/.." && source scripts/settings.sh
kind delete cluster --name kafka-lab
docker image rm "$CLIENT_IMAGE" "$CLIENT_IMAGE:2.6.0" "$CLIENT_IMAGE:2.6.1" >/dev/null 2>&1 || true
