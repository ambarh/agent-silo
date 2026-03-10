#!/usr/bin/env bats

load '../test_helper/setup'

setup() {
  export TEST_TEMP_DIR="$(temp_make)"
  export CONTAINER_NAME="agent-sandbox-test-$$"
}

teardown() {
  docker rm -f "${CONTAINER_NAME}" 2>/dev/null || true
  temp_del "${TEST_TEMP_DIR}"
}

@test "container starts successfully with SKIP_FIREWALL=1" {
  run docker run --name "${CONTAINER_NAME}" -e SKIP_FIREWALL=1 -d agent-sandbox:latest sleep 60
  assert_success
  
  run docker ps --filter "name=${CONTAINER_NAME}" --format "{{.Status}}"
  assert_success
  assert_output --partial "Up"
}

@test "workspace is accessible in container" {
  mkdir -p "${TEST_TEMP_DIR}/workspace"
  echo "test content" > "${TEST_TEMP_DIR}/workspace/test.txt"
  
  run docker run --name "${CONTAINER_NAME}" \
    -v "${TEST_TEMP_DIR}/workspace:/workspace" \
    -e SKIP_FIREWALL=1 \
    -e QUIET=1 \
    agent-sandbox:latest \
    cat /workspace/test.txt
  assert_success
  assert_output "test content"
}

@test "agent user can write to workspace" {
  mkdir -p "${TEST_TEMP_DIR}/workspace"
  
  run docker run --name "${CONTAINER_NAME}" \
    -v "${TEST_TEMP_DIR}/workspace:/workspace" \
    -e SKIP_FIREWALL=1 \
    -e QUIET=1 \
    agent-sandbox:latest \
    bash -c "echo 'written by agent' > /workspace/output.txt && cat /workspace/output.txt"
  assert_success
  assert_output "written by agent"
  
  assert_file_exist "${TEST_TEMP_DIR}/workspace/output.txt"
}

@test "credential directories are created" {
  run docker run --name "${CONTAINER_NAME}" \
    -e SKIP_FIREWALL=1 \
    -e QUIET=1 \
    agent-sandbox:latest \
    bash -c "ls -d /home/agent/.claude /home/agent/.gemini /home/agent/.local/share/kiro-cli"
  assert_success
  assert_output --partial "/home/agent/.claude"
  assert_output --partial "/home/agent/.gemini"
  assert_output --partial "/home/agent/.local/share/kiro-cli"
}

@test "entrypoint prints welcome banner" {
  run docker run --name "${CONTAINER_NAME}" \
    -e SKIP_FIREWALL=1 \
    agent-sandbox:latest \
    echo "test"
  assert_success
  assert_output --partial "Agent Sandbox"
  assert_output --partial "claude --dangerously-skip-permissions"
}
