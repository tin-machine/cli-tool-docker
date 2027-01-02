# =========================
# Common base
# =========================
FROM ubuntu:26.04 AS base
SHELL ["/bin/bash", "-euxo", "pipefail", "-c"]

# Buildx がサポートするアーキテクチャ
ARG TARGETARCH

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=ja_JP.UTF-8 \
    LC_ALL=ja_JP.UTF-8 \
    TZ=Asia/Tokyo

RUN apt-get update && \
    apt-get -y upgrade && \
    apt-get -y --no-install-recommends install \
      language-pack-ja language-pack-ja-base locales tzdata && \
    locale-gen ja_JP.UTF-8 && \
    apt-get -y --no-install-recommends install \
      age \
      ansible \
      ansible-lint \
      bat \
      binutils \
      bubblewrap \
      build-essential \
      cabextract \
      cargo \
      chafa \
      cmake \
      composer \
      ca-certificates \
      curl \
      direnv \
      bind9-dnsutils \
      docker.io \
      docker-compose-v2 \
      eza \
      fd-find \
      ffmpeg \
      file \
      fish \
      fonts-ipaexfont-gothic \
      fortune-mod \
      fzf \
      gh \
      ghostscript \
      git \
      golang \
      golang-docker-credential-helpers \
      gosu \
      graphviz \
      grim \
      hugo \
      imagemagick \
      inotify-tools \
      innoextract \
      iproute2 \
      iputils-ping \
      jq \
      latexmk \
      libarchive-tools \
      libxcb-shape0 \
      libxcb-xfixes0 \
      libmysqlclient-dev \
      libsixel-bin \
      lv \
      luarocks \
      make \
      mesa-utils \
      mutt \
      msitools \
      mosh \
      mupdf-tools \
      mysql-client \
      net-tools \
      nmap \
      nkf \
      openjdk-21-jdk \
      7zip \
      7zip-rar \
      passwd \
      php \
      pkg-config \
      poppler-utils \
      python3-full \
      python3-pip \
      python3-pynvim \
      pipx \
      qpdf \
      rbenv \
      resvg \
      ripgrep \
      rsync \
      ruby \
      ruby-dev \
      screen \
      shellcheck \
      slurp \
      scrot \
      sqlite3 \
      strace \
      sudo \
      tcpdump \
      tar \
      texlive-latex-base \
      texlive-latex-recommended \
      texlive-fonts-recommended \
      tshark \
      tmux \
      tig \
      trash-cli \
      tree \
      unshield \
      unzip \
      vulkan-tools \
      w3m-img \
      wget \
      x11-utils \
      xdotool \
      xxd \
      yamllint \
      zstd && \
    rm -rf /var/lib/apt/lists/*

# =========================
# Build toolchain stage
# =========================
FROM base AS build
RUN apt-get update && \
    apt-get -y --no-install-recommends install \
      autoconf \
      automake \
      bison \
      build-essential \
      cmake \
      gettext \
      libevent-dev \
      libssl-dev \
      libxcb-shape0-dev \
      libxcb-xfixes0-dev \
      libncurses-dev \
      ninja-build \
      shfmt \
      pkg-config && \
    rm -rf /var/lib/apt/lists/*

# =========================
# Neovim build
# =========================
FROM build AS neovim-build
WORKDIR /build/neovim
RUN git clone https://github.com/neovim/neovim.git . && \
    git fetch origin && \
    git checkout release-0.12 && \
    make -j"$(nproc)" VERBOSE=1 CMAKE_BUILD_TYPE=Release \
      CMAKE_EXTRA_FLAGS="-DCMAKE_INSTALL_PREFIX=/opt/neovim" && \
    make install

# =========================
# gitcommit parser: build outside interactive Neovim sessions
# =========================
FROM ubuntu:26.04 AS nvim-gitcommit-build
SHELL ["/bin/bash", "-euxo", "pipefail", "-c"]
RUN apt-get update && \
    apt-get -y --no-install-recommends install ca-certificates gcc libc6-dev python3 && \
    rm -rf /var/lib/apt/lists/*
COPY scripts/build-nvim-gitcommit.py /build-nvim-gitcommit.py
RUN python3 /build-nvim-gitcommit.py --output-dir /out/opt/nvim-parsers/gitcommit

FROM scratch AS nvim-gitcommit-artifacts
COPY --from=nvim-gitcommit-build /out/opt/nvim-parsers/ /opt/nvim-parsers/

# =========================
# tmux build (with sixel)
# =========================
FROM build AS tmux-build
ARG TMUX_VERSION=3.8
WORKDIR /build/tmux
RUN git clone --depth 1 --branch "${TMUX_VERSION}" https://github.com/tmux/tmux.git . && \
    sh autogen.sh && \
    ./configure --enable-sixel --prefix=/opt/tmux && \
    make -j"$(nproc)" && \
    make install

# =========================
# lazygit (arch-aware)
# =========================
FROM build AS lazygit
SHELL ["/bin/bash", "-euxo", "pipefail", "-c"]
ARG TARGETARCH
ARG LAZYGIT_VERSION=v0.68.0
RUN case "$TARGETARCH" in \
      amd64)  A=linux_x86_64 ;; \
      arm64)  A=linux_arm64  ;; \
      *) echo "Unsupported TARGETARCH: $TARGETARCH"; exit 1 ;; \
    esac; \
    curl -fL -o /tmp/lazygit.tar.gz "https://github.com/jesseduffield/lazygit/releases/download/${LAZYGIT_VERSION}/lazygit_${LAZYGIT_VERSION#v}_${A}.tar.gz"; \
    mkdir -p /out && tar -xzf /tmp/lazygit.tar.gz -C /out lazygit

# =========================
# navi , zoxide via cargo
# =========================
FROM build AS cargo-install
ENV CARGO_HOME=/opt/cargo \
    RUSTUP_HOME=/opt/rustup \
    PATH=/opt/cargo/bin:$PATH
# crates.io の yazi は build.rs で yazi-build 経由のインストールを要求する
RUN curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | \
      sh -s -- -y --no-modify-path && \
    /opt/cargo/bin/cargo install navi && \
    /opt/cargo/bin/cargo install zoxide --locked && \
    install -Dm0755 /opt/cargo/bin/navi /out/bin/navi && \
    install -Dm0755 /opt/cargo/bin/zoxide /out/bin/zoxide

# Runtime development tools use a pinned Rustup toolchain.
ARG RUST_VERSION=1.95.0
RUN export RUSTUP_HOME=/out/opt/rustup && \
    rustup toolchain install "$RUST_VERSION" --profile minimal --component rustfmt --no-self-update && \
    rustup default "$RUST_VERSION" && \
    install -Dm0755 /opt/cargo/bin/rustup /out/bin/rustup && \
    for proxy in cargo rustc rustdoc rustfmt cargo-fmt; do ln -s rustup "/out/bin/$proxy"; done

# =========================
# nerdctl(full) install (arch-aware)
# =========================
FROM build AS nerdctl-install
ARG TARGETARCH
ARG NERDCTL_VERSION=v2.4.4
SHELL ["/bin/bash", "-euxo", "pipefail", "-c"]
# 作業用ディレクトリを固定で用意して切り替える
WORKDIR /tmp/nerdctl
RUN case "$TARGETARCH" in \
      amd64)  A=amd64 ;; \
      arm64)  A=arm64 ;; \
      *) echo "Unsupported TARGETARCH: $TARGETARCH"; exit 1 ;; \
    esac; \
    F="nerdctl-full-${NERDCTL_VERSION#v}-linux-${A}.tar.gz"; \
    URL="https://github.com/containerd/nerdctl/releases/download/${NERDCTL_VERSION}/${F}"; \
    curl -fLO "$URL"; \
    tar -xzf "$F"; \
    install -d /out/bin; \
    cp -a ./bin/* /out/bin/
# 後片付け（次の命令のためにルートへ戻し、作業ディレクトリを削除）
WORKDIR /
RUN rm -rf /tmp/nerdctl

# =========================
# CNI plugins (arch-aware)
# =========================
FROM build AS cni-install
ARG TARGETARCH
ARG CNI_VERSION=v1.9.1
SHELL ["/bin/bash", "-euxo", "pipefail", "-c"]
RUN case "$TARGETARCH" in \
      amd64)  A=amd64 ;; \
      arm64)  A=arm64 ;; \
      *) echo "Unsupported TARGETARCH: $TARGETARCH"; exit 1 ;; \
    esac; \
    URL="https://github.com/containernetworking/plugins/releases/download/${CNI_VERSION}/cni-plugins-linux-${A}-${CNI_VERSION}.tgz"; \
    mkdir -p /opt/cni/bin; \
    curl -L "$URL" | tar -xz -C /opt/cni/bin; \
    ls -1 /opt/cni/bin

# =========================
# osc52 CLI
# =========================
FROM build AS go-cli-install
ARG TARGETARCH
ARG OSC_VERSION=v0.4.8
SHELL ["/bin/bash", "-euxo", "pipefail", "-c"]
RUN case "$TARGETARCH" in \
      amd64)  OSC_A=x86_64 ;; \
      arm64)  OSC_A=arm64 ;; \
      *) echo "Unsupported TARGETARCH: $TARGETARCH"; exit 1 ;; \
    esac; \
    curl -sSL -o /tmp/osc.tar.gz "https://github.com/theimpostor/osc/releases/download/${OSC_VERSION}/osc_Linux_${OSC_A}.tar.gz"; \
    tar -xzf /tmp/osc.tar.gz -C /tmp; \
    install -D /tmp/osc /out/osc

# =========================
# yazi (prebuilt, arch-aware)
# =========================
FROM base AS yazi-install
ARG TARGETARCH
SHELL ["/bin/bash", "-euxo", "pipefail", "-c"]
RUN set -eux; \
    case "$TARGETARCH" in \
      amd64)  YAZI_ARCH=x86_64-unknown-linux-gnu ;; \
      arm64)  YAZI_ARCH=aarch64-unknown-linux-gnu ;; \
      *) echo "Unsupported TARGETARCH: $TARGETARCH"; exit 1 ;; \
    esac; \
    URL="https://github.com/sxyazi/yazi/releases/latest/download/yazi-${YAZI_ARCH}.zip"; \
    echo "Fetching: ${URL}"; \
    mkdir -p /tmp/yazi /out/bin /out/share; \
    curl -fL -o /tmp/yazi.zip "${URL}"; \
    unzip -q /tmp/yazi.zip -d /tmp/yazi; \
    ROOT="/tmp/yazi"; \
    if [ -d "/tmp/yazi/yazi-${YAZI_ARCH}" ]; then ROOT="/tmp/yazi/yazi-${YAZI_ARCH}"; fi; \
    if [ -x "${ROOT}/yazi" ]; then install -Dm0755 "${ROOT}/yazi" /out/bin/yazi; fi; \
    if [ -x "${ROOT}/ya" ]; then install -Dm0755 "${ROOT}/ya" /out/bin/ya; fi; \
    if [ -d "${ROOT}/share" ]; then cp -a "${ROOT}/share/." /out/share/; fi

# =========================
# tools stage (集約)
# =========================
FROM base AS lean-install
SHELL ["/bin/bash", "-euxo", "pipefail", "-c"]
ARG TARGETARCH
ENV LEAN_VERSION=4.36.0
# Use the official release archive, which bundles both Lean and Lake.
# hadolint ignore=DL3008
RUN apt-get update && apt-get install -y --no-install-recommends zstd && rm -rf /var/lib/apt/lists/*
RUN case "$TARGETARCH" in \
      amd64) asset=linux; sha=2b7ab1ed8b92d2e6abfaf41344823b510064dbc9c0260cac73eb496ab2dea6eb ;; \
      arm64) asset=linux_aarch64; sha=35471998152191ef809418ce5bf61f8fc5f209e5e3be05b48bdc4949fdb3e726 ;; \
      *) echo "Unsupported Lean architecture: $TARGETARCH" >&2; exit 1 ;; \
    esac && \
    curl -fsSL --retry 3 -o /tmp/lean.tar.zst "https://github.com/leanprover/lean4/releases/download/v${LEAN_VERSION}/lean-${LEAN_VERSION}-${asset}.tar.zst" && \
    printf '%s  %s\n' "$sha" /tmp/lean.tar.zst | sha256sum -c - && \
    mkdir -p /opt/lean && \
    tar --zstd --no-same-owner -xf /tmp/lean.tar.zst -C /opt/lean --strip-components=1 && \
    rm /tmp/lean.tar.zst

FROM base AS tools
COPY --from=lean-install /opt/lean /opt/lean
SHELL ["/bin/bash", "-euxo", "pipefail", "-c"]
ARG TARGETARCH
ARG PI_CODING_AGENT_VERSION=1.11.0

ENV CLOUDSDK_INSTALL_DIR=/usr/local/google-cloud-sdk \
    AQUA_VERSION=v2.65.2 \
    AQUA_GLOBAL_CONFIG=/usr/local/etc/aqua.yaml \
    AQUA_ROOT_DIR=/usr/local/aqua \
    VOLTA_HOME=/opt/volta \
    PATH="/opt/lean/bin:/usr/local/bin:/usr/local/aqua/bin:/usr/local/google-cloud-sdk/google-cloud-sdk/bin:/opt/npm-global/bin:/opt/volta/bin:/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin"

# gcc-11 参照を回避（必要要件に合わせて）
RUN ln -sf "$(command -v gcc)" /usr/bin/gcc-11

# Google Cloud SDK
RUN curl -fsSL https://sdk.cloud.google.com | bash -s -- --disable-prompts --install-dir="${CLOUDSDK_INSTALL_DIR}"

# aqua 本体
COPY aqua.yaml /usr/local/etc/aqua.yaml
COPY aqua-checksums.json /usr/local/etc/aqua-checksums.json
# 作業ディレクトリを切り替えて実行（cd 不要）
WORKDIR /usr/local/etc
RUN curl -sSfL -o /tmp/aqua.tar.gz "https://github.com/aquaproj/aqua/releases/download/${AQUA_VERSION}/aqua_linux_${TARGETARCH}.tar.gz" && \
    tar -xzf /tmp/aqua.tar.gz -C /usr/local/bin aqua && \
    rm /tmp/aqua.tar.gz && \
    aqua install && \
    uv_bin="$(aqua which uv)" && \
    uvx_bin="$(aqua which uvx)" && \
    test -x "${uv_bin}" && \
    test -x "${uvx_bin}" && \
    ln -sf "${uv_bin}" /usr/local/bin/uv && \
    ln -sf "${uvx_bin}" /usr/local/bin/uvx && \
    test "$(command -v uv)" = /usr/local/bin/uv && \
    test "$(command -v uvx)" = /usr/local/bin/uvx && \
    /usr/local/bin/uv --version && \
    /usr/local/bin/uvx --version
# 以降で作業ディレクトリに依存しないなら戻しておくと親切
WORKDIR /

# Volta（公式スクリプトで確実に導入）
ARG CODEX_VERSION=0.179.0
RUN curl -fsSL https://get.volta.sh | bash -s -- --skip-setup && \
    mkdir -p "$VOLTA_HOME" && \
    volta install node@v24.22.1 && \
    volta install \
      tree-sitter-cli \
      @anthropic-ai/claude-code \
      @google/gemini-cli \
      "@openai/codex@${CODEX_VERSION}" \
      openclaw \
      jsonlint \
      opencode-ai \
      markdownlint-cli \
      mcp-local-rag && \
    test "$(codex --version)" = "codex-cli ${CODEX_VERSION}" && \
    npm_config_ignore_scripts=true volta install \
      "@earendil-works/pi-coding-agent@${PI_CODING_AGENT_VERSION}" && \
    pi --version && \
    rm -rf /root/.npm /root/.cache/node-gyp

# sops
ARG SOPS_VERSION=v3.13.3
ARG TARGETARCH
RUN set -eux; \
    case "$TARGETARCH" in \
      amd64) ARCH=amd64 ;; \
      arm64) ARCH=arm64 ;; \
      *) echo "Unsupported TARGETARCH: $TARGETARCH" >&2; exit 1 ;; \
    esac; \
    URL="https://github.com/getsops/sops/releases/download/${SOPS_VERSION}/sops-${SOPS_VERSION}.linux.${ARCH}"; \
    curl -L "$URL" -o /usr/local/bin/sops; \
    chmod +x /usr/local/bin/sops; \
    /usr/local/bin/sops --version

# lychee link checker
ARG LYCHEE_VERSION=lychee-v0.24.2
RUN set -eux; \
    case "$TARGETARCH" in \
      amd64) \
        LYCHEE_ARCH=x86_64-unknown-linux-musl; \
        LYCHEE_SHA256=73657a111819a30c47c08352896796f23d64e4eb2b3ed39b6d32149241566fc5 ;; \
      arm64) \
        LYCHEE_ARCH=aarch64-unknown-linux-gnu; \
        LYCHEE_SHA256=91a7bd65685da41b90ccb9bc867a3d649a7818042dae04ff405e55a25bddee4c ;; \
      *) echo "Unsupported TARGETARCH: $TARGETARCH" >&2; exit 1 ;; \
    esac; \
    LYCHEE_TARBALL="/tmp/lychee.tar.gz"; \
    curl -fsSL -o "$LYCHEE_TARBALL" "https://github.com/lycheeverse/lychee/releases/download/${LYCHEE_VERSION}/lychee-${LYCHEE_ARCH}.tar.gz"; \
    echo "${LYCHEE_SHA256}  ${LYCHEE_TARBALL}" | sha256sum -c -; \
    tar -xzf "$LYCHEE_TARBALL" -C /tmp; \
    install -m0755 "/tmp/lychee-${LYCHEE_ARCH}/lychee" /usr/local/bin/lychee; \
    rm -rf "$LYCHEE_TARBALL" "/tmp/lychee-${LYCHEE_ARCH}"; \
    lychee --version

# gws (Google Workspace CLI)
# aqua registry に無いため、lychee と同じく Release の musl バイナリを sha256 固定で入れる
ARG GWS_VERSION=v0.22.5
RUN set -eux; \
    case "$TARGETARCH" in \
      amd64) \
        GWS_ARCH=x86_64; \
        GWS_SHA256=4db473dde4b1ab872e4ff35d769b0d4af1f1a6441a605e79d5cf8ada9c87e920 ;; \
      arm64) \
        GWS_ARCH=aarch64; \
        GWS_SHA256=e700fe63524932b10ec2130b47ece90aa850e66005fe52ccfc4cf8767bf9919a ;; \
      *) echo "Unsupported TARGETARCH: $TARGETARCH" >&2; exit 1 ;; \
    esac; \
    GWS_TARBALL="/tmp/gws.tar.gz"; \
    curl -fsSL -o "$GWS_TARBALL" "https://github.com/googleworkspace/cli/releases/download/${GWS_VERSION}/google-workspace-cli-${GWS_ARCH}-unknown-linux-musl.tar.gz"; \
    echo "${GWS_SHA256}  ${GWS_TARBALL}" | sha256sum -c -; \
    mkdir /tmp/gws-x; \
    tar -xzf "$GWS_TARBALL" -C /tmp/gws-x; \
    install -m0755 /tmp/gws-x/gws /usr/local/bin/gws; \
    rm -rf "$GWS_TARBALL" /tmp/gws-x; \
    gws --version

# fff-mcp (AI file-search MCP server)
ARG FFF_MCP_VERSION=v0.9.5
RUN set -eux; \
    case "$TARGETARCH" in \
      amd64) \
        FFF_MCP_ARCH=x86_64-unknown-linux-musl; \
        FFF_MCP_SHA256=8e1b0dfbb3b5b05d57b086c3b75c838d283b489b4cadb8636c6b044f29bbe407 ;; \
      arm64) \
        FFF_MCP_ARCH=aarch64-unknown-linux-musl; \
        FFF_MCP_SHA256=67b6a26e24c87ace2cc585ee340c835069fa606e0b36fa87ae066e818ad3bac2 ;; \
      *) \
        echo "Unsupported TARGETARCH: $TARGETARCH" >&2; exit 1 ;; \
    esac; \
    URL="https://github.com/dmtrKovalenko/fff.nvim/releases/download/${FFF_MCP_VERSION}/fff-mcp-${FFF_MCP_ARCH}"; \
    curl -fsSL -o /tmp/fff-mcp "${URL}"; \
    echo "${FFF_MCP_SHA256}  /tmp/fff-mcp" | sha256sum -c -; \
    install -Dm0755 /tmp/fff-mcp /usr/local/bin/fff-mcp; \
    rm -f /tmp/fff-mcp

# DevRag (Markdown RAG MCP server)
ARG DEVRAG_VERSION=v1.4.4
# Extract native libraries only from the pinned official PyPI wheels.
ARG ONNXRUNTIME_VERSION=1.22.0
# hadolint ignore=SC2016
RUN set -eux; \
    case "$TARGETARCH" in \
      amd64) \
        DEVRAG_ARCH=linux-x64; \
        DEVRAG_SHA256=6e852e619fcb89b064396ee2a32a3fe9173a699a8d92a68723c1124aeadc2bc8; \
        ONNXRUNTIME_ARCH=x86_64; \
        ONNXRUNTIME_WHEEL_PATH=8c/60/16d219b8868cc8e8e51a68519873bdb9f5f24af080b62e917a13fff9989b; \
        ONNXRUNTIME_SHA256=6964a975731afc19dc3418fad8d4e08c48920144ff590149429a5ebe0d15fb3c ;; \
      arm64) \
        DEVRAG_ARCH=linux-arm64; \
        DEVRAG_SHA256=068cf0ff6cceb2091c6ad1e590d14194b290f09d74e131458a668840927cf5b5; \
        ONNXRUNTIME_ARCH=aarch64; \
        ONNXRUNTIME_WHEEL_PATH=03/79/36f910cd9fc96b444b0e728bba14607016079786adf032dae61f7c63b4aa; \
        ONNXRUNTIME_SHA256=c8601128eaef79b636152aea76ae6981b7c9fc81a618f584c15d78d42b310f1c ;; \
      *) \
        echo "Unsupported TARGETARCH: $TARGETARCH" >&2; exit 1 ;; \
    esac; \
    DEVRAG_TARBALL="/tmp/devrag-${DEVRAG_ARCH}.tar.gz"; \
    ONNXRUNTIME_WHEEL="/tmp/onnxruntime-${ONNXRUNTIME_ARCH}.whl"; \
    curl -fsSL -o "${DEVRAG_TARBALL}" "https://github.com/tomohiro-owada/devrag/releases/download/${DEVRAG_VERSION}/devrag-${DEVRAG_ARCH}.tar.gz"; \
    echo "${DEVRAG_SHA256}  ${DEVRAG_TARBALL}" | sha256sum -c -; \
    install -d "/opt/devrag/${DEVRAG_VERSION}"; \
    tar -xzf "${DEVRAG_TARBALL}" -C "/opt/devrag/${DEVRAG_VERSION}"; \
    test -x "/opt/devrag/${DEVRAG_VERSION}/devrag-${DEVRAG_ARCH}"; \
    curl -fsSL -o "${ONNXRUNTIME_WHEEL}" "https://files.pythonhosted.org/packages/${ONNXRUNTIME_WHEEL_PATH}/onnxruntime-${ONNXRUNTIME_VERSION}-cp312-cp312-manylinux_2_27_${ONNXRUNTIME_ARCH}.manylinux_2_28_${ONNXRUNTIME_ARCH}.whl"; \
    echo "${ONNXRUNTIME_SHA256}  ${ONNXRUNTIME_WHEEL}" | sha256sum -c -; \
    ONNXRUNTIME_DIR="/opt/onnxruntime/onnxruntime-${ONNXRUNTIME_ARCH}-${ONNXRUNTIME_VERSION}"; \
    install -d "${ONNXRUNTIME_DIR}/lib"; \
    unzip -j "${ONNXRUNTIME_WHEEL}" "onnxruntime/capi/libonnxruntime.so.${ONNXRUNTIME_VERSION}" 'onnxruntime/capi/libonnxruntime_providers_shared.so' -d "${ONNXRUNTIME_DIR}/lib"; \
    unzip -j "${ONNXRUNTIME_WHEEL}" onnxruntime/LICENSE onnxruntime/ThirdPartyNotices.txt -d "${ONNXRUNTIME_DIR}"; \
    ln -s "libonnxruntime.so.${ONNXRUNTIME_VERSION}" "${ONNXRUNTIME_DIR}/lib/libonnxruntime.so"; \
    ln -sf "/opt/onnxruntime/onnxruntime-${ONNXRUNTIME_ARCH}-${ONNXRUNTIME_VERSION}/lib/libonnxruntime.so" "/opt/onnxruntime/onnxruntime-${ONNXRUNTIME_ARCH}-${ONNXRUNTIME_VERSION}/lib/onnxruntime.so"; \
    chown -R root:root "/opt/devrag/${DEVRAG_VERSION}" "/opt/onnxruntime/onnxruntime-${ONNXRUNTIME_ARCH}-${ONNXRUNTIME_VERSION}"; \
    printf '%s\n' \
      '#!/bin/bash' \
      'set -euo pipefail' \
      'export DEVRAG_THREADS="${DEVRAG_THREADS:-8}"' \
      "export LD_LIBRARY_PATH=\"/opt/onnxruntime/onnxruntime-${ONNXRUNTIME_ARCH}-${ONNXRUNTIME_VERSION}/lib\${LD_LIBRARY_PATH:+:\${LD_LIBRARY_PATH}}\"" \
      "exec \"/opt/devrag/${DEVRAG_VERSION}/devrag-${DEVRAG_ARCH}\" \"\$@\"" \
      > /usr/local/bin/devrag; \
    chmod 0755 /usr/local/bin/devrag; \
    rm -f "${DEVRAG_TARBALL}" "${ONNXRUNTIME_WHEEL}"; \
    devrag --version

# leaf (markdown previewer)
ARG LEAF_VERSION=1.24.2
RUN set -eux; \
    case "$TARGETARCH" in \
      amd64) \
        LEAF_ARCH=x86_64 \
        LEAF_SHA256=b985eefcfd0c4b74d72c0c5d7b9ffa4aec045022b49f09636c2388b57c0ce183 ;; \
      arm64) \
        LEAF_ARCH=arm64 \
        LEAF_SHA256=b2326c0e968b2bc8ce705b555966582c70d41343d4661479e9affa210f2e8641 ;; \
      *) \
        echo "Unsupported TARGETARCH: $TARGETARCH" >&2; exit 1 ;; \
    esac; \
    URL="https://github.com/RivoLink/leaf/releases/download/${LEAF_VERSION}/leaf-linux-${LEAF_ARCH}"; \
    curl -fsSL -o /tmp/leaf "${URL}"; \
    echo "${LEAF_SHA256}  /tmp/leaf" | sha256sum -c -; \
    install -Dm0755 /tmp/leaf /usr/local/bin/leaf; \
    rm -f /tmp/leaf

# Chawan TUI browser
ARG CHAWAN_VERSION=0.4.0
ARG CHAWAN_DEB_SHA256=858eb1fb02897a24af4e1d20a17a82692dad100b09ef0064f5f9199e3647dda1
# This stage explicitly uses Bash, including its string substitution below.
# hadolint ignore=SC3060
RUN set -eux; \
    case "$TARGETARCH" in \
      amd64) \
        CHAWAN_VERSION_DASH="${CHAWAN_VERSION//./-}"; \
        CHAWAN_DEB="/tmp/chawan-${CHAWAN_VERSION}-amd64.deb"; \
        curl -fsSL -o "${CHAWAN_DEB}" "https://git.sr.ht/~bptato/chawan/refs/download/v${CHAWAN_VERSION}/chawan-${CHAWAN_VERSION_DASH}-amd64.deb"; \
        echo "${CHAWAN_DEB_SHA256}  ${CHAWAN_DEB}" | sha256sum -c -; \
        dpkg -i "${CHAWAN_DEB}"; \
        rm -f "${CHAWAN_DEB}"; \
        cha --version; \
        ;; \
      arm64) \
        echo "Chawan ${CHAWAN_VERSION} official binary package is amd64-only; skipping for TARGETARCH=${TARGETARCH}"; \
        ;; \
      *) \
        echo "Unsupported TARGETARCH: $TARGETARCH" >&2; exit 1 ;; \
    esac

# --- Stylua (prebuilt) ---
ARG STYLUA_VERSION=v0.20.0
RUN set -eux; \
    tmpdir="$(mktemp -d)"; \
    trap 'rm -rf "$tmpdir"' EXIT; \
    case "$TARGETARCH" in \
      amd64)  A=x86_64 ;; \
      arm64)  A=aarch64 ;; \
      *) echo "Unsupported TARGETARCH: $TARGETARCH" >&2; exit 1 ;; \
    esac; \
    URL="https://github.com/JohnnyMorganz/StyLua/releases/download/${STYLUA_VERSION}/stylua-linux-${A}.zip"; \
    echo "Fetching: ${URL}"; \
    curl -fL -o "$tmpdir/stylua.zip" "${URL}"; \
    unzip -q "$tmpdir/stylua.zip" -d "$tmpdir"; \
    install -m0755 "$tmpdir/stylua" /usr/local/bin/stylua

# luacheck / Ruby 開発系
RUN luarocks install luacheck && \
    gem install --no-document ruby-lsp rubocop erb_lint

# =========================
# Runtime artifacts
# =========================
FROM scratch AS artifacts

# Neovim / tmux / nerdctl / lazygit / CNI / cargo-built tools / osc の成果物を集約
COPY --from=neovim-build     /opt/neovim            /opt/neovim
COPY --from=nvim-gitcommit-build /out/opt/nvim-parsers/ /opt/nvim-parsers/
COPY --from=tmux-build       /opt/tmux              /opt/tmux
COPY --from=nerdctl-install  /out/bin/              /usr/local/bin/
COPY --from=lazygit          /out/lazygit           /usr/local/bin/lazygit
COPY --from=cni-install      /opt/cni               /opt/cni
COPY --from=cargo-install    /out/bin/              /usr/local/bin/
COPY --from=cargo-install    /out/opt/rustup/        /opt/rustup/
COPY --from=go-cli-install   /out/osc               /usr/local/bin/osc
COPY --from=yazi-install     /out/bin/yazi          /usr/local/bin/yazi
COPY --from=yazi-install     /out/bin/ya            /usr/local/bin/ya
COPY --from=yazi-install     /out/share/            /usr/local/share/
COPY --chmod=0755 entrypoint.bash /usr/local/bin/entrypoint.bash

# =========================
# Final runtime image
# =========================
FROM tools AS final
SHELL ["/bin/bash", "-euxo", "pipefail", "-c"]

ENV RUSTUP_HOME=/opt/rustup \
    PATH="/opt/neovim/bin:/opt/tmux/bin:/opt/cni/bin:/opt/bin:${PATH}"

# Ubuntu イメージには UID/GID 1000 の ubuntu ユーザーが含まれる場合がある。
# ホストユーザーと同じ UID/GID のユーザーを entrypoint で作成できるようにし、
# sudo/admin の補助グループを引き継がないよう削除する。
RUN if getent passwd ubuntu >/dev/null; then userdel -r ubuntu; fi && \
    if getent group ubuntu >/dev/null; then groupdel ubuntu; fi

# artifacts contains only the curated runtime tree above.
# hadolint ignore=DL3067
COPY --from=artifacts / /
# Final image smoke checks for sandbox and managed tool entrypoints.
RUN command -v age >/dev/null && \
    command -v age-keygen >/dev/null && \
    test "$(command -v uv)" = /usr/local/bin/uv && \
    test "$(command -v uvx)" = /usr/local/bin/uvx && \
    test -x /usr/local/bin/uv && \
    test -x /usr/local/bin/uvx && \
    /usr/local/bin/uv --version && \
    /usr/local/bin/uvx --version && \
    rustup show active-toolchain && \
    rustc --version && \
    cargo --version && \
    cargo fmt --version
# Both architecture builds execute this offline as an unprivileged user.
RUN --network=none work="$(mktemp -d)" && \
    chmod 755 "$work" && \
    printf '%s\n' 'theorem smoke : 2 + 2 = 4 := rfl' > "$work/Smoke.lean" && \
    cd "$work" && \
    runuser -u nobody -- env "PATH=$PATH" lean --version && \
    runuser -u nobody -- env "PATH=$PATH" lake --version && \
    runuser -u nobody -- env "PATH=$PATH" lean Smoke.lean && \
    rm -rf "$work"
# ホームを virtiofs（Rancher Desktop / Lima）でマウントすると、ディレクトリの所有者が
# 0:0 と報告されることがあり（同じパスでも実行ごとに 502 になったり 0 になったりする）、
# git が "detected dubious ownership" で止まる。
# このコンテナはホストユーザー1人が自分のホームを触る前提なので、イメージ内のシステム設定で
# すべてのディレクトリを safe 扱いにする（ホスト側の ~/.gitconfig は共有なので触らない）。
RUN git config --system --add safe.directory '*' && \
    test "$(git config --system --get safe.directory)" = '*'
ENTRYPOINT ["/usr/local/bin/entrypoint.bash"]

# デフォルトのコマンド
CMD ["tail", "-F", "/dev/null"]

# k3s の native snapshotter は各 layer を展開時に複製する。
# ARM64 workspace 用だけ最終 filesystem を単一 layer にして、容量を抑える。
# runtime 設定は final と base/tools の ENV に合わせて維持する。
FROM scratch AS workspace-flat
# Deliberately flatten the runtime tree for the native snapshotter.
# hadolint ignore=DL3067
COPY --from=final / /
ENV DEBIAN_FRONTEND=noninteractive \
    LANG=ja_JP.UTF-8 \
    LC_ALL=ja_JP.UTF-8 \
    TZ=Asia/Tokyo \
    CLOUDSDK_INSTALL_DIR=/usr/local/google-cloud-sdk \
    AQUA_VERSION=v2.65.2 \
    AQUA_GLOBAL_CONFIG=/usr/local/etc/aqua.yaml \
    AQUA_ROOT_DIR=/usr/local/aqua \
    VOLTA_HOME=/opt/volta \
    RUSTUP_HOME=/opt/rustup \
    PATH=/opt/neovim/bin:/opt/tmux/bin:/opt/cni/bin:/opt/bin:/opt/lean/bin:/usr/local/bin:/usr/local/aqua/bin:/usr/local/google-cloud-sdk/google-cloud-sdk/bin:/opt/npm-global/bin:/opt/volta/bin:/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin
ENTRYPOINT ["/usr/local/bin/entrypoint.bash"]
CMD ["tail", "-F", "/dev/null"]

# SSHはCLI workspaceとは別containerで終端し、共有tmux socketへ接続する。
FROM ubuntu:26.04 AS workspace-ssh-sidecar
SHELL ["/bin/bash", "-euxo", "pipefail", "-c"]
ENV DEBIAN_FRONTEND=noninteractive \
    LANG=ja_JP.UTF-8 \
    LC_ALL=ja_JP.UTF-8 \
    TZ=Asia/Tokyo \
    PATH=/opt/tmux/bin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
RUN apt-get update && \
    apt-get -y upgrade && \
    apt-get -y --no-install-recommends install \
      libevent-core-2.1-7t64 libtinfo6 locales openssh-server passwd && \
    locale-gen ja_JP.UTF-8 && \
    install -d -m 0755 /work-home && \
    rm -rf /var/lib/apt/lists/*
COPY --from=tmux-build /opt/tmux /opt/tmux
RUN tmux -V
COPY --chmod=0755 workspace-ssh-entrypoint.bash /usr/local/bin/workspace-ssh-entrypoint
COPY --chmod=0755 workspace-login.bash /usr/local/bin/workspace-login
ENTRYPOINT ["/usr/local/bin/workspace-ssh-entrypoint"]
EXPOSE 22

# 既定 build と amd64 image は従来の layer 構成を維持する。
FROM final AS default
