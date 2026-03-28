#!/usr/bin/env bats

load '../test_helper/setup'

@test "build.sh successfully builds Docker image" {
  run "${PROJECT_ROOT}/build.sh"
  assert_success
  assert_output --partial "Building agent-silo:latest"
}

@test "built image exists with correct tag" {
  run docker images agent-silo:latest --format "{{.Repository}}:{{.Tag}}"
  assert_success
  assert_output "agent-silo:latest"
}

@test "built image contains expected tools" {
  run docker run --rm -e SKIP_FIREWALL=1 -e QUIET=1 agent-silo:latest which claude
  assert_success
  
  run docker run --rm -e SKIP_FIREWALL=1 -e QUIET=1 agent-silo:latest which gemini
  assert_success
  
  run docker run --rm -e SKIP_FIREWALL=1 -e QUIET=1 agent-silo:latest which kiro-cli
  assert_success
  
  run docker run --rm -e SKIP_FIREWALL=1 -e QUIET=1 agent-silo:latest which dig
  assert_success
  
  run docker run --rm -e SKIP_FIREWALL=1 -e QUIET=1 agent-silo:latest which iptables
  assert_success
}

@test "built image has agent user" {
  run docker run --rm -e SKIP_FIREWALL=1 -e QUIET=1 agent-silo:latest id agent
  assert_success
  assert_output --partial "uid="
  assert_output --partial "gid="
}

@test "built image has correct entrypoint" {
  run docker run --rm -e SKIP_FIREWALL=1 -e QUIET=1 agent-silo:latest cat /usr/local/bin/entrypoint.sh
  assert_success
  assert_output --partial "Agent Silo Entrypoint"
}

@test "built image has firewall script" {
  run docker run --rm -e SKIP_FIREWALL=1 -e QUIET=1 agent-silo:latest cat /usr/local/bin/init-firewall.sh
  assert_success
  assert_output --partial "Agent Silo Firewall"
}

@test "built image has whitelist configuration" {
  run docker run --rm -e SKIP_FIREWALL=1 -e QUIET=1 agent-silo:latest cat /etc/agent-silo/whitelist.conf
  assert_success
  assert_output --partial "api.anthropic.com"
}
