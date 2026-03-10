#!/usr/bin/env bats

load '../test_helper/setup'

@test "build.sh successfully builds Docker image" {
  run "${PROJECT_ROOT}/build.sh"
  assert_success
  assert_output --partial "Building agent-sandbox:latest"
}

@test "built image exists with correct tag" {
  run docker images agent-sandbox:latest --format "{{.Repository}}:{{.Tag}}"
  assert_success
  assert_output "agent-sandbox:latest"
}

@test "built image contains expected tools" {
  run docker run --rm -e SKIP_FIREWALL=1 -e QUIET=1 agent-sandbox:latest which claude
  assert_success
  
  run docker run --rm -e SKIP_FIREWALL=1 -e QUIET=1 agent-sandbox:latest which gemini
  assert_success
  
  run docker run --rm -e SKIP_FIREWALL=1 -e QUIET=1 agent-sandbox:latest which kiro-cli
  assert_success
  
  run docker run --rm -e SKIP_FIREWALL=1 -e QUIET=1 agent-sandbox:latest which dig
  assert_success
  
  run docker run --rm -e SKIP_FIREWALL=1 -e QUIET=1 agent-sandbox:latest which iptables
  assert_success
}

@test "built image has agent user" {
  run docker run --rm -e SKIP_FIREWALL=1 -e QUIET=1 agent-sandbox:latest id agent
  assert_success
  assert_output --partial "uid="
  assert_output --partial "gid="
}

@test "built image has correct entrypoint" {
  run docker run --rm -e SKIP_FIREWALL=1 -e QUIET=1 agent-sandbox:latest cat /usr/local/bin/entrypoint.sh
  assert_success
  assert_output --partial "Agent Sandbox Entrypoint"
}

@test "built image has firewall script" {
  run docker run --rm -e SKIP_FIREWALL=1 -e QUIET=1 agent-sandbox:latest cat /usr/local/bin/init-firewall.sh
  assert_success
  assert_output --partial "Agent Sandbox Firewall"
}

@test "built image has whitelist configuration" {
  run docker run --rm -e SKIP_FIREWALL=1 -e QUIET=1 agent-sandbox:latest cat /etc/agent-sandbox/whitelist.conf
  assert_success
  assert_output --partial "api.anthropic.com"
}
