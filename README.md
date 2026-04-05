# Agent Silo: Secure Container for AI Coding Assistants

[![Tests](https://github.com/ambarh/agent-silo/actions/workflows/test.yml/badge.svg)](https://github.com/ambarh/agent-silo/actions/workflows/test.yml)

A plain Docker/Podman container setup that isolates AI coding agents (Claude Code,
Gemini CLI, Kiro CLI, etc.) from your host machine while letting you edit code
normally in your preferred local editor (VS Code, Vim, JetBrains, etc.).

## Architecture

```
┌─────────────────────────────────────┐
│  Host Machine                       │
│                                     │
│  ┌───────────────────────────────┐  │
│  │ Local IDE / Editor            │  │
│  │ (VS Code, Vim, JetBrains...)  │  │
│  │ edits files on disk as usual  │  │
│  └──────────┬────────────────────┘  │
│             │ bind mount            │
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
│  │  - gemini --yolo          │      │
│  │  - kiro-cli               │      │
│  │                           │      │
│  │  ┌─────────────────────┐  │      │
│  │  │ Firewall (iptables) │  │      │
│  │  │ whitelist-only      │  │      │
│  │  └─────────────────────┘  │      │
│  │                           │      │
│  │  Dynamic user matching    │      │
│  │  (matches your host UID)  │      │
│  └───────────────────────────┘      │
└─────────────────────────────────────┘
```

## What's Protected

- **Host Filesystem**: The container can only see `/workspace` (your project) and
  agent config directories (`~/.claude`, etc.) — not your home directory,
  SSH keys, or browser data.
- **Network**: Outbound connections are restricted to a whitelist (LLM APIs,
  package registries, GitHub). Everything else is blocked.
- **Blast radius**: If the agent does something destructive, only the container
  and the mounted project directory are affected. Your host OS is untouched.

## File Ownership & Permissions

To ensure that files created inside the container are owned by you on the host (and don't break `git` or your local editor), the silo dynamically matches your UID/GID:

- **Rootless (Docker/Podman)**: You map to `root` (UID 0) inside the container. The agent runs as `root` to preserve host ownership parity.
- **Rootful (Docker)**: The agent user's UID/GID is modified to match your host UID/GID exactly.

### Trade-offs (The "Cons")
- **Internal Hardening**: When running as `root` (in rootless mode), the agent can modify the container's *internal* system files (like `/etc` or `/usr/bin`).
- **Capability Persistence**: Capabilities like `NET_ADMIN` (required for the firewall) are retained by the agent process when running as root.
- **Tool Compatibility**: Rare tools may warn about running as UID 0, or refuse to run at all (e.g. `claude` with security flags). The silo exports `IS_SANDBOX=1` to ensure `claude --dangerously-skip-permissions` works correctly even when running as root (which is required for file write access in rootless mode).

## What's NOT Protected

- Files inside the mounted project directory (including `.env` files).
- Agent credentials (`~/.claude`, etc.) are bind-mounted from the host.
- Data exfiltration via DNS is theoretically possible.
- **Trust**: Only use this with repositories you trust.

## Quick Start

```bash
# 1. Build the image
./build.sh

# 2. Run in your project directory
cd ~/projects/my-app
/path/to/agent-silo/run.sh

# 3. (Optional) Run with Docker-in-Docker support
DOCKER=on /path/to/agent-silo/run.sh          # secure mode (targeted caps)
DOCKER=privileged /path/to/agent-silo/run.sh   # privileged mode (full access)

# 4. Inside the container, start your agent
claude --dangerously-skip-permissions
# OR
gemini --yolo

# 5. (Optional) Open additional shell sessions by just running the same command again
/path/to/agent-silo/run.sh
```

## Files

| File                 | Purpose                                              |
|----------------------|------------------------------------------------------|
| `Dockerfile`         | Container image with agent tooling                   |
| `init-firewall.sh`   | Network whitelist (runs at container start)           |
| `build.sh`           | Builds the Docker image                              |
| `run.sh`             | Launches the container, or attaches if already running |
| `shell.sh`           | Opens an additional shell in a running container      |
| `run-podman.sh`      | Podman variant (rootless by default)                  |
| `whitelist.conf`     | Editable domain whitelist for the firewall            |

## Testing

This project has comprehensive test coverage using [Bats (Bash Automated Testing System)](https://github.com/bats-core/bats-core).

### Quick Start

```bash
# Run all tests
./test.sh

# Run only unit tests (fast, no Docker required)
./test.sh unit

# Run integration tests (requires Docker)
./test.sh integration
```

### Test Structure

- **Unit tests** (`test/unit/`): Fast, isolated tests with mocked dependencies
- **Integration tests** (`test/integration/`): Full Docker container tests
- **CI/CD**: Automated testing on every push via GitHub Actions

See [test/README.md](test/README.md) for detailed testing documentation.

## Docker-in-Docker

The silo supports running Docker inside the container for agents that need to build images or run containers.

| Mode | Command | Security |
|------|---------|----------|
| **Secure** (default) | `DOCKER=on ./run.sh` | Adds targeted capabilities (`SYS_ADMIN`, `MKNOD`) and disables seccomp/AppArmor. Other hardening (capability dropping, firewall) remains active. |
| **Privileged** | `DOCKER=privileged ./run.sh` | Full `--privileged` mode. Use only if secure mode doesn't work for your workflow. |

**Security notes:**
- Both modes disable `no-new-privileges` (required for the Docker daemon).
- Docker images/layers are persisted in a named volume (`agent-silo-docker-*`) across sessions.
- Nested Docker containers create their own network bridges and bypass the iptables whitelist firewall. Treat DinD as having unrestricted network access.

## Customization

### Adding domains to the network whitelist
Edit `whitelist.conf` to add domains your project needs (e.g., private registries,
cloud APIs). Then restart the container.

### Using with Podman
Use `run-podman.sh`. Podman runs rootless by default on Linux, which adds an extra layer of host protection: even if an attacker escapes the container, they land as an unprivileged user on your host.
