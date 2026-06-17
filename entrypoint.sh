#!/usr/bin/env bash
# ── Agent Silo Entrypoint ────────────────────────────────────────────────────
#
# Runs as root to:
#   1. Copy host credentials into agent-owned directories
#   2. Initialize the iptables firewall
# Then drops to the unprivileged agent user.
# ──────────────────────────────────────────────────────────────────────────────

set -euo pipefail

AGENT_USER="agent"
AGENT_HOME="/home/${AGENT_USER}"

# ── Logging helper (silent when QUIET=1) ────────────────────────────────────
log() { [ "${QUIET:-0}" = "1" ] || echo "$@"; }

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
    # Kiro CLI: Clear auth tokens from SQLite database (auth_kv table stores key-value pairs
    # where keys follow pattern 'kirocli:*:token'). We preserve non-auth data like history,
    # conversations, and state which live in separate tables.
    if command -v sqlite3 &>/dev/null && [ -f "${AGENT_HOME}/.local/share/kiro-cli/data.sqlite3" ]; then
        sqlite3 "${AGENT_HOME}/.local/share/kiro-cli/data.sqlite3" \
            "DELETE FROM auth_kv WHERE key LIKE 'kirocli:%:token';" 2>/dev/null || true
    fi
}
trap cleanup_credentials EXIT

# ── Match /workspace ownership ───────────────────────────────────────────────
# To ensure files created in the container have the correct ownership on the
# host, we adjust the agent user's UID and GID to match the /workspace directory.
# This handles both rootful Docker and rootless Podman (with --userns=keep-id).
WORKSPACE_UID="$(stat -c '%u' /workspace)"
WORKSPACE_GID="$(stat -c '%g' /workspace)"
AGENT_UID="$(id -u "${AGENT_USER}")"
AGENT_GID="$(id -g "${AGENT_USER}")"

if [ "$WORKSPACE_UID" != "0" ] && [ "$WORKSPACE_UID" != "$AGENT_UID" ]; then
    log "Updating ${AGENT_USER} UID to ${WORKSPACE_UID} (matches host user)"
    usermod -o -u "$WORKSPACE_UID" "${AGENT_USER}" 2>&1 | grep -v "no changes" || true
fi

if [ "$WORKSPACE_GID" != "0" ] && [ "$WORKSPACE_GID" != "$AGENT_GID" ]; then
    log "Updating ${AGENT_USER} GID to ${WORKSPACE_GID} (matches host group)"
    groupmod -o -g "$WORKSPACE_GID" "${AGENT_USER}" 2>&1 | grep -v "no changes" || true
    usermod -g "$WORKSPACE_GID" "${AGENT_USER}" 2>&1 | grep -v "no changes" || true
fi

# Ensure the agent user owns its own home and persistent volumes after UID/GID change.
# Only run the expensive recursive chown when UID or GID was actually remapped.
# We ignore errors on read-only host mounts.
if [ "$WORKSPACE_UID" != "0" ] && { [ "$WORKSPACE_UID" != "$AGENT_UID" ] || [ "$WORKSPACE_GID" != "$AGENT_GID" ]; }; then
    log "Fixing ownership after UID/GID change (this may take a moment)..."
    chown -R "${AGENT_USER}:${AGENT_USER}" "${AGENT_HOME}" /commandhistory 2>/dev/null || true
fi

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
    chmod 600 "${AGENT_HOME}/.claude/.credentials.json"
fi

# Copy onboarding/account state from host. This file lives in $HOME (not inside
# the $HOME/.claude volume), so it's always ephemeral and must be refreshed.
if [ -f "${AGENT_HOME}/.claude.json-host" ]; then
    cp --no-preserve=ownership "${AGENT_HOME}/.claude.json-host" "${AGENT_HOME}/.claude.json"
    chown "${AGENT_USER}:${AGENT_USER}" "${AGENT_HOME}/.claude.json"
    chmod 600 "${AGENT_HOME}/.claude.json"
fi

