#!/usr/bin/env bash
# Ubuntu Setup 5.8.1 • Ubuntu 24.04 amd64 • Bash 5+
# Run as the account being configured. No sudo in front of this script.
set -o pipefail
usage() {
cat <<'USAGE'
Ubuntu Setup 5.8.1
  bash ubuntu-setup.sh [--remote user@host] [--check] [options]
  --check             Print the inventory without Gum, sudo or installation
  --no-docker         Exclude Docker
  --no-docker-group   Do not add the account to the privileged docker group
  --no-zsh            Exclude the Zsh bundle
  --zsh-only          Show only the Zsh bundle
  --fonts             MesloLGS NF only (run locally for the SSH client)
  --updater-only      Maintain zsh-update in an existing managed setup
  --fix-path          Include a separate shell PATH repair if needed
  --all, --menu       Open the checklist with no items selected
  --help              Show this help
Tab switches Install / Uninstall. Both start empty. Space toggles. D clears.
A selects all eligible installs only. Confirm removal with Y. N, Enter or Esc goes back.
Esc cancels. No selection removes existing software. Ubuntu 24.04 amd64 only.
USAGE
}
die() { printf 'Error: %s\n' "$*" >&2; exit 1; }
has() { command -v "$1" >/dev/null 2>&1; }
scope=normal grant=1 allow_zsh=1 docker=1 fix_path=0 check=0 switched=0
target='' worker='' mask='' me=$(id -un)
original_path=$PATH
export LC_CTYPE=C.UTF-8
export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
gd="${XDG_CONFIG_HOME:-$HOME/.config}/ghostty"
declare -a titles groups detectors installers bundles opts done_list
declare -A index
category() { section=$1; }
declare -a ids
register() {
  [[ $1 =~ ^[a-z0-9][a-z0-9+._-]*$ && ! ${index[$1]+yes} ]] || die "Duplicate or invalid application ID: $1"
  ids+=("$1")
  index[$1]=${#titles[@]}
  groups+=("$section"); titles+=("$2"); detectors+=("$3"); installers+=("$4"); bundles+=("$5")
}
add_app() { local name=$1; shift; register "$1" "$name" check_apt install_apt "$*"; }
add_custom() { register "$1" "$2" "$3" "$4" "${5:-}"; }

# ── Edit this catalog. APT: add_app "Display name" package [package ...]
# Custom: add_custom id "Label" check_function install_function ["apt dependencies"]
# Checks receive an index. Return 0 complete, 1 missing, 2 partial, 3 protected.
# Installers receive the same index, return zero on success and are checked again.
catalog() {
  if [[ $scope != normal ]]; then
    category 'Shell & Appearance'
    case $scope in
      --fonts) add_custom zsh 'MesloLGS NF' check_zsh install_zsh 'fontconfig curl ca-certificates' ;;
      --updater-only) add_custom zsh 'Zsh updater' check_zsh install_zsh ;;
      *) zsh_entry ;;
    esac
    return
  fi
  category 'System Essentials'
  add_app 'Git' git
  add_app 'Curl' curl
  add_app 'Wget' wget
  add_app 'Build Essential' build-essential
  add_app 'CA Certificates' ca-certificates
  add_app 'GnuPG' gnupg
  add_app 'Software Properties' software-properties-common

  category 'Terminal Utilities'
  add_app 'Nano' nano
  add_app 'Tmux' tmux
  add_app 'Htop' htop
  add_app 'Btop' btop
  add_app 'Tree' tree
  add_app 'jq' jq
  add_app 'Ripgrep' ripgrep
  add_app 'Fzf' fzf

  category 'Shell & Appearance'
  if ((allow_zsh)); then zsh_entry; fi
  add_custom ghostty 'Ghostty' check_ghost install_ghost

  category 'Development Tools'
  add_app 'GitHub CLI' gh
  add_app 'Python + pip + venv + dev' python3 python3-pip python3-venv python3-dev
  add_custom uv 'uv' check_uv install_uv 'curl ca-certificates'
  add_custom node 'NVM + Node.js LTS + npm' check_node install_runtime 'curl ca-certificates'
  add_custom pnpm 'pnpm' check_pnpm install_pnpm

  category 'Containers & AI'
  if ((docker)); then add_custom docker 'Docker Engine + Compose + Buildx' check_docker install_docker 'curl ca-certificates'; fi
  add_custom hermes 'Hermes Agent CLI' check_hermes hermes_install 'git curl ca-certificates'
  add_custom opencode 'OpenCode CLI' check_opencode install_opencode 'curl ca-certificates tar gzip'
  add_custom claude 'Claude Code CLI' check_claude install_claude 'curl ca-certificates'
  add_custom codex 'Codex CLI' check_codex install_codex 'curl ca-certificates tar gzip'
  add_custom chatgpt 'ChatGPT Desktop + Codex' check_chatgpt install_chatgpt 'curl ca-certificates'
  add_custom 9router '9Router + boot service' check_9router install_9router
  add_custom headroom 'Headroom AI + boot service' check_headroom install_headroom 'curl ca-certificates'

  category 'Web Browsers'
  add_custom chrome 'Google Chrome' check_chrome install_chrome 'curl ca-certificates'
  add_custom one '1Browser' check_one install_one 'curl ca-certificates'
  add_custom roxy 'RoxyBrowser' check_roxy install_roxy 'curl ca-certificates'

  category 'Desktop Utilities'
  add_app 'Flameshot' flameshot
  add_app 'Mousepad' mousepad
  add_app 'Clipman' xfce4-clipman
  add_app 'File Roller + Archive Tools' file-roller zip unzip 7zip unrar thunar-archive-plugin
  if ((fix_path)); then add_custom path 'Repair login shell PATH' check_paths install_paths; fi
}
zsh_entry() { add_custom zsh 'Zsh + Oh My Zsh + Powerlevel10k' check_zsh install_zsh 'git curl ca-certificates fontconfig python3 fzf zsh'; }

