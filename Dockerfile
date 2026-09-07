# syntax=docker/dockerfile:1
# Override UBUNTU_IMAGE with an equivalent official registry mirror or a digest.
ARG UBUNTU_IMAGE=ubuntu:24.04
FROM ${UBUNTU_IMAGE} AS desktop-base
SHELL ["/bin/bash", "-euo", "pipefail", "-c"]
ARG DEBIAN_FRONTEND=noninteractive
ARG TARGETARCH=amd64
ARG APT_MIRROR=https://mirrors.tuna.tsinghua.edu.cn/ubuntu/
# Keep security updates direct by default; it can be set to the same mirror.
ARG APT_SECURITY_MIRROR=https://security.ubuntu.com/ubuntu/
ARG NPM_REGISTRY=https://mirrors.huaweicloud.com/repository/npm/
ARG PIP_INDEX_URL=https://repo.huaweicloud.com/repository/pypi/simple/
# A cloud builder can use a reachable transport while preserving the runtime
# defaults. Empty build-only overrides inherit the corresponding normal source.
ARG BUILD_APT_MIRROR=
ARG BUILD_APT_SECURITY_MIRROR=
ENV APT_MIRROR=${APT_MIRROR} \
    APT_SECURITY_MIRROR=${APT_SECURITY_MIRROR} \
    NPM_REGISTRY=${NPM_REGISTRY} \
    NPM_CONFIG_USERCONFIG=/root/.npmrc \
    PIP_INDEX_URL=${PIP_INDEX_URL} \
    PIP_DISABLE_PIP_VERSION_CHECK=1 \
    LANG=C.UTF-8 LC_ALL=C.UTF-8 TZ=Asia/Shanghai \
    HOME=/root USER=root DISPLAY=:0 \
    XDG_RUNTIME_DIR=/run/user/0 \
    LIBGL_ALWAYS_SOFTWARE=1
USER 0:0
WORKDIR /workspace

# Ubuntu's minimal image has no CA bundle. Bootstrap only CA certificates from
# its original signed source, then use the configurable HTTPS sources below.
RUN test "${TARGETARCH}" = amd64 \
    && test "$(dpkg --print-architecture)" = amd64 \
    && printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d \
    && chmod 0755 /usr/sbin/policy-rc.d \
    && apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates \
    && rm -rf /var/lib/apt/lists/*
COPY --chmod=0755 scripts/configure-package-sources.sh /usr/local/bin/
COPY config/apt-packages.txt /tmp/apt-packages.txt
RUN APT_MIRROR="${BUILD_APT_MIRROR:-${APT_MIRROR}}" \
    APT_SECURITY_MIRROR="${BUILD_APT_SECURITY_MIRROR:-${APT_SECURITY_MIRROR}}" \
    /usr/local/bin/configure-package-sources.sh \
    && apt-get update \
    && sed -e 's/#.*//' -e '/^[[:space:]]*$/d' /tmp/apt-packages.txt \
        | xargs apt-get install -y --no-install-recommends \
    && locale-gen en_US.UTF-8 zh_CN.UTF-8 \
    && mkdir -p /root/Desktop /workspace /opt/free-desktop /usr/local/share/free-desktop \
    && dpkg-query -W -f='${Package}\t${Version}\t${Architecture}\n' \
        > /usr/local/share/free-desktop/apt-packages.lock.tsv \
    && rm -rf /var/lib/apt/lists/* /tmp/apt-packages.txt

# Enable this bounded probe on a native amd64 builder. It deliberately remains
# opt-in because an amd64 image built through host emulation is a different test.
ARG VERIFY_NATIVE_RUNTIME=0
RUN --mount=type=bind,source=config/desktop/spyder-smoke.py,target=/tmp/spyder-smoke.py,ro \
    if [[ "${VERIFY_NATIVE_RUNTIME}" == 1 ]]; then \
      timeout --kill-after=5s 30s python3 -u -c \
        'import subprocess,zmq; subprocess.run(["/usr/bin/true"],check=True,timeout=5); print("ZMQ_FORK_BEFORE_PASS",flush=True); c=zmq.Context(); s=c.socket(zmq.REP); print("ZMQ_FORK_AFTER_BEGIN",flush=True); subprocess.run(["/usr/bin/true"],check=True,timeout=5); print("NATIVE_ZMQ_FORK=PASS",flush=True); s.close(linger=0); c.term()'; \
      install -d -m 0700 /run/user/0; \
      timeout --kill-after=10s 110s dbus-run-session -- xvfb-run -a \
        -s '-screen 0 1280x900x24' python3 /tmp/spyder-smoke.py \
        --output /usr/local/share/free-desktop/native-spyder --timeout 75; \
    fi

