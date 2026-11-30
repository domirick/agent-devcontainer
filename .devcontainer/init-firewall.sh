#!/bin/bash
set -euo pipefail

# Output formatting
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

echo -e "${GREEN}==> Initializing DevContainer Security Firewall...${NC}"

AGENT="${AGENT_CLI:-gemini}"
echo -e "${GREEN}==> Target Agent Profile: ${YELLOW}${AGENT}${NC}"

# Verify root privileges
if [ "$(id -u)" -ne 0 ]; then
    echo -e "${RED}Error: init-firewall.sh must be executed as root.${NC}" >&2
    exit 1
fi

# 1. Reset existing rules
iptables -F OUTPUT 2>/dev/null || true
iptables -F INPUT 2>/dev/null || true
iptables -t nat -F OUTPUT 2>/dev/null || true
ipset destroy allowed_ips 2>/dev/null || true

# 2. Block all IPv6 traffic to prevent IPv6 leakage/bypass
if command -v ip6tables >/dev/null 2>&1; then
    ip6tables -P INPUT DROP 2>/dev/null || true
    ip6tables -P FORWARD DROP 2>/dev/null || true
    ip6tables -P OUTPUT DROP 2>/dev/null || true
fi

# 3. Create ipset for allowed IP addresses
ipset create allowed_ips hash:ip -exist

# Define domain lists
COMMON_DOMAINS=(
    # Essential DNS
    "1.1.1.1"
    "1.0.0.1"
    "8.8.8.8"
    "8.8.4.4"
    "dns.google"
    "cloudflare-dns.com"
    # GitHub & repositories
    "github.com"
    "api.github.com"
    "raw.githubusercontent.com"
    "github.githubassets.com"
    "collector.github.com"
    "ghcr.io"
    "pkg-containers.githubusercontent.com"
    "objects.githubusercontent.com"
    # Package registries & runtime
    "registry.npmjs.org"
    "registry.npmmirror.com"
    "nodejs.org"
    # Linux repositories
    "deb.debian.org"
    "security.debian.org"
)

GEMINI_DOMAINS=(
    "generativelanguage.googleapis.com"
    "aistudio.google.com"
    "accounts.google.com"
    "oauth2.googleapis.com"
    "www.googleapis.com"
    "content.googleapis.com"
    "storage.googleapis.com"
    "googleapis.com"
    "google.com"
)

COPILOT_DOMAINS=(
    "api.githubcopilot.com"
    "copilot-proxy.githubusercontent.com"
    "api.individual.githubcopilot.com"
    "api.business.githubcopilot.com"
    "api.enterprise.githubcopilot.com"
    "default.exp-tas.com"
    "telemetry.github.com"
    "vscode-sync.trafficmanager.net"
)

OPENCODE_DOMAINS=(
    "opencode.ai"
    "api.opencode.ai"
    "openrouter.ai"
    "api.anthropic.com"
    "api.openai.com"
    "generativelanguage.googleapis.com"
)

CLAUDE_DOMAINS=(
    "api.anthropic.com"
    "claude.ai"
    "console.anthropic.com"
    "statsig.anthropic.com"
    "statsigapi.net"
    "auth.anthropic.com"
)

DOMAINS=("${COMMON_DOMAINS[@]}")

case "$AGENT" in
    gemini)
        DOMAINS+=("${GEMINI_DOMAINS[@]}")
        ;;
    copilot)
        DOMAINS+=("${COPILOT_DOMAINS[@]}")
        ;;
    opencode)
        DOMAINS+=("${OPENCODE_DOMAINS[@]}")
        ;;
    claude)
        DOMAINS+=("${CLAUDE_DOMAINS[@]}")
        ;;
    *)
        echo -e "${YELLOW}Warning: Unknown agent '$AGENT', applying common domains only.${NC}"
        ;;
esac

