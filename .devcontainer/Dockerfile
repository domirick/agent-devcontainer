FROM node:26-trixie-slim@sha256:0266f6c9d930c7e62881a56f737231ea23fc02b0e96703da0784a09032f71389

ARG AGENT_CLI=gemini
ENV AGENT_CLI=${AGENT_CLI}
ENV DEBIAN_FRONTEND=noninteractive

# Pinned CLI versions — bump these deliberately after reviewing release notes
# and running 'npm audit' to avoid silent supply-chain updates.
ARG GEMINI_CLI_VERSION=0.71.1
ARG COPILOT_CLI_VERSION=1.0.116
ARG OPENCODE_CLI_VERSION=1.19.6
ARG CLAUDE_CLI_VERSION=2.1.332

# 1. Install base utilities and network/security packages (Minimalist)
# hadolint ignore=DL3008
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    git \
    procps \
    jq \
    locales \
    # Firewall and network isolation utilities
    iptables \
    ipset \
    dnsmasq \
    dnsutils \
    && apt-get autoremove -y && apt-get clean -y \
    && rm -rf /var/lib/apt/lists/*

# 2. Locale generation
RUN sed -i '/en_US.UTF-8/s/^# //g' /etc/locale.gen && locale-gen
ENV LANG=en_US.UTF-8
ENV LANGUAGE=en_US:en
ENV LC_ALL=en_US.UTF-8

# 3. Setup npm global directory for unprivileged 'node' user
ENV NPM_CONFIG_PREFIX=/home/node/.npm-global
ENV PATH=/home/node/.npm-global/bin:$PATH
RUN mkdir -p /home/node/.npm-global \
    && chown -R node:node /home/node/.npm-global

# 4. Command history persistence (Bash)
RUN mkdir -p /commandhistory \
    && touch /commandhistory/.bash_history \
    && chown -R node:node /commandhistory \
    && echo "export HISTFILE=/commandhistory/.bash_history" >> /home/node/.bashrc

# 5. Create workspace directory
RUN mkdir -p /workspace && chown -R node:node /workspace

# 6. Install ONLY the requested agent CLI (Strict Single-Agent Policy)
USER node
RUN case "$AGENT_CLI" in \
      gemini) \
        echo ">>> Installing Google Gemini CLI..." && \
        npm install -g @google/gemini-cli@${GEMINI_CLI_VERSION} ;; \
      copilot) \
        echo ">>> Installing GitHub Copilot CLI..." && \
        npm install -g @github/copilot@${COPILOT_CLI_VERSION} ;; \
      opencode) \
        echo ">>> Installing OpenCode CLI..." && \
        npm install -g opencode-ai@${OPENCODE_CLI_VERSION} ;; \
      claude) \
        echo ">>> Installing Claude Code CLI..." && \
        npm install -g @anthropic-ai/claude-code@${CLAUDE_CLI_VERSION} ;; \
      *) \
        echo "ERROR: Unsupported AGENT_CLI='$AGENT_CLI'. Allowed values: gemini, copilot, opencode, claude" >&2 && \
        exit 1 ;; \
    esac && \
    npm cache clean --force

# 7. Install secure system scripts & system-wide git hardening (owned by root:root, immutable by node user)
# Entrypoint starts as root only to initialize iptables/dnsmasq, then drops all caps and execs 'node' via setpriv.
# hadolint ignore=DL3002
USER root

RUN git config --system core.hooksPath /dev/null \
    && git config --system --add safe.directory /workspace

COPY init-firewall.sh /usr/local/bin/init-firewall.sh
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
COPY post-create.sh /usr/local/bin/post-create.sh
RUN chown root:root /usr/local/bin/init-firewall.sh /usr/local/bin/entrypoint.sh /usr/local/bin/post-create.sh \
    && chmod 0755 /usr/local/bin/init-firewall.sh /usr/local/bin/entrypoint.sh /usr/local/bin/post-create.sh

WORKDIR /workspace

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["sleep", "infinity"]
