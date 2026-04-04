#!/usr/bin/env bash
# ── Agent Silo Firewall ───────────────────────────────────────────────────
#
# Restricts outbound network access to whitelisted domains only.
# Runs as root at container startup via the entrypoint.
#
# Uses iptables-restore / ip6tables-restore for atomic rule application.
# This avoids a window of unrestricted traffic during re-resolves, since
# the entire ruleset is swapped in a single kernel call.
#
# Set QUIET=1 to suppress output (used by the background re-resolve loop).
#
# Based on the approach from Anthropic's official claude-code devcontainer,
# adapted for a standalone container setup.
# ──────────────────────────────────────────────────────────────────────────────

set -euo pipefail

WHITELIST_FILE="${WHITELIST_FILE:-/etc/agent-silo/whitelist.conf}"
RESOLVED=0
FAILED=0
TOTAL=0

# ── Logging helper (silent when QUIET=1) ────────────────────────────────────
log() { [ "${QUIET:-0}" = "1" ] || echo "$@"; }

log "=== Agent Silo Firewall ==="
log "Reading whitelist from ${WHITELIST_FILE}"

# ── Resolve whitelisted domains (parallel) ──────────────────────────────────
IPV4_ADDRS=()
IPV6_ADDRS=()
TMPDIR=$(mktemp -d)
trap "rm -rf ${TMPDIR}" EXIT

resolve_domain() {
    local domain="$1" tmpfile="$2"
    local ips="" ips6=""
    # Try 10 times to catch more IPs from rotation (many CDNs/APIs rotate DNS)
    for i in {1..10}; do
        ips+="$(dig +short "$domain" A 2>/dev/null | grep -E '^([0-9]{1,3}\.){3}[0-9]{1,3}$' || true) "
        ips6+="$(dig +short "$domain" AAAA 2>/dev/null | grep -E '^[0-9a-fA-F:]+$' || true) "
    done
    # Deduplicate
    ips=$(echo "$ips" | tr ' ' '\n' | sort -u | xargs)
    ips6=$(echo "$ips6" | tr ' ' '\n' | sort -u | xargs)
    echo "$domain|$ips|$ips6" > "$tmpfile"
}

if [ -f "${WHITELIST_FILE}" ]; then
    while IFS= read -r domain || [ -n "$domain" ]; do
        domain=$(echo "$domain" | sed 's/#.*//' | xargs)
        [ -z "$domain" ] && continue
        TOTAL=$((TOTAL + 1))
        
        # Launch parallel resolution (limit to 20 concurrent jobs)
        while [ "$(jobs -r | wc -l)" -ge 20 ]; do sleep 0.1; done
        resolve_domain "$domain" "${TMPDIR}/${TOTAL}" &
    done < "${WHITELIST_FILE}"
    wait
    
    # Collect results
    for result in "${TMPDIR}"/*; do
        [ -f "$result" ] || continue
        IFS='|' read -r domain ips ips6 < "$result"
        
        if [ -z "$ips" ] && [ -z "$ips6" ]; then
            log "  WARN: Could not resolve ${domain} — skipping"
            FAILED=$((FAILED + 1))
            continue
        fi
        
        for ip in $ips; do IPV4_ADDRS+=("$ip"); done
        for ip in $ips6; do IPV6_ADDRS+=("$ip"); done
        RESOLVED=$((RESOLVED + 1))
        log "  OK: ${domain} ($(echo "$ips" "$ips6" | wc -w) addresses)"
    done
else
    log "  WARN: No whitelist file found at ${WHITELIST_FILE}"
    log "  WARN: Firewall will block ALL outbound traffic except DNS"
fi

# ── Build iptables-restore ruleset for atomic application ────────────────────
# The entire filter table is replaced in one kernel call — no window where
# traffic is unrestricted between flush and rule insertion.

build_ruleset() {
    local addrs_var="$1"
    # Start with table header and chain policies
    cat <<'HEADER'
*filter
:INPUT ACCEPT [0:0]
:FORWARD ACCEPT [0:0]
:OUTPUT DROP [0:0]
-A OUTPUT -o lo -j ACCEPT
-A OUTPUT -m state --state ESTABLISHED,RELATED -j ACCEPT
-A OUTPUT -p udp --dport 53 -j ACCEPT
-A OUTPUT -p tcp --dport 53 -j ACCEPT
HEADER
    # Per-IP allow rules
    local -n addrs="$addrs_var"
    for ip in "${addrs[@]+"${addrs[@]}"}"; do
        echo "-A OUTPUT -d ${ip} -j ACCEPT"
    done
    echo "COMMIT"
}

build_ruleset IPV4_ADDRS | iptables-restore
build_ruleset IPV6_ADDRS | ip6tables-restore

log ""
log "=== Firewall active ==="
log "  Resolved: ${RESOLVED}/${TOTAL} domains"
[ "$FAILED" -gt 0 ] && log "  Failed:   ${FAILED}/${TOTAL} (container will still start)"
log "  Policy:   DEFAULT DENY (all non-whitelisted outbound blocked)"
log ""
