#!/usr/bin/env bats

load '../test_helper/setup'

setup() {
  export TEST_TEMP_DIR="$(temp_make)"
  export PATH="${TEST_TEMP_DIR}:${PATH}"
  export WHITELIST_FILE="${TEST_TEMP_DIR}/whitelist.conf"
}

teardown() {
  temp_del "${TEST_TEMP_DIR}"
}

@test "init-firewall.sh skips comments in whitelist" {
  cat > "${WHITELIST_FILE}" << 'EOF'
# This is a comment
example.com
# Another comment
test.com
EOF

  # Mock commands
  cat > "${TEST_TEMP_DIR}/dig" << 'EOF'
#!/bin/bash
echo "93.184.216.34"
EOF
  chmod +x "${TEST_TEMP_DIR}/dig"
  
  cat > "${TEST_TEMP_DIR}/iptables-restore" << 'EOF'
#!/bin/bash
cat > "${TEST_TEMP_DIR}/iptables.rules"
exit 0
EOF
  chmod +x "${TEST_TEMP_DIR}/iptables-restore"
  
  cat > "${TEST_TEMP_DIR}/ip6tables-restore" << 'EOF'
#!/bin/bash
exit 0
EOF
  chmod +x "${TEST_TEMP_DIR}/ip6tables-restore"
  
  run "${PROJECT_ROOT}/init-firewall.sh"
  assert_success
  assert_output --partial "example.com"
  assert_output --partial "test.com"
  refute_output --partial "# This is a comment"
}

@test "init-firewall.sh skips blank lines in whitelist" {
  cat > "${WHITELIST_FILE}" << 'EOF'

example.com

test.com

EOF

  cat > "${TEST_TEMP_DIR}/dig" << 'EOF'
#!/bin/bash
echo "93.184.216.34"
EOF
  chmod +x "${TEST_TEMP_DIR}/dig"
  
  cat > "${TEST_TEMP_DIR}/iptables-restore" << 'EOF'
#!/bin/bash
cat > /dev/null
exit 0
EOF
  chmod +x "${TEST_TEMP_DIR}/iptables-restore"
  
  cat > "${TEST_TEMP_DIR}/ip6tables-restore" << 'EOF'
#!/bin/bash
cat > /dev/null
exit 0
EOF
  chmod +x "${TEST_TEMP_DIR}/ip6tables-restore"
  
  run "${PROJECT_ROOT}/init-firewall.sh"
  assert_success
  assert_output --partial "Resolved: 2/2"
}

@test "init-firewall.sh handles missing whitelist file" {
  export WHITELIST_FILE="${TEST_TEMP_DIR}/nonexistent.conf"
  
  cat > "${TEST_TEMP_DIR}/iptables-restore" << 'EOF'
#!/bin/bash
cat > /dev/null
exit 0
EOF
  chmod +x "${TEST_TEMP_DIR}/iptables-restore"
  
  cat > "${TEST_TEMP_DIR}/ip6tables-restore" << 'EOF'
#!/bin/bash
cat > /dev/null
exit 0
EOF
  chmod +x "${TEST_TEMP_DIR}/ip6tables-restore"
  
  run "${PROJECT_ROOT}/init-firewall.sh"
  assert_success
  assert_output --partial "No whitelist file found"
  assert_output --partial "block ALL outbound traffic"
}

@test "init-firewall.sh QUIET=1 suppresses output" {
  cat > "${WHITELIST_FILE}" << 'EOF'
example.com
EOF

  cat > "${TEST_TEMP_DIR}/dig" << 'EOF'
#!/bin/bash
echo "93.184.216.34"
EOF
  chmod +x "${TEST_TEMP_DIR}/dig"
  
  cat > "${TEST_TEMP_DIR}/iptables-restore" << 'EOF'
#!/bin/bash
cat > /dev/null
exit 0
EOF
  chmod +x "${TEST_TEMP_DIR}/iptables-restore"
  
  cat > "${TEST_TEMP_DIR}/ip6tables-restore" << 'EOF'
#!/bin/bash
cat > /dev/null
exit 0
EOF
  chmod +x "${TEST_TEMP_DIR}/ip6tables-restore"
  
  export QUIET=1
  run "${PROJECT_ROOT}/init-firewall.sh"
  assert_success
  assert_output ""
}

@test "init-firewall.sh handles failed DNS resolution" {
  cat > "${WHITELIST_FILE}" << 'EOF'
example.com
nonexistent.invalid
EOF

  cat > "${TEST_TEMP_DIR}/dig" << EOF
#!/bin/bash
echo "\$@" >> "${TEST_TEMP_DIR}/dig.log"
# dig +short DOMAIN A
# \$1=+short \$2=DOMAIN \$3=A
if [[ "\$2" == "example.com" ]]; then
  echo "93.184.216.34"
fi
exit 0
EOF
  chmod +x "${TEST_TEMP_DIR}/dig"
  
  cat > "${TEST_TEMP_DIR}/iptables-restore" << 'EOF'
#!/bin/bash
cat > /dev/null
exit 0
EOF
  chmod +x "${TEST_TEMP_DIR}/iptables-restore"
  
  cat > "${TEST_TEMP_DIR}/ip6tables-restore" << 'EOF'
#!/bin/bash
cat > /dev/null
exit 0
EOF
  chmod +x "${TEST_TEMP_DIR}/ip6tables-restore"
  
  run "${PROJECT_ROOT}/init-firewall.sh"
  assert_success
  assert_output --partial "Could not resolve nonexistent.invalid"
  assert_output --partial "Resolved: 1/2"
  assert_output --partial "Failed:   1/2"
}

@test "init-firewall.sh generates iptables rules with DNS allowed" {
  cat > "${WHITELIST_FILE}" << 'EOF'
example.com
EOF

  cat > "${TEST_TEMP_DIR}/dig" << 'EOF'
#!/bin/bash
echo "93.184.216.34"
EOF
  chmod +x "${TEST_TEMP_DIR}/dig"
  
  cat > "${TEST_TEMP_DIR}/iptables-restore" << 'EOF'
#!/bin/bash
cat > "${TEST_TEMP_DIR}/iptables.rules"
exit 0
EOF
  chmod +x "${TEST_TEMP_DIR}/iptables-restore"
  
  cat > "${TEST_TEMP_DIR}/ip6tables-restore" << 'EOF'
#!/bin/bash
cat > /dev/null
exit 0
EOF
  chmod +x "${TEST_TEMP_DIR}/ip6tables-restore"
  
  run "${PROJECT_ROOT}/init-firewall.sh"
  assert_success
  
  run cat "${TEST_TEMP_DIR}/iptables.rules"
  assert_output --partial "OUTPUT DROP"
  assert_output --partial "-p udp --dport 53 -j ACCEPT"
  assert_output --partial "-p tcp --dport 53 -j ACCEPT"
  assert_output --partial "-d 93.184.216.34 -j ACCEPT"
}