FROM desktop-base AS languages
ARG NODE_VERSION=24.20.0
ARG NODE_DIST_URL=https://nodejs.org/dist
ARG RUST_VERSION=1.98.1
ARG RUSTUP_VERSION=1.29.1
ARG RUSTUP_DIST_SERVER=https://static.rust-lang.org
ARG RUSTUP_UPDATE_ROOT=https://static.rust-lang.org/rustup
ENV RUSTUP_HOME=/opt/rustup CARGO_HOME=/opt/cargo \
    RUSTUP_DIST_SERVER=${RUSTUP_DIST_SERVER} RUSTUP_UPDATE_ROOT=${RUSTUP_UPDATE_ROOT} \
    PATH=/opt/cargo/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/usr/games
# Node archives are checked against the checksum file from the same official release.
RUN curl -fL --retry 3 --connect-timeout 30 --max-time 600 \
        "${NODE_DIST_URL}/v${NODE_VERSION}/node-v${NODE_VERSION}-linux-x64.tar.xz" -o /tmp/node.tar.xz \
    && curl -fL --retry 3 --connect-timeout 30 --max-time 120 \
        "${NODE_DIST_URL}/v${NODE_VERSION}/SHASUMS256.txt" -o /tmp/node-sha256 \
    && expected=$(awk -v asset="node-v${NODE_VERSION}-linux-x64.tar.xz" '$2 == asset {print $1}' /tmp/node-sha256) \
    && test "${#expected}" = 64 \
    && printf '%s  /tmp/node.tar.xz\n' "$expected" | sha256sum -c - \
    && tar -xJf /tmp/node.tar.xz -C /usr/local --strip-components=1 \
    && printf '%s  %s\n' "$expected" "node-v${NODE_VERSION}-linux-x64.tar.xz" \
        > /usr/local/share/free-desktop/node.sha256 \
    && node --version && npm --version \
    && rm -f /tmp/node.tar.xz /tmp/node-sha256
# The rustup installer is a checked official binary, never a piped shell script.
RUN curl -fL --retry 3 --connect-timeout 30 --max-time 300 \
        "${RUSTUP_UPDATE_ROOT}/archive/${RUSTUP_VERSION}/x86_64-unknown-linux-gnu/rustup-init" -o /tmp/rustup-init \
    && curl -fL --retry 3 --connect-timeout 30 --max-time 120 \
        "${RUSTUP_UPDATE_ROOT}/archive/${RUSTUP_VERSION}/x86_64-unknown-linux-gnu/rustup-init.sha256" -o /tmp/rustup.sha256 \
    && expected=$(awk '{print $1; exit}' /tmp/rustup.sha256) \
    && test "${#expected}" = 64 \
    && printf '%s  /tmp/rustup-init\n' "$expected" | sha256sum -c - \
    && chmod 0755 /tmp/rustup-init \
    && /tmp/rustup-init -y --profile minimal --default-toolchain "$RUST_VERSION" --no-modify-path \
    && rustup set auto-self-update disable \
    && rustc --version && cargo --version \
    && rustup show > /usr/local/share/free-desktop/rust-toolchain.txt \
    && rm -f /tmp/rustup-init /tmp/rustup.sha256

# Keep installers in separate layers so an application update can reuse the
# large Ubuntu desktop and toolchain layers. Caches never enter image layers.
FROM languages AS vendor-apps
ARG DESKTOP_ASSET_BASE_URL=
ENV DESKTOP_ASSET_MANIFEST=/opt/free-desktop/config/desktop-assets.json
# Bound later repository refreshes: a stalled connection must not leave an
# otherwise cached desktop build waiting indefinitely for package metadata.
RUN printf 'Acquire::http::Timeout "60";\nAcquire::https::Timeout "60";\nAcquire::Retries "3";\nAPT::Update::Error-Mode "any";\n' \
    > /etc/apt/apt.conf.d/80free-desktop-network
