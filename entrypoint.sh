#!/usr/bin/env bash
# ── Agent Sandbox Entrypoint ─────────────────────────────────────────────────
#
# Runs as root to:
#   1. Copy host credentials into agent-owned directories
#   2. Initialize the iptables firewall
# Then drops to the unprivileged agent user.
# ──────────────────────────────────────────────────────────────────────────────

set -euo pipefail

AGENT_USER="agent"
AGENT_HOME="/home/${AGENT_USER}"

# ── Clean up copied credentials on exit ───────────────────────────────────
# Credentials are copied from read-only host mounts into writable locations
# for the session. Remove them when the container stops so they don't persist
# in the named volumes across sessions (a compromised future session could
# read stale tokens).
cleanup_credentials() {
    rm -f "${AGENT_HOME}/.claude/.credentials.json"
    rm -f "${AGENT_HOME}/.claude.json"
    rm -f "${AGENT_HOME}/.gemini/oauth_creds.json"
    rm -f "${AGENT_HOME}/.gemini/google_accounts.json"
}
trap cleanup_credentials EXIT

# ── Fix /workspace ownership for rootless Docker/Podman ──────────────────────
# Bind-mounted directories appear owned by root due to UID remapping. Add the
# agent user to the owning group so it can read/write the project files.
WORKSPACE_GID="$(stat -c '%g' /workspace)"
usermod -aG "$WORKSPACE_GID" "${AGENT_USER}"

# ── Copy host credentials ────────────────────────────────────────────────────
# Host directories are bind-mounted read-only at *-host paths. We copy their
# contents into agent-owned directories to handle UID remapping in rootless
# Docker/Podman.
# ── Claude Code auth ─────────────────────────────────────────────────────────
# Always refresh credentials from host (tokens may have been rotated).
if [ -f "${AGENT_HOME}/.claude-host/.credentials.json" ]; then
    cp --no-preserve=ownership "${AGENT_HOME}/.claude-host/.credentials.json" \
        "${AGENT_HOME}/.claude/.credentials.json"
    chown "${AGENT_USER}:${AGENT_USER}" "${AGENT_HOME}/.claude/.credentials.json"
fi

# Copy onboarding/account state from host. This file lives in $HOME (not inside
# the $HOME/.claude volume), so it's always ephemeral and must be refreshed.
if [ -f "${AGENT_HOME}/.claude.json-host" ]; then
    cp --no-preserve=ownership "${AGENT_HOME}/.claude.json-host" "${AGENT_HOME}/.claude.json"
    chown "${AGENT_USER}:${AGENT_USER}" "${AGENT_HOME}/.claude.json"
fi

# ── Gemini CLI auth ──────────────────────────────────────────────────────────
for f in oauth_creds.json google_accounts.json; do
    if [ -f "${AGENT_HOME}/.gemini-host/${f}" ]; then
        cp --no-preserve=ownership "${AGENT_HOME}/.gemini-host/${f}" \
            "${AGENT_HOME}/.gemini/${f}"
        chown "${AGENT_USER}:${AGENT_USER}" "${AGENT_HOME}/.gemini/${f}"
    fi
done

# ── Initialize firewall (needs root for iptables) ────────────────────────────
if [ "${SKIP_FIREWALL:-}" = "1" ]; then
    echo "Firewall: SKIPPED (SKIP_FIREWALL=1)"
else
    echo "Initializing network firewall..."
    if /usr/local/bin/init-firewall.sh; then
        # Re-resolve whitelisted domains every 15 minutes so CDN IP changes
        # are picked up without restarting the container.
        ( while true; do
              sleep 900
              QUIET=1 /usr/local/bin/init-firewall.sh || true
          done ) &
    else
        echo ""
        echo "WARNING: Firewall initialization failed."
        echo "This can happen in rootless Podman or restricted environments."
        echo "Consider using NETWORK=none for strict isolation instead."
        echo ""
    fi
fi

# Print a welcome banner
echo ""
echo "╔══════════════════════════════════════════════════════════════╗"
echo "║  Agent Sandbox                                              ║"
echo "║                                                             ║"
echo "║  Your project is mounted at /workspace                      ║"
echo "║  Network is restricted to whitelisted domains               ║"
echo "║  Host filesystem is NOT accessible                          ║"
echo "║                                                             ║"
echo "║  Start your agent:                                          ║"
echo "║    claude --dangerously-skip-permissions                    ║"
echo "║                                                             ║"
echo "║  Your local IDE sees all file changes in real time.         ║"
echo "╚══════════════════════════════════════════════════════════════╝"
echo ""

# Drop to the unprivileged agent user and execute CMD (defaults to zsh)
exec runuser -u "${AGENT_USER}" -- "$@"
