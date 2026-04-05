#!/usr/bin/env bash
# ── Shell into a running Agent Silo container ────────────────────────────────
#
# Usage:
#   ./shell.sh                  # opens a shell in the silo for the current dir
#   ./shell.sh /path/to/project # opens a shell in the silo for that project
#
# ──────────────────────────────────────────────────────────────────────────────
set -euo pipefail

PROJECT_DIR="${1:-$(pwd)}"
PROJECT_DIR="$(cd "$PROJECT_DIR" && pwd)"
PROJECT_SLUG="$(basename "$PROJECT_DIR")"
CONTAINER_NAME="agent-silo-${PROJECT_SLUG}"

# Auto-detect container runtime
if command -v docker &>/dev/null && docker inspect "${CONTAINER_NAME}" &>/dev/null; then
    RUNTIME=docker
elif command -v podman &>/dev/null && podman inspect "${CONTAINER_NAME}" &>/dev/null; then
    RUNTIME=podman
else
    echo "Error: container '${CONTAINER_NAME}' is not running."
    echo "Start it first with: ./run.sh ${PROJECT_DIR}"
    exit 1
fi

EXEC_ARGS=(exec -it)

# Pass terminal capabilities from host
[ -n "${TERM:-}" ]      && EXEC_ARGS+=(-e "TERM=${TERM}")
[ -n "${COLORTERM:-}" ] && EXEC_ARGS+=(-e "COLORTERM=${COLORTERM}")

# IS_SANDBOX=1 is exported inside the entrypoint but not inherited by exec'd
# processes, so we pass it explicitly.
EXEC_ARGS+=(-e "IS_SANDBOX=1")

# Mirror the entrypoint's root-vs-agent user decision so the shell experience
# matches the primary session.
WORKSPACE_UID="$("${RUNTIME}" exec "${CONTAINER_NAME}" stat -c '%u' /workspace)"
if [ "${WORKSPACE_UID}" = "0" ]; then
    EXEC_ARGS+=(-u root -e "HOME=/home/agent" -e "USER=root")
else
    EXEC_ARGS+=(-u agent)
fi

EXEC_ARGS+=(-w /workspace "${CONTAINER_NAME}" zsh)

"${RUNTIME}" "${EXEC_ARGS[@]}"
