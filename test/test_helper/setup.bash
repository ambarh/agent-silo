#!/usr/bin/env bash
# Common test setup for all bats tests

# Determine test root directory
TEST_ROOT="$(cd "${BATS_TEST_DIRNAME}/.." && pwd)"
if [[ "${BATS_TEST_DIRNAME}" == */unit ]] || [[ "${BATS_TEST_DIRNAME}" == */integration ]]; then
  TEST_ROOT="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)"
fi

# Load bats helper libraries
load "${TEST_ROOT}/test/test_helper/bats-support/load"
load "${TEST_ROOT}/test/test_helper/bats-assert/load"
load "${TEST_ROOT}/test/test_helper/bats-file/load"

# Project root directory
PROJECT_ROOT="${TEST_ROOT}"

# Export common paths
export PROJECT_ROOT
export PATH="${PROJECT_ROOT}:${PATH}"
