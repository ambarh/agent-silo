# Agent Sandbox: Secure Container for AI Coding Assistants

[![Tests](https://github.com/YOUR_USERNAME/agent-sandbox/actions/workflows/test.yml/badge.svg)](https://github.com/YOUR_USERNAME/agent-sandbox/actions/workflows/test.yml)

A plain Docker/Podman container setup that isolates AI coding agents (Claude Code,
Gemini CLI, Kiro CLI, etc.) from your host machine while letting you edit code
normally in your local JetBrains IDE (or any editor).

## Architecture

```
┌─────────────────────────────────────┐
│  Host Machine                       │
│                                     │
│  ┌───────────────────────────────┐  │
│  │ JetBrains IDE (IntelliJ/     │  │
│  │ PyCharm/etc.) edits files    │  │
│  │ directly on disk as usual    │  │
│  └──────────┬────────────────────┘  │
│             │ bind mount             │
│  ~/projects/my-app ◄────────────┐   │
│             │                   │   │
│  ┌──────────▼────────────────┐  │   │
│  │  Docker Container         │  │   │
│  │                           │  │   │
│  │  /workspace (= your code) │──┘   │
│  │                           │      │
│  │  Agent runs here:         │      │
│  │  - claude --dangerously-  │      │
│  │    skip-permissions       │      │
│  │  - kiro-cli               │      │
│  │  - gemini-cli             │      │
│  │  - codex                  │      │
│  │                           │      │
│  │  ┌─────────────────────┐  │      │
│  │  │ Firewall (iptables) │  │      │
│  │  │ whitelist-only      │  │      │
│  │  └─────────────────────┘  │      │
│  │                           │      │
│  │  Non-root user, dropped   │      │
│  │  capabilities, no-new-    │      │
│  │  privileges               │      │
│  └───────────────────────────┘      │
└─────────────────────────────────────┘
```

## What's Protected

- **Filesystem**: The container can only see `/workspace` (your project) and
  agent config directories (`~/.claude`, `~/.gemini`, `~/.kiro`) — not your home directory,
  SSH keys, browser data, or anything else.
- **Network**: Outbound connections are restricted to a whitelist (LLM APIs,
  package registries, GitHub). Everything else is blocked.
- **Privileges**: Container runs as a non-root user with all Linux capabilities
  dropped and privilege escalation disabled.
- **Blast radius**: If the agent does something destructive, only the container
  and the mounted project directory are affected. Your host is untouched.

## What's NOT Protected

- Files inside the mounted project directory (including `.env` files).
- Agent credentials (`~/.claude`, `~/.gemini`, `~/.kiro`) are bind-mounted from the host.
- Git credentials if you mount them (optional — disabled by default).
- Data exfiltration via DNS is theoretically possible.
- Only use this with repositories you trust.

## Prerequisites

- Docker or Podman installed on your Linux machine
- An API key for your coding agent (e.g., `ANTHROPIC_API_KEY`)

## Quick Start

```bash
# 1. Build the image (once)
./build.sh

# 2. Run the agent sandbox in your project directory
cd ~/projects/my-app
/path/to/agent-sandbox/run.sh

# 3. Inside the container, start your agent
claude --dangerously-skip-permissions

# 4. Edit code in your JetBrains IDE as normal — changes sync instantly
```

## Files

| File                 | Purpose                                              |
|----------------------|------------------------------------------------------|
| `Dockerfile`         | Container image with agent tooling                   |
| `init-firewall.sh`   | Network whitelist (runs at container start)           |
| `build.sh`           | Builds the Docker image                              |
| `run.sh`             | Launches the container with security flags            |
| `run-podman.sh`      | Podman variant (rootless by default)                  |
| `whitelist.conf`     | Editable domain whitelist for the firewall            |

## Testing

This project has comprehensive test coverage using [Bats (Bash Automated Testing System)](https://github.com/bats-core/bats-core).

### Quick Start

```bash
# Run all tests
./test/bats/bin/bats test/

# Run only unit tests (fast, no Docker required)
./test/bats/bin/bats test/unit/

# Run integration tests (requires Docker)
./test/bats/bin/bats test/integration/
```

### Test Structure

- **Unit tests** (`test/unit/`): Fast, isolated tests with mocked dependencies
- **Integration tests** (`test/integration/`): Full Docker container tests
- **CI/CD**: Automated testing on every push via GitHub Actions

See [test/README.md](test/README.md) for detailed testing documentation.

## Customization

### Adding domains to the network whitelist

Edit `whitelist.conf` to add domains your project needs (e.g., private registries,
cloud APIs). Then rebuild or restart the container.

### Changing the base image

Edit the `FROM` line in `Dockerfile` to use a different base (e.g., a Python or
Java image) depending on your project's language.

### Mounting git credentials (optional, reduces isolation)

If you need `git push` from inside the container, uncomment the git credential
mount lines in `run.sh`. Be aware this exposes your git identity to the agent.

### Using with Podman

Use `run-podman.sh` instead of `run.sh`. Podman runs rootless by default on
Linux, which adds an extra layer of host protection.
