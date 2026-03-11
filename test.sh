#!/usr/bin/env bash
# ── Run Agent Sandbox Tests ──────────────────────────────────────────────────
#
# Usage:
#   ./test.sh                       # run all tests
#   ./test.sh unit                  # run only unit tests
#   ./test.sh integration           # run only integration tests (requires Docker)
#   ./test.sh smoke                 # run only smoke tests
#   ./test.sh test/unit/build.bats  # run specific test file
#
# ──────────────────────────────────────────────────────────────────────────────
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BATS="${SCRIPT_DIR}/test/bats/bin/bats"

# 1. Ensure submodules are initialized
if [ ! -f "$BATS" ]; then
    echo "Initializing submodules..."
    git submodule update --init --recursive
fi

# 2. Determine which tests to run
SUITE="${1:-all}"

case "$SUITE" in
    unit)
        echo "Suite: Unit Tests (fast, no Docker required)"
        echo ""
        "$BATS" -r "${SCRIPT_DIR}/test/unit/"
        ;;
    integration)
        echo "Suite: Integration Tests (requires Docker)"
        echo ""
        "$BATS" -r "${SCRIPT_DIR}/test/integration/"
        ;;
    smoke)
        echo "Suite: Smoke Tests"
        echo ""
        "$BATS" "${SCRIPT_DIR}/test/smoke.bats"
        ;;
    all)
        echo "Suite: All Tests (unit, integration, smoke)"
        echo ""
        "$BATS" -r "${SCRIPT_DIR}/test/unit/"
        "$BATS" -r "${SCRIPT_DIR}/test/integration/"
        "$BATS" "${SCRIPT_DIR}/test/smoke.bats"
        ;;
    *)
        # If it's a file or directory, run it directly
        if [ -e "$SUITE" ]; then
            echo "Suite: Custom (${SUITE})"
            echo ""
            if [ -d "$SUITE" ]; then
                "$BATS" -r "$SUITE"
            else
                "$BATS" "$SUITE"
            fi
        else
            echo "Error: Unknown test suite '${SUITE}'"
            echo "Usage: ./test.sh [unit|integration|smoke|all|path/to/test]"
            exit 1
        fi
        ;;
esac
