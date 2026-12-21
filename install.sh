#!/usr/bin/env bash
# Ubuntu Setup release launcher. Keep stdin attached to the terminal for the TUI.
set -euo pipefail
base=https://github.com/milyarderpro/apps-setup/releases/latest/download
for tool in curl sha256sum mktemp; do
  command -v "$tool" >/dev/null || { echo "Missing command: $tool" >&2; exit 1; }
done
tmp=$(mktemp -d "${TMPDIR:-/tmp}/ubuntu-release.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
trap 'exit 130' HUP INT TERM
download() {
  curl -q -fsSL --retry 2 --connect-timeout 15 --max-time 120 --proto '=https' --proto-redir '=https' -o "$tmp/$1" "$base/$1"
}
# Bootstrap only when the first public release is not available yet.
status=$(curl -q -sSL --retry 2 --connect-timeout 15 --max-time 90 --proto '=https' --proto-redir '=https' -w '%{http_code}' -o "$tmp/ubuntu-setup.sh.sha256" "$base/ubuntu-setup.sh.sha256")
case $status in
  200) read -r hash name < "$tmp/ubuntu-setup.sh.sha256" ;;
  404)
    base=https://raw.githubusercontent.com/milyarderpro/apps-setup/e888e811ff1320957446366cbd5239a38e74363e
    name=ubuntu-setup.sh
    hash=83847130bef183dddd750d6cc82a86ddea7b6379ca7079fd3c3f8d62edefdca4
    ;;
  *) echo "Release lookup failed (HTTP $status)." >&2; exit 1 ;;
esac
download ubuntu-setup.sh
if [[ ! $hash =~ ^[[:xdigit:]]{64}$ || $name != ubuntu-setup.sh ]] ||
   ! (cd "$tmp" && printf '%s  ubuntu-setup.sh\n' "$hash" | sha256sum --check --status -); then
  echo 'Release checksum mismatch. Installation stopped.' >&2
  exit 1
fi
bash -n "$tmp/ubuntu-setup.sh"
bash "$tmp/ubuntu-setup.sh" "$@"
