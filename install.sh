#!/usr/bin/env bash
# Keep stdin attached to the terminal. Never fall back to an older UI.
set -euo pipefail
base=https://github.com/milyarderpro/apps-setup/releases/latest/download
tmp=$(mktemp -d "${TMPDIR:-/tmp}/ubuntu-release.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
trap 'exit 130' HUP INT TERM
for name in ubuntu-setup.sh.sha256 ubuntu-setup.sh; do
  curl -q -fsSL --retry 2 --connect-timeout 15 --max-time 120 --proto '=https' --proto-redir '=https' -o "$tmp/$name" "$base/$name"
done
read -r hash file < "$tmp/ubuntu-setup.sh.sha256"
if [[ ! $hash =~ ^[[:xdigit:]]{64}$ || $file != ubuntu-setup.sh ]] ||
   ! (cd "$tmp" && printf '%s  ubuntu-setup.sh\n' "$hash" | sha256sum --check --status -); then
  echo 'Release checksum mismatch. Installation stopped.' >&2
  exit 1
fi
bash -n "$tmp/ubuntu-setup.sh"
bash "$tmp/ubuntu-setup.sh" "$@"