COPY config/desktop-assets.json /opt/free-desktop/config/
COPY --chmod=0755 scripts/install-desktop-extras.sh scripts/extract-appimage.py /opt/free-desktop/scripts/
RUN --mount=type=cache,id=free-desktop-assets,target=/var/cache/free-desktop/assets,sharing=locked \
    DESKTOP_ASSET_BASE_URL="${DESKTOP_ASSET_BASE_URL}" /opt/free-desktop/scripts/install-desktop-extras.sh vendor \
    && rm -rf /var/lib/apt/lists/*

FROM vendor-apps AS desktop-apps
RUN --mount=type=cache,id=free-desktop-assets,target=/var/cache/free-desktop/assets,sharing=locked \
    DESKTOP_ASSET_BASE_URL="${DESKTOP_ASSET_BASE_URL}" /opt/free-desktop/scripts/install-desktop-extras.sh extras \
    && rm -rf /var/lib/apt/lists/*

FROM desktop-apps AS unity-apps
COPY --chmod=0755 scripts/install-unity.sh /opt/free-desktop/scripts/
RUN --mount=type=cache,id=free-desktop-unity,target=/var/cache/free-desktop,sharing=locked \
    /opt/free-desktop/scripts/install-unity.sh \
    && rm -rf /var/lib/apt/lists/*

FROM unity-apps AS web-apps
ARG BUILD_NPM_REGISTRY=
ARG BUILD_PIP_INDEX_URL=
COPY web/ /opt/free-desktop/web/
COPY --chmod=0755 scripts/install-web-apps.sh scripts/run-web-apps.sh /opt/free-desktop/scripts/
RUN --mount=type=cache,id=free-desktop-web-assets,target=/var/cache/free-desktop/web-assets,sharing=locked \
    WEB_ASSET_CACHE_DIR=/var/cache/free-desktop/web-assets \
    NPM_CONFIG_REGISTRY="${BUILD_NPM_REGISTRY:-${NPM_REGISTRY}}" \
    PIP_INDEX_URL="${BUILD_PIP_INDEX_URL:-${PIP_INDEX_URL}}" \
    /opt/free-desktop/scripts/install-web-apps.sh

FROM web-apps AS free-desktop
ARG SOURCE_REVISION=unknown
ARG IMAGE_VERSION=dev
LABEL org.opencontainers.image.title="free-desktop" \
    org.opencontainers.image.description="Ubuntu 24.04 root desktop with configurable package mirrors" \
    org.opencontainers.image.source="https://github.com/chengzegang/free-desktop" \
    org.opencontainers.image.revision="${SOURCE_REVISION}" \
    org.opencontainers.image.version="${IMAGE_VERSION}"
COPY config/desktop/ /usr/local/share/free-desktop/
COPY config/supervisord.conf /etc/supervisor/free-desktop.conf
COPY --chmod=0755 scripts/start-desktop.sh scripts/healthcheck.sh scripts/desktop-smoke.sh \
    scripts/configure-root-apps.sh /usr/local/bin/
RUN /usr/local/bin/configure-root-apps.sh \
    && /usr/local/bin/configure-package-sources.sh \
    && ln -sf vnc.html /usr/share/novnc/index.html \
    && dpkg-query -W -f='${Package}\t${Version}\t${Architecture}\n' \
        > /usr/local/share/free-desktop/apt-packages.lock.tsv \
    && rm -f /etc/machine-id /var/lib/dbus/machine-id \
    && install -m 0644 /dev/null /etc/machine-id \
    && ln -s /etc/machine-id /var/lib/dbus/machine-id
ENV ENABLE_WEB_APPS=0 WEB_BIND_ADDRESS=127.0.0.1
EXPOSE 6080
USER 0:0
WORKDIR /workspace
HEALTHCHECK --interval=30s --timeout=15s --start-period=90s --retries=3 \
    CMD ["/usr/local/bin/healthcheck.sh"]
ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/start-desktop.sh"]
CMD ["desktop"]
