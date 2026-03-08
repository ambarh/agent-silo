#!/usr/bin/env bash
# ── Agent Sandbox Firewall ───────────────────────────────────────────────────
#
# Restricts outbound network access to whitelisted domains only.
# Runs as root at container startup via the entrypoint.
#
# Based on the approach from Anthropic's official claude-code devcontainer,
# adapted for a standalone container setup.
# ──────────────────────────────────────────────────────────────────────────────

set -euo pipefail

WHITELIST_FILE="/etc/agent-sandbox/whitelist.conf"
RESOLVED=0
FAILED=0
TOTAL=0

echo "=== Agent Sandbox Firewall ==="
echo "Reading whitelist from ${WHITELIST_FILE}"

# ── Flush existing OUTPUT rules (idempotent restarts) ────────────────────────
iptables  -F OUTPUT 2>/dev/null || true
ip6tables -F OUTPUT 2>/dev/null || true

# ── Allow loopback ───────────────────────────────────────────────────────────
iptables  -A OUTPUT -o lo -j ACCEPT
ip6tables -A OUTPUT -o lo -j ACCEPT

# ── Allow established / related connections ──────────────────────────────────
iptables  -A OUTPUT -m state --state ESTABLISHED,RELATED -j ACCEPT
ip6tables -A OUTPUT -m state --state ESTABLISHED,RELATED -j ACCEPT

# ── Allow DNS (needed to resolve whitelisted domains) ────────────────────────
iptables  -A OUTPUT -p udp --dport 53 -j ACCEPT
iptables  -A OUTPUT -p tcp --dport 53 -j ACCEPT
ip6tables -A OUTPUT -p udp --dport 53 -j ACCEPT
ip6tables -A OUTPUT -p tcp --dport 53 -j ACCEPT

# ── Resolve each whitelisted domain and allow its IPs ────────────────────────
if [ -f "${WHITELIST_FILE}" ]; then
    while IFS= read -r domain || [ -n "$domain" ]; do
        # Skip comments and blank lines
        domain=$(echo "$domain" | sed 's/#.*//' | xargs)
        [ -z "$domain" ] && continue

        TOTAL=$((TOTAL + 1))

        # Resolve domain to IPs (may return multiple)
        ips=$(dig +short "$domain" A 2>/dev/null | grep -E '^[0-9]+\.' || true)
        ips6=$(dig +short "$domain" AAAA 2>/dev/null | grep -E '^[0-9a-fA-F:]+$' || true)

        if [ -z "$ips" ] && [ -z "$ips6" ]; then
            echo "  WARN: Could not resolve ${domain} — skipping"
            FAILED=$((FAILED + 1))
            continue
        fi

        for ip in $ips; do
            iptables -A OUTPUT -d "$ip" -j ACCEPT 2>/dev/null || true
        done

        for ip in $ips6; do
            ip6tables -A OUTPUT -d "$ip" -j ACCEPT 2>/dev/null || true
        done

        RESOLVED=$((RESOLVED + 1))
        echo "  OK: ${domain} ($(echo $ips $ips6 | wc -w) addresses)"

    done < "${WHITELIST_FILE}"
else
    echo "  WARN: No whitelist file found at ${WHITELIST_FILE}"
    echo "  WARN: Firewall will block ALL outbound traffic except DNS"
fi

# ── Default deny ─────────────────────────────────────────────────────────────
iptables  -A OUTPUT -j DROP
ip6tables -A OUTPUT -j DROP

echo ""
echo "=== Firewall active ==="
echo "  Resolved: ${RESOLVED}/${TOTAL} domains"
[ "$FAILED" -gt 0 ] && echo "  Failed:   ${FAILED}/${TOTAL} (container will still start)"
echo "  Policy:   DEFAULT DENY (all non-whitelisted outbound blocked)"
echo ""
