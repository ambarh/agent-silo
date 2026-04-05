#!/usr/bin/env bash
# ── Run Agent Silo (Docker) ──────────────────────────────────────────────────
#
# Usage:
#   ./run.sh                        # mounts current directory as /workspace
#   ./run.sh /path/to/project       # mounts specified directory
#   FIREWALL=off ./run.sh           # disable network firewall (full internet)
#   NETWORK=none ./run.sh           # complete network isolation (no internet)
#   DOCKER=on ./run.sh              # enable Docker-in-Docker (secure mode)
#   DOCKER=privileged ./run.sh      # enable Docker-in-Docker (full privileged)
#
# ──────────────────────────────────────────────────────────────────────────────
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMAGE_NAME="${AGENT_SILO_IMAGE:-agent-silo}"
TAG="${AGENT_SILO_TAG:-latest}"
PROJECT_SLUG="$(basename "${1:-$(pwd)}")"
CONTAINER_NAME="agent-silo-${PROJECT_SLUG}"

# Project directory: first arg, or current directory
PROJECT_DIR="${1:-$(pwd)}"
PROJECT_DIR="$(cd "$PROJECT_DIR" && pwd)"  # resolve to absolute path

if [ ! -d "$PROJECT_DIR" ]; then
    echo "Error: ${PROJECT_DIR} is not a directory"
    exit 1
fi

echo "╔══════════════════════════════════════════════════════════════╗"
echo "║  Agent Silo — Docker                                        ║"
echo "╠══════════════════════════════════════════════════════════════╣"
echo "║  Project:   ${PROJECT_DIR}"
echo "║  Image:     ${IMAGE_NAME}:${TAG}"
echo "║  Container: ${CONTAINER_NAME}"
echo "╚══════════════════════════════════════════════════════════════╝"
echo ""

# ── Build Docker arguments ───────────────────────────────────────────────────

DOCKER_ARGS=(
    run
    -it
    --rm
    --name "${CONTAINER_NAME}"

    # ── Filesystem: only the project directory ────────────────────────────
    -v "${PROJECT_DIR}:/workspace"

    # ── Persistent volumes (survive container restarts) ───────────────────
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

    # ── Security hardening ────────────────────────────────────────────────
    --cap-drop=ALL
    # Add back NET_ADMIN + NET_RAW for iptables firewall inside container
    --cap-add=NET_ADMIN
    --cap-add=NET_RAW
    # CHOWN + DAC_OVERRIDE + FOWNER: needed by entrypoint (as root) to copy
    # host credentials into agent-owned directories. These capabilities are
    # automatically dropped when the entrypoint switches to the agent user.
    --cap-add=CHOWN
    --cap-add=DAC_OVERRIDE
    --cap-add=FOWNER
    --cap-add=SETUID
    --cap-add=SETGID

    # ── API keys (pass from host environment) ─────────────────────────────
    # Only keys that are set will be passed through
)

# Pass through API keys and terminal capabilities if they exist in the host environment
[ -n "${ANTHROPIC_API_KEY:-}" ]    && DOCKER_ARGS+=(-e "ANTHROPIC_API_KEY=${ANTHROPIC_API_KEY}")
[ -n "${OPENAI_API_KEY:-}" ]       && DOCKER_ARGS+=(-e "OPENAI_API_KEY=${OPENAI_API_KEY}")
[ -n "${GEMINI_API_KEY:-}" ]       && DOCKER_ARGS+=(-e "GEMINI_API_KEY=${GEMINI_API_KEY}")
[ -n "${GOOGLE_API_KEY:-}" ]       && DOCKER_ARGS+=(-e "GOOGLE_API_KEY=${GOOGLE_API_KEY}")
[ -n "${TERM:-}" ]                 && DOCKER_ARGS+=(-e "TERM=${TERM}")
[ -n "${COLORTERM:-}" ]            && DOCKER_ARGS+=(-e "COLORTERM=${COLORTERM}")


# ── Network mode ─────────────────────────────────────────────────────────────
if [ "${NETWORK:-}" = "none" ]; then
    echo "Network: FULLY ISOLATED (--network=none)"
    DOCKER_ARGS+=(--network=none)
    # Remove NET_ADMIN/NET_RAW caps since no network at all
    # (they were added above but won't matter with --network=none)
elif [ "${FIREWALL:-}" = "off" ]; then
    echo "Network: UNRESTRICTED (firewall disabled)"
    DOCKER_ARGS+=(-e "SKIP_FIREWALL=1")
else
    echo "Network: WHITELISTED (iptables firewall active)"
fi

# ── Docker-in-Docker (DinD) ─────────────────────────────────────────────────
if [ "${DOCKER:-}" = "on" ]; then
    echo "Docker:  ENABLED (secure mode — targeted capabilities)"
    DOCKER_ARGS+=(
        --cap-add=SYS_ADMIN
        --cap-add=MKNOD
        --security-opt seccomp=unconfined
        --security-opt apparmor=unconfined
        -v "agent-silo-docker-${PROJECT_SLUG}:/var/lib/docker"
        -e DOCKER_ENABLED=1
    )
elif [ "${DOCKER:-}" = "privileged" ]; then
    echo "Docker:  ENABLED (privileged mode — reduced isolation)"
    DOCKER_ARGS+=(
        --privileged
        -v "agent-silo-docker-${PROJECT_SLUG}:/var/lib/docker"
        -e DOCKER_ENABLED=1
    )
else
    # no-new-privileges is incompatible with DinD, so only add it when Docker is off
    DOCKER_ARGS+=(--security-opt=no-new-privileges)
fi

# ── Optional: Git credentials (UNCOMMENT to enable — reduces isolation) ──────
# DOCKER_ARGS+=(-v "${HOME}/.gitconfig:/home/agent/.gitconfig:ro")
# DOCKER_ARGS+=(-v "${HOME}/.ssh:/home/agent/.ssh:ro")

# ── Optional: Forward SSH agent (UNCOMMENT to enable) ────────────────────────
# if [ -n "${SSH_AUTH_SOCK:-}" ]; then
#     DOCKER_ARGS+=(-v "${SSH_AUTH_SOCK}:/ssh-agent" -e "SSH_AUTH_SOCK=/ssh-agent")
# fi

echo ""

# ── Launch or attach ─────────────────────────────────────────────────────────
if docker inspect "${CONTAINER_NAME}" &>/dev/null; then
    echo "Container already running — opening new shell session."
    echo ""
    exec "${SCRIPT_DIR}/shell.sh" "${PROJECT_DIR}"
else
    docker "${DOCKER_ARGS[@]}" "${IMAGE_NAME}:${TAG}"
fi
