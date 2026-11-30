#!/usr/bin/env bash
# Installs a Swift toolchain under ~/.local (no sudo) for compiling and testing
# the platform-independent package on Ubuntu 24.04 x86_64.
set -euo pipefail

version="$(cat "$(dirname "$0")/../.swift-version")"
name="swift-${version}-RELEASE-ubuntu24.04"
base="https://download.swift.org/swift-${version}-release/ubuntu2404/swift-${version}-RELEASE"
prefix="${HOME}/.local/opt"

if [[ -x "${prefix}/${name}/usr/bin/swift" ]]; then
    echo "Swift ${version} is already installed in ${prefix}/${name}"
    exit 0
fi

work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT

echo "Downloading ${name}..."
curl -fsSL --retry 3 -o "${work}/${name}.tar.gz" "${base}/${name}.tar.gz"
curl -fsSL --retry 3 -o "${work}/${name}.tar.gz.sig" "${base}/${name}.tar.gz.sig"
curl -fsSL --retry 3 -o "${work}/keys.asc" "https://swift.org/keys/all-keys.asc"

# A private keyring keeps the user's own GPG setup untouched.
export GNUPGHOME="${work}/gnupg"
mkdir -m 700 "${GNUPGHOME}"
gpg --batch --quiet --import "${work}/keys.asc"
gpg --batch --verify "${work}/${name}.tar.gz.sig" "${work}/${name}.tar.gz"

mkdir -p "${prefix}"
tar -xzf "${work}/${name}.tar.gz" -C "${prefix}"
echo "Installed: ${prefix}/${name}/usr/bin"