# ── Target helpers
pkg() { [[ $(dpkg-query -W -f='${db:Status-Status}' "$1" 2>/dev/null) == installed ]]; }
check_apt() {
  local -a ps
  local x seen=0
  read -ra ps <<< "${bundles[$1]}"
  for x in "${ps[@]}"; do if pkg "$x"; then ((seen+=1)); fi; done
  ((seen==${#ps[@]})) && return 0
  ((seen)) && return 2
  return 1
}
install_apt() { :; } # Missing APT components are installed by run_item.
fetch() { curl -q -fLsS --retry 2 --connect-timeout 20 --proto '=https' --proto-redir '=https' -o "$2" "$1"; }
source_file=/etc/apt/sources.list.d/onebrowser-browser.sources
bad_source() {
  local f=$source_file
  [[ -f $f && ! -L $f ]] && grep -Eq '^URIs:[[:space:]]+https://dl\.google\.com/linux/chrome-stable/deb/?[[:space:]]*$' "$f" &&
    grep -Eq '^Signed-By:[[:space:]]+/usr/share/keyrings/onebrowser-browser\.gpg[[:space:]]*$' "$f" &&
    [[ $(grep -c '^URIs:' "$f") == 1 ]]
}
fix_source() {
  if bad_source; then
    echo 'Disabling invalid 1Browser source pointing to Google'
    sudo mv --backup=numbered "$source_file" "$source_file.disabled"
  fi
}
refreshed=0
apt_install() {
  fix_source || return 1
  if ((!refreshed)); then
    sudo apt-get -o APT::Update::Error-Mode=any -o Acquire::Retries=2 update || return 1
    refreshed=1
  fi
  sudo env DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=90 -o Acquire::Retries=2 install -y --no-remove "$@"
}
ensure_apt() {
  local x missing=()
  for x in "$@"; do pkg "$x" || missing+=("$x"); done
  if ((${#missing[@]})); then apt_install "${missing[@]}"; fi
}
check_uv() { has uv; }
# Only migrate launchers belonging to a verified npm package. A user may
# intentionally have ~/.local as their normal global prefix.
npm_match() {
  local root=$1 name=$2
  [[ -L $root/bin/$name && -x $root/bin/$name ]] || return 1
  /usr/bin/python3 -I - "$root" "$name" <<'MATCH'
import json,sys
from pathlib import Path
root,name=Path(sys.argv[1]),sys.argv[2]
pkg=root/'lib/node_modules'/name
link=root/'bin'/name
try:
    meta=json.loads((pkg/'package.json').read_text())
    entry=meta['bin']
    if isinstance(entry,dict): entry=entry[name]
    target=(pkg/entry).resolve()
    ok=(pkg.resolve()==pkg and link.parent.resolve()==link.parent and
        meta['name']==name and pkg in target.parents and link.resolve()==target)
except (ValueError,KeyError,TypeError,OSError,RuntimeError):
    ok=False
sys.exit(0 if ok else 1)
MATCH
}
npm_layout() {
  local name=$1 old="$HOME/.local" other link
  global_root='' legacy=0 current=0
  if has npm && has node; then
    global_root=$(npm prefix -g 2>/dev/null) || global_root=''
    [[ $global_root == /* && $global_root != *$'\n'* ]] || global_root=''
  fi
  if [[ -n $global_root ]]; then
    link="$global_root/bin/$name"
    if npm_match "$global_root" "$name"; then current=1
    elif [[ -e $link || -L $link || -e $global_root/lib/node_modules/$name ]]; then return 3; fi
  fi
  if [[ $global_root != "$old" ]]; then
    if npm_match "$old" "$name"; then legacy=1
    elif [[ -e $old/bin/$name || -L $old/bin/$name || -e $old/lib/node_modules/$name ]]; then return 3; fi
  fi
  other=$(type -P "$name" || :)
  if [[ -n $other && $other != "$old/bin/$name" && $other != "$global_root/bin/$name" ]]; then return 3; fi
  if ((legacy && current)); then return 5; fi
  if ((legacy)); then return 4; fi
  if ((current)); then return 0; fi
  return 1
}
check_pnpm() { npm_layout pnpm; }
prepare_global() {
  local name=$1 state=0
  npm_layout "$name" || state=$?
  ((state!=3)) || return 1
  if [[ -z $global_root ]]; then echo 'Node.js and npm required.'; return 1; fi
  if ((!current)); then
    if [[ $global_root != "$HOME/"* && ! -w $global_root ]]; then
      echo 'Global npm prefix not writable. Select NVM + Node.js LTS + npm.'; return 1
    fi
    npm install -g "$name@latest" --prefer-online --engine-strict --no-audit --no-fund || return 1
  fi
  npm_match "$global_root" "$name" || return 1
  export PATH="$global_root/bin:$PATH"
  hash -r
}
finish_global() {
  local name=$1
  if ((legacy)); then
    [[ $global_root != "$HOME/.local" ]] && npm_match "$global_root" "$name" &&
      npm_match "$HOME/.local" "$name" || return 1
    npm uninstall --global --ignore-scripts --prefix "$HOME/.local" "$name" || return 1
    hash -r
  fi
  npm_match "$global_root" "$name"
}
install_pnpm() {
  prepare_global pnpm && "$global_root/bin/pnpm" --version && finish_global pnpm
}

check_hermes() { has hermes; }
# Use the official standalone installers under the target user. Never start login.
router_unit="$HOME/.config/systemd/user/apps-setup-9router.service"
router_legacy() {
  cat <<'UNIT'
# Managed by Apps Setup: 9Router
[Unit]
Description=9Router local dashboard
StartLimitIntervalSec=0

[Service]
Type=exec
WorkingDirectory=%h
Environment=HOME=%h NVM_DIR=%h/.nvm XDG_CONFIG_HOME=%h/.config
Environment=PATH=%h/.local/bin:/usr/local/bin:/usr/bin:/bin
UnsetEnvironment=DISPLAY WAYLAND_DISPLAY
ExecStartPre=/usr/bin/python3 -c "import socket; s=socket.socket(); s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1); s.bind(('127.0.0.1',20128))"
ExecStart=/bin/bash -c 'if [[ -s "%h/.nvm/nvm.sh" ]]; then source "%h/.nvm/nvm.sh" --no-use && nvm use --silent default || nvm use --silent node || command -v node || exit 1; fi; exec "%h/.local/bin/9router" --tray --skip-update --no-browser --host 127.0.0.1 --port 20128'
Restart=always
RestartSec=10
TimeoutStopSec=20

[Install]
WantedBy=default.target
UNIT
}
router_service() {
  local line
  while IFS= read -r line; do
    if [[ $line == ExecStart=* ]]; then
      cat <<'LAUNCH'
ExecStart=:/bin/bash -c 'if [[ -s "$NVM_DIR/nvm.sh" ]]; then source "$NVM_DIR/nvm.sh" --no-use && nvm use --silent default || nvm use --silent node || command -v node || exit 1; fi; root=$(npm prefix -g) || exit 1; app="$root/bin/9router"; if [[ ! -x "$app" ]]; then shopt -s nullglob; copies=("$NVM_DIR"/versions/node/v*/bin/9router); [[ ${#copies[@]} == 1 ]] || exit 1; app=${copies[0]}; export PATH="${app%%/*}:$PATH"; fi; exec "$app" --tray --skip-update --no-browser --host 127.0.0.1 --port 20128'
LAUNCH
    else
      printf '%s\n' "$line"
    fi
  done < <(router_legacy)
}
router_linger() { [[ $(loginctl show-user "$me" -p Linger --value 2>/dev/null) == yes ]]; }
router_owned() {
  [[ ! -L $router_unit && -f $router_unit ]] && router_service | cmp -s - "$router_unit"
}
router_old_owned() {
  [[ ! -L $router_unit && -f $router_unit ]] && router_legacy | cmp -s - "$router_unit"
}
check_9router() {
  local state=0
  if [[ -e $router_unit || -L $router_unit ]]; then router_owned || router_old_owned || return 3; fi
  npm_layout 9router || state=$?
  ((state==0)) || return "$state"
  router_owned && router_linger &&
    systemctl --user is-enabled --quiet apps-setup-9router.service &&
    systemctl --user is-active --quiet apps-setup-9router.service && return 0
  return 2
}
router_start() {
  local attempt
  router_linger || sudo loginctl enable-linger "$me" || return 1
  systemctl --user daemon-reload &&
    systemctl --user enable apps-setup-9router.service &&
    systemctl --user restart apps-setup-9router.service || return 1
  for attempt in {1..60}; do
    if systemctl --user is-active --quiet apps-setup-9router.service &&
       /usr/bin/python3 -c 'import socket; socket.create_connection(("127.0.0.1",20128),1).close()' 2>/dev/null; then
      return 0
    fi
    sleep 1
  done
  echo '9Router is not ready. Check journalctl --user -u apps-setup-9router.service'
  return 1
}
install_9router() {
  local had=0 active=0 enabled=0 unit=apps-setup-9router.service tmp
  prepare_global 9router || return 1
  mkdir -p "${router_unit%/*}" || return 1
  if [[ -e $router_unit || -L $router_unit ]]; then
    router_owned || router_old_owned || return 1
    had=1
    cp "$router_unit" "$work/previous.unit" || return 1
    systemctl --user is-active --quiet "$unit" && active=1
    systemctl --user is-enabled --quiet "$unit" && enabled=1
  fi
  tmp=$(mktemp "$router_unit.XXXXXXXX") || return 1
  router_service >"$tmp" && mv -T "$tmp" "$router_unit" || return 1
  if router_start; then
    finish_global 9router
    return $?
  fi
  echo 'Restoring previous service settings. Old package retained.'
  systemctl --user stop "$unit" || :
  ((enabled)) || systemctl --user disable "$unit" || :
  if ((had)); then cp "$work/previous.unit" "$router_unit"; else rm -f "$router_unit"; fi
  systemctl --user daemon-reload
  if ((active)); then systemctl --user start "$unit"; fi
  return 1
}
headroom_unit="$HOME/.config/systemd/user/apps-setup-headroom.service"
headroom_service() {
  cat <<'UNIT'
[Unit]
Description=Headroom AI local proxy

[Service]
WorkingDirectory=%h
Environment=HEADROOM_BEACON=off
ExecStartPre=/usr/bin/python3 -I -c "import socket; s=socket.socket(); s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1); s.bind(('127.0.0.1',8787))"
ExecStart=%h/.local/bin/headroom proxy --host 127.0.0.1 --port 8787
Restart=on-failure
RestartSec=10

[Install]
WantedBy=default.target
UNIT
}
headroom_healthy() {
  /usr/bin/python3 -I - <<'PY'
import http.client,json
c=http.client.HTTPConnection('127.0.0.1',8787,timeout=1)
try:
    c.request('GET','/livez')
    r=c.getresponse()
    d=json.loads(r.read(16384))
    exit_ok=r.status==200 and isinstance(d,dict) and d.get('service')=='headroom-proxy' and d.get('alive') is True
except (OSError,http.client.HTTPException,ValueError):
    exit_ok=False
raise SystemExit(not exit_ok)
PY
}
headroom_free() {
  /usr/bin/python3 -I -c "import socket; s=socket.socket(); s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1); s.bind(('127.0.0.1',8787))" 2>/dev/null
}
check_headroom() {
  local layout unit=apps-setup-headroom.service
  layout=$(manage headroom 0) || return 3
  [[ $layout != protected ]] || return 3
  if [[ -f $headroom_unit ]] && systemctl --user is-active --quiet "$unit"; then
    [[ $layout == ready ]] && router_linger && systemctl --user is-enabled --quiet "$unit" && headroom_healthy && return 0
    return 2
  fi
  headroom_free || return 3
  [[ $layout == absent && ! -f $headroom_unit ]] && return 1
  return 2
}
install_headroom() {
  local layout unit=apps-setup-headroom.service new=0 i
  layout=$(manage headroom 0) || return 1
  [[ $layout != protected ]] || return 1
  if ! headroom_free && ! { [[ -f $headroom_unit ]] && systemctl --user is-active --quiet "$unit"; }; then
    echo 'Stop the manual proxy or free port 8787 first.'; return 1
  fi
  has uv || install_uv || return 1
  if [[ $layout != ready ]]; then
    local extras=proxy,code opts=() module missing
    [[ ${layout%%:*} == *-ml ]] && extras+=,ml
    # Only refresh modules missing from an otherwise complete uv receipt.
    if [[ $layout == broken* ]]; then
      missing=${layout#*:}
      for module in pip tree-sitter tree-sitter-language-pack; do
        if [[ ,$missing, == *",$module,"* ]]; then opts+=(--reinstall-package "$module"); fi
      done
    fi
    uv tool install --python 3.13 --with pip "${opts[@]}" "headroom-ai[$extras]" || return 1
  fi
  [[ $(manage headroom 0) == ready ]] || return 1
  router_linger || sudo loginctl enable-linger "$me" || return 1
  if [[ ! -f $headroom_unit ]]; then
    mkdir -p "${headroom_unit%/*}" && (set -C; headroom_service >"$headroom_unit") || return 1
    new=1
  fi
  if systemctl --user daemon-reload && systemctl --user enable "$unit" && systemctl --user restart "$unit"; then
    for i in {1..90}; do
      if systemctl --user is-active --quiet "$unit" && headroom_healthy; then return 0; fi
      sleep 1
    done
  fi
  if ((new)) && headroom_service | cmp -s - "$headroom_unit"; then
    systemctl --user disable --now "$unit" && rm -- "$headroom_unit" && systemctl --user daemon-reload
  fi
  echo "Headroom failed to start. Check journalctl --user -u $unit"
  return 1
}

codex_sandbox() {
  timeout 8 bwrap --unshare-user --ro-bind / / -- /usr/bin/true >/dev/null 2>&1
}
ensure_codex_sandbox() {
  local name=bwrap-userns-restrict src=/usr/share/apparmor/extra-profiles dst=/etc/apparmor.d
  codex_sandbox && return 0
  ensure_apt bubblewrap || return 1
  codex_sandbox && return 0
  if [[ $(type -P bwrap) != /usr/bin/bwrap || $(cat /proc/sys/kernel/apparmor_restrict_unprivileged_userns 2>/dev/null) != 1 ]]; then
    echo 'Bubblewrap probe failed. Check kernel and container restrictions.'; return 1
  fi
  ensure_apt apparmor-profiles apparmor-utils || return 1
  if [[ ! -f $src/$name || -L $dst/$name || -e $dst/disable/$name || -L $dst/disable/$name ||
        -e $dst/bwrap || -L $dst/bwrap || -e $dst/usr.bin.bwrap || -L $dst/usr.bin.bwrap ]]; then
    echo 'Missing distribution profile or custom Bubblewrap policy. Review AppArmor.'; return 1
  fi
  if [[ ! -e $dst/$name ]]; then sudo cp -nT "$src/$name" "$dst/$name" || return 1; fi
  [[ -f $dst/$name && ! -L $dst/$name ]] && cmp -s "$src/$name" "$dst/$name" &&
    sudo /usr/sbin/apparmor_parser -r "$dst/$name" && codex_sandbox
}

check_codex() {
  local f
  if type -P codex >/dev/null; then codex_sandbox && return 0; return 2; fi
  # Do not install another provider over an inactive NVM copy or custom launcher.
  for f in "$HOME/.local/bin/codex" "$NVM_DIR"/versions/node/v*/bin/codex; do
    if [[ -e $f || -L $f ]]; then return 3; fi
  done
  if [[ ${CODEX_HOME:-$HOME/.codex} != "$HOME/.codex" ||
        ${CODEX_INSTALL_DIR:-$HOME/.local/bin} != "$HOME/.local/bin" ||
        -L $HOME/.codex || -L $HOME/.codex/packages || -L $HOME/.codex/packages/standalone ]]; then return 3; fi
  return 1
}
install_codex() {
  ensure_codex_sandbox || return 1
  type -P codex >/dev/null && return 0
  local exe="$HOME/.local/bin/codex" script="$work/codex.sh"
  fetch https://chatgpt.com/codex/install.sh "$script" &&
    sh -n "$script" &&
    CODEX_NON_INTERACTIVE=1 sh "$script" &&
    [[ -x $exe ]] && timeout 45 "$exe" --version
}
check_chatgpt() {
  if pkg chatgpt; then
    [[ -x /usr/bin/chatgpt && -f /usr/share/applications/chatgpt.desktop ]] && return 0
    return 3
  fi
  if type -P chatgpt >/dev/null || [[ -L /usr/bin/chatgpt ]]; then return 3; fi
  return 1
}
install_chatgpt() {
  local deb="$work/chatgpt.deb"
  fetch https://persistent.oaistatic.com/codex-app-prod/linux/deb/latest/chatgpt_amd64.deb "$deb" || return 1
  if [[ $(dpkg-deb -f "$deb" Package) != chatgpt || $(dpkg-deb -f "$deb" Architecture) != amd64 ]]; then
    echo 'Expected the ChatGPT amd64 package.'; return 1
  fi
  chmod 644 "$deb" && apt_install "$deb" && check_chatgpt
}
check_opencode() {
  type -P opencode >/dev/null && return 0
  if [[ -e $HOME/.local/bin/opencode || -L $HOME/.local/bin/opencode ]]; then return 3; fi
  if [[ -e $HOME/.opencode/bin/opencode || -L $HOME/.opencode/bin/opencode ]]; then return 3; fi
  return 1
}
check_claude() {
  type -P claude >/dev/null && return 0
  if [[ -e $HOME/.local/bin/claude || -L $HOME/.local/bin/claude ]]; then return 3; fi
  return 1
}
install_opencode() {
  local exe="$HOME/.opencode/bin/opencode" link="$HOME/.local/bin/opencode"
  fetch https://opencode.ai/v2/install "$work/opencode.sh" &&
    bash -n "$work/opencode.sh" &&
    bash "$work/opencode.sh" --no-modify-path || return 1
  [[ -f $exe && -x $exe ]] || return 1
  timeout 45 "$exe" --version || return 1
  mkdir -p "$HOME/.local/bin" || return 1
  if [[ ! -e $link && ! -L $link ]]; then ln -sT "$exe" "$link" || return 1; fi
  [[ $link -ef $exe ]]
}
install_claude() {
  local exe="$HOME/.local/bin/claude"
  fetch https://claude.ai/install.sh "$work/claude.sh" &&
    bash -n "$work/claude.sh" &&
    bash "$work/claude.sh" &&
    [[ -f $exe && -x $exe ]] &&
    timeout 45 "$exe" --version
}
check_roxy() { pkg roxybrowser || pkg roxy-browser || has roxybrowser; }
install_roxy() { browser_install https://dl.roxybrowser.com/app-download/Linux-64-latest roxy; }
check_chrome() { pkg google-chrome-stable || has google-chrome; }
check_one() {
  local p
  for p in onebrowser-browser onebrowser 1browser 1browser-browser onebrowser-browser-stable 1browser-stable; do
    if pkg "$p" || has "$p"; then bad_source && return 2; return 0; fi
  done
  return 1
}
install_chrome() { browser_install https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb chrome; }
install_one() {
  fix_source || return 1
  check_one && return 0
  local rc=0
  browser_install https://releases-lin.1browser.com/1browser.deb one || rc=$?
  fix_source || return 1
  return "$rc"
}
check_ghost() {
  local f
  has ghostty || return 1
  [[ -e $gd/config || -e $gd/config.ghostty ]] || return 2
  for f in /var/lib/snapd/desktop/applications/*ghostty*.desktop; do
    if [[ -f $f && ! -e $HOME/.local/share/applications/${f##*/} && :${XDG_DATA_DIRS:-}: != *:/var/lib/snapd/desktop:* ]]; then return 2; fi
  done
  return 0
}
install_ghost() {
  if ! has ghostty; then ensure_apt snapd && ghost_install || return 1; fi
  launcher || return 1
  if [[ ! -e $gd/config && ! -e $gd/config.ghostty ]]; then ghost_config; fi
}
check_zsh() {
  local result rc
  result=$(check=1 zsh_module 2>&1); rc=$?
  if ((rc)); then
    if [[ $scope == --updater-only || -L $HOME/.zshrc || $rc == 2 || $result == *'Original preserved'* || $result == *'Unexpected origin'* || $result == *'Not a Git repository'* ]]; then return 3; fi
    return 2
  fi
  if [[ $result == *'[ZSH] 0' ]] && check_apt "$1"; then return 0; fi
  if [[ $scope != --fonts && ( -s $HOME/.zshrc || -d $HOME/.oh-my-zsh ) ]]; then return 2; fi
  return 1
}
install_zsh() {
  if [[ $scope != --fonts && $scope != --updater-only && $(getent passwd "$me" | cut -d: -f7) != */zsh ]]; then switched=1; fi
  check=0 zsh_module || return 1
  if ((switched)); then install_paths || return 1; fi
  return 0
}
check_node() {
  if [[ -s $NVM_DIR/nvm.sh ]] && has node && has npm; then return 0; fi
  if has node || [[ -s $NVM_DIR/nvm.sh ]]; then return 2; fi
  return 1
}
install_runtime() {
  [[ -s $NVM_DIR/nvm.sh ]] || nvm_install || return 1
  load_nvm || return 1
  if ! has node || ! has npm; then nvm install --lts || return 1; fi
  shell_paths 0 1
}
check_paths() {
  local out n=0 b=0
  [[ -s $NVM_DIR/nvm.sh ]] && n=1
  [[ -d $HOME/.local/bin ]] && b=1
  out=$(check=1 shell_paths "$b" "$n")
  [[ -z $out ]]
}
install_paths() {
  local n=0 b=0
  [[ -s $NVM_DIR/nvm.sh ]] && n=1
  [[ -d $HOME/.local/bin ]] && b=1
  shell_paths "$b" "$n"
}
engine_pkgs=(docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin docker-ce-rootless-extras)
in_docker() { id -nG "$me" | tr ' ' '\n' | grep -Fxq docker; }
check_docker() {
  local p
  if ! pkg docker-ce; then
    if pkg docker.io || pkg podman-docker || { has docker && ! pkg docker-ce-cli; }; then
      if docker compose version >/dev/null 2>&1 && docker buildx version >/dev/null 2>&1; then return 0; fi
      return 3
    fi
    for p in docker-compose docker-compose-v2 docker-doc containerd runc; do pkg "$p" && return 3; done
    return 1
  fi
  for p in "${engine_pkgs[@]}"; do pkg "$p" || return 2; done
  systemctl is-enabled --quiet docker && systemctl is-active --quiet docker || return 2
  if ((grant)) && ! in_docker; then return 2; fi
  return 0
}
install_docker() {
  local p missing=()
  for p in "${engine_pkgs[@]}"; do pkg "$p" || missing+=("$p"); done
  if ((${#missing[@]})); then docker_packages "${missing[@]}" || return 1; fi
  sudo systemctl enable --now docker || return 1
  sudo docker -H unix:///var/run/docker.sock version && docker compose version && docker buildx version || return 1
  if ((grant)) && ! in_docker; then sudo usermod -aG docker "$me" || return 1; fi
  return 0
}
browser_install() {
  local url=$1 expected=$2 deb="$work/$2.deb" name
  if [[ $expected == roxy && -n ${ROXYBROWSER_DEB:-} ]]; then
    [[ -f $ROXYBROWSER_DEB ]] && cp -- "$ROXYBROWSER_DEB" "$deb" || return 1
  elif ! fetch "$url" "$deb"; then
    if [[ $expected == roxy ]]; then
      echo 'RoxyBrowser download failed. For a local run, set ROXYBROWSER_DEB to the official .deb from https://roxybrowser.com/download'
    fi
    return 1
  fi
  name=$(dpkg-deb -f "$deb" Package) || return 1
  case "$expected/$name" in
    roxy/roxybrowser|roxy/roxy-browser)
      [[ $(dpkg-deb -f "$deb" Architecture) == amd64 ]] || { echo 'Expected RoxyBrowser amd64'; return 1; } ;;
    chrome/google-chrome-stable|one/onebrowser|one/onebrowser-browser|one/1browser|one/1browser-browser|one/onebrowser-browser-stable|one/1browser-stable) ;;
    *) echo "Unexpected package name: $name"; return 1 ;;
  esac
  if pkg "$name"; then skip "$name"; return 0; fi
  chmod 644 "$deb" && apt_install "$deb" && pkg "$name"
}
ghost_install() {
  sudo systemctl enable --now snapd.socket && sudo snap wait system seed.loaded &&
  sudo snap install ghostty --classic
}
launcher() {
  local d="$HOME/.local/share/applications" f
  mkdir -p "$d" || return 1
  for f in /var/lib/snapd/desktop/applications/*ghostty*.desktop; do
    [[ -f $f ]] || continue
    [[ -e "$d/${f##*/}" ]] || ln -s "$f" "$d/" || return 1
  done
}
ghost_config() {
  mkdir -p "$gd" || return 1
  (set -C; cat > "$gd/config.ghostty" <<'CFG'
theme = Catppuccin Mocha
font-size = 12
window-padding-x = 12
window-padding-y = 10
window-width = 110
window-height = 30
background-opacity = 1
cursor-style = block
cursor-style-blink = false
mouse-hide-while-typing = true
copy-on-select = clipboard
confirm-close-surface = true
CFG
  )
}
nvm_install() {
  mkdir -p "$NVM_DIR" &&
  fetch https://raw.githubusercontent.com/nvm-sh/nvm/v0.42.0/install.sh "$work/nvm.sh" &&
  PROFILE=/dev/null bash "$work/nvm.sh" && [[ -s $NVM_DIR/nvm.sh ]]
}
load_nvm() {
  [[ -s $NVM_DIR/nvm.sh ]] || return 1
  if ((check)); then
    local v path
    # Inspect NVM binaries without running the loader in check mode.
    if [[ -r $NVM_DIR/alias/default ]]; then
      v=$(head -1 "$NVM_DIR/alias/default")
      if [[ $v =~ ^v?[0-9]+([.][0-9]+)*$ ]]; then
        path=$NVM_DIR/versions/node/v${v#v}/bin
        if [[ -x $path/node ]]; then export PATH="$path:$PATH"; return 0; fi
      fi
    fi
    # Match the newest installed version for a major/minor or LTS alias.
    local pattern='v*'
    if [[ ( $v == 'lts/*' || $v =~ ^lts/[[:alnum:]_-]+$ ) && -f $NVM_DIR/alias/$v ]]; then
      v=$(head -1 "$NVM_DIR/alias/$v")
      if [[ $v =~ ^lts/[[:alnum:]_-]+$ && -f $NVM_DIR/alias/$v ]]; then v=$(head -1 "$NVM_DIR/alias/$v"); fi
    fi
    if [[ $v =~ ^v?[0-9]+([.][0-9]+)*$ ]]; then pattern="v${v#v}.*"; fi
    if [[ $v =~ ^v?[0-9]+[.][0-9]+[.][0-9]+$ ]]; then pattern="v${v#v}"; fi
    if [[ $v != system ]]; then
      path=$(find "$NVM_DIR/versions/node" -mindepth 1 -maxdepth 1 -name "$pattern" -type d 2>/dev/null | sort -V | tail -1)
      if [[ -n $path && -x $path/bin/node ]]; then export PATH="$path/bin:$PATH"; fi
    fi
    return 0
  fi
  . "$NVM_DIR/nvm.sh" --no-use || return 1
  nvm use --silent default >/dev/null 2>&1 || has node || nvm use --silent node >/dev/null 2>&1
  return 0
}
install_uv() {
  fetch https://astral.sh/uv/install.sh "$work/uv.sh" &&
  UV_NO_MODIFY_PATH=1 sh "$work/uv.sh" && uv --version
}
# Never source shell profiles to check PATH.
# Only link newly installed tools or explicit PATH repairs.
shell_paths() {
  local want_bin=$1 want_nvm=$2 login rc dir tmp shell
  (( want_bin || want_nvm )) || return 0
  login=$(getent passwd "$me" | cut -d: -f7)
  shell=${login##*/}
  case $shell in
    bash) rc=$HOME/.bashrc ;;
    zsh)
      if ((!allow_zsh && !fix_path)); then echo '[INFO] --no-zsh enabled. Preserved .zshrc.'; return 0; fi
      rc=$HOME/.zshrc ;;
    *) echo "[INFO] Manage $shell manually."; return 0 ;;
  esac
  if [[ -L $rc || ( -e $rc && ! -f $rc ) ]]; then echo "[CHECK] Preserved $rc."; return 0; fi
  if [[ $shell == zsh && -s $rc ]] && ! grep -Eq '^# Ubuntu Zsh setup v[234]$' "$rc" && ((!fix_path)); then
    echo '[INFO] Custom .zshrc preserved. Use --fix-path if needed.' 
    return 0
  fi
  if { (( ! switched )) && [[ :$original_path: == *":$HOME/.local/bin:"* ]]; } || grep -qsE '^[^#]*(PATH=|path=).*\.local/bin' "$rc"; then want_bin=0; fi
  if grep -qsE '^[^#]*nvm\.sh' "$rc" || { (( ! switched )) && [[ $original_path == *"$NVM_DIR/versions/node/"* ]]; }; then want_nvm=0; fi
  (( want_bin || want_nvm )) || return 0
  if ((check)); then echo "[INFO] Review PATH in $rc. SSH and login environments can differ."; return 0; fi
  dir=$(mktemp -d "$HOME/.setup-path.XXXXXXXX") || return 1
  tmp=$dir/new
  if [[ -e $rc ]]; then
    cp -p "$rc" "$dir/original" && cp -p "$rc" "$tmp" || return 1
    echo "Backup of $rc at $dir/original"
  else
    : > "$tmp" || return 1
  fi
  {
    echo
    if ((want_bin)); then
      echo 'case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) export PATH="$HOME/.local/bin:$PATH" ;; esac'
    fi
    if ((want_nvm)); then
      echo 'export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"'
      echo 'if [ -s "$NVM_DIR/nvm.sh" ]; then . "$NVM_DIR/nvm.sh"; fi'
    fi
  } >> "$tmp" || return 1
  "$login" -n "$tmp" && mv -T "$tmp" "$rc" || return 1
  rmdir "$dir" 2>/dev/null || :
  done_list+=("Aktivasi alat di $rc")
  echo "[OK] $rc"
}
# Run the v4 Zsh module in isolation. Check mode does not write files.
zsh_module() {
  bash -s -- "$scope" "$check" <<'ZSH_MODULE_END'
set -Eeuo pipefail
stage=preparation
trap 'rc=$?; echo "FAILED: $stage (line $LINENO, code $rc). See the preceding output." >&2; exit "$rc"' ERR
fail() { echo "FAILED: $*" >&2; exit 1; }
(( EUID != 0 )) || fail 'Use a normal account without sudo.'
mode=$1
check=$2
export GIT_TERMINAL_PROMPT=0 GIT_ASKPASS=/bin/false
export GIT_SSH_COMMAND='ssh -o BatchMode=yes -o StrictHostKeyChecking=yes'
export GIT_HTTP_LOW_SPEED_LIMIT=100 GIT_HTTP_LOW_SPEED_TIME=45
if (( ! check )); then
  tmp=$(mktemp -d "$HOME/.zsh-install.XXXXXXXX")
  trap 'rm -rf -- "$tmp"' EXIT
fi
changed=0
skip() { printf '[SKIP] %s\n' "$*"; }
added() { changed=$((changed+1)); printf '[DONE] %s\n' "$*"; }
need_step() { echo "[MISSING] $*"; changed=$((changed+1)); }
if [[ $mode != --fonts ]]; then
  user=$(id -un)
  previous=$(getent passwd "$user" | cut -d: -f7)
  [[ -n $previous ]] || fail 'Cannot detect login shell.'
  [[ ! -L ~/.zshrc && ( ! -e ~/.zshrc || -f ~/.zshrc ) ]] || fail 'Review .zshrc. Original preserved.'
  legacy=0
  if [[ -s ~/.zshrc ]] && ! grep -Eq '^# Ubuntu Zsh setup v[234]$' ~/.zshrc; then
    # Only accept the exact legacy v2 profile fragment.
    stripped=$(sed '/^[[:space:]]*$/d' ~/.zshrc)
    known=$(cat <<'LEGACY'
# setup-vps: PATH pengguna
export PATH="$HOME/.local/bin:$PATH"
export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
if [ -s "$NVM_DIR/nvm.sh" ]; then . "$NVM_DIR/nvm.sh"; fi
LEGACY
)
    if [[ $mode != --updater-only && ( $stripped == "$known" || $stripped == "$(head -2 <<< "$known")" ) ]]; then
      legacy=1
    else
      echo '[CHECK] Custom .zshrc preserved. Skipped Zsh.'
      exit 2
    fi
  fi
fi
if [[ $mode != --updater-only ]]; then
stage='font MesloLGS NF'
newfonts=0
if ((!check)); then command -v fc-query >/dev/null && command -v fc-cache >/dev/null || fail 'Install fontconfig first.'; fi
fonts="$HOME/.local/share/fonts/MesloLGS"
if ((!check)); then mkdir -p "$fonts"; fi
for style in Regular Bold Italic 'Bold Italic'; do
  file="MesloLGS NF $style.ttf"
  if fc-query --format '%{family}' "$fonts/$file" 2>/dev/null | grep -q Meslo; then skip "$file"; continue; fi
  if ((check)); then need_step "$file"; continue; fi
  [[ ! -e "$fonts/$file" && ! -L "$fonts/$file" ]] || fail "Preserved invalid font: $file"
  url="https://raw.githubusercontent.com/romkatv/powerlevel10k-media/master/${file// /%20}"
  if command -v curl >/dev/null; then
    curl --disable -fsSL --connect-timeout 15 --max-time 75 --retry 2 "$url" -o "$tmp/$file"
  else
    wget -q --timeout=30 --tries=3 -O "$tmp/$file" "$url"
  fi
  fc-query --format '%{family}' "$tmp/$file" | grep -q Meslo
  install -m644 "$tmp/$file" "$fonts/$file"
  newfonts=$((newfonts+1))
  added "$file"
done
if (( newfonts )); then fc-cache -f "$fonts"; fi
if [[ $mode == --fonts ]]; then echo "[ZSH] $changed"; exit 0; fi
fi
if [[ $mode == --updater-only && ! -s ~/.zshrc ]]; then fail 'Requires a managed Zsh setup.'; fi
stage='Oh My Zsh, theme and plugin repositories'
echo 'Checking six repositories'
omz="$HOME/.oh-my-zsh"
custom="$omz/custom"
theme="$custom/themes/powerlevel10k"
clone() {
  local url="https://github.com/$1.git" dest="$2" origin
  if [[ ! -e "$dest" && ! -L "$dest" ]]; then
    [[ $mode != --updater-only ]] || fail "Missing repository in $dest. Run full Zsh setup."
    if ((check)); then need_step "$1"; return 0; fi
    timeout 240 git clone --depth=1 "$url" "$tmp/repo" </dev/null
    [[ -s "$tmp/repo/$3" ]] || fail "Incomplete download: $1"
    mkdir -p "$(dirname "$dest")"
    mv -nT "$tmp/repo" "$dest"
    [[ ! -e "$tmp/repo" ]] || fail "Destination changed: $dest"
    added "$1"
  else
    [[ -e "$dest/.git" ]] || { echo "Not a Git repository: $dest"; exit 1; }
    origin=$(git -C "$dest" remote get-url origin)
    origin=${origin%.git}
    [[ ${origin,,}.git == "${url,,}" ]] || { echo "Unexpected origin in $dest"; exit 1; }
    skip "$1"
  fi
  [[ -s "$dest/$3" ]] || { echo "Missing file: $dest/$3"; exit 1; }
}
clone ohmyzsh/ohmyzsh "$omz" oh-my-zsh.sh
clone romkatv/powerlevel10k "$theme" powerlevel10k.zsh-theme
clone agkozak/zsh-z "$custom/plugins/zsh-z" zsh-z.plugin.zsh
clone Aloxaf/fzf-tab "$custom/plugins/fzf-tab" fzf-tab.plugin.zsh
for p in zsh-autosuggestions zsh-syntax-highlighting; do
  clone "zsh-users/$p" "$custom/plugins/$p" "$p.plugin.zsh"
done
stage='Zsh configuration and verification'
echo 'Checking configuration and login shell'
if [[ ! -e ~/.p10k.zsh && ! -L ~/.p10k.zsh ]]; then
  [[ $mode != --updater-only ]] || fail "Missing Powerlevel10k config"
  if ((check)); then need_step 'Preset Rainbow'
  else cp "$theme/config/p10k-rainbow.zsh" ~/.p10k.zsh; added 'Preset Rainbow'; fi
else
  skip ".p10k.zsh"
fi
template=$(cat <<'RC'
# Ubuntu Zsh setup v4
export ZSH="$HOME/.oh-my-zsh"
ZSH_CUSTOM="$ZSH/custom"
POWERLEVEL9K_DISABLE_CONFIGURATION_WIZARD=true
ZSH_THEME="powerlevel10k/powerlevel10k"
zstyle ':omz:update' mode disabled
plugins=(git zsh-z fzf-tab zsh-autosuggestions zsh-syntax-highlighting)
source "$ZSH/oh-my-zsh.sh"
source "$HOME/.p10k.zsh"

zsh-update() {
  emulate -L zsh
  local -x GIT_TERMINAL_PROMPT=0 GIT_ASKPASS=/bin/false
  local -x GIT_SSH_COMMAND='ssh -o BatchMode=yes -o StrictHostKeyChecking=yes'
  local repo
  local -a repos=("$ZSH" "$ZSH_CUSTOM/themes/powerlevel10k"
    "$ZSH_CUSTOM/plugins/zsh-z" "$ZSH_CUSTOM/plugins/fzf-tab" "$ZSH_CUSTOM/plugins/zsh-autosuggestions"
    "$ZSH_CUSTOM/plugins/zsh-syntax-highlighting")
  for repo in "${repos[@]}"; do
    [[ -d "$repo/.git" ]] || { echo "Missing repository: $repo"; return 1; }
    git -C "$repo" diff --quiet HEAD -- || { echo "Review local changes: $repo"; return 1; }
  done
  for repo in "${repos[@]}"; do
    echo "Update ${repo:t}"
    timeout 240 git -C "$repo" pull --ff-only </dev/null || { echo "Update failed: $repo"; return 1; }
  done
  echo 'Update complete. Start a new terminal or run exec zsh.'
}
RC
)
if [[ -s ~/.zshrc && $legacy == 0 ]]; then
  if command -v python3 >/dev/null; then
    template=$(python3 - "$HOME/.zshrc" "$template" "$mode" <<'MIGRATE'
from pathlib import Path
import re, sys
old = Path(sys.argv[1])
s = old.read_text()
def stop():
    sys.exit("Unexpected .zshrc format. Original preserved.")
if not re.search(r'(?m)^# Ubuntu Zsh setup v[234]$', s):
    stop()
pattern = r'(?m)^[ \t]*plugins=\(([\w\s-]*)\)'
matches = re.findall(pattern, s)
if len(matches) != 1:
    stop()
plugins = matches[0].split()
if sys.argv[3] == '--updater-only':
    if plugins.count('fzf-tab') != 1:
        sys.exit("Missing or duplicate fzf-tab. Run full Zsh setup.")
else:
    required = "git zsh-z fzf-tab zsh-autosuggestions zsh-syntax-highlighting".split()
    if [p for p in plugins if p in required] != required:
        extra = [p for p in plugins if p not in required]
        plugins = required[:3]+extra+required[3:]
        s = re.sub(pattern, 'plugins=('+' '.join(plugins)+')',s)
template = sys.argv[2]
arr = r'(?ms)^zsh-update\(\) \{\n(?:(?!^\}).)*?^  local -a repos=\(([^)]*)\)'
m = re.search(arr,s)
if not m:
    if 'zsh-update' in s:
        stop()
    s = s.rstrip()+'\n\n'+template[template.index('zsh-update() {'):]
else:
    body = m.group(1)
    paths = re.findall(r'"[^"]+"',re.search(arr,template).group(1))
    missing = [x for x in paths if x not in body]
    if missing:
        s = s[:m.end(1)]+' '+' '.join(missing)+s[m.end(1):]
print(s,end='')
MIGRATE
)
  else
    fail 'Python 3 is required to read existing settings.'
  fi
elif ((legacy)); then
  template+=$'\n\n'"$stripped"
fi
if [[ -f ~/.zshrc && $(cat ~/.zshrc) == "$template" ]]; then same=1; else same=0; fi
if ((check)); then
  if ((same)); then skip .zshrc; else need_step 'Konfigurasi Zsh v4'; fi
  if [[ $mode != --updater-only && ${previous##*/} != zsh ]]; then need_step 'Login shell Zsh'; fi
  echo "[ZSH] $changed"
  exit 0
fi
if ((same)); then cp "$HOME/.zshrc" "$tmp/.zshrc"
else printf '%s\n' "$template" > "$tmp/.zshrc"; fi
if [[ -f ~/.zshrc ]]; then chmod --reference="$HOME/.zshrc" "$tmp/.zshrc"; fi
zsh -n "$tmp/.zshrc"
zsh -n "$HOME/.p10k.zsh"
if (( changed )) || ! cmp -s "$tmp/.zshrc" "$HOME/.zshrc"; then
  ZDOTDIR="$tmp" timeout 150 zsh -ic '(( $+functions[zsh-update] && $+functions[p10k] && $+functions[_zsh_autosuggest_start] && $+functions[_zsh_highlight] )) && whence z >/dev/null && whence enable-fzf-tab >/dev/null' </dev/null
fi
shell=$previous
if [[ $mode != --updater-only && ${previous##*/} != zsh ]]; then
  shell=/usr/bin/zsh
  grep -qxF "$shell" /etc/shells || shell=/bin/zsh
  [[ -x $shell ]] && grep -qxF "$shell" /etc/shells || fail 'Zsh is missing in /etc/shells.'
else
  skip 'Login shell'
fi
backup='' 
if ! cmp -s "$tmp/.zshrc" "$HOME/.zshrc"; then
  if [[ -e ~/.zshrc || -L ~/.zshrc ]]; then
    backup=$(mktemp -d "$HOME/.zsh-backup.XXXXXXXX")
    cp -a ~/.zshrc "$backup/"
    echo "Backup: $backup/.zshrc"
  fi
  mv -Tf "$tmp/.zshrc" "$HOME/.zshrc"
  if [[ $previous != "$shell" ]] && ! sudo chsh -s "$shell" "$user" </dev/null; then
    if [[ -n $backup ]]; then mv -Tf "$backup/.zshrc" ~/.zshrc; else rm -f ~/.zshrc; fi
    fail 'Shell change failed. Restored .zshrc. Check sudo access.'
  fi
  added '.zshrc'
else
  skip '.zshrc and backup'
  if [[ $previous != "$shell" ]]; then sudo chsh -s "$shell" "$user" </dev/null; fi
fi
if [[ $previous != "$shell" ]]; then added "Login shell Zsh"; fi
echo "[ZSH] $changed"
ZSH_MODULE_END
}
hermes_install() {
  fetch https://hermesagent.com/install.sh "$work/hermes.sh" &&
  bash "$work/hermes.sh" --non-interactive && has hermes
}
docker_packages() {
  local p
  for p in docker.io docker-compose docker-compose-v2 docker-doc podman-docker containerd runc; do
    if pkg "$p"; then echo "Found $p. Existing Docker packages preserved."; return 1; fi
  done
  if ! grep -qsE '^[[:space:]]*(deb |URIs:).*download\.docker\.com/linux/ubuntu' /etc/apt/sources.list /etc/apt/sources.list.d/*.{list,sources}; then
    sudo install -m 0755 -d /etc/apt/keyrings || return 1
    if [[ ! -s /etc/apt/keyrings/docker.asc ]]; then
      fetch https://download.docker.com/linux/ubuntu/gpg "$work/docker.asc" &&
      sudo install -m 0644 "$work/docker.asc" /etc/apt/keyrings/docker.asc || return 1
    fi
    printf '%s\n' 'Types: deb' 'URIs: https://download.docker.com/linux/ubuntu' 'Suites: noble' 'Components: stable' 'Architectures: amd64' 'Signed-By: /etc/apt/keyrings/docker.asc' > "$work/docker.sources"
    sudo install -m 0644 "$work/docker.sources" /etc/apt/sources.list.d/setup-vps-docker.sources || return 1
    refreshed=0
  fi
  apt_install "$@"
}

# ── Inventory protocol. Only numeric states and fixed flags cross back to the UI.
probe() {
  local i=$1 rc
  "${detectors[i]}" "$i" >/dev/null 2>&1; rc=$?
  case $rc in 0|1|2|3|4|5) return "$rc" ;; *) return 3 ;; esac
}
manage() {
  local i fields=()
  for i in "${!titles[@]}"; do
    fields+=("${ids[i]}" "${titles[i]}" "${installers[i]}" "${bundles[i]}")
  done
  HEADROOM_UNIT_CONTENT="$(headroom_service)" ROUTER_OLD_CONTENT="$(router_legacy)" ROUTER_UNIT_CONTENT="$(router_service)" /usr/bin/python3 -I - "$1" "$scope" "$2" "${fields[@]}" <<'PY52'
"""Local removal engine. Never interpret manifest strings as commands or paths."""
import os, sys, re, stat, json, time, shutil, subprocess, tempfile, termios, tty, select, pwd
from pathlib import Path

from dataclasses import dataclass, field

HOME = Path.home()
ACCOUNT = pwd.getpwuid(os.getuid())
STATE = HOME/'.local/state/ubuntu-setup'
MAN = STATE/'manifests'
ROUTER_UNIT='.config/systemd/user/apps-setup-9router.service'

env = dict(os.environ, LC_ALL="C", DEBIAN_FRONTEND="noninteractive")
class Refuse(Exception): pass

def run(*args, optional=False):
    p = subprocess.run(args, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                       errors='replace', env=env, stdin=subprocess.DEVNULL)
    if p.returncode and not optional:
        raise Refuse(f"{Path(args[0]).name} failed ({p.returncode})")
    return p.stdout.strip() if not p.returncode else ''

def inventory():
    s=run('/usr/bin/dpkg-query','-W','-f=${Package}\\t${db:Status-Abbrev}\\t${Version}\\t${Essential}\\t${Protected}\\t${Priority}\\n')
    return {r[0]:r[1:] for line in s.splitlines() if len(r:=line.split('\t'))>=6}
DB=inventory()
def installed(p):
    return DB.get(p,[''])[0][1:2]=='i'
def pkg_config(p):
    return DB.get(p,[''])[0][1:2]=='c'
def exists(rel):
    return os.path.lexists(HOME/rel)

# Each entry is a literal path relative to this account. No expansion, globs or sudo.
DATA={
 '9router':'.9router',
 'headroom':'.headroom .cache/headroom .config/headroom',
 'git':'.cache/git', 'wget':'.wget-hsts .wgetrc', 'curl':'.curlrc .config/curl',
 'nano':'.nanorc .config/nano .local/share/nano', 'tmux':'.tmux.conf .config/tmux',
 'htop':'.config/htop', 'btop':'.config/btop', 'ripgrep':'.ripgreprc',
 'fzf':'.fzf.bash .fzf.zsh .fzf-history', 'gh':'.config/gh .cache/gh',
 'uv':'.cache/uv .config/uv', 'pnpm':'.config/pnpm .cache/pnpm',
 'ghostty':'.config/ghostty .cache/ghostty snap/ghostty .local/share/applications/ghostty_ghostty.desktop .local/share/applications/ghostty_com.mitchellh.ghostty.desktop',
 'flameshot':'.config/flameshot .config/autostart/org.flameshot.Flameshot.desktop',
 'mousepad':'.config/Mousepad .config/mousepad',
 'xfce4-clipman':'.cache/xfce4/clipman .config/xfce4/panel/clipman-actions.xml .config/xfce4/xfconf/xfce-perchannel-xml/xfce4-clipman.xml',
 'roxy':'.config/RoxyBrowser .config/roxybrowser .cache/RoxyBrowser .cache/roxybrowser .local/share/RoxyBrowser .local/share/roxybrowser .local/state/RoxyBrowser .local/state/roxybrowser',
 'chrome':'.config/google-chrome .cache/google-chrome',
 'one':'.config/1browser .cache/1browser .config/1Browser .cache/1Browser .config/onebrowser-browser .cache/onebrowser-browser',
 'claude':'.claude .claude.json .claude.json.backup .cache/claude .config/claude .local/state/claude',
 'opencode':'.config/opencode .local/share/opencode .local/state/opencode .cache/opencode .opencode',
 'hermes':'.hermes .cache/hermes .config/hermes',
 'docker':'.docker', 'node':'.nvm/.cache', 'zsh':'.zcompdump .zsh_history .cache/p10k-instant-prompt',
}
NPM={'codex':('@openai/codex',),'9router':('9router',),'claude':('@anthropic-ai/claude-code',),'opencode':('@opencode/cli','opencode-ai'),'pnpm':('pnpm','@pnpm/exe')}
BINS={'headroom':'headroom','codex':'codex','chatgpt':'chatgpt','9router':'9router','roxy':'roxybrowser','claude':'claude','opencode':'opencode','node':'node','pnpm':'pnpm','hermes':'hermes','uv':'uv','ghostty':'ghostty','chrome':'google-chrome','one':'1browser'}
APT={'chatgpt':['chatgpt'],'roxy':['roxybrowser','roxy-browser'],'chrome':['google-chrome-stable'], 'one':'onebrowser-browser onebrowser 1browser 1browser-browser onebrowser-browser-stable 1browser-stable'.split(),
     'docker':'docker-ce docker-ce-cli docker-buildx-plugin docker-compose-plugin docker-ce-rootless-extras docker.io docker-compose-v2'.split(),
     'zsh':['zsh'],'ghostty':['ghostty'],'node':['nodejs','npm'],'uv':['uv'],'pnpm':['pnpm']}
CORE={'python3','ca-certificates','gnupg','software-properties-common','apt','sudo','dpkg','bash','coreutils','systemd','openssh-server','ubuntu-minimal'}
REPOS={
 'docker':['/etc/apt/sources.list.d/setup-vps-docker.sources','/etc/apt/sources.list.d/docker.list','/etc/apt/sources.list.d/docker.sources'],
 'chrome':['/etc/apt/sources.list.d/google-chrome.sources','/etc/apt/sources.list.d/google-chrome.list'],
 'one':['/etc/apt/sources.list.d/onebrowser-browser.sources','/etc/apt/sources.list.d/onebrowser-browser.sources.disabled']}
KEYS={'docker':'/etc/apt/keyrings/docker.asc','chrome':'/usr/share/keyrings/google-chrome.gpg','one':'/usr/share/keyrings/onebrowser-browser.gpg'}
def mounts():
    return {Path(re.sub(r'\\([0-7]{3})',lambda m:chr(int(m[1],8)),s.split()[4]))
            for s in Path('/proc/self/mountinfo').read_text().splitlines()}
def safe(rel):
    if not rel or Path(rel).is_absolute() or '..' in Path(rel).parts or rel=='.':
        raise Refuse('Unsafe location')
    p=HOME/rel
    if HOME==Path('/') or not HOME.is_absolute() or HOME!=Path(ACCOUNT.pw_dir) or HOME.resolve()!=HOME:
        raise Refuse('Unverified account home')
    if p.parent.resolve()!=p.parent:
        raise Refuse(f'Symlinked parent: {rel}')
    if any(p==m or p in m.parents for m in mounts()): raise Refuse(f'Mount below {rel}')
    return p

def protect_tree(rel):
    p=safe(rel)
    if p.is_symlink() or not p.is_dir(): return
    def fail(e): raise Refuse('Cannot inspect '+rel)
    for root,dirs,files in os.walk(p,onerror=fail,followlinks=False):
        name=Path(root).relative_to(HOME).as_posix()
        if '.git' in dirs+files:
            if (Path(root)/'.git').is_symlink(): raise Refuse('Linked Git metadata')
            if name=='.nvm':
                origin=run('git','-C',root,'remote','get-url','origin').removesuffix('.git')
                if origin!='https://github.com/nvm-sh/nvm' or run('git','-C',root,'status','--porcelain','--untracked-files=normal'):
                    raise Refuse('Preserve custom NVM installation')
            elif name=='.hermes/hermes-agent':
                if run('git','-C',root,'status','--porcelain','--untracked-files=normal'):
                    raise Refuse('Preserve modified Hermes checkout')
            elif name=='.oh-my-zsh' or name in ZREPOS:
                if run('git','-C',root,'status','--porcelain','--untracked-files=normal'):
                    raise Refuse('Preserve local Zsh edits')
            else: raise Refuse(f'Project found in {rel}')
            if '.git' in dirs: dirs.remove('.git')
        if name in ('.headroom','.hermes','.config/Codex','.config/ChatGPT') and any(d in dirs and ((Path(root)/d).is_symlink() or os.listdir(Path(root)/d)) for d in ['projects','workspace','workspaces']):
            raise Refuse('Move workspaces before cleanup')

def erase(rel):
    p=safe(rel)
    if not exists(rel): return
    if p.is_symlink() or p.is_file(): p.unlink()
    elif p.is_dir() and shutil.rmtree.avoids_symlink_attacks:
        protect_tree(rel)
        shutil.rmtree(p)
    else: raise Refuse(f'Unsafe type: {rel}')

def atom(path, content, mode=0o600):
    safe(str(path.relative_to(HOME)))
    path.parent.mkdir(mode=0o700,parents=True,exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent,delete=False) as f:
        f.write(content); os.fchmod(f.fileno(),mode)
    os.replace(f.name,path)
def statefile(key):
    return MAN/(key+'.json')
def record(key):
    try:
        p=safe(str(statefile(key).relative_to(HOME)))
        if p.is_symlink() or p.stat().st_size>100000: return {}
        obj=json.loads(p.read_bytes())
        return obj if isinstance(obj,dict) and obj.get('id')==key else {}
    except (OSError,ValueError,Refuse): return {}

ZREPOS={'.oh-my-zsh/custom/themes/powerlevel10k'}|{'.oh-my-zsh/custom/plugins/'+x for x in ('zsh-z','fzf-tab','zsh-autosuggestions','zsh-syntax-highlighting')}
@dataclass
class Plan:
    key:str
    label:str
    method:str=''
    packages:list=field(default_factory=list)
    programs:list=field(default_factory=list)
    data:list=field(default_factory=list)
    special:list=field(default_factory=list)
    pkgconfig:list=field(default_factory=list)
    sources:list=field(default_factory=list)
    why:str=''
    manager:tuple=()
    def paths(self, clean):
        paths=self.programs+(self.data if clean else [])
        return [p for p in paths if not any(Path(q) in Path(p).parents for q in paths)]
    def status(self):
        if self.why: return '3'
        if self.programs or self.packages or self.method: return '1'
        if self.data or self.pkgconfig or self.sources: return '2'
        return '0'

def manager(key,exe):
    if key not in NPM: return ()
    for parent in exe.resolve().parents:
        for pkg in NPM[key]:
            if not parent.as_posix().endswith('/node_modules/'+pkg): continue
            if not (parent/'package.json').is_file(): continue
            try:
                if json.loads((parent/'package.json').read_text()).get('name')!=pkg: continue
            except (ValueError,OSError): continue
            prefix=parent
            for _ in pkg.split('/'): prefix=prefix.parent
            if prefix.parent.name!='lib': continue
            prefix=prefix.parent.parent
            if HOME in prefix.parents and prefix.resolve()==prefix and shutil.which('npm'):
                return ('npm','uninstall','--global','--ignore-scripts','--prefix',str(prefix),pkg)
    if shutil.which('pnpm') and key!='pnpm' and '.local/share/pnpm' in str(exe) and HOME in exe.parents:
        root=Path(run('pnpm','root','-g',optional=True))
        for pkg in NPM[key]:
            if HOME in root.parents and (root/pkg/'package.json').is_file():
                return ('pnpm','remove','--global','--ignore-scripts',pkg)
    return ()

def repositories(key):
    out=[]
    for f in REPOS.get(key,[]):
        p=Path(f)
        if not p.is_file() or p.is_symlink() or p.resolve()!=p: continue
        text=p.read_text(errors='replace')
        urls=re.findall(r'https?://([^/\\s]+)',text)
        domains={'chrome':{'dl.google.com'},'one':{'dl.google.com','releases-lin.1browser.com'},'docker':{'download.docker.com'}}
        if urls and set(urls)<=domains[key] and (key!='one' or 'onebrowser-browser.gpg' in text):
            out.append(f)
    return out

# Keep project trees, worktrees, skills and unknown files out of cleanup.
CODEX_STATE=('auth.json config.toml history.jsonl version.json session_index.jsonl '
             'sessions archived_sessions log tmp cache models_cache.json '
             'state_5.sqlite state_5.sqlite-shm state_5.sqlite-wal '
             'logs_1.sqlite logs_1.sqlite-shm logs_1.sqlite-wal')
REMOVING=set()
def codex_plan(p,exe):
    launcher='.local/bin/codex'
    root='.codex/packages/standalone'
    if exists(launcher) and not p.manager:
        link=safe(launcher)
        base=safe(root)
        current=base/'current'
        releases=base/'releases'
        if (link.is_symlink() and not base.is_symlink() and not releases.is_symlink()
            and current.is_symlink() and current.resolve().parent==releases
            and link.readlink() in (current/'bin/codex',current/'codex')
            and current.resolve() in link.resolve().parents
            and (not exe or Path(exe)==link)):
            p.method='Standalone'
            p.programs.extend([launcher,root])
        else: p.why='Unknown Codex launcher'
    if (installed('chatgpt') and 'chatgpt' not in REMOVING) or (shutil.which('chatgpt') and not installed('chatgpt')):
        p.special.append('preserve shared Codex data for ChatGPT Desktop')
    elif os.environ.get('CODEX_HOME',str(HOME/'.codex'))==str(HOME/'.codex'):
        p.data.extend('.codex/'+f for f in CODEX_STATE.split() if exists('.codex/'+f))

HEADROOM_UNIT='.config/systemd/user/apps-setup-headroom.service'
def headroom_layout():
    import tomllib
    unit=HOME/HEADROOM_UNIT
    tool=HOME/'.local/share/uv/tools/headroom-ai'
    link=HOME/'.local/bin/headroom'
    if any(os.environ.get(k,str(v))!=str(v) for k,v in (
        ('UV_TOOL_DIR',tool.parent),('UV_TOOL_BIN_DIR',link.parent),
        ('XDG_DATA_HOME',HOME/'.local/share'),('XDG_CONFIG_HOME',HOME/'.config'),
        ('XDG_BIN_HOME',link.parent))): return 'protected'
    if unit.parent.resolve()!=unit.parent or tool.resolve()!=tool or link.parent.resolve()!=link.parent:
        return 'protected'
    for base in (Path('/etc/systemd/user'),Path('/usr/lib/systemd/user'),HOME/'.local/share/systemd/user'):
        if any(base.glob('*headroom*.service*')): return 'protected'
    if exists('.headroom/deploy') or any(unit.parent.glob('*headroom*.service.d')): return 'protected'
    if any(f!=unit for f in unit.parent.glob('*headroom*.service')): return 'protected'
    if exists(HEADROOM_UNIT) and (unit.is_symlink() or not unit.is_file() or
            unit.read_bytes()!=(os.environ['HEADROOM_UNIT_CONTENT']+'\n').encode()): return 'protected'
    exe=shutil.which('headroom')
    if exe and Path(exe)!=link: return 'protected'
    if not os.path.lexists(tool) and not os.path.lexists(link):
        return 'protected' if os.path.lexists(link.parent/'headroom-cache-ttl') else 'absent'
    try:
        receipt=tool/'uv-receipt.toml'
        if receipt.is_symlink() or not receipt.is_file(): return 'protected'
        meta=tomllib.loads(receipt.read_text())['tool']
        reqs=meta['requirements']
        apps=[r for r in reqs if r['name']=='headroom-ai']
        if len(apps)!=1: return 'protected'
        extras=set(apps[0].get('extras',[]))
        if 'proxy' not in extras: return 'protected'
        if not link.is_symlink() or not os.access(link,os.X_OK): return 'protected'
        for ep in meta['entrypoints']:
            name=ep['name']
            dest=link.parent/name
            if (name not in ('headroom','headroom-cache-ttl') or Path(ep['install-path'])!=dest
                or dest.resolve()!=tool/'bin'/name): return 'protected'
        if not any(ep['name']=='headroom' for ep in meta['entrypoints']): return 'protected'
        # Inspect the tool without running its interpreter or contacting PyPI.
        declared='code' in extras and any(r['name']=='pip' for r in reqs)
        modules=('pip','tree_sitter','tree_sitter_language_pack')
        sites=list(tool.glob('lib/python*/site-packages'))
        if len(sites)!=1: return 'protected'
        missing=[m.replace('_','-') for m in modules if not (sites[0]/m/'__init__.py').is_file()]
        if declared and not missing: return 'ready'
        # Replacing custom requirements could silently drop pins or other packages.
        if (extras-{'proxy','code','ml'} or meta.get('python','3.13')!='3.13'
            or set(meta)-{'requirements','entrypoints','python'}
            or any(r['name'] not in ('headroom-ai','pip') or set(r)-{'name','extras'} for r in reqs)):
            return 'protected'
        suffix='-ml' if 'ml' in extras else ''
        return 'broken'+suffix+':'+','.join(missing) if declared else 'repair'+suffix
    except (OSError,KeyError,TypeError,ValueError,RuntimeError,AttributeError): return 'protected'

def make(key,label,kind,pkgs,scope):
    p=Plan(key,label)
    if key=='path' or (key=='zsh' and scope!='normal' and scope!='--zsh-only'): return p
    names=pkgs if kind=='install_apt' else APT.get(key,[])
    p.packages=[q for q in names if installed(q) and q not in CORE]
    p.pkgconfig=[q for q in names if pkg_config(q) and q not in CORE]
    if not p.packages and names and all(q in CORE for q in names) and any(installed(q) for q in names):
        p.why='System package'
    p.sources=repositories(key)
    p.data=[s for s in DATA.get(key,'').split() if exists(s)]
    if p.packages: p.method='APT'
    exe=shutil.which(BINS.get(key,'_unknown_'))
    if key=='ghostty' and Path('/snap/bin/ghostty').is_symlink():
        if p.method: p.why='Multiple providers'
        p.method='Snap'
    if key=='node' and exists('.nvm/nvm.sh'):
        if p.method: p.why='NVM and system Node coexist'
        p.method='NVM'
        p.programs=['.nvm']
    if key=='zsh':
        if exists('.zshrc') and not (HOME/'.zshrc').is_file(): p.why='Unrecognized profile'; return p
        if exists('.oh-my-zsh/oh-my-zsh.sh') and exists('.zshrc') and not (HOME/'.zshrc').is_symlink() and '# Ubuntu Zsh setup v' in (HOME/'.zshrc').read_text(errors='replace'):
            p.programs=['.oh-my-zsh']
            if exists('.oh-my-zsh/custom'):
                custom=safe('.oh-my-zsh/custom')
                if custom.is_symlink(): p.why='Custom Oh My Zsh directory'
                elif any(f.name not in ('plugins','themes','example.zsh') for f in custom.iterdir()): p.why='Custom Oh My Zsh files'
                else:
                    for folder in ('themes','plugins'):
                        root=custom/folder
                        if root.is_symlink() or (root.is_dir() and any(q.name not in ('example','example.zsh-theme') and str(q.relative_to(HOME)) not in ZREPOS for q in root.iterdir())): p.why='Custom theme or plugin'
            p.method='Zsh bundle'
            p.special.append('restore login shell and unlink managed profile')
            if exists('.p10k.zsh') and (HOME/'.oh-my-zsh/custom/themes/powerlevel10k/config/p10k-rainbow.zsh').is_file() and (HOME/'.p10k.zsh').read_bytes()==(HOME/'.oh-my-zsh/custom/themes/powerlevel10k/config/p10k-rainbow.zsh').read_bytes(): p.data.append('.p10k.zsh')
        elif p.packages or exists('.oh-my-zsh'): p.why='Custom shell'
    if key=='zsh' and p.method=='Zsh bundle':
        for variant in ('Regular','Italic','Bold','Bold Italic'):
            font='.local/share/fonts/MesloLGS/MesloLGS NF '+variant+'.ttf'
            if font in record(key).get('created',[]) and exists(font):
                st=(HOME/font).lstat()
                if record(key).get('files',{}).get(font)==[st.st_mtime_ns,st.st_size]:
                    p.data.append(font)
    if key=='docker' and p.packages:
        p.special.append('stop local Docker service')
        if Path('/var/lib/docker').exists(): p.special.append('/var/lib/docker (clean only, ALL local volumes and images)')
    if key=='hermes' and any(exists('.hermes/hermes-agent/'+f) for f in ('hermes','hermes_cli','hermes_cli.py','venv/bin/hermes','.venv/bin/hermes')):
        p.programs.append('.hermes/hermes-agent')
        p.method='Hermes'
    if key=='hermes' and exists('.config/systemd/user/hermes-gateway.service'):
        unit=safe('.config/systemd/user/hermes-gateway.service')
        if unit.is_symlink() or not unit.is_file() or 'hermes' not in unit.read_text(errors='replace'): p.why='Custom gateway'
        p.programs.append('.config/systemd/user/hermes-gateway.service')
        p.special.append('stop user gateway')
    if key=='headroom':
        layout=headroom_layout()
        if layout=='protected': p.why='Custom Headroom installation or service'
        if layout not in ('absent','protected'):
            if not shutil.which('uv'): p.why='uv required'
            p.manager=('uv','tool','uninstall','headroom-ai')
            p.method='uv'
        if exists(HEADROOM_UNIT):
            p.programs.append(HEADROOM_UNIT)
            p.special.append('stop and disable Headroom boot service')
    if key=='9router' and exists(ROUTER_UNIT):
        unit=safe(ROUTER_UNIT)
        if unit.is_symlink() or not unit.is_file() or unit.read_bytes() not in [(os.environ[k]+'\n').encode() for k in ('ROUTER_UNIT_CONTENT','ROUTER_OLD_CONTENT')]:
            p.why='Custom 9Router service'
        else:
            p.programs.append(ROUTER_UNIT)
            p.special.append('stop and disable 9Router boot service')
    if key=='chatgpt':
        for folder in ('.config/Codex','.config/ChatGPT'):
            if exists(folder+'/Local State') or exists(folder+'/Preferences'):
                p.data.append(folder)
    if key in ('9router','pnpm','codex'):
        # Include inactive NVM versions. Never purge shared data under a second copy.
        links=[HOME/'.local/bin'/key,*HOME.glob('.nvm/versions/node/v*/bin/'+key)]
        if exe: links.append(Path(exe))
        found={x.resolve():x for x in links if x.is_file() and os.access(x,os.X_OK)}
        if len(found)>1: p.why='Multiple copies. Review Install first'
        elif found and not exe: exe=str(next(iter(found.values())))
    if key in NPM and exe:
        p.manager=manager(key,Path(exe))
        if p.manager:
            if p.method: p.why='Multiple providers'
            p.method=p.manager[0]
    if key=='codex': codex_plan(p,exe)
    if key in ('claude','opencode','uv','pnpm','hermes') and not p.manager and not p.packages:
        launcher='.local/bin/'+key
        if key=='opencode' and exists('.opencode/bin/opencode'):
            p.programs.append('.opencode/bin/opencode')
        if key=='claude' and exists('.local/share/claude/versions'):
            p.programs.append('.local/share/claude/versions')
        if exists(launcher):
            f=HOME/launcher
            if f.is_symlink():
                dest=f.resolve()
                if not any(dest==HOME/q or HOME/q in dest.parents for q in p.programs): p.why='Unknown symlink'
            elif key=='hermes':
                if not f.is_file() or f.stat().st_size>65536 or b'hermes-agent' not in f.read_bytes(): p.why='Unknown launcher'
            elif key=='uv':
                if exists('.local/bin/uvx'): p.programs.append('.local/bin/uvx')
            elif not record(key): p.why='Unknown binary'
            p.programs.insert(0,launcher)
        if p.programs and not p.method: p.method='Native'
        if exe and not any(Path(exe)==HOME/q or Path(exe).resolve()==(HOME/q).resolve() for q in p.programs): p.why='Unknown provider'
    if exe and p.method=='APT' and key in BINS and not (Path(exe).parent in (Path('/usr/bin'),Path('/bin')) or key=='one'):
        p.why='Multiple providers'
    if exe and not p.method and not p.packages: p.why='Unknown provider'
    for q in set(p.paths(True)+p.programs):
        try: safe(q)
        except (Refuse,OSError): p.why='Unsafe path'
    return p

def snapshot(row,scope):
    key,label,kind,deps=row
    p=make(*row,scope)
    files=p.programs+p.data+p.sources
    if key in KEYS and Path(KEYS[key]).is_file(): files.append(KEYS[key])
    if key=='zsh':
        files+=sorted(ZREPOS)+['.local/share/fonts/MesloLGS/MesloLGS NF '+q+'.ttf' for q in ('Regular','Bold','Italic','Bold Italic')]
    files=[f for f in files if Path(f).is_absolute() or exists(f)]
    for f in ['.bashrc','.zshrc','.p10k.zsh','.config/ghostty/config.ghostty']:
        if exists(f): files.append(f)
    statmap={}
    for f in files:
        if f.startswith('/'): path=Path(f)
        else: path=safe(f)
        st=path.lstat()
        statmap[f]=[st.st_mtime_ns,st.st_size]
    binary=shutil.which(BINS.get(key,key))
    versions={q:DB[q][1] for q in set(p.packages+deps) if installed(q)}
    version=versions.get(key,'')
    if key=='9router' and binary and p.method=='npm':
        try:
            version=json.loads((Path(binary).resolve().parent/'package.json').read_text()).get('version','')
        except (OSError,ValueError): pass
    if not version and binary and key in ('codex','opencode','claude','uv','node','pnpm','hermes','ghostty'):
        try:
            output=subprocess.run([binary,'--version'],capture_output=True,text=True,timeout=6,stdin=subprocess.DEVNULL).stdout
            m=re.search(r'\b\d+\.\d+(?:\.\d+)?',output)
            if m: version=m[0]
        except (OSError,ValueError,subprocess.TimeoutExpired): pass
    return dict(id=key,method=p.method or kind,version=version,packages=versions,files=statmap,executable=binary,
                shell=ACCOUNT.pw_shell,services=[x for x in (['docker.service','docker.socket'] if key=='docker' else ['hermes-gateway.service'] if key=='hermes' else []) if run('systemctl','is-enabled',x,optional=True)])
def manifest(row,scope,previous):
    new=snapshot(row,scope)
    old=json.loads(previous)
    key=row[0]
    saved=record(key)
    new.update(previous_services=saved.get('previous_services',old['services']),installed_at=int(time.time()),previous_shell=saved.get('previous_shell',old['shell']),
               preexisting=saved.get('preexisting',list(old['packages'])),
               created=sorted(set(new['files'])-set(old['files'])|set(saved.get('created',[]))),
               modified=[f for f in old['files'] if f in new['files'] and new['files'][f]!=old['files'][f]])
    atom(statefile(key),json.dumps(new,indent=2).encode())

def apt_plan(names,clean):
    if not names: return []
    for q in names:
        if q in CORE or not re.fullmatch('[a-z0-9][a-z0-9.+-]*',q) or DB.get(q,[])[2:4].count('yes') or DB[q][-1] in ('required','important'):
            raise Refuse('Protected system package '+q)
    args=['/usr/bin/apt-get','-o','APT::Get::AutomaticRemove=false','purge' if clean else 'remove',*names]
    report=run(args[0],'-s',*args[1:])
    planned=set(re.findall(r'^(?:Remv|Purg) ([^ :\n]+)',report,re.M))
    if planned!=set(names) or re.search(r'^(Inst|Conf) ',report,re.M):
        raise Refuse('APT would change other packages: '+', '.join(sorted(planned-set(names))))
    return args
def apt_remove(names,clean):
    if names:
        args=apt_plan(names,clean)
        run('/usr/bin/sudo',*args,'-y')
        current=inventory()
        if any(current.get(q,[''])[0][1:2] in ('i','c' if clean else 'i') for q in names):
            raise Refuse('APT removal could not be verified')

def profile(p,apply):
    if p.key=='zsh' and p.method=='Zsh bundle':
        f=safe('.zshrc')
        if f.is_symlink(): raise Refuse('Linked profile')
        text=f.read_text()
        pat=r'(?ms)^# Ubuntu Zsh setup v[234]\nexport ZSH="\$HOME/\.oh-my-zsh"\nZSH_CUSTOM="\$ZSH/custom"\nPOWERLEVEL9K_DISABLE_CONFIGURATION_WIZARD=true\nZSH_THEME="powerlevel10k/powerlevel10k"\nzstyle [^\n]*\nplugins=\([^\n]*\)\nsource "\$ZSH/oh-my-zsh\.sh"\nsource "\$HOME/\.p10k\.zsh"\n'
        edited,n=re.subn(pat,'',text)
        if n!=1: raise Refuse('Custom Zsh profile. Preserve manually.')
        edited=re.sub(r'(?ms)^zsh-update\(\) \{\n  emulate -L zsh\n.*?^\}\n?', '',edited,count=1)
        if not apply: return
        if ACCOUNT.pw_shell.endswith('/zsh'):
            previous=record('zsh').get('previous_shell','')
            shell=previous if previous in ('/bin/bash','/usr/bin/bash','/bin/sh','/bin/dash') and previous in Path('/etc/shells').read_text().splitlines() else '/bin/bash'
            run('/usr/bin/sudo','/usr/bin/chsh','-s',shell,ACCOUNT.pw_name)
            if pwd.getpwuid(os.getuid()).pw_shell!=shell: raise Refuse('Shell change failed')
        atom(STATE/'backups'/('zshrc-'+str(time.time_ns())),f.read_bytes())
        atom(f,edited.encode())
    if p.key=='node' and apply and p.method=='NVM':
        for name in ('.bashrc','.zshrc'):
            f=safe(name)
            if not f.is_file() or f.is_symlink(): continue
            content=f.read_bytes()
            after=content.replace(b'export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"\nif [ -s "$NVM_DIR/nvm.sh" ]; then . "$NVM_DIR/nvm.sh"; fi\n',b'')
            if after!=content:
                atom(STATE/'backups'/(name+str(time.time_ns())),content)
                atom(f,after)

def docker_guard():
    if not Path('/var/lib/docker').exists(): return
    if Path('/var/lib/docker').resolve()!=Path('/var/lib/docker') or any(str(m)=='/var/lib/docker' or str(m).startswith('/var/lib/docker/') for m in mounts()):
        raise Refuse('Stop containers and unmount Docker storage first')
    if run('/usr/bin/sudo','/usr/bin/docker','-H','unix:///var/run/docker.sock','info','--format','{{.DockerRootDir}}')!='/var/lib/docker':
        raise Refuse('Custom Docker storage')
def one_plan(p,clean):
    if p.status() not in ('1','2'): raise Refuse('Protected or no longer installed')
    if p.status()=='2' and not clean: return
    if p.method=='Snap' and any(1000<=u.pw_uid<65534 and u.pw_uid!=os.getuid() and Path(u.pw_dir).exists() for u in pwd.getpwall()):
        raise Refuse('Snap may affect other local accounts')
    if p.key in ('git','fzf') and exists('.oh-my-zsh/oh-my-zsh.sh'):
        raise Refuse('Managed Zsh still uses this tool')
    if p.key=='codex' and clean and p.data and (installed('chatgpt') or shutil.which('chatgpt')):
        raise Refuse('ChatGPT Desktop remains. Shared Codex data preserved.')
    if p.key=='pnpm' and any((HOME/'.local/share/pnpm/global').glob('*/node_modules/*')):
        raise Refuse('Other global pnpm tools detected')
    if p.key=='headroom' and HEADROOM_UNIT not in p.programs:
        import socket
        with socket.socket() as sock:
            sock.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
            try: sock.bind(('127.0.0.1',8787))
            except OSError: raise Refuse('Stop the manual proxy on port 8787 first')
    if p.key=='uv' and exists('.local/share/uv/tools/headroom-ai'):
        raise Refuse('Remove Headroom before uv')
    if p.key=='node' and shutil.which('9router'):
        raise Refuse('Remove 9Router before Node')
    if p.key=='node' and shutil.which('pnpm'):
        raise Refuse('Review or remove pnpm before Node')
    if p.key=='zsh' and p.packages:
        if any(x.pw_uid!=os.getuid() and x.pw_shell.endswith('/zsh') for x in pwd.getpwall()): raise Refuse('Zsh is another account’s login shell')
    if p.method=='NVM':
        if not clean: raise Refuse('NVM combines program and data. Keep mode left it intact.')
        if len(list((HOME/'.nvm/versions/node').glob('v*')))>1: raise Refuse('Multiple Node versions in use')
        for f in (HOME/'.nvm/versions/node').glob('*/lib/node_modules/*'):
            if f.name not in ('npm','corepack'): raise Refuse('Remove global npm tools first')
    if p.key=='hermes' and Path('/etc/systemd/system/hermes-gateway.service').exists(): raise Refuse('System gateway protected')
    names=p.packages+(p.pkgconfig if clean else [])
    apt_plan(names,clean)
    for rel in set(p.paths(clean)+p.programs): protect_tree(rel)
    profile(p,False)
    if p.key=='docker' and clean and p.packages:
        docker_guard()
        if any(1000<=u.pw_uid<65534 and u.pw_uid!=os.getuid() and Path(u.pw_dir).exists() for u in pwd.getpwall()):
            raise Refuse('Docker data may be shared with other local accounts')
    if p.key=='docker' and p.packages:
        if run('/usr/bin/sudo','/usr/bin/docker','-H','unix:///var/run/docker.sock','ps','-q'):
            raise Refuse('Stop running containers first')
        run('/usr/bin/sudo','/usr/bin/systemctl','stop','docker.socket','docker.service')
    if p.key=='hermes' and '.config/systemd/user/hermes-gateway.service' in p.programs:
        run('systemctl','--user','disable','--now','hermes-gateway.service')
    if p.key=='zsh': profile(p,True)
    if HEADROOM_UNIT in p.programs:
        run('systemctl','--user','disable','--now','apps-setup-headroom.service')
    if ROUTER_UNIT in p.programs:
        run('systemctl','--user','disable','--now','apps-setup-9router.service')
    if p.manager:
        run(*p.manager)
        if p.manager[0]=='npm' and (Path(p.manager[-2])/'lib/node_modules'/p.manager[-1]).exists():
            raise Refuse('npm package remains. User data preserved.')
    if p.method=='Snap':
        run('/usr/bin/sudo','/usr/bin/snap','remove','ghostty',*(['--purge'] if clean else []))
        if Path('/snap/bin/ghostty').is_symlink(): raise Refuse('Snap still installed')
    apt_remove(names,clean)
    if p.key=='node': profile(p,True)
    for rel in p.programs:
        if exists(rel): erase(rel)
    if any(exists(q) for q in p.programs): raise Refuse('Launcher still present')
    if p.key in BINS and shutil.which(BINS[p.key]): raise Refuse('Another provider remains. User data preserved.')
    if HEADROOM_UNIT in p.programs or ROUTER_UNIT in p.programs or '.config/systemd/user/hermes-gateway.service' in p.programs:
        run('systemctl','--user','daemon-reload')
    if clean:
        for rel in p.data: erase(rel)
        if p.key=='docker' and p.packages and '/var/lib/docker (clean only, ALL local volumes and images)' in p.special:
            if any(str(m)=='/var/lib/docker' or str(m).startswith('/var/lib/docker/') for m in mounts()): raise Refuse('Storage still mounted')
            if Path('/var/lib/docker').resolve()!=Path('/var/lib/docker'): raise Refuse('Storage path changed')
            run('/usr/bin/sudo','/usr/bin/rm','-rf','--one-file-system','--','/var/lib/docker')
            if Path('/var/lib/docker').exists(): raise Refuse('Docker storage remains')
        for source in p.sources:
            if source in repositories(p.key): run('/usr/bin/sudo','/usr/bin/unlink',source)
        if p.sources and p.key in KEYS:
            k=KEYS[p.key]
            others=[Path('/etc/apt/sources.list'),*Path('/etc/apt/sources.list.d').glob('*.list'),*Path('/etc/apt/sources.list.d').glob('*.sources')]
            if Path(k).is_file() and Path(k).resolve()==Path(k) and not any(x.exists() and k in x.read_text(errors='ignore') for x in others):
                run('/usr/bin/sudo','/usr/bin/unlink',k)
        if any(exists(q) for q in p.data): raise Refuse('Data remains')
    if statefile(p.key).exists(): erase(str(statefile(p.key).relative_to(HOME)))


def size(p):
    try:
        x=subprocess.run(['du','-sx','-B1','--',p],stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,text=True,timeout=15)
        return int(x.stdout.split()[0]) if x.returncode==0 else 0
    except (OSError,ValueError,IndexError,subprocess.TimeoutExpired): return 0

def escaped(s):
    return ''.join(c if c.isprintable() else '?' for c in s)
def preview(plans):
    clean=True
    offset=0
    estimates={}
    for p in plans:
        for q in p.paths(True)+p.programs:
            safe(q)
            estimates[q]=size(HOME/q)
    with open('/dev/tty','rb+',buffering=0) as t:
        fd=t.fileno()
        attrs=termios.tcgetattr(fd)
        write=lambda s:t.write(s.encode())
        try:
            tty.setcbreak(fd)
            while True:
                w,h=os.get_terminal_size(fd)
                if w<46 or h<13: return None
                lines=[]
                total=0
                for p in plans:
                    lines.append('  '+p.label+'  /  '+(p.method or 'leftovers'))
                    for q in p.paths(clean):
                        lines.append('    ~/'+q)
                        total+=estimates[q]
                    for q in p.packages+(p.pkgconfig if clean else []): lines.append('    APT '+q)
                    if clean:
                        for q in p.sources: lines.append('    '+q)
                        if p.sources: lines.append('    unused vendor key if unshared')
                    for q in p.special:
                        if clean or 'clean only' not in q: lines.append('    '+q)
                    if p.status()=='2' and not clean: lines.append('    Skip (keep data)')
                lines=[part for line in lines for part in [line[i:i+w-3] for i in range(0,len(line),w-3)]]
                cap=h-9
                offset=min(max(0,offset),max(0,len(lines)-cap))
                render=['  \033[1;38;2;243;139;168mUninstall   /   Review removal\033[0m','']
                render.extend(escaped(s)[:w-2] for s in lines[offset:offset+cap])
                render+=['',f'  {offset+1}–{min(len(lines),offset+cap)} of {len(lines)}   ↑ ↓ scroll',
                         '  '+('☒' if clean else '☐')+' Remove configuration, cache and data',
                         f'  Known user files: ~{total/(1<<20):.1f} MiB',
                         f'  Space toggle   Uninstall {len(plans)} selected? [y/N]']
                write('\033[H\033[J'+'\r\n'.join(render))
                c=t.read(1)
                if c==b'\x1b':
                    if not select.select([fd],[],[],0.10)[0]: return None
                    if t.read(1)==b'[' and select.select([fd],[],[],0.10)[0]:
                        offset+={b'A':-1,b'B':1}.get(t.read(1),0)
                elif c in (b'n',b'N',b'\n',b'\r',b''): return None
                elif c==b' ': clean=not clean; offset=0
                elif c in (b'y',b'Y'):
                    return clean
        finally: termios.tcsetattr(fd,termios.TCSANOW,attrs)

def build(row,scope):
    try: return make(*row,scope)
    except (Refuse,OSError,ValueError,RuntimeError): return Plan(row[0],row[1],why='Unverified location')

def main():
    action,scope,mask,*fields=sys.argv[1:]
    if action=='headroom':
        print(headroom_layout())
        return
    rows=[(k,l,m,d.split()) for k,l,m,d in zip(*[iter(fields)]*4)]
    if not rows or len(rows)*4!=len(fields): raise Refuse('Invalid catalog')
    if action=='scan':
        print(''.join(build(r,scope).status() for r in rows))
        return
    if action=='before':
        print(json.dumps(snapshot(rows[int(mask)],scope)))
        return
    if action=='after':
        manifest(rows[int(mask)],scope,os.environ['SETUP_BEFORE'])
        return
    if action!='remove' or not re.fullmatch('[01]+',mask) or len(mask)!=len(rows): raise Refuse('Invalid selection')
    REMOVING.update(row[0] for row,bit in zip(rows,mask) if bit=='1')
    pairs=[(row,build(row,scope)) for row,bit in zip(rows,mask) if bit=='1']
    if not pairs or any(p.status() not in ('1','2') for _,p in pairs): return 42
    clean=preview([p for _,p in pairs])
    if clean is None: return 42
    print('\033[H\033[J\033[?25h  Removing selected applications…',flush=True)
    if any(p.packages or p.pkgconfig or p.sources or p.method in ('Snap','Zsh bundle') for _,p in pairs):
        if subprocess.call(['/usr/bin/sudo','-v']): return 1
    logdir=safe('.local/state/ubuntu-setup/logs')
    logdir.mkdir(mode=0o700,parents=True,exist_ok=True)
    errors=ok=skipped=0
    before=shutil.disk_usage(HOME).free
    with tempfile.NamedTemporaryFile(dir=logdir,prefix='remove-',mode='w',delete=False) as log:
        for row,p in sorted(pairs,key=lambda x: -1 if x[1].key=='chatgpt' else int(x[1].key in ('git','node','curl','fzf','uv'))):
            if p.status()=='2' and not clean:
                skipped+=1; continue
            try:
                global DB
                DB=inventory()
                if build(row,scope)!=p: raise Refuse('Plan changed. Scan again.')
                one_plan(p,clean)
                DB=inventory()
                remaining=build(row,scope)
                if remaining.status() in ('1','3') or clean and remaining.status()=='2': raise Refuse('Remaining components. Review before retrying.')
                msg='✓ '+p.label+' removed'
                ok+=1
            except (OSError,Refuse,ValueError,RuntimeError) as ex:
                errors+=1
                msg='× '+p.label+' · '+escaped(str(ex))
            print(msg,flush=True); print(msg,file=log)
        diff=shutil.disk_usage(HOME).free-before
        print(f'{ok} removed · {skipped} skipped · {errors} failed   Home free space Δ {diff/(1<<20):+.1f} MiB')
        print('Log:',log.name)
    return int(bool(errors))

try: sys.exit(main())
except KeyboardInterrupt: sys.exit(130)
except (Refuse,OSError,ValueError,RuntimeError) as ex:
    print('Stopped:',escaped(str(ex)),file=sys.stderr); sys.exit(1)

PY52
}
scan() {
  local i states='' needs=0 src=0
  for i in "${!titles[@]}"; do probe "$i"; states+=$?; done
  has npm || needs=1
  bad_source && src=1
  local removals
  if [[ -x /usr/bin/python3 ]] && removals=$(manage scan 0); then :
  else removals=${states//?/0}; echo "Uninstall unavailable. Check system Python 3." >&2; fi
  echo "US5 $states $needs $src $removals"
}
run_item() {
  local i=$1 deps=()
  read -ra deps <<< "${bundles[i]}"
  ensure_apt "${deps[@]}" || return 1
  "${installers[i]}" "$i" || return 1
  case ${installers[i]} in
    install_uv|install_pnpm|hermes_install|install_opencode|install_claude|install_codex|install_9router|install_headroom) shell_paths 1 0 || return 1 ;;
  esac
  hash -r
  probe "$i"
}
spin() {
  local n=0 f='⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏'
  while :; do printf '\r%s %s' "${f:n:1}" "$1"; n=$(((n+1)%10)); sleep .13; done
}
finish_spin() {
  if [[ -n ${spid:-} ]]; then
    kill "$spid" 2>/dev/null; wait "$spid" 2>/dev/null
    spid=''; printf '\r\033[K'
  fi
}
apply() {
  local i total=0 pos=0 ok=0 skip=0 failed=() rc logdir log label
  [[ $mask =~ ^[01]+$ && ${#mask} == ${#titles[@]} ]] || die 'Invalid selection'
  for i in "${!titles[@]}"; do
    if [[ ${mask:i:1} == 1 ]]; then ((total+=1)); fi
  done
  ((total)) || return 0
  logdir="${XDG_STATE_HOME:-$HOME/.local/state}/ubuntu-setup"
  mkdir -p "$logdir" || return 1
  log=$(mktemp "$logdir/installation-XXXXXXXX.log") || return 1
  work=$(mktemp -d "${TMPDIR:-/tmp}/ubuntu-setup.XXXXXXXX") || return 1
  trap 'finish_spin; rm -rf -- "$work"' EXIT
  trap 'exit 130' INT TERM HUP
  chmod 711 "$work" || return 1
  printf '\nUbuntu Setup   /   %s@%s\nLog: %s\n\n' "$me" "$(hostname)" "$log"
  for i in "${!titles[@]}"; do
    [[ ${mask:i:1} == 1 ]] || continue
    ((pos+=1))
    label="${titles[i]}"
    printf '\n[%d/%d] %s\n' "$pos" "$total" "$label" >> "$log"
    probe "$i"; rc=$?
    if ((rc==0)); then
      printf '✓ %s   Already installed\n' "$label"; ((skip+=1)); continue
    fi
    if ((rc==3)); then
      printf '– %s   Existing setup protected\n' "$label"; failed+=("$label"); continue
    fi
    # Prime the credential prompt before redirecting package output to the log.
    local need_sudo=0 dep deps=()
    read -ra deps <<< "${bundles[i]}"
    for dep in "${deps[@]}"; do pkg "$dep" || need_sudo=1; done
    case ${installers[i]} in
      install_chatgpt|install_chrome|install_one|install_roxy|install_docker) need_sudo=1 ;;
      install_codex) codex_sandbox || need_sudo=1 ;;
      install_headroom|install_9router) router_linger || need_sudo=1 ;;
      install_ghost) has ghostty || need_sudo=1 ;;
      install_zsh) if [[ $scope != --fonts && $scope != --updater-only && $(getent passwd "$me" | cut -d: -f7) != */zsh ]]; then need_sudo=1; fi ;;
    esac
    if ((need_sudo)); then sudo -v || return 1; fi
    if [[ -t 1 ]]; then spin "[$pos/$total] $label" & spid=$!; fi
    local before
    before=$(manage before "$i" 2>>"$log") || before=''
    run_item "$i" </dev/null >>"$log" 2>&1; rc=$?
    if ((rc==0)); then
      if [[ -z $before ]] || ! SETUP_BEFORE="$before" manage after "$i" >>"$log" 2>&1; then
        echo "Warning: no verified manifest for $label." >&2
      fi
    fi
    finish_spin
    if ((rc==0)); then
      if [[ ${ids[i]} == codex ]]; then echo 'Restart an existing Codex background server using /daemon.'; fi
      ((ok+=1)); printf '✓ %s   Installed\n' "$label"
    else
      failed+=("$label"); printf '× %s   Failed, see log\n' "$label"
    fi
  done
  printf '\n%d installed   %d skipped   %d failed\n' "$ok" "$skip" "${#failed[@]}"
  if [[ ${index[docker]+found} && $grant == 1 ]]; then
    i=${index[docker]}
    [[ ${mask:i:1} == 1 ]] && echo 'Sign in again for new Docker permissions.'
  fi
  ((switched)) && echo 'Start a new login session to use Zsh.'
  if ((skip || ok)); then
    echo 'Open a new terminal to load any updated shell settings.'
  fi
  if ((${#failed[@]})); then printf '  × %s\n' "${failed[@]}"; return 1; fi
  return 0
}
target_main() {
  local ID VERSION_ID
  source /etc/os-release || return 1
  [[ $ID == ubuntu && $VERSION_ID == 24.04 && $(dpkg --print-architecture) == amd64 ]] || die 'Target must be Ubuntu 24.04 amd64.'
  ((EUID!=0)) || die 'Run as a normal user, without sudo.'
  export PATH="$HOME/.local/bin:$PATH:/snap/bin:$HOME/.local/share/pnpm:$HOME/.opencode/bin"
  if [[ $1 == scan ]]; then
    check=1
    load_nvm || :
    scan
  elif [[ $1 == remove ]]; then
    check=1
    load_nvm || :
    manage remove "$mask"
  else
    check=0
    if [[ ${index[codex]+x} && ${mask:${index[codex]}:1} == 1 ]] || [[ ${index[node]+x} && ${mask:${index[node]}:1} == 1 ]] || [[ ${index[pnpm]+x} && ${mask:${index[pnpm]}:1} == 1 ]] || [[ ${index[9router]+x} && ${mask:${index[9router]}:1} == 1 ]]; then load_nvm || :; fi
    apply
  fi
}

# ── Local UI. SSH runs only the target helpers. Use a private multiplexed session.
self=${BASH_SOURCE[0]}
scratch='' link='' active=0
leave_screen() {
  if ((active)); then
    stty "$tty_state" <&7 2>/dev/null
    printf '\033[0m\033[?25h\033[?1049l'
    active=0
  fi
}
cleanup() {
  leave_screen
  if [[ -n $link && -S $link ]]; then ssh -S "$link" -O exit -- "$target" >/dev/null 2>&1 || :; fi
  if [[ -n $scratch ]]; then rm -rf -- "$scratch"; fi
}
tempdir() {
  [[ -n $scratch ]] || scratch=$(mktemp -d "${TMPDIR:-/tmp}/ubuntu-ui.XXXXXXXX") || die 'Cannot create private temporary directory'
}
connect() {
  tempdir
  link=$scratch/ssh
  ssh -M -S "$link" -o ControlPersist=600 -o ConnectTimeout=20 -o ServerAliveInterval=30 -fN -- "$target" || die 'SSH connection failed'
}
execute() {
  local action=$1 tty=-T payload
  if [[ -z $target ]]; then (target_main "$action"); return $?; fi
  [[ $action == apply || $action == remove ]] && tty=-tt
  payload=$(gzip -c < "$self" | base64 -w0) || return 1
  # Arguments in opts are fixed switches from the parser. mask consists of bits only.
  ssh "$tty" -S "$link" -o BatchMode=yes -o ServerAliveInterval=30 -- "$target" "bash -c 'data=\$(printf %s \"\$1\" | base64 -d | gzip -dc) || exit 1; shift; exec bash /dev/fd/3 \"\$@\" 3<<<\"\$data\"' setup $payload ${opts[*]} --worker-$action ${mask:-0}"
}
gum_setup() {
  gum_bin=$(type -P gum) && return 0
  [[ $(uname -sm) == 'Linux x86_64' ]] || return 1
  tempdir
  local archive=gum_0.17.0_Linux_x86_64.tar.gz
  local sha=69ee169bd6387331928864e94d47ed01ef649fbfe875baed1bbf27b5377a6fdb
  local url="https://github.com/charmbracelet/gum/releases/download/v0.17.0/$archive"
  printf 'Preparing temporary Gum 0.17.0…\n'
  if has curl; then
    curl -q -fsSL --connect-timeout 8 --max-time 40 --proto '=https' --proto-redir '=https' "$url" -o "$scratch/gum.tgz" || return 1
  elif has wget; then
    wget --https-only -q -T 15 -t 1 -O "$scratch/gum.tgz" "$url" || return 1
  else return 1; fi
  printf '%s  %s\n' "$sha" "$scratch/gum.tgz" | sha256sum --check --status - || { echo 'Gum checksum mismatch. Download discarded.' >&2; return 1; }
  tar -xOzf "$scratch/gum.tgz" --wildcards '*/gum' > "$scratch/gum" || return 1
  chmod 700 "$scratch/gum" && "$scratch/gum" --version >/dev/null || return 1
  gum_bin=$scratch/gum
}
read_inventory() {
  local result i rc
  printf 'Scanning %s…\n' "$location" >&2
  result=$(execute scan) || die 'Inventory failed'
  result=${result##*$'\n'}
  [[ $result =~ ^US5[[:space:]]([012345]+)[[:space:]]([01])[[:space:]]([01])[[:space:]]([0123]+)$ ]] || die 'Unexpected inventory response'
  states=${BASH_REMATCH[1]}; no_npm=${BASH_REMATCH[2]}; invalid_src=${BASH_REMATCH[3]}; removal=${BASH_REMATCH[4]}
  [[ ${#removal} == ${#titles[@]} ]] || die "Removal catalog mismatch"
  [[ ${#states} == ${#titles[@]} ]] || die 'Catalog mismatch'
  installed=0; protected=0; remaining=0
  for i in "${!titles[@]}"; do
    rc=${states:i:1}
    picked[i]=0; installs[i]=0; removals[i]=0
    case $rc in
      0) ((installed+=1)) ;;
      3) ((protected+=1)) ;;
      *) ((remaining+=1)) ;;
    esac
  done
  return 0
}
report() {
  local last='' i names=(Installed Missing Partial Protected Migrate Duplicate)
  printf 'Ubuntu Setup  /  Ubuntu 24.04 amd64  /  %s\n' "$location"
  for i in "${!titles[@]}"; do
    if [[ ${groups[i]} != "$last" ]]; then last=${groups[i]}; printf '\n%s\n' "$last"; fi
    if [[ ${removal:i:1} == 2 ]]; then printf '  %-11s %s\n' Leftovers "${titles[i]}"; continue; fi
    printf '  %-11s %s\n' "${names[${states:i:1}]}" "${titles[i]}"
  done
  printf '\n%d installed   %d missing or partial   %d protected\n' "$installed" "$remaining" "$protected"
  ((invalid_src)) && echo 'Found an invalid 1Browser source pointing to Google.'
  return 0
}

# Gum styles are cached. Bash owns the viewport so headings and complete rows
# cannot be toggled and confirmation stays in the same footer.
declare -A headings
paint() {
  local color=$1 message=$2 fallback=$3 out
  if [[ -n $gum_bin ]] && out=$(CLICOLOR_FORCE=1 "$gum_bin" style --bold --foreground "$color" "$message" 2>/dev/null) && [[ -n $out ]]; then
    printf '%s' "$out"
  else printf '%s%s%s' "$fallback" "$message" "$reset"; fi
}
palette() {
  reset=$'\033[0m'; green=$'\033[38;2;166;227;161m'; lavender=$'\033[38;2;180;190;254m'
  muted=$'\033[38;2;147;153;178m'; peach=$'\033[38;2;250;179;135m'; mauve=$'\033[38;2;203;166;247m'
  text=$'\033[38;2;205;214;244m'; focus=$'\033[48;2;49;50;68m'
  local group
  banner=$(paint '#CBA6F7' 'Ubuntu Setup' "$mauve")
  for group in "${groups[@]}"; do
    if [[ ! ${headings[$group]+x} ]]; then headings[$group]=$(paint '#FAB387' "${group^^}" "$peach"); fi
  done
}
uninstall=0
declare -a installs removals visible
selectable() {
  if ((uninstall)); then [[ ${removal:$1:1} == [12] ]]; else [[ ${states:$1:1} == [1245] ]]; fi
}
view_rows() {
  local i
  visible=()
  for i in "${!titles[@]}"; do
    if ((!uninstall)) || [[ ${removal:i:1} != 0 ]]; then visible+=("$i"); fi
  done
  cursor=0; top=0
  for i in "${!visible[@]}"; do
    if selectable "${visible[i]}"; then cursor=$i; break; fi
  done
  if ((cursor>6)); then top=$((cursor-3)); fi
}
selected() { [[ -n ${index[$1]+x} && ${picked[${index[$1]}]} == 1 ]]; }
count_selection() {
  count=0; mask=''
  local x
  for x in "${picked[@]}"; do ((count+=x)); mask+=$x; done
}
all_rows() {
  local i
  for i in "${!titles[@]}"; do if selectable "$i"; then picked[i]=$1; fi; done
}
key_read() {
  local c='' suffix='' part=''
  key=''
  IFS= read -rsn1 -u7 c || { key=exit; return; }
  case $c in
    $'\033')
      if ! IFS= read -rsn1 -t .10 -u7 part; then key=esc; return; fi
      [[ $part == '[' || $part == O ]] || return
      while IFS= read -rsn1 -t .08 -u7 part; do
        suffix+=$part
        [[ $part == [a-zA-Z~] || ${#suffix} -gt 8 ]] && break
      done
      case $suffix in A) key=up;; B) key=down;; H|1~) key=home;; F|4~) key=end;; 5~) key=pgup;; 6~) key=pgdown;; esac ;;
    $'\t') key=tab ;;
    '') key=enter ;;
    ' ') key=space ;;
    *) key=${c,,} ;;
  esac
}
# Calculate the visible list with a category heading even in the middle of a group.
draw() {
  local j modebar red=$'\033[38;2;243;139;168m'
  local rows cols cap i used last group mark fg label here line flag body='' start endpos
  local warn='' hint='' help='' info='' short=''
  read -r rows cols < <(stty size <&7)
  rows=${rows:-24}; cols=${cols:-80}
  if ((rows<13 || cols<46)); then
    printf '\033[H\033[JResize to 46 x 13 or larger. Esc exits.'
    small=1; return
  fi
  small=0
  ((cols>82)) && cols=82
  count_selection
  cap=$((rows-10))
  if ((cursor<top)); then top=$cursor; fi
  endpos=0
  while ((${#visible[@]})); do
    used=0; last=''; endpos=$top
    for ((j=top;j<${#visible[@]};j++)); do
      i=${visible[j]}
      group=${groups[i]}
      if [[ $group != "$last" ]]; then ((used+=1)); last=$group; fi
      ((used+=1))
      ((used>cap)) && break
      endpos=$((j+1))
    done
    ((cursor<endpos)) && break
    ((top+=1))
  done
  last=''; used=0
  for ((j=top;j<endpos;j++)); do
    i=${visible[j]}
    group=${groups[i]}
    if [[ $group != "$last" ]]; then
      body+="  ${headings[$group]}$reset"$'\033[K\n'
      last=$group; ((used+=1))
    fi
    here=' '; flag=''; label=${titles[i]}
    if ((uninstall)); then
      if [[ ${removal:i:1} == 3 ]]; then mark='–'; fg=$muted; label+=' · protected'
      elif ((picked[i])); then mark='☒'; fg=$red
      else mark='☐'; fg=$muted; fi
      if [[ ${removal:i:1} == 2 ]]; then label+=' · leftovers'; fi
    else
    case ${states:i:1} in
      0) mark='✓'; fg=$green ;;
      3) mark='–'; fg=$muted; label+=' · protected' ;;
      *) if ((picked[i])); then mark='☒'; fg=$lavender; else mark='☐'; fg=$muted; fi
         case ${states:i:1} in
           2) if [[ ${ids[i]} =~ ^(9router|headroom|codex)$ ]]; then label+=' · repair'; else label+=' · partial'; fi ;;
           4) label+=' · migrate' ;;
           5) label+=' · duplicate' ;;
         esac ;;
    esac
    fi
    if ((cursor==j)); then here='❯'; flag=$focus; fi
    printf -v line ' %s%s%s %s%s %s%-*.*s%s' "$flag" "$mauve" "$here" "$fg" "$mark" "$fg" "$((cols-8))" "$((cols-8))" "$label" "$reset"
    body+="$line"$'\033[K\n'; ((used+=1))
  done
  while ((used<cap)); do body+=$'\033[K\n'; ((used+=1)); done
  if selected chatgpt && ((!uninstall)); then hint='ChatGPT Desktop download ~516 MiB. Size may vary.'; fi
  if selected docker && ((grant)); then warn='Docker group grants root-level access.'; fi
  if selected zsh && [[ $scope != --fonts && $scope != --updater-only ]]; then
    hint='Zsh becomes your login shell.'
  fi
  if ((confirm)); then
    if ((invalid_src)); then hint="Invalid 1Browser APT source may be disabled."; fi
    for i in "${!titles[@]}"; do
      if [[ ${picked[i]} == 1 && ${states:i:1} == [45] ]]; then hint="Migrate npm tools and remove verified old copies."; fi
    done
    if selected headroom && [[ ${states:${index[uv]}:1} != 0 ]]; then hint='Headroom also installs uv.'; fi
    help="Install $count selected items? [y/N]"
    info='Y install   N / Enter / Esc return'
  else
    help='↑↓ Move   Space Toggle   A All   D Clear'
    info='Enter Review   Esc Exit   Home / End Jump'
    if ((remaining==0)); then help='Nothing to install. Esc to exit.'; fi
  fi
  modebar="$lavender[ Install ]$muted   Uninstall"
  if ((uninstall)); then
    modebar="$muted Install   $red[ Uninstall ]"
    warn='No Select All. Review before deleting.'
    hint='Clean by default · Space in preview to keep data'
    help='↑↓ Move   Space Toggle   D Clear'
    info='Tab Install   Enter Review   Esc Exit'
    if (( ! ${#visible[@]} )); then warn='No removable apps detected.'; fi
  elif ((!confirm)); then info='Tab Uninstall   Enter Review   Esc Exit'; fi
  [[ -n $notice ]] && info=$notice
  short="Ubuntu 24.04 · amd64 · $location"
  local out
  printf -v out '\033[H  %s%s  %sv5.8.1%s\033[K\n  %s%.*s%s\033[K\n  %s%s\033[K\n%s\033[K\n  %s%d installed  %s%d selected  %s%d/%d%s\033[K\n  %s%.*s%s\033[K\n  %s%.*s%s\033[K\n  %s%.*s%s\033[K\n  %s%.*s%s\033[J' \
    "$banner" "$reset" "$muted" "$reset" "$muted" "$((cols-3))" "$short" "$reset" "$modebar" "$reset" "$body" \
    "$green" "$installed" "$lavender" "$count" "$muted" "$((${#visible[@]} ? cursor+1 : 0))" "${#visible[@]}" "$reset" \
    "$peach" "$((cols-3))" "$warn" "$reset" "$peach" "$((cols-3))" "$hint" "$reset" \
    "$text" "$((cols-3))" "$help" "$reset" "$muted" "$((cols-3))" "$info" "$reset"
  printf '%s' "$out"
}
checklist() {
  local cursor=0 top=0 confirm=0 key='' notice='' small=0 count=0
  local last_i=0 last_r=0 result=0 idx
  view_rows
  exec 7<>/dev/tty || return 1
  tty_state=$(stty -g <&7) || return 1
  active=1
  printf '\033[?1049h\033[?25l\033[2J'
  stty -echo -icanon min 1 time 0 <&7
  trap 'draw' WINCH
  while :; do
    draw
    key_read
    notice=''
    [[ $key == exit ]] && return 1
    if ((small)); then [[ $key == esc ]] && return 1; continue; fi
    if ((confirm)); then
      case $key in y) return 0 ;; n|enter|esc) confirm=0 ;; esac
      continue
    fi
    case $key in
      esc|q) return 1 ;;
      tab)
        if ((uninstall)); then
          removals=("${picked[@]}"); picked=("${installs[@]}"); last_r=$cursor
          uninstall=0; view_rows; cursor=$last_i
        else
          installs=("${picked[@]}"); picked=("${removals[@]}"); last_i=$cursor
          uninstall=1; view_rows; cursor=$last_r
        fi
        top=0 ;;
      up) ((cursor>0)) && ((cursor-=1)) ;;
      down) ((cursor+1<${#visible[@]})) && ((cursor+=1)) ;;
      home) cursor=0 ;;
      end) ((${#visible[@]})) && cursor=$((${#visible[@]}-1)) ;;
      pgup) cursor=$((cursor>8 ? cursor-8 : 0)) ;;
      pgdown) ((${#visible[@]})) && cursor=$((cursor+8<${#visible[@]} ? cursor+8 : ${#visible[@]}-1)) ;;
      a) if ((!uninstall)); then all_rows 1; fi ;;
      d) all_rows 0 ;;
      space)
        ((${#visible[@]})) || continue
        idx=${visible[cursor]}
        if selectable "$idx"; then picked[idx]=$((1-picked[idx])); else notice='Already installed or protected.'; fi ;;
      enter)
        if ((count==0)); then notice='Nothing selected.'; continue; fi
        if ((uninstall)); then
          trap - WINCH
          stty "$tty_state" <&7
          printf '\033[H\033[JPreparing removal preview…'
          execute remove; result=$?
          if ((result != 42)); then
            printf '\nPress Enter to rescan or Esc to exit.'
            stty -echo -icanon min 1 time 0 <&7
            key_read
            if [[ $key == esc || $key == exit ]]; then return 2; fi
            read_inventory
            last_i=0; last_r=0; view_rows
          fi
          printf '\033[?25l'
          stty -echo -icanon min 1 time 0 <&7
          trap 'draw' WINCH
          continue
        fi
        if selected 9router && ((no_npm)) && ! selected node; then notice='Select Node.js first. 9Router needs npm.'; continue; fi
        if selected pnpm && ((no_npm)) && ! selected node; then notice='Select Node.js first. pnpm needs npm.'; continue; fi
        confirm=1 ;;
    esac
  done
}
main() {
  while (($#)); do
    case $1 in
      --help|-h) usage; return ;;
      --remote)
        [[ -z $target && ${2:-} =~ ^[a-zA-Z0-9_][a-zA-Z0-9_.-]*@[a-zA-Z0-9][a-zA-Z0-9.-]*$ ]] || die 'Use --remote user@host'
        target=$2; shift 2; continue ;;
      --check) check=1; shift; continue ;;
      --menu|--all) shift; continue ;;
      --no-docker) docker=0 ;;
      --no-docker-group) grant=0 ;;
      --no-zsh) allow_zsh=0 ;;
      --zsh-only|--fonts|--updater-only) scope=$1 ;;
      --fix-path) fix_path=1 ;;
      --worker-scan|--worker-apply|--worker-remove)
        [[ $self == /dev/fd/3 && $# == 2 && ${2:-} =~ ^[01]+$ ]] || die 'Internal switch'
        worker=${1#--worker-}; mask=$2; break ;;
      *) die "Unknown option $1" ;;
    esac
    opts+=("$1"); shift
  done
  if [[ $scope != normal && $scope != --fonts && $allow_zsh == 0 ]]; then die 'Conflicting Zsh switches'; fi
  catalog
  if [[ -n $worker ]]; then target_main "$worker"; return $?; fi
  location=Local
  trap cleanup EXIT
  trap 'exit 130' INT TERM HUP
  if ((!check)) && [[ ! -t 1 || ! -t 0 ]]; then die 'Interactive terminal required. Use --check to print an inventory.'; fi
  if [[ -n $target ]]; then location="SSH $target"; connect; fi
  read_inventory
  if ((check)); then report; return; fi
  gum_bin=''
  gum_setup || { gum_bin=''; echo 'Gum unavailable. Using the built-in Bash interface.' >&2; }
  palette
  checklist || { leave_screen; return 0; }
  trap - WINCH
  leave_screen
  exec 7>&-
  execute apply
}
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then main "$@"; fi
