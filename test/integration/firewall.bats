#!/usr/bin/env bats

load '../test_helper/setup'

setup() {
  export CONTAINER_NAME="agent-sandbox-firewall-test-$$"
}

teardown() {
  docker rm -f "${CONTAINER_NAME}" 2>/dev/null || true
}

@test "firewall initializes in privileged container" {
  run docker run --name "${CONTAINER_NAME}" \
    --privileged \
    --cap-add=NET_ADMIN \
    agent-sandbox:latest \
    bash -c "sleep 2 && echo 'done'"
  assert_success
  assert_output --partial "Initializing network firewall"
  assert_output --partial "Firewall active"
}

@test "firewall creates iptables rules" {
  run docker run --name "${CONTAINER_NAME}" \
    --privileged \
    --cap-add=NET_ADMIN \
    -e QUIET=1 \
    agent-sandbox:latest \
    bash -c "sleep 2 && iptables -L OUTPUT -n"
  assert_success
  assert_output --partial "DROP"
}

@test "firewall allows DNS traffic" {
  run docker run --name "${CONTAINER_NAME}" \
    --privileged \
    --cap-add=NET_ADMIN \
    -e QUIET=1 \
    agent-sandbox:latest \
    bash -c "sleep 2 && iptables -L OUTPUT -n | grep -E 'dpt:53'"
  assert_success
}

@test "firewall allows whitelisted domains" {
  run docker run --name "${CONTAINER_NAME}" \
    --privileged \
    --cap-add=NET_ADMIN \
    -e QUIET=1 \
    agent-sandbox:latest \
    bash -c "sleep 2 && iptables -L OUTPUT -n -v"
  assert_success
  # Should have rules for whitelisted IPs
  assert_output --partial "ACCEPT"
}

@test "firewall resolves domains from whitelist" {
  run docker run --name "${CONTAINER_NAME}" \
    --privileged \
    --cap-add=NET_ADMIN \
    agent-sandbox:latest \
    bash -c "sleep 1 && echo 'done'"
  assert_success
  assert_output --partial "Resolved:"
  assert_output --partial "domains"
}

@test "firewall default policy is DROP" {
  run docker run --name "${CONTAINER_NAME}" \
    --privileged \
    --cap-add=NET_ADMIN \
    -e QUIET=1 \
    agent-sandbox:latest \
    bash -c "sleep 2 && iptables -L OUTPUT -n | head -1"
  assert_success
  assert_output --partial "DROP"
}
