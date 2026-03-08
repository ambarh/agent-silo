# Testing Guide

This directory contains comprehensive tests for the agent-sandbox project using the [Bats (Bash Automated Testing System)](https://github.com/bats-core/bats-core) framework.

## Test Structure

```
test/
├── bats/                    # Bats framework (git submodule)
├── test_helper/             # Helper libraries
│   ├── bats-support/        # Core support library (git submodule)
│   ├── bats-assert/         # Assertion helpers (git submodule)
│   ├── bats-file/           # File system assertions (git submodule)
│   └── setup.bash           # Common test setup
├── unit/                    # Unit tests (fast, mocked)
│   ├── build.bats           # Tests for build.sh
│   └── init-firewall.bats   # Tests for init-firewall.sh
├── integration/             # Integration tests (slower, real Docker)
│   ├── build.bats           # Docker image build tests
│   ├── runtime.bats         # Container runtime tests
│   ├── firewall.bats        # Firewall tests (requires privileged)
│   └── credentials.bats     # Credential handling tests
└── smoke.bats               # Basic smoke tests
```

## Running Tests Locally

### Prerequisites

- Docker installed and running
- Git submodules initialized (automatically done on clone with `--recursive`)

If you cloned without `--recursive`, initialize submodules:

```bash
git submodule update --init --recursive
```

### Run All Tests

```bash
# Run all tests (unit + integration)
./test/bats/bin/bats test/
```

### Run Specific Test Suites

```bash
# Unit tests only (fast, no Docker required)
./test/bats/bin/bats test/unit/

# Integration tests (requires Docker)
./test/bats/bin/bats test/integration/

# Specific test file
./test/bats/bin/bats test/unit/build.bats
```

### Run Privileged Tests

Firewall tests require privileged Docker containers:

```bash
# These tests need --privileged flag in Docker
./test/bats/bin/bats test/integration/firewall.bats
```

Note: Privileged tests may fail in some environments (e.g., rootless Docker/Podman without proper configuration). They run successfully in GitHub Actions.

## Test Types

### Unit Tests

Fast, isolated tests that mock external dependencies:

- **build.bats**: Tests build.sh logic (environment variables, argument passing)
- **init-firewall.bats**: Tests firewall script logic (whitelist parsing, DNS resolution, rule generation)

Unit tests use mocked commands (docker, dig, iptables) to test logic without requiring actual system resources.

### Integration Tests

Slower tests that build and run actual Docker containers:

- **build.bats**: Verifies Docker image builds successfully and contains expected tools
- **runtime.bats**: Tests container startup, workspace mounting, and basic functionality
- **firewall.bats**: Tests firewall initialization and iptables rules (requires privileged mode)
- **credentials.bats**: Tests credential copying, permissions, and ownership

## CI/CD

Tests run automatically in GitHub Actions on every push and pull request:

- **Unit Tests**: Run on every commit (fast feedback)
- **Integration Tests**: Build Docker image and test container behavior
- **Privileged Tests**: Test firewall functionality with Docker-in-Docker

See `.github/workflows/test.yml` for the complete CI configuration.

## Writing New Tests

### Basic Test Structure

```bash
#!/usr/bin/env bats

load '../test_helper/setup'

@test "description of what is being tested" {
  run command_to_test
  assert_success
  assert_output "expected output"
}
```

### Common Assertions

```bash
# Exit status
assert_success          # Exit code is 0
assert_failure          # Exit code is non-zero

# Output matching
assert_output "exact"                    # Exact match
assert_output --partial "substring"      # Contains substring
refute_output --partial "not present"    # Does not contain

# File system
assert_file_exist "/path/to/file"
assert_dir_exist "/path/to/dir"
```

### Using Temporary Directories

```bash
setup() {
  export TEST_TEMP_DIR="$(temp_make)"
}

teardown() {
  temp_del "${TEST_TEMP_DIR}"
}

@test "example with temp dir" {
  echo "test" > "${TEST_TEMP_DIR}/file.txt"
  assert_file_exist "${TEST_TEMP_DIR}/file.txt"
}
```

### Mocking Commands

```bash
setup() {
  export TEST_TEMP_DIR="$(temp_make)"
  export PATH="${TEST_TEMP_DIR}:${PATH}"
}

@test "example with mocked command" {
  cat > "${TEST_TEMP_DIR}/docker" << 'EOF'
#!/bin/bash
echo "mocked docker"
exit 0
EOF
  chmod +x "${TEST_TEMP_DIR}/docker"
  
  run docker --version
  assert_output "mocked docker"
}
```

## Troubleshooting

### Submodules not initialized

```bash
git submodule update --init --recursive
```

### Docker not available

Integration tests require Docker. Unit tests can run without Docker.

### Permission denied errors

Some scripts need execute permissions:

```bash
chmod +x build.sh run.sh init-firewall.sh entrypoint.sh
```

### Privileged tests fail

Firewall tests require privileged containers. If running in a restricted environment:

```bash
# Skip privileged tests
./test/bats/bin/bats test/unit/ test/integration/build.bats test/integration/runtime.bats test/integration/credentials.bats
```

## Resources

- [Bats Documentation](https://bats-core.readthedocs.io/)
- [bats-assert Library](https://github.com/bats-core/bats-assert)
- [bats-file Library](https://github.com/bats-core/bats-file)
