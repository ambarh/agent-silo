FROM debian:bookworm-slim

ARG USERNAME=agent
ARG USER_UID=1000
ARG USER_GID=1000
ARG GO_VERSION=1.26.1

# ── System dependencies ──────────────────────────────────────────────────────
RUN apt-get update && apt-get install -y --no-install-recommends \
    git \
    curl \
    wget \
    sudo \
    ca-certificates \
    gnupg \
    ripgrep \
    fd-find \
    jq \
    tree \
    htop \
    unzip \
    zip \
    rsync \
    tmux \
    zsh \
    python3 \
    python3-pip \
    python3-venv \
    less \
    vim \
    nano \
    man-db \
    iptables \
    sqlite3 \
    iproute2 \
    dnsutils \
    iputils-ping \
    netcat-openbsd \
    socat \
    make \
    build-essential \
    pkg-config \
    libssl-dev \
    zlib1g-dev \
    libbz2-dev \
    libreadline-dev \
    libsqlite3-dev \
    libncursesw5-dev \
    xz-utils \
    tk-dev \
    libxml2-dev \
    libxmlsec1-dev \
    libffi-dev \
    liblzma-dev \
    bat \
    fzf \
    zoxide \
    && ln -s /usr/bin/batcat /usr/local/bin/bat \
    && ln -s /usr/bin/fdfind /usr/local/bin/fd \
    && ln -s /usr/bin/vim /usr/local/bin/vi \
    && rm -rf /var/lib/apt/lists/*

# ── Install GitHub CLI ───────────────────────────────────────────────────────
RUN curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg | dd of=/usr/share/keyrings/githubcli-archive-keyring.gpg \
    && chmod go+r /usr/share/keyrings/githubcli-archive-keyring.gpg \
    && echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" | tee /etc/apt/sources.list.d/github-cli.list > /dev/null \
    && apt-get update && apt-get install -y gh \
    && rm -rf /var/lib/apt/lists/*

# ── Install Docker (Engine + CLI) ───────────────────────────────────────────
RUN install -m 0755 -d /etc/apt/keyrings \
    && curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc \
    && chmod a+r /etc/apt/keyrings/docker.asc \
    && echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/debian $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | tee /etc/apt/sources.list.d/docker.list > /dev/null \
    && apt-get update && apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin \
    && rm -rf /var/lib/apt/lists/*

# ── Install Go ───────────────────────────────────────────────────────────────
RUN arch="$(dpkg --print-architecture)" \
    && curl -fsSL "https://go.dev/dl/go${GO_VERSION}.linux-${arch}.tar.gz" \
       | tar -C /usr/local -xzf - \
    && ln -s /usr/local/go/bin/go   /usr/local/bin/go \
    && ln -s /usr/local/go/bin/gofmt /usr/local/bin/gofmt

# ── Install Node.js (needed for Gemini CLI) ──────────────────────────────────
ARG NODE_MAJOR=22
RUN curl -fsSL https://deb.nodesource.com/setup_${NODE_MAJOR}.x | bash - \
    && apt-get install -y --no-install-recommends nodejs \
    && npm install -g pnpm typescript ts-node \
    && rm -rf /var/lib/apt/lists/*

# ── Global PATH ─────────────────────────────────────────────────────────────
ENV PATH="/home/${USERNAME}/.local/bin:/home/${USERNAME}/go/bin:/home/${USERNAME}/.cargo/bin:/usr/local/go/bin:${PATH}"
ENV TERM=xterm-256color

# ── Create non-root user ─────────────────────────────────────────────────────
RUN groupadd --gid ${USER_GID} ${USERNAME} \
    && useradd --uid ${USER_UID} --gid ${USER_GID} -m -s /bin/zsh ${USERNAME} \
    && groupadd -f docker \
    && usermod -aG docker ${USERNAME}

# ── Install Rust ──────────────────────────────────────────────────────────────
USER ${USERNAME}
RUN curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
USER root

# ── Install Python tools ─────────────────────────────────────────────────────
USER ${USERNAME}
RUN curl -LsSf https://astral.sh/uv/install.sh | sh
RUN /home/${USERNAME}/.local/bin/uv tool install ruff
RUN /home/${USERNAME}/.local/bin/uv tool install black
RUN /home/${USERNAME}/.local/bin/uv tool install pylint
USER root

# ── Install Claude Code ───────────────────────────────────────────────────────
# The installer places the binary in ~/.local/bin/claude.
# We install as the non-root user so it lands in /home/agent/.local/bin/.
USER ${USERNAME}
RUN curl -fsSL https://claude.ai/install.sh | bash
USER root

# ── Install Gemini CLI ───────────────────────────────────────────────────────
RUN npm install -g @google/gemini-cli

# ── Install Kiro CLI ────────────────────────────────────────────────────────
USER ${USERNAME}
RUN curl -fsSL https://cli.kiro.dev/install | bash
USER root

# ── Install Antigravity CLI ──────────────────────────────────────────────────
USER ${USERNAME}
RUN curl -fsSL https://antigravity.google/cli/install.sh | bash
USER root

# ── Copy firewall script ─────────────────────────────────────────────────────
COPY init-firewall.sh /usr/local/bin/init-firewall.sh
COPY whitelist.conf /etc/agent-silo/whitelist.conf
RUN chmod +x /usr/local/bin/init-firewall.sh

# ── Persist shell history across sessions via a volume ────────────────────────
RUN mkdir -p /commandhistory \
    && touch /commandhistory/.zsh_history \
    && touch /commandhistory/.bash_history \
    && chown -R ${USERNAME}:${USERNAME} /commandhistory

# ── Agent config directories ──────────────────────────────────────────────────
# Host credentials are mounted read-only at *-host paths; the entrypoint copies
# them here so the agent user can read/write them regardless of UID remapping.
RUN mkdir -p /home/${USERNAME}/.claude /home/${USERNAME}/.gemini \
        /home/${USERNAME}/.gemini/antigravity-cli /home/${USERNAME}/.kiro \
        /home/${USERNAME}/.local/share/kiro-cli \
    && chown ${USERNAME}:${USERNAME} /home/${USERNAME}/.claude /home/${USERNAME}/.gemini \
        /home/${USERNAME}/.gemini/antigravity-cli /home/${USERNAME}/.kiro \
    && chown -R ${USERNAME}:${USERNAME} /home/${USERNAME}/.local/share/kiro-cli

# ── Git config ──────────────────────────────────────────────────────────────
# /workspace is bind-mounted and may appear owned by a different UID (e.g. root
# in rootless Docker/Podman). Mark it safe so git doesn't refuse to operate.
RUN git config --system --add safe.directory /workspace

# ── Shell config ─────────────────────────────────────────────────────────────
RUN echo 'export HISTFILE=/commandhistory/.zsh_history' >> /home/${USERNAME}/.zshrc \
    && echo 'export HISTSIZE=10000' >> /home/${USERNAME}/.zshrc \
    && echo 'export SAVEHIST=10000' >> /home/${USERNAME}/.zshrc \
    && echo 'setopt SHARE_HISTORY' >> /home/${USERNAME}/.zshrc \
    && echo 'export PATH=$HOME/.local/bin:$HOME/go/bin:$HOME/.cargo/bin:$PATH' >> /home/${USERNAME}/.zshrc \
    && echo 'export GOPATH=$HOME/go' >> /home/${USERNAME}/.zshrc \
    && echo 'setopt PROMPT_SUBST' >> /home/${USERNAME}/.zshrc \
    && echo 'export PROMPT="%F{cyan}silo%f:%F{yellow}%1~%f %# "' >> /home/${USERNAME}/.zshrc \
    && echo 'eval "$(zoxide init zsh)"' >> /home/${USERNAME}/.zshrc \
    && echo 'cd /workspace 2>/dev/null' >> /home/${USERNAME}/.zshrc \
    && chown ${USERNAME}:${USERNAME} /home/${USERNAME}/.zshrc

# ── Entrypoint ───────────────────────────────────────────────────────────────
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

# Entrypoint runs as root to set up firewall and copy credentials,
# then drops to the agent user via runuser.
WORKDIR /workspace

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["zsh"]
