#!/usr/bin/env bats

load '../test_helper/setup'

setup() {
  export TEST_TEMP_DIR="$(temp_make)"
  export PATH="${TEST_TEMP_DIR}:${PATH}"

  # Default mock docker: container exists and exec succeeds
  cat > "${TEST_TEMP_DIR}/docker" << 'EOF'
#!/bin/bash
if [[ "$1" == "inspect" ]]; then exit 0; fi
if [[ "$1" == "exec" ]]; then
  echo "docker exec $*" >> "${TEST_TEMP_DIR}/exec.log"
  exit 0
fi
exit 0
EOF
  chmod +x "${TEST_TEMP_DIR}/docker"

  # No podman by default
  cat > "${TEST_TEMP_DIR}/podman" << 'EOF'
#!/bin/bash
exit 1
EOF
  chmod +x "${TEST_TEMP_DIR}/podman"
}

teardown() {
  temp_del "${TEST_TEMP_DIR}"
}

# ── Error cases ───────────────────────────────────────────────────────────────

@test "shell.sh fails when container is not running" {
  # Both runtimes report container not found
  cat > "${TEST_TEMP_DIR}/docker" << 'EOF'
#!/bin/bash
exit 1
EOF
  chmod +x "${TEST_TEMP_DIR}/docker"

  run "${PROJECT_ROOT}/shell.sh" "${TEST_TEMP_DIR}"
  assert_failure
  assert_output --partial "not running"
}

@test "shell.sh prints container name in error message" {
  cat > "${TEST_TEMP_DIR}/docker" << 'EOF'
#!/bin/bash
exit 1
EOF
  chmod +x "${TEST_TEMP_DIR}/docker"

  run "${PROJECT_ROOT}/shell.sh" "${TEST_TEMP_DIR}"
  assert_failure
  assert_output --partial "agent-silo-$(basename "${TEST_TEMP_DIR}")"
}

# ── Runtime detection ─────────────────────────────────────────────────────────

@test "shell.sh uses docker when docker has the container" {
  run "${PROJECT_ROOT}/shell.sh" "${TEST_TEMP_DIR}"
  assert_success
  run cat "${TEST_TEMP_DIR}/exec.log"
  assert_output --partial "docker exec"
}

@test "shell.sh falls back to podman when only podman has the container" {
  # docker inspect fails, podman inspect succeeds
  cat > "${TEST_TEMP_DIR}/docker" << 'EOF'
#!/bin/bash
exit 1
EOF
  chmod +x "${TEST_TEMP_DIR}/docker"

  cat > "${TEST_TEMP_DIR}/podman" << 'EOF'
#!/bin/bash
if [[ "$1" == "inspect" ]]; then exit 0; fi
if [[ "$1" == "exec" ]]; then
  echo "podman exec $*" >> "${TEST_TEMP_DIR}/exec.log"
  exit 0
fi
exit 0
EOF
  chmod +x "${TEST_TEMP_DIR}/podman"

  run "${PROJECT_ROOT}/shell.sh" "${TEST_TEMP_DIR}"
  assert_success
  run cat "${TEST_TEMP_DIR}/exec.log"
  assert_output --partial "podman exec"
}

# ── Exec arguments ────────────────────────────────────────────────────────────

@test "shell.sh passes IS_SANDBOX=1 to exec" {
  run "${PROJECT_ROOT}/shell.sh" "${TEST_TEMP_DIR}"
  assert_success
  run cat "${TEST_TEMP_DIR}/exec.log"
  assert_output --partial "IS_SANDBOX=1"
}

@test "shell.sh execs into /workspace" {
  run "${PROJECT_ROOT}/shell.sh" "${TEST_TEMP_DIR}"
  assert_success
  run cat "${TEST_TEMP_DIR}/exec.log"
  assert_output --partial "/workspace"
}

@test "shell.sh passes TERM when set" {
  export TERM="xterm-256color"
  run "${PROJECT_ROOT}/shell.sh" "${TEST_TEMP_DIR}"
  assert_success
  run cat "${TEST_TEMP_DIR}/exec.log"
  assert_output --partial "TERM=xterm-256color"
}

@test "shell.sh passes COLORTERM when set" {
  export COLORTERM="truecolor"
  run "${PROJECT_ROOT}/shell.sh" "${TEST_TEMP_DIR}"
  assert_success
  run cat "${TEST_TEMP_DIR}/exec.log"
  assert_output --partial "COLORTERM=truecolor"
}

# ── User switching ────────────────────────────────────────────────────────────

@test "shell.sh execs as root when /workspace is owned by root" {
  cat > "${TEST_TEMP_DIR}/docker" << 'EOF'
#!/bin/bash
if [[ "$1" == "inspect" ]]; then exit 0; fi
if [[ "$1" == "exec" ]]; then
  # Handle the stat call used to check ownership
  if [[ "$*" == *"stat -c %u /workspace"* ]]; then
    echo "0"
    exit 0
  fi
  echo "docker exec $*" >> "${TEST_TEMP_DIR}/exec.log"
  exit 0
fi
exit 0
EOF
  chmod +x "${TEST_TEMP_DIR}/docker"

  run "${PROJECT_ROOT}/shell.sh" "${TEST_TEMP_DIR}"
  assert_success
  run cat "${TEST_TEMP_DIR}/exec.log"
  assert_output --partial "-u root"
  assert_output --partial "USER=root"
  assert_output --partial "HOME=/home/agent"
}

@test "shell.sh execs as agent when /workspace is owned by non-root" {
  cat > "${TEST_TEMP_DIR}/docker" << 'EOF'
#!/bin/bash
if [[ "$1" == "inspect" ]]; then exit 0; fi
if [[ "$1" == "exec" ]]; then
  # Handle the stat call used to check ownership (UID 1000 = agent)
  if [[ "$*" == *"stat -c %u /workspace"* ]]; then
    echo "1000"
    exit 0
  fi
  echo "docker exec $*" >> "${TEST_TEMP_DIR}/exec.log"
  exit 0
fi
exit 0
EOF
  chmod +x "${TEST_TEMP_DIR}/docker"

  run "${PROJECT_ROOT}/shell.sh" "${TEST_TEMP_DIR}"
  assert_success
  run cat "${TEST_TEMP_DIR}/exec.log"
  assert_output --partial "-u agent"
  refute_output --partial "-u root"
}
