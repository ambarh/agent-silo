#!/usr/bin/env bash
# ── Run Agent Silo (Podman — rootless) ───────────────────────────────────────
#
# Podman runs rootless by default on Linux, providing an extra isolation layer:
# even if an attacker escapes the container, they land as an unprivileged user
# in a user namespace, not as host root.
#
# Usage:
#   ./run-podman.sh                    # mounts current directory
#   ./run-podman.sh /path/to/project   # mounts specified directory
#   NETWORK=none ./run-podman.sh       # complete network isolation
#
# NOTE: iptables-based firewall inside a rootless Podman container requires
# slirp4netns or pasta and may not work on all setups. If the firewall fails
# to initialize, consider using NETWORK=none for strict isolation, or
# FIREWALL=off if you accept full internet access.
# ──────────────────────────────────────────────────────────────────────────────
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMAGE_NAME="${AGENT_SILO_IMAGE:-agent-silo}"
TAG="${AGENT_SILO_TAG:-latest}"
PROJECT_SLUG="$(basename "${1:-$(pwd)}")"
CONTAINER_NAME="agent-silo-${PROJECT_SLUG}"

PROJECT_DIR="${1:-$(pwd)}"
PROJECT_DIR="$(cd "$PROJECT_DIR" && pwd)"

if [ ! -d "$PROJECT_DIR" ]; then
    echo "Error: ${PROJECT_DIR} is not a directory"
    exit 1
fi

echo "╔══════════════════════════════════════════════════════════════╗"
echo "║  Agent Silo — Podman (rootless)                             ║"
echo "╠══════════════════════════════════════════════════════════════╣"
echo "║  Project:   ${PROJECT_DIR}"
echo "║  Image:     ${IMAGE_NAME}:${TAG}"
echo "║  Container: ${CONTAINER_NAME}"
echo "╚══════════════════════════════════════════════════════════════╝"
echo ""

# ── Check if image exists, build if not ──────────────────────────────────────
if ! podman image exists "${IMAGE_NAME}:${TAG}" 2>/dev/null; then
    echo "Image not found. Building with podman..."
    podman build \
        --build-arg USER_UID="$(id -u)" \
        --build-arg USER_GID="$(id -g)" \
        -t "${IMAGE_NAME}:${TAG}" \
        "${SCRIPT_DIR}"
fi

PODMAN_ARGS=(
    run
    -it
    --rm
    --name "${CONTAINER_NAME}"

    # ── Filesystem ────────────────────────────────────────────────────────
    -v "${PROJECT_DIR}:/workspace"
    -v "agent-silo-history-${PROJECT_SLUG}:/commandhistory"
    -v "agent-silo-claude-${PROJECT_SLUG}:/home/agent/.claude"
    -v "agent-silo-gemini-${PROJECT_SLUG}:/home/agent/.gemini"
    -v "agent-silo-kiro-${PROJECT_SLUG}:/home/agent/.kiro"
    -v "agent-silo-kiro-data-${PROJECT_SLUG}:/home/agent/.local/share/kiro-cli"

    # ── Host credentials (read-only — auth files copied into volumes at startup)
    -v "${HOME}/.claude:/home/agent/.claude-host:ro"
    -v "${HOME}/.claude.json:/home/agent/.claude.json-host:ro"
    -v "${HOME}/.gemini:/home/agent/.gemini-host:ro"
    -v "${HOME}/.kiro:/home/agent/.kiro-host:ro"
    -v "${HOME}/.local/share/kiro-cli:/home/agent/.local/share/kiro-cli-host:ro"

    # ── Security ──────────────────────────────────────────────────────────
    --cap-drop=ALL
    --cap-add=NET_ADMIN
    --cap-add=NET_RAW
    --cap-add=CHOWN
    --cap-add=DAC_OVERRIDE
    --cap-add=FOWNER
    --cap-add=SETUID
    --cap-add=SETGID

    # Map host UID 1:1 into container so bind-mounted files have correct ownership
    --userns=keep-id
)

# Pass API keys and terminal capabilities
[ -n "${ANTHROPIC_API_KEY:-}" ]    && PODMAN_ARGS+=(-e "ANTHROPIC_API_KEY=${ANTHROPIC_API_KEY}")
[ -n "${OPENAI_API_KEY:-}" ]       && PODMAN_ARGS+=(-e "OPENAI_API_KEY=${OPENAI_API_KEY}")
[ -n "${GEMINI_API_KEY:-}" ]       && PODMAN_ARGS+=(-e "GEMINI_API_KEY=${GEMINI_API_KEY}")
[ -n "${GOOGLE_API_KEY:-}" ]       && PODMAN_ARGS+=(-e "GOOGLE_API_KEY=${GOOGLE_API_KEY}")
[ -n "${TERM:-}" ]                 && PODMAN_ARGS+=(-e "TERM=${TERM}")
[ -n "${COLORTERM:-}" ]            && PODMAN_ARGS+=(-e "COLORTERM=${COLORTERM}")


# Network mode
if [ "${NETWORK:-}" = "none" ]; then
    echo "Network: FULLY ISOLATED (--network=none)"
    PODMAN_ARGS+=(--network=none)
elif [ "${FIREWALL:-}" = "off" ]; then
    echo "Network: UNRESTRICTED (firewall disabled)"
    PODMAN_ARGS+=(-e "SKIP_FIREWALL=1")
else
    echo "Network: WHITELISTED (iptables firewall — may need --cap-add in rootless mode)"
fi

# ── Docker-in-Docker (DinD) ─────────────────────────────────────────────────
if [ "${DOCKER:-}" = "on" ]; then
    echo "Docker:  ENABLED (secure mode — targeted capabilities)"
    PODMAN_ARGS+=(
        --cap-add=SYS_ADMIN
        --cap-add=MKNOD
        --security-opt seccomp=unconfined
        --security-opt apparmor=unconfined
        -v "agent-silo-docker-${PROJECT_SLUG}:/var/lib/docker"
        -e DOCKER_ENABLED=1
    )
elif [ "${DOCKER:-}" = "privileged" ]; then
    echo "Docker:  ENABLED (privileged mode — reduced isolation)"
    PODMAN_ARGS+=(
        --privileged
        -v "agent-silo-docker-${PROJECT_SLUG}:/var/lib/docker"
        -e DOCKER_ENABLED=1
    )
else
    # no-new-privileges is incompatible with DinD, so only add it when Docker is off
    PODMAN_ARGS+=(--security-opt=no-new-privileges)
fi

echo ""

# ── Launch or attach ─────────────────────────────────────────────────────────
if podman inspect "${CONTAINER_NAME}" &>/dev/null; then
    echo "Container already running — opening new shell session."
    echo ""
    exec "${SCRIPT_DIR}/shell.sh" "${PROJECT_DIR}"
else
    podman "${PODMAN_ARGS[@]}" "${IMAGE_NAME}:${TAG}"
fi
