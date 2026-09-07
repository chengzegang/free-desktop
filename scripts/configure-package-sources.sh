#!/usr/bin/env bash
# Configure Ubuntu's deb822 source and language registries without changing trust.
set -euo pipefail
test "$(id -u)" = 0 || { echo 'Package-source configuration requires root.' >&2; exit 1; }
APT_MIRROR=${APT_MIRROR:-https://mirrors.tuna.tsinghua.edu.cn/ubuntu/}
APT_SECURITY_MIRROR=${APT_SECURITY_MIRROR:-https://security.ubuntu.com/ubuntu/}
NPM_REGISTRY=${NPM_CONFIG_REGISTRY:-${NPM_REGISTRY:-https://mirrors.huaweicloud.com/repository/npm/}}
PIP_INDEX_URL=${PIP_INDEX_URL:-https://repo.huaweicloud.com/repository/pypi/simple/}
# Newlines would introduce unintended apt/npm configuration directives.
for value in "$APT_MIRROR" "$APT_SECURITY_MIRROR" "$NPM_REGISTRY" "$PIP_INDEX_URL"; do
    case "$value" in
        *$'\n'*|*$'\r'*|*' '*) echo 'Registry URLs must be a single URL without whitespace.' >&2; exit 2 ;;
        https://*|http://*) ;;
        *) echo 'Registry URLs must use HTTP or HTTPS.' >&2; exit 2 ;;
    esac
done
install -d -m 0755 /etc/apt/sources.list.d
cat > /etc/apt/sources.list.d/ubuntu.sources <<EOF
Types: deb
URIs: ${APT_MIRROR%/}/
Suites: noble noble-updates noble-backports
Components: main restricted universe multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg

Types: deb
URIs: ${APT_SECURITY_MIRROR%/}/
Suites: noble-security
Components: main restricted universe multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg
EOF
cat > /etc/pip.conf <<EOF
[global]
index-url = ${PIP_INDEX_URL%/}/
disable-pip-version-check = true
timeout = 120
EOF
install -d /usr/local/etc
printf 'registry=%s\nfetch-retries=3\nfetch-timeout=120000\n' "$NPM_REGISTRY" > /usr/local/etc/npmrc
printf 'Package sources configured. Run apt-get update before installing new OS packages.\n'