# Append user-provided additional domains
if [ -n "${ADDITIONAL_ALLOWED_DOMAINS:-}" ]; then
    echo -e "${YELLOW}Adding custom domains from ADDITIONAL_ALLOWED_DOMAINS...${NC}"
    IFS=',' read -ra ADDR <<< "$ADDITIONAL_ALLOWED_DOMAINS"
    for d in "${ADDR[@]}"; do
        # Pure-bash whitespace trim (avoids xargs quote-parsing errors under set -e)
        d_clean="${d#"${d%%[![:space:]]*}"}"
        d_clean="${d_clean%"${d_clean##*[![:space:]]}"}"
        # Validate: must be a well-formed hostname/domain label (no wildcards,
        # no raw IPs, no shell metacharacters, max 253 chars per RFC 1035).
        if [[ -z "$d_clean" ]]; then
            continue
        fi
        if [[ ${#d_clean} -gt 253 ]]; then
            echo -e " ${RED}✗ Rejected (too long): $d_clean${NC}" >&2
            continue
        fi
        if [[ ! "$d_clean" =~ ^([a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\.)+[a-zA-Z]{2,}$ ]]; then
            echo -e " ${RED}✗ Rejected (invalid domain format): $d_clean${NC}" >&2
            continue
        fi
        DOMAINS+=("$d_clean")
        echo -e " ${GREEN}+${NC} $d_clean"
    done
fi

# 4. Configure dnsmasq for dynamic domain-to-ipset resolution
# This solves the problem of rotating dynamic IPs / low TTLs causing timeouts
# NOTE: config is written to /etc (root-owned, 0755) rather than /tmp to prevent
# a TOCTOU race where the unprivileged node user could overwrite the file between
# the write and the dnsmasq startup.
DNSMASQ_CONF="/etc/dnsmasq-devcontainer.conf"
rm -f "$DNSMASQ_CONF"
cat << 'EOF' > "$DNSMASQ_CONF"
port=53
listen-address=127.0.0.1
bind-interfaces
pid-file=
server=1.1.1.1
server=8.8.8.8
domain-needed
bogus-priv
EOF

echo -e "\n${GREEN}Configuring dynamic ipset resolution via dnsmasq...${NC}"
for domain in "${DOMAINS[@]}"; do
    if [[ ! "$domain" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        echo "ipset=/${domain}/allowed_ips" >> "$DNSMASQ_CONF"
    fi
done

# Start or restart dnsmasq
chmod 0644 "$DNSMASQ_CONF"
pkill -x dnsmasq 2>/dev/null || true
dnsmasq -C "$DNSMASQ_CONF"

# Pre-populate ipset with initial resolution
echo -e "${GREEN}Pre-resolving initial endpoints...${NC}"
for domain in "${DOMAINS[@]}"; do
    if [[ "$domain" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        ipset -! add allowed_ips "$domain" 2>/dev/null || true
    else
        ips=$(dig +short "@127.0.0.1" "$domain" 2>/dev/null | grep -E '^[0-9.]+$' || echo "")
        if [ -n "$ips" ]; then
            for ip in $ips; do
                ipset -! add allowed_ips "$ip" 2>/dev/null || true
            done
            echo -e " ${GREEN}✓${NC} $domain"
        else
            echo -e " ${YELLOW}⚠${NC} $domain (deferred to runtime resolution)"
        fi
    fi
done

# Ensure container uses local dnsmasq exclusively for DNS queries.
# Write in-place (not sed -i) because Docker bind-mounts /etc/resolv.conf
# and atomic rename fails with EBUSY.
if [ -w /etc/resolv.conf ]; then
    printf 'nameserver 127.0.0.1\n' > /etc/resolv.conf
else
    echo -e "${RED}Error: /etc/resolv.conf is not writable; cannot enforce local dnsmasq DNS.${NC}" >&2
    exit 1
fi

# 5. Apply iptables firewall rules
echo -e "\n${GREEN}Applying strict iptables rules...${NC}"

# Set default DROP policies before building allow rules so no traffic leaks
# while the chains are being populated.
iptables -P OUTPUT DROP
iptables -P INPUT DROP
iptables -P FORWARD DROP

# Allow local loopback
iptables -A INPUT -i lo -j ACCEPT
iptables -A OUTPUT -o lo -j ACCEPT

# Explicit anti-lateral movement: Block Host, LAN, CGNAT, link-local/metadata,
# and all internal Docker networks. These MUST come before ESTABLISHED,RELATED
# so an existing connection to a private IP cannot survive firewall activation.
iptables -A OUTPUT -d 10.0.0.0/8 -j DROP
iptables -A OUTPUT -d 172.16.0.0/12 -j DROP
iptables -A OUTPUT -d 192.168.0.0/16 -j DROP   # covers entire 192.168.x.x range
iptables -A OUTPUT -d 100.64.0.0/10 -j DROP    # CGNAT / Tailscale
iptables -A OUTPUT -d 169.254.0.0/16 -j DROP   # link-local & cloud metadata

# Allow established and related connections (after the private-range blocks above)
iptables -A INPUT -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
iptables -A OUTPUT -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT

# Allow DNS queries strictly to local dnsmasq or upstream servers from dnsmasq
iptables -A OUTPUT -p udp -d 127.0.0.1 --dport 53 -j ACCEPT
iptables -A OUTPUT -p tcp -d 127.0.0.1 --dport 53 -j ACCEPT
iptables -A OUTPUT -p udp -d 1.1.1.1 --dport 53 -j ACCEPT
iptables -A OUTPUT -p tcp -d 1.1.1.1 --dport 53 -j ACCEPT
iptables -A OUTPUT -p udp -d 8.8.8.8 --dport 53 -j ACCEPT
iptables -A OUTPUT -p tcp -d 8.8.8.8 --dport 53 -j ACCEPT

# Allow HTTPS (443) and HTTP (80) ONLY to destinations in the allowed_ips ipset
iptables -A OUTPUT -p tcp -m multiport --dports 80,443 -m set --match-set allowed_ips dst -j ACCEPT

# Explicit final catch-all DROP (belt-and-suspenders alongside the default policy)
iptables -A OUTPUT -j DROP

echo -e "${GREEN}✓ DevContainer firewall active!${NC}"
echo -e "${YELLOW}Agent is locked down to allowed endpoints only.${NC}\n"
