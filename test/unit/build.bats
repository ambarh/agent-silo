#!/usr/bin/env bats

load '../test_helper/setup'

setup() {
  export TEST_TEMP_DIR="$(temp_make)"
  export PATH="${TEST_TEMP_DIR}:${PATH}"
}

teardown() {
  temp_del "${TEST_TEMP_DIR}"
}

@test "build.sh uses default image name and tag" {
  # Create mock docker command
  cat > "${TEST_TEMP_DIR}/docker" << 'EOF'
#!/bin/bash
echo "$@" >> "${TEST_TEMP_DIR}/docker.log"
exit 0
EOF
  chmod +x "${TEST_TEMP_DIR}/docker"
  
  run "${PROJECT_ROOT}/build.sh"
  assert_success
  assert_output --partial "Building agent-sandbox:latest"
  
  run cat "${TEST_TEMP_DIR}/docker.log"
  assert_output --partial "build"
  assert_output --partial "-t agent-sandbox:latest"
}

@test "build.sh respects AGENT_SANDBOX_IMAGE environment variable" {
  cat > "${TEST_TEMP_DIR}/docker" << 'EOF'
#!/bin/bash
echo "$@" >> "${TEST_TEMP_DIR}/docker.log"
exit 0
EOF
  chmod +x "${TEST_TEMP_DIR}/docker"
  
  export AGENT_SANDBOX_IMAGE="custom-image"
  run "${PROJECT_ROOT}/build.sh"
  assert_success
  assert_output --partial "Building custom-image:latest"
  
  run cat "${TEST_TEMP_DIR}/docker.log"
  assert_output --partial "-t custom-image:latest"
}

@test "build.sh respects AGENT_SANDBOX_TAG environment variable" {
  cat > "${TEST_TEMP_DIR}/docker" << 'EOF'
#!/bin/bash
echo "$@" >> "${TEST_TEMP_DIR}/docker.log"
exit 0
EOF
  chmod +x "${TEST_TEMP_DIR}/docker"
  
  export AGENT_SANDBOX_TAG="v1.0.0"
  run "${PROJECT_ROOT}/build.sh"
  assert_success
  assert_output --partial "Building agent-sandbox:v1.0.0"
  
  run cat "${TEST_TEMP_DIR}/docker.log"
  assert_output --partial "-t agent-sandbox:v1.0.0"
}

@test "build.sh passes USER_UID and USER_GID as build args" {
  cat > "${TEST_TEMP_DIR}/docker" << 'EOF'
#!/bin/bash
echo "$@" >> "${TEST_TEMP_DIR}/docker.log"
exit 0
EOF
  chmod +x "${TEST_TEMP_DIR}/docker"
  
  run "${PROJECT_ROOT}/build.sh"
  assert_success
  
  run cat "${TEST_TEMP_DIR}/docker.log"
  assert_output --partial "--build-arg USER_UID="
  assert_output --partial "--build-arg USER_GID="
}

@test "build.sh fails when docker command fails" {
  cat > "${TEST_TEMP_DIR}/docker" << 'EOF'
#!/bin/bash
exit 1
EOF
  chmod +x "${TEST_TEMP_DIR}/docker"
  
  run "${PROJECT_ROOT}/build.sh"
  assert_failure
}
