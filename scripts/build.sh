#!/usr/bin/env bash
# Builds static nenapu binaries into dist/, with the web gallery inside.
#
#   scripts/build.sh                 build every target
#   scripts/build.sh linux/arm64     build one target
#   SKIP_WEB=1 scripts/build.sh      build without the web gallery
#
# The web gallery needs Flutter. Without it (or with SKIP_WEB=1) the
# binaries are built anyway and serve a placeholder page.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
out="$root/dist"
web_dist="$root/server/internal/web/dist"

targets=("linux/arm64" "linux/amd64" "darwin/arm64")
if [ "$#" -gt 0 ]; then
  targets=("$@")
fi

# A release says so with NENAPU_VERSION; other builds are named after their
# commit.
version="${NENAPU_VERSION:-$(git -C "$root" describe --tags --always --dirty)}"
version="${version#v}"
echo "this is Nenapu $version"

# Start from an empty web folder so a stale build is never bundled.
find "$web_dist" -mindepth 1 ! -name .gitkeep -delete

if [ "${SKIP_WEB:-0}" = "1" ]; then
  echo "SKIP_WEB=1: building without the web gallery"
elif ! command -v flutter >/dev/null 2>&1; then
  echo "flutter not found: building without the web gallery"
else
  echo "building the web gallery"
  (
    cd "$root/app"
    flutter pub get
    # --no-web-resources-cdn bundles the rendering engine, so the
    # gallery works on a home network with no internet access.
    flutter build web --release --no-web-resources-cdn \
      --dart-define="NENAPU_VERSION=$version"
  )
  cp -R "$root/app/build/web/." "$web_dist/"
fi

mkdir -p "$out"
cd "$root/server"

for target in "${targets[@]}"; do
  os="${target%/*}"
  arch="${target#*/}"
  bin="$out/nenapu-$os-$arch"
  echo "building $bin"
  CGO_ENABLED=0 GOOS="$os" GOARCH="$arch" go build -trimpath \
    -ldflags "-s -w -X nenapu/server/internal/version.Version=$version" -o "$bin" .
done
