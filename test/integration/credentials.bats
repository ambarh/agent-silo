#!/usr/bin/env bats

load '../test_helper/setup'

setup() {
  export TEST_TEMP_DIR="$(temp_make)"
  export CONTAINER_NAME="agent-sandbox-creds-test-$$"
  
  # Create mock credential directories
  mkdir -p "${TEST_TEMP_DIR}/claude-host"
  mkdir -p "${TEST_TEMP_DIR}/gemini-host"
  mkdir -p "${TEST_TEMP_DIR}/kiro-cli-host"
}

teardown() {
  docker rm -f "${CONTAINER_NAME}" 2>/dev/null || true
  temp_del "${TEST_TEMP_DIR}"
}

@test "claude credentials are copied from host mount" {
  echo '{"token":"test-token"}' > "${TEST_TEMP_DIR}/claude-host/.credentials.json"
  
  run docker run --name "${CONTAINER_NAME}" \
    -v "${TEST_TEMP_DIR}/claude-host:/home/agent/.claude-host:ro" \
    -e SKIP_FIREWALL=1 \
    -e QUIET=1 \
    agent-sandbox:latest \
    cat /home/agent/.claude/.credentials.json
  assert_success
  assert_output --partial "test-token"
}

@test "gemini credentials are copied from host mount" {
  echo '{"oauth":"test-oauth"}' > "${TEST_TEMP_DIR}/gemini-host/oauth_creds.json"
  
  run docker run --name "${CONTAINER_NAME}" \
    -v "${TEST_TEMP_DIR}/gemini-host:/home/agent/.gemini-host:ro" \
    -e SKIP_FIREWALL=1 \
    -e QUIET=1 \
    agent-sandbox:latest \
    cat /home/agent/.gemini/oauth_creds.json
  assert_success
  assert_output --partial "test-oauth"
}

@test "copied credentials have correct ownership" {
  echo '{"token":"test"}' > "${TEST_TEMP_DIR}/claude-host/.credentials.json"
  
  run docker run --name "${CONTAINER_NAME}" \
    -v "${TEST_TEMP_DIR}/claude-host:/home/agent/.claude-host:ro" \
    -e SKIP_FIREWALL=1 \
    -e QUIET=1 \
    agent-sandbox:latest \
    stat -c "%U:%G" /home/agent/.claude/.credentials.json
  assert_success
  assert_output "agent:agent"
}

@test "copied credentials have correct permissions" {
  echo '{"token":"test"}' > "${TEST_TEMP_DIR}/claude-host/.credentials.json"

  run docker run --name "${CONTAINER_NAME}" \
    -v "${TEST_TEMP_DIR}/claude-host:/home/agent/.claude-host:ro" \
    -e SKIP_FIREWALL=1 \
    -e QUIET=1 \
    agent-sandbox:latest \
    stat -c "%a" /home/agent/.claude/.credentials.json
  assert_success
  # Should be readable by owner (at least 400 or 600)
  [[ "${output}" =~ ^[46]00$ ]]
}

@test "gemini copied credentials have correct permissions" {
  echo '{"oauth":"test-oauth"}' > "${TEST_TEMP_DIR}/gemini-host/oauth_creds.json"

  run docker run --name "${CONTAINER_NAME}" \
    -v "${TEST_TEMP_DIR}/gemini-host:/home/agent/.gemini-host:ro" \
    -e SKIP_FIREWALL=1 \
    -e QUIET=1 \
    agent-sandbox:latest \
    stat -c "%a" /home/agent/.gemini/oauth_creds.json
  assert_success
  [[ "${output}" =~ ^[46]00$ ]]
}

@test "kiro copied credentials have correct permissions" {
  # Create a minimal SQLite DB with an auth_kv table
  mkdir -p "${TEST_TEMP_DIR}/kiro-cli-host"
  sqlite3 "${TEST_TEMP_DIR}/kiro-cli-host/data.sqlite3" \
    "CREATE TABLE IF NOT EXISTS auth_kv (key TEXT PRIMARY KEY, value TEXT); INSERT INTO auth_kv VALUES ('kirocli:default:token', 'test-token');"

  run docker run --name "${CONTAINER_NAME}" \
    -v "${TEST_TEMP_DIR}/kiro-cli-host:/home/agent/.local/share/kiro-cli-host:ro" \
    -e SKIP_FIREWALL=1 \
    -e QUIET=1 \
    agent-sandbox:latest \
    stat -c "%a" /home/agent/.local/share/kiro-cli/data.sqlite3
  assert_success
  [[ "${output}" =~ ^[46]00$ ]]
}

@test "workspace ownership is fixed for agent user" {
  mkdir -p "${TEST_TEMP_DIR}/workspace"
  echo "test" > "${TEST_TEMP_DIR}/workspace/file.txt"
  
  run docker run --name "${CONTAINER_NAME}" \
    -v "${TEST_TEMP_DIR}/workspace:/workspace" \
    -e SKIP_FIREWALL=1 \
    -e QUIET=1 \
    agent-sandbox:latest \
    bash -c "touch /workspace/newfile.txt && stat -c '%U' /workspace/newfile.txt"
  assert_success
  assert_output --partial "agent"
}

@test "host credential mounts are read-only" {
  echo '{"token":"test"}' > "${TEST_TEMP_DIR}/claude-host/.credentials.json"
  
  run docker run --name "${CONTAINER_NAME}" \
    -v "${TEST_TEMP_DIR}/claude-host:/home/agent/.claude-host:ro" \
    -e SKIP_FIREWALL=1 \
    -e QUIET=1 \
    agent-sandbox:latest \
    bash -c "echo 'modified' > /home/agent/.claude-host/.credentials.json 2>&1 || echo 'read-only'"
  assert_success
  assert_output --partial "read-only"
}
