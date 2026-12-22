#!/usr/bin/env bash
# Builds static nenapu binaries into dist/.
#
#   scripts/build.sh            build every target
#   scripts/build.sh linux/arm64   build one target
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
out="$root/dist"

targets=("linux/arm64" "linux/amd64" "darwin/arm64")
if [ "$#" -gt 0 ]; then
  targets=("$@")
fi

mkdir -p "$out"
cd "$root/server"

for target in "${targets[@]}"; do
  os="${target%/*}"
  arch="${target#*/}"
  bin="$out/nenapu-$os-$arch"
  echo "building $bin"
  CGO_ENABLED=0 GOOS="$os" GOARCH="$arch" go build -trimpath -ldflags "-s -w" -o "$bin" .
done
