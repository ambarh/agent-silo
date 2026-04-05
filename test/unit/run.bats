#!/usr/bin/env bats

load '../test_helper/setup'

setup() {
  export TEST_TEMP_DIR="$(temp_make)"
  export PATH="${TEST_TEMP_DIR}:${PATH}"

  # Track shell.sh invocations by shadowing it in PATH won't work since run.sh
  # calls it via absolute SCRIPT_DIR. Instead we create a fake shell.sh next to
  # run.sh via a symlink farm — but that would mutate the repo. The simplest
  # approach: copy run.sh to a temp dir and patch SCRIPT_DIR there.
  cp "${PROJECT_ROOT}/run.sh" "${TEST_TEMP_DIR}/run.sh"
  # Patch SCRIPT_DIR to point at TEST_TEMP_DIR so our fake shell.sh is used
  sed -i "s|SCRIPT_DIR=\"\$(cd \"\$(dirname \"\${BASH_SOURCE\[0\]}\")\" && pwd)\"|SCRIPT_DIR=\"${TEST_TEMP_DIR}\"|" \
    "${TEST_TEMP_DIR}/run.sh"

  # Fake shell.sh that records it was called
  cat > "${TEST_TEMP_DIR}/shell.sh" << 'EOF'
#!/bin/bash
echo "shell.sh called with: $*" >> "${TEST_TEMP_DIR}/shell.log"
exit 0
EOF
  chmod +x "${TEST_TEMP_DIR}/shell.sh"
}

teardown() {
  temp_del "${TEST_TEMP_DIR}"
}

# ── Attach mode (container already running) ───────────────────────────────────

@test "run.sh delegates to shell.sh when container is already running" {
  cat > "${TEST_TEMP_DIR}/docker" << 'EOF'
#!/bin/bash
if [[ "$1" == "inspect" ]]; then exit 0; fi
exit 0
EOF
  chmod +x "${TEST_TEMP_DIR}/docker"

  run "${TEST_TEMP_DIR}/run.sh" "${TEST_TEMP_DIR}"
  assert_success
  assert_output --partial "already running"
  assert_file_exist "${TEST_TEMP_DIR}/shell.log"
}

@test "run.sh passes project dir to shell.sh when attaching" {
  cat > "${TEST_TEMP_DIR}/docker" << 'EOF'
#!/bin/bash
if [[ "$1" == "inspect" ]]; then exit 0; fi
exit 0
EOF
  chmod +x "${TEST_TEMP_DIR}/docker"

  run "${TEST_TEMP_DIR}/run.sh" "${TEST_TEMP_DIR}"
  assert_success
  run cat "${TEST_TEMP_DIR}/shell.log"
  assert_output --partial "${TEST_TEMP_DIR}"
}

# ── Launch mode (no existing container) ──────────────────────────────────────

@test "run.sh launches new container when none is running" {
  cat > "${TEST_TEMP_DIR}/docker" << 'EOF'
#!/bin/bash
if [[ "$1" == "inspect" ]]; then exit 1; fi
echo "$@" >> "${TEST_TEMP_DIR}/docker.log"
exit 0
EOF
  chmod +x "${TEST_TEMP_DIR}/docker"

  run "${TEST_TEMP_DIR}/run.sh" "${TEST_TEMP_DIR}"
  assert_success
  assert_file_exist "${TEST_TEMP_DIR}/docker.log"
  run cat "${TEST_TEMP_DIR}/docker.log"
  assert_output --partial "run"
}

@test "run.sh does not call shell.sh when launching fresh container" {
  cat > "${TEST_TEMP_DIR}/docker" << 'EOF'
#!/bin/bash
if [[ "$1" == "inspect" ]]; then exit 1; fi
exit 0
EOF
  chmod +x "${TEST_TEMP_DIR}/docker"

  run "${TEST_TEMP_DIR}/run.sh" "${TEST_TEMP_DIR}"
  assert_success
  assert_file_not_exist "${TEST_TEMP_DIR}/shell.log"
}
