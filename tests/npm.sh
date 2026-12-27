#!/usr/bin/env bash
# Offline lifecycle: no registry requests, no real systemd or account settings.
set -eo pipefail
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export HOME="$tmp" NVM_DIR="$tmp/.nvm" npm_config_offline=true npm_config_ignore_scripts=true
export npm_config_prefix="$NVM_DIR/versions/node/v24.0.0"
mkdir -p "$tmp/tools"
ln -s "$(command -v npm)" "$tmp/tools/npm"
ln -s "$(command -v node)" "$tmp/tools/node"
export PATH="$HOME/.local/bin:$npm_config_prefix/bin:$tmp/tools:/usr/bin:/bin"
source ./ubuntu-setup.sh
work="$tmp/work"
mkdir -p "$work" "$HOME/.9router" "${router_unit%/*}"
echo untouched >"$HOME/.9router/settings"
fixture() {
  local root=$1 name=$2 v=$3 dest="$1/lib/node_modules/$2"
  mkdir -p "$root/bin" "$dest"
  printf '{"name":"%s","version":"%s","bin":{"%s":"cli.js"}}\n' "$name" "$v" "$name" >"$dest/package.json"
  printf '#!/bin/bash\necho "%s"\n' "$v" >"$dest/cli.js"
  chmod +x "$dest/cli.js"
  ln -sf "../lib/node_modules/$name/cli.js" "$root/bin/$name"
}
expect() {
  local rc=0
  "$2" || rc=$?
  [[ $rc == "$1" ]] || { echo "$2 expected $1 got $rc"; exit 1; }
}
npm() {
  if [[ $1 == install ]]; then
    [[ $2 == -g && $3 == *@latest && $* != *--prefix* ]] || exit 2
    fixture "$npm_config_prefix" "${3%@latest}" 2.0.0
  else command npm "$@"; fi
}
loginctl() { echo yes; }
systemctl() { echo "$*" >>"$HOME/service.log"; }
expect 1 check_pnpm
install_pnpm
expect 0 check_pnpm
fixture "$HOME/.local" pnpm 1.0.0
expect 5 check_pnpm
install_pnpm
[[ ! -e $HOME/.local/bin/pnpm && $(pnpm -v) == 2.0.0 ]]
fixture "$HOME/.local" 9router 1.0.0
router_legacy >"$router_unit"
expect 4 check_9router
( router_start() { return 1; }; if install_9router; then exit 1; fi )
router_old_owned
[[ -x $HOME/.local/bin/9router ]]
expect 5 check_9router
( router_start() { return 0; }; install_9router )
router_owned
expect 0 check_9router
[[ ! -e $HOME/.local/bin/9router && $(cat "$HOME/.9router/settings") == untouched ]]
fixture "$npm_config_prefix" 9router 3.0.0
expect 0 check_9router
[[ $(9router) == 3.0.0 ]]
echo '# custom' >>"$router_unit"
expect 3 check_9router
echo 'npm install, migration, rollback, duplicates, upgrade and protected service OK'
