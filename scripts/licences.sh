#!/usr/bin/env bash
# Prints the licences of everything that is compiled into the server. Those
# of the web gallery and the app are in the app: Settings > Licences.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../server"

echo "Nenapu is free software under the GNU Affero General Public License v3.0."
echo "The server also contains the following, each under its own licence."

{
  for os in linux darwin; do
    GOOS="$os" CGO_ENABLED=0 go list -deps -f '{{with .Module}}{{if not .Main}}{{.Path}} {{.Version}}|{{.Dir}}{{end}}{{end}}' .
  done
  echo "Go $(go env GOVERSION)|$(go env GOROOT)"
} | sort -u | while IFS='|' read -r name dir; do
  [ -n "$name" ] || continue
  files="$(find "$dir" -maxdepth 1 -type f \( -iname 'LICEN[CS]E*' -o -iname 'COPYING*' -o -iname 'NOTICE*' \) | sort)"
  if [ -z "$files" ]; then
    echo "no licence found for $name" >&2
    exit 1
  fi
  printf '\n\n================================================================\n%s\n' "$name"
  while read -r file; do
    printf '\n'
    cat "$file"
  done <<<"$files"
done
