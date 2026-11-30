# Isolated AI Agent Container for Development

[![Docker](https://img.shields.io/badge/docker-compose%20v2-blue?logo=docker)](https://www.docker.com/)
[![Dev Containers](https://img.shields.io/badge/VS%20Code-Dev%20Containers-blue?logo=visualstudiocode)](https://code.visualstudio.com/)
[![Security](https://img.shields.io/badge/firewall-iptables%20%2B%20ipset-green)](https://netfilter.org/)
[![Runtime](https://img.shields.io/badge/optional-gVisor%20%28runsc%29-purple)](https://gvisor.dev/)

A hardened, security-focused container environment for running autonomous AI agent CLIs safely. It confines agent execution to an unprivileged user, blocks unauthorized local network access, and dynamically restricts outbound traffic using a domain-allowlist firewall.

---

## Supported Agents

| Agent | Package | Binary | Auth Method |
| :--- | :--- | :--- | :--- |
| **Google Gemini CLI** | `@google/gemini-cli` | `gemini` | Google Login / `GEMINI_API_KEY` |
| **GitHub Copilot CLI** | `@github/copilot` | `copilot` | GitHub Login / `GITHUB_TOKEN` |
| **Claude Code** | `@anthropic-ai/claude-code` | `claude` | Anthropic Login / `ANTHROPIC_API_KEY` |
| **OpenCode CLI** | `opencode-ai` | `opencode` | Interactive login / Provider API keys |

> **Single-Agent Policy:** Only the selected agent CLI and its dependencies are installed in each build, minimizing attack surface and container footprint.

---

## Quick Start

> **Prerequisites:** [Docker](https://www.docker.com/) with Compose v2 installed. For the editor workflow, [VS Code](https://code.visualstudio.com/) with the [Dev Containers extension](https://marketplace.visualstudio.com/items?itemName=ms-vscode-remote.remote-containers).

### 1. Configure Environment

Copy `.env.example` to `.env` and set your target workspace path:

```bash
cp .env.example .env
```

```env
# Path to project directory to mount into /workspace (defaults to ..)
PROJECT_DIR=../my-project

# Active agent: gemini | copilot | opencode | claude
AGENT_CLI=gemini

# Outbound domain firewall
ENABLE_FIREWALL=true
```

> [!NOTE]
> For regular development, interactive login inside the container is recommended over hardcoding API keys in `.env`.

### 2. Select Active Agent

Run the switcher script to configure the active profile and `.devcontainer` configuration:

```bash
# Linux / macOS / WSL
./switch-agent.sh gemini

# Windows (PowerShell)
.\switch-agent.ps1 gemini
```

*(Run without arguments to launch an interactive selection menu.)*

### 3. Launch the Sandbox

Choose one of two launch workflows:

#### Option A: Visual Studio Code (Recommended)
1. Install the **Dev Containers** extension (`ms-vscode-remote.remote-containers`).
2. Open this folder in VS Code.
3. Press `F1` (or `Ctrl+Shift+P` / `Cmd+Shift+P`) and run:  
   **Dev Containers: Reopen in Container**

#### Option B: Standalone Docker Compose (Terminal)
```bash
# Build and start container
docker compose build --no-cache
docker compose up -d

# Enter interactive shell as unprivileged 'node' user
docker compose exec -u node agent-sandbox bash
```

Inside the container, run the configured CLI command (`gemini`, `copilot`, `claude`, or `opencode`).

---

## Security Architecture

```
┌─────────────────────────────────────────────────────────────┐
│                       Host Machine                          │
│   Private LAN (192.168.0.0/16, 10.0.0.0/8) - BLOCKED        │
│   Host Gateway & Internal Docker (172.16.0.0/12) - BLOCKED  │
└──────────────────────────────▲──────────────────────────────┘
                               │ (Firewall DROP)
┌──────────────────────────────┴──────────────────────────────┐
│                    Sandbox Container                        │
│                                                             │
│   User: node (UID 1000, no sudoers entry, no root)          │
│   Flags: no-new-privileges:true, default seccomp profile    │
│   Docker Socket: Not mounted (no host daemon access)        │
│                                                             │
│   Outbound Traffic:                                         │
│   ├── DNS (Port 53) ──► dnsmasq (1.1.1.1 / 8.8.8.8)         │
│   │                         │ (dynamically populates)       │
│   │                         ▼                               │
│   └── Allowed Domains ──► ipset (agent endpoints, npm, git) │
│   └── All other WAN   ──► REJECT / DROP                     │
└─────────────────────────────────────────────────────────────┘
```

### Key Security Controls

- **Unprivileged Execution & Capability Drop:** `entrypoint.sh` initializes the firewall as root, then uses `setpriv` to permanently zero out all capability sets (`CapBnd`, `CapInh`, `CapAmb`), enforce `NoNewPrivs`, and switch to `node` (UID 1000) in a single exec. Combined with `cap_drop: ALL` and `no-new-privileges:true`, processes cannot regain root or modify firewall rules.
- **Fail-Closed Firewall:** When `ENABLE_FIREWALL=true` (the default), the container refuses to start if `iptables`/`dnsmasq` initialization fails, preventing silent unprotected execution.
- **No Docker Socket Access:** The host Docker socket (`/var/run/docker.sock`) is not mounted, preventing container access to the host Docker daemon.
- **Dynamic Domain Allowlist:** Outbound HTTP/HTTPS is restricted by `iptables` (default `DROP` on `INPUT`, `OUTPUT`, and `FORWARD`) and resolved dynamically via `dnsmasq` + `ipset`, with strict RFC 1035 validation on `ADDITIONAL_ALLOWED_DOMAINS`.
- **Anti-Lateral Movement:** Firewall rules drop outbound traffic to private subnets (RFC 1918), CGNAT (`100.64.0.0/10`), and link-local/cloud metadata (`169.254.0.0/16`) **before** `ESTABLISHED,RELATED`, mitigating lateral movement to host or LAN services.
- **Pinned Agent CLI Versions:** Agent packages in `.devcontainer/Dockerfile` are pinned to explicit versions to prevent silent supply-chain updates.
- **Git Hook Protection:** System-wide git configuration (`/etc/gitconfig`, root-owned) sets `core.hooksPath=/dev/null` to prevent untrusted repositories from triggering arbitrary local executable hooks.

### Adding Allowed Domains

To grant access to additional APIs or documentation endpoints, specify them in `.env`:

```env
ADDITIONAL_ALLOWED_DOMAINS=docs.python.org,api.example.com
```

---

## Deployment Comparison: VS Code vs. Standalone Compose

| Feature | VS Code Dev Containers | Standalone Compose (`docker compose up`) |
| :--- | :--- | :--- |
| **Interface** | Integrated editor & terminal | Standard terminal shell |
| **Port Forwarding** | Dynamic tunnel over VS Code RPC | Kernel-level NAT (disabled by default) |
| **Automatic Port Discovery** | Yes (sniffs listening sockets) | No |
| **Browser Injection / CSRF Risk** | Possible via auto-open notifications | Minimal / N/A (no browser bridge) |
| **Process Footprint** | VS Code Server runs in container | Only agent and user shell |
| **Isolation Profile** | High (convenient for coding) | Strongest (no IDE service co-located) |

> [!TIP]
> Automatic port forwarding is disabled by default (`"remote.autoForwardPorts": false`) in all `.devcontainer/*/devcontainer.json` profiles to reduce unintended host exposure.

---

## Recommended Workflow: Isolated Git Clones

Allowing an autonomous agent direct write access to your primary working tree risks unintended edits or uncommitted state changes. Git's `--shared` clone feature creates a fast, isolated working copy:

```bash
# 1. Create a lightweight local clone pointing to a new branch
git clone --shared . ../agent-worktree -b agent/feature-task

# 2. In .env, point PROJECT_DIR to the isolated directory
PROJECT_DIR=../agent-worktree

# 3. Launch the container and let the agent work
docker compose up -d
docker compose exec -u node agent-sandbox bash

# 4. In your primary repository, inspect and merge the changes
git fetch ../agent-worktree agent/feature-task
git diff HEAD..FETCH_HEAD
git merge FETCH_HEAD

# 5. Remove the temporary worktree when done
rm -rf ../agent-worktree
```

---

## Advanced Hardening: gVisor (`runsc`) Kernel Isolation

For high-security environments, standard container kernel sharing can be replaced with **[gVisor](https://gvisor.dev/)**, an open-source application kernel that intercepts and sandboxes system calls.

### 1. Install `runsc` on Host (Debian/Ubuntu)
```bash
sudo apt-get update && sudo apt-get install -y apt-transport-https ca-certificates curl gnupg
curl -fsSL https://gvisor.dev/archive.key | sudo gpg --dearmor -o /usr/share/keyrings/gvisor-archive-keyring.gpg
echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/gvisor-archive-keyring.gpg] https://storage.googleapis.com/gvisor/releases release main" | sudo tee /etc/apt/sources.list.d/gvisor.list > /dev/null

sudo apt-get update && sudo apt-get install -y runsc
sudo runsc install
sudo systemctl restart docker
```

### 2. Enable in `docker-compose.yml`
Uncomment the `runtime` directive in `docker-compose.yml`:
```yaml
services:
  agent-sandbox:
    runtime: runsc
    # ...
```

---

## Security Improvements over Community Baselines

Many standard community agent devcontainers lack defense-in-depth protections. This sandbox applies comprehensive hardening controls:

| Vector | Typical Community Baseline | This Sandbox |
| :--- | :--- | :--- |
| **Root Escalation** | Sudoers scripts in `/workspace` allow root takeover | No sudoers entry; scripts restricted to `/usr/local/bin` (`0755`) |
| **Docker Breakout** | Host `/var/run/docker.sock` mounted directly | Docker socket not exposed |
| **Network Firewall** | Static `dig` resolution; IPv6 unblocked; unrestricted DNS | Dynamic `dnsmasq` + `ipset` resolution; IPv6 disabled; DNS locked |
| **Agent Selection** | Single fixed CLI installation | Strict profile switcher builds only the chosen CLI |
| **Git Safety** | Default configuration | `core.hooksPath=/dev/null` neutralizes malicious hooks |
| **Privileges** | Unconfined seccomp profiles | `no-new-privileges:true` with standard seccomp profile |

---

## Project Structure

```
agent-devcontainer/
├── .devcontainer/
│   ├── Dockerfile                 # Hardened Node 24 base image
│   ├── devcontainer.json          # Active devcontainer configuration
│   ├── entrypoint.sh              # Container startup & privilege drop
│   ├── init-firewall.sh           # Dynamic iptables + ipset firewall
│   ├── post-create.sh             # Shell environment & git safety config
│   ├── gemini/devcontainer.json   # Gemini CLI profile
│   ├── copilot/devcontainer.json  # GitHub Copilot CLI profile
│   ├── opencode/devcontainer.json # OpenCode CLI profile
│   └── claude/devcontainer.json   # Claude Code CLI profile
├── .env.example                   # Environment configuration template
├── docker-compose.yml             # Standalone Compose specification
├── switch-agent.sh                # Bash agent profile switcher
├── switch-agent.ps1               # PowerShell agent profile switcher
└── README.md                      # Documentation
```

---

## Acknowledgments

- **[Anthropic](https://github.com/anthropics/claude-code)** — For pioneering the containerized network sandbox architecture with dynamic firewalling.
- **[@samhann](https://github.com/samhann/gemini-cli-container)** — For early community exploration of containerizing the Gemini CLI.

---

## License

Distributed under the Apache 2.0 License.

