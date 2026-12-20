#!/bin/bash
# Installs a Swift toolchain on Linux (e.g. a Claude Code cloud session) by
# unpacking the official `swift` Docker Hub image, with no Docker daemon.
# Use this when download.swift.org is blocked but registry-1.docker.io is not.
#
#   ./scripts/linux-toolchain.sh [tag]      # default tag: 6.2-jammy
#   export PATH=$PATH:/opt/swift-root/usr/bin   # append, so its bundled grep does not shadow the system one
#
# Needs: curl, tar, python3. Installs to $SWIFT_ROOT (default /opt/swift-root).
set -euo pipefail
TAG="${1:-6.2-jammy}"
ROOT="${SWIFT_ROOT:-/opt/swift-root}"
case "$(uname -m)" in x86_64) ARCH=amd64 ;; aarch64) ARCH=arm64 ;; *) echo "unsupported arch"; exit 1 ;; esac

if [ -x "$ROOT/usr/bin/swift" ]; then "$ROOT/usr/bin/swift" --version | head -1; exit 0; fi

REG=https://registry-1.docker.io/v2/library/swift
TOKEN=$(curl -fsS "https://auth.docker.io/token?service=registry.docker.io&scope=repository:library/swift:pull" \
  | python3 -I -c 'import sys,json;print(json.load(sys.stdin)["token"])')
get() { curl -fsSL -H "Authorization: Bearer $TOKEN" "$@"; }

DIGEST=$(get -H "Accept: application/vnd.oci.image.index.v1+json,application/vnd.docker.distribution.manifest.list.v2+json" \
  "$REG/manifests/$TAG" | ARCH=$ARCH python3 -I -c '
import sys,json,os
for m in json.load(sys.stdin)["manifests"]:
    if m["platform"]["architecture"]==os.environ["ARCH"] and m["platform"]["os"]=="linux":
        print(m["digest"]); break')
LAYERS=$(get -H "Accept: application/vnd.oci.image.manifest.v1+json,application/vnd.docker.distribution.manifest.v2+json" \
  "$REG/manifests/$DIGEST" | python3 -I -c 'import sys,json;print(*[l["digest"] for l in json.load(sys.stdin)["layers"]])')

mkdir -p "$ROOT"
for d in $LAYERS; do echo "layer $d"; get "$REG/blobs/$d" | tar -xz -C "$ROOT"; done
"$ROOT/usr/bin/swift" --version | head -1