# ── Gemini CLI auth ──────────────────────────────────────────────────────────
for f in oauth_creds.json google_accounts.json; do
    if [ -f "${AGENT_HOME}/.gemini-host/${f}" ]; then
        cp --no-preserve=ownership "${AGENT_HOME}/.gemini-host/${f}" \
            "${AGENT_HOME}/.gemini/${f}"
        chown "${AGENT_USER}:${AGENT_USER}" "${AGENT_HOME}/.gemini/${f}"
        chmod 600 "${AGENT_HOME}/.gemini/${f}"
    fi
done

# ── Antigravity CLI config ────────────────────────────────────────────────────
mkdir -p "${AGENT_HOME}/.gemini/antigravity-cli"
if [ -f "${AGENT_HOME}/.gemini-host/antigravity-cli/settings.json" ]; then
    cp --no-preserve=ownership "${AGENT_HOME}/.gemini-host/antigravity-cli/settings.json" \
        "${AGENT_HOME}/.gemini/antigravity-cli/settings.json"
    chown "${AGENT_USER}:${AGENT_USER}" "${AGENT_HOME}/.gemini/antigravity-cli/settings.json"
    chmod 600 "${AGENT_HOME}/.gemini/antigravity-cli/settings.json"
fi

# ── Kiro CLI auth ───────────────────────────────────────────────────────
# Kiro CLI stores auth tokens in a SQLite database at
# ~/.local/share/kiro-cli/data.sqlite3. We preserve the container's database
# (with history/state) but refresh auth tokens from the host on every startup.
mkdir -p "${AGENT_HOME}/.local/share/kiro-cli"
if [ -f "${AGENT_HOME}/.local/share/kiro-cli-host/data.sqlite3" ] && \
   command -v sqlite3 &>/dev/null; then
    # Copy host DB to temp location
    cp --no-preserve=ownership "${AGENT_HOME}/.local/share/kiro-cli-host/data.sqlite3" \
        "${AGENT_HOME}/.local/share/kiro-cli/host-temp.sqlite3"
    
    # If container DB doesn't exist, use host DB as starting point
    if [ ! -f "${AGENT_HOME}/.local/share/kiro-cli/data.sqlite3" ]; then
        mv "${AGENT_HOME}/.local/share/kiro-cli/host-temp.sqlite3" \
            "${AGENT_HOME}/.local/share/kiro-cli/data.sqlite3"
    else
        # Refresh auth tokens from host into container DB (only if host has tokens)
        if sqlite3 "${AGENT_HOME}/.local/share/kiro-cli/host-temp.sqlite3" \
            "SELECT 1 FROM auth_kv WHERE key LIKE 'kirocli:%:token' LIMIT 1;" >/dev/null 2>&1; then
            sqlite3 "${AGENT_HOME}/.local/share/kiro-cli/data.sqlite3" <<EOF
ATTACH DATABASE '${AGENT_HOME}/.local/share/kiro-cli/host-temp.sqlite3' AS host;
DELETE FROM auth_kv WHERE key LIKE 'kirocli:%:token';
INSERT OR REPLACE INTO auth_kv SELECT * FROM host.auth_kv WHERE key LIKE 'kirocli:%:token';
DETACH DATABASE host;
EOF
        fi
        rm -f "${AGENT_HOME}/.local/share/kiro-cli/host-temp.sqlite3"
    fi
fi
# Only chown the data.sqlite3 file (not the entire directory recursively)
chown "${AGENT_USER}:${AGENT_USER}" "${AGENT_HOME}/.local/share/kiro-cli/data.sqlite3" 2>/dev/null || true
chmod 600 "${AGENT_HOME}/.local/share/kiro-cli/data.sqlite3" 2>/dev/null || true
# Copy ~/.kiro settings (MCP config, agents, etc.) if present
if [ -d "${AGENT_HOME}/.kiro-host" ]; then
    mkdir -p "${AGENT_HOME}/.kiro"
    cp -a --no-preserve=ownership "${AGENT_HOME}/.kiro-host/." "${AGENT_HOME}/.kiro/"
    chown -R "${AGENT_USER}:${AGENT_USER}" "${AGENT_HOME}/.kiro"
