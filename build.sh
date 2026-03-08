#!/usr/bin/env bash
# ── Build the Agent Sandbox image ────────────────────────────────────────────
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMAGE_NAME="${AGENT_SANDBOX_IMAGE:-agent-sandbox}"
TAG="${AGENT_SANDBOX_TAG:-latest}"

echo "Building ${IMAGE_NAME}:${TAG} ..."

docker build \
    --build-arg USER_UID="$(id -u)" \
    --build-arg USER_GID="$(id -g)" \
    -t "${IMAGE_NAME}:${TAG}" \
    "${SCRIPT_DIR}"

echo ""
echo "Done. Run with:  ./run.sh"
