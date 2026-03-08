#!/usr/bin/env bats

load 'test_helper/setup'

@test "bats is working" {
  run echo "hello bats"
  assert_success
  assert_output "hello bats"
}

@test "project root is accessible" {
  assert_dir_exist "${PROJECT_ROOT}"
}

@test "main scripts exist" {
  assert_file_exist "${PROJECT_ROOT}/build.sh"
  assert_file_exist "${PROJECT_ROOT}/run.sh"
  assert_file_exist "${PROJECT_ROOT}/init-firewall.sh"
  assert_file_exist "${PROJECT_ROOT}/entrypoint.sh"
}