fi

# ── Start Docker Daemon ───────────────────────────────────────────────────────
if [ "${DOCKER_ENABLED:-}" = "1" ] && command -v dockerd &>/dev/null; then
    log "Starting Docker daemon..."
    # Clear any stale pid files that might exist from a previous session
    rm -f /var/run/docker.pid
    
    # Start dockerd in the background. We redirect output to a log file
    # to avoid cluttering the agent's shell, but it's available for debugging.
    dockerd > /var/log/dockerd.log 2>&1 &
    
    # Wait for the daemon to be ready (up to 30 seconds)
    timeout=30
    while ! docker info >/dev/null 2>&1; do
        if [ "$timeout" -le 0 ]; then
            log "  WARNING: Docker daemon failed to start within 30s."
            break
        fi
        sleep 1
        timeout=$((timeout - 1))
    done
    
    if [ "$timeout" -gt 0 ]; then
        log "  OK: Docker daemon is ready."
    fi
fi

# ── Export Sandbox indicator ─────────────────────────────────────────────────
# Claude Code refuses --dangerously-skip-permissions when running as root
# unless IS_SANDBOX=1 is set.
export IS_SANDBOX=1

# ── Initialize firewall (needs root for iptables) ────────────────────────────
if [ "${SKIP_FIREWALL:-}" = "1" ]; then
    log "Firewall: SKIPPED (SKIP_FIREWALL=1)"
else
    log "Initializing network firewall..."
    if /usr/local/bin/init-firewall.sh; then
        # Re-resolve whitelisted domains every 15 minutes so CDN IP changes
        # are picked up without restarting the container.
        ( while true; do
              sleep 900
              QUIET=1 /usr/local/bin/init-firewall.sh || true
          done ) &
    else
        log ""
        log "ERROR: Firewall initialization failed."
        log "This can happen in rootless Podman or restricted environments."
        log "Ensure the container has NET_ADMIN and NET_RAW capabilities."
        log "To run without network isolation, set SKIP_FIREWALL=1."
        log ""
        exit 1
    fi
fi

# Print a welcome banner
log ""
log "╔══════════════════════════════════════════════════════════════╗"
log "║  Agent Silo                                                 ║"
log "║                                                             ║"
log "║  Your project is mounted at /workspace                      ║"
log "║  Network is restricted to whitelisted domains               ║"
log "║  Host filesystem is NOT accessible                          ║"
log "║                                                             ║"
log "║  Start your agent:                                          ║"
log "║    claude --dangerously-skip-permissions                    ║"
log "║    gemini --yolo                                            ║"
log "║    agy --dangerously-skip-permissions                       ║"
log "║    kiro-cli                                                 ║"
log "║                                                             ║"
log "║  Your local IDE sees all file changes in real time.         ║"
log "╚══════════════════════════════════════════════════════════════╝"
log ""

# ── Drop Privileges ──────────────────────────────────────────────────────────
# If /workspace is owned by root (UID 0), we stay as root. In rootless Docker/
# Podman, "root" inside the container is actually the host user. Staying as
# root ensures created files have the correct ownership on the host.
# Otherwise, we drop to the agent user (whose UID/GID we matched above).

if [ "$(id -u)" = "0" ] && [ "$WORKSPACE_UID" = "0" ]; then
    log "Running as root to match workspace ownership (host user mapping)."
    # Root uses the agent's home directory to access all installed tools and config.
    export HOME="${AGENT_HOME}"
    export USER=root
    # Ensure root owns the TTY for interactive use
    [ -t 0 ] && chown root "$(tty)" 2>/dev/null || true
    exec "$@"
else
    # Drop to the unprivileged agent user
    # Ensure the agent user owns the TTY for interactive use
    [ -t 0 ] && chown "${AGENT_USER}" "$(tty)" 2>/dev/null || true
    exec runuser -u "${AGENT_USER}" -- "$@"
fi
