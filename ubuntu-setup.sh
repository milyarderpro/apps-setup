#!/usr/bin/env bash
# Ubuntu Setup 5.1 • Ubuntu 24.04 amd64 • Bash 5+
# Run as the account being configured. No sudo in front of this script.
set -o pipefail
usage() {
cat <<'USAGE'
Ubuntu Setup 5.1
  bash ubuntu-setup.sh [--remote user@host] [--check] [options]
  --check             Print the inventory without Gum, sudo or installation
  --no-docker         Exclude Docker
  --no-docker-group   Do not add the account to the privileged docker group
  --no-zsh            Exclude the Zsh bundle
  --zsh-only          Show only the Zsh bundle
  --fonts             MesloLGS NF only (run locally for the SSH client)
  --updater-only      Maintain zsh-update in an existing managed setup
  --fix-path          Include a separate shell PATH repair if needed
  --all, --menu       Open the checklist with missing items selected
  --help              Show this help
Up/Down move, Space toggles, A selects all, D clears. Enter then Y installs.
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
register() {
  [[ $1 =~ ^[a-z0-9][a-z0-9+._-]*$ && ! ${index[$1]+yes} ]] || die "Duplicate or invalid application ID: $1"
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

  category 'Web Browsers'
  add_custom chrome 'Google Chrome' check_chrome install_chrome 'curl ca-certificates'
  add_custom one '1Browser' check_one install_one 'curl ca-certificates'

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
check_pnpm() { has pnpm; }
check_hermes() { has hermes; }
# Use the official standalone installers under the target user. Never start login.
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
  fetch "$url" "$deb" || return 1
  name=$(dpkg-deb -f "$deb" Package) || return 1
  case "$expected/$name" in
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
    for path in "$NVM_DIR"/versions/node/v*/bin; do
      if [[ -x $path/node ]]; then export PATH="$PATH:$path"; fi
    done
    return 0
  fi
  . "$NVM_DIR/nvm.sh" --no-use || return 1
  nvm use --silent default >/dev/null 2>&1 || has node || nvm use --silent node >/dev/null 2>&1
  return 0
}
install_pnpm() {
  if ! has npm; then echo "npm unavailable. Check Node.js."; return 1; fi
  npm install --prefix "$HOME/.local" -g pnpm && pnpm -v
}
install_uv() {
  fetch https://astral.sh/uv/install.sh "$work/uv.sh" &&
  UV_NO_MODIFY_PATH=1 UV_INSTALL_DIR="$HOME/.local/bin" sh "$work/uv.sh" && uv --version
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
  case $rc in 0|1|2|3) return "$rc" ;; *) return 3 ;; esac
}
scan() {
  local i states='' needs=0 src=0
  for i in "${!titles[@]}"; do probe "$i"; states+=$?; done
  has npm || needs=1
  bad_source && src=1
  echo "US5 $states $needs $src"
}
run_item() {
  local i=$1 deps=()
  read -ra deps <<< "${bundles[i]}"
  ensure_apt "${deps[@]}" || return 1
  "${installers[i]}" "$i" || return 1
  case ${installers[i]} in
    install_uv|install_pnpm|hermes_install|install_opencode|install_claude) shell_paths 1 0 || return 1 ;;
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
      install_chrome|install_one|install_docker) need_sudo=1 ;;
      install_ghost) has ghostty || need_sudo=1 ;;
      install_zsh) if [[ $scope != --fonts && $scope != --updater-only && $(getent passwd "$me" | cut -d: -f7) != */zsh ]]; then need_sudo=1; fi ;;
    esac
    if ((need_sudo)); then sudo -v || return 1; fi
    if [[ -t 1 ]]; then spin "[$pos/$total] $label" & spid=$!; fi
    run_item "$i" </dev/null >>"$log" 2>&1; rc=$?
    finish_spin
    if ((rc==0)); then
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
  else
    check=0
    if [[ ${index[node]+x} && ${mask:${index[node]}:1} == 1 ]] || [[ ${index[pnpm]+x} && ${mask:${index[pnpm]}:1} == 1 ]]; then load_nvm || :; fi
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
  [[ $action == apply ]] && tty=-tt
  payload=$(base64 -w0 < "$self") || return 1
  # Arguments in opts are fixed switches from the parser. mask consists of bits only.
  ssh "$tty" -S "$link" -o BatchMode=yes -o ServerAliveInterval=30 -- "$target" "bash -c 'data=\$(printf %s \"\$1\" | base64 -d) || exit 1; shift; exec bash /dev/fd/3 \"\$@\" 3<<<\"\$data\"' setup $payload ${opts[*]} --worker-$action ${mask:-0}"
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
  [[ $result =~ ^US5[[:space:]]([0123]+)[[:space:]]([01])[[:space:]]([01])$ ]] || die 'Unexpected inventory response'
  states=${BASH_REMATCH[1]}; no_npm=${BASH_REMATCH[2]}; invalid_src=${BASH_REMATCH[3]}
  [[ ${#states} == ${#titles[@]} ]] || die 'Catalog mismatch'
  installed=0; protected=0; remaining=0
  for i in "${!titles[@]}"; do
    rc=${states:i:1}
    picked[i]=0
    case $rc in
      0) ((installed+=1)) ;;
      3) ((protected+=1)) ;;
      *) picked[i]=1; ((remaining+=1)) ;;
    esac
  done
  return 0
}
report() {
  local last='' i names=(Installed Missing Partial Protected)
  printf 'Ubuntu Setup  /  Ubuntu 24.04 amd64  /  %s\n' "$location"
  for i in "${!titles[@]}"; do
    if [[ ${groups[i]} != "$last" ]]; then last=${groups[i]}; printf '\n%s\n' "$last"; fi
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
selectable() { [[ ${states:$1:1} == [12] ]]; }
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
move_cursor() {
  local next=$((cursor+$1))
  while ((next>=0 && next<${#titles[@]})); do
    if selectable "$next" || ((remaining==0)); then cursor=$next; return; fi
    ((next+=$1))
  done
  # Allow scrolling past long runs of completed items at either edge.
  if ((cursor+$1>=0 && cursor+$1<${#titles[@]})); then ((cursor+=$1)); fi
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
    '') key=enter ;;
    ' ') key=space ;;
    *) key=${c,,} ;;
  esac
}
# Calculate the visible list with a category heading even in the middle of a group.
draw() {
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
  while :; do
    used=0; last=''; endpos=$top
    for ((i=top;i<${#titles[@]};i++)); do
      group=${groups[i]}
      if [[ $group != "$last" ]]; then ((used+=1)); last=$group; fi
      ((used+=1))
      ((used>cap)) && break
      endpos=$((i+1))
    done
    ((cursor<endpos)) && break
    ((top+=1))
  done
  last=''; used=0
  for ((i=top;i<endpos;i++)); do
    group=${groups[i]}
    if [[ $group != "$last" ]]; then
      body+="  ${headings[$group]}$reset"$'\033[K\n'
      last=$group; ((used+=1))
    fi
    here=' '; flag=''; label=${titles[i]}
    case ${states:i:1} in
      0) mark='✓'; fg=$green ;;
      3) mark='–'; fg=$muted; label+=' · protected' ;;
      *) if ((picked[i])); then mark='☒'; fg=$lavender; else mark='☐'; fg=$muted; fi
         [[ ${states:i:1} == 2 ]] && label+=' · partial' ;;
    esac
    if ((cursor==i)); then here='❯'; flag=$focus; fi
    printf -v line ' %s%s%s %s%s %s%-*.*s%s' "$flag" "$mauve" "$here" "$fg" "$mark" "$fg" "$((cols-8))" "$((cols-8))" "$label" "$reset"
    body+="$line"$'\033[K\n'; ((used+=1))
  done
  while ((used<cap)); do body+=$'\033[K\n'; ((used+=1)); done
  if selected docker && ((grant)); then warn='Docker group grants root-level access.'; fi
  if selected zsh && [[ $scope != --fonts && $scope != --updater-only ]]; then
    hint='Zsh becomes your login shell.'
  fi
  if ((confirm)); then
    if ((invalid_src)); then hint="Invalid 1Browser APT source may be disabled."; fi
    help="Install $count selected items? [y/N]"
    info='Y install   N / Enter / Esc return'
  else
    help='↑↓ Move   Space Toggle   A All   D Clear'
    info='Enter Review   Esc Exit   Home / End Jump'
    if ((remaining==0)); then help='Nothing to install. Esc to exit.'; fi
  fi
  [[ -n $notice ]] && info=$notice
  short="Ubuntu 24.04 · amd64 · $location"
  local out
  printf -v out '\033[H  %s%s  %sv5.1%s\033[K\n  %s%.*s%s\033[K\n\033[K\n%s\033[K\n  %s%d installed  %s%d selected  %s%d/%d%s\033[K\n  %s%.*s%s\033[K\n  %s%.*s%s\033[K\n  %s%.*s%s\033[K\n  %s%.*s%s\033[J' \
    "$banner" "$reset" "$muted" "$reset" "$muted" "$((cols-3))" "$short" "$reset" "$body" \
    "$green" "$installed" "$lavender" "$count" "$muted" "$((cursor+1))" "${#titles[@]}" "$reset" \
    "$peach" "$((cols-3))" "$warn" "$reset" "$peach" "$((cols-3))" "$hint" "$reset" \
    "$text" "$((cols-3))" "$help" "$reset" "$muted" "$((cols-3))" "$info" "$reset"
  printf '%s' "$out"
}
checklist() {
  local cursor=0 top=0 confirm=0 key='' notice='' small=0 count=0
  # Show the first pending item immediately, even on a nearly complete machine.
  if ((remaining)); then
    while ! selectable "$cursor"; do ((cursor+=1)); done
    if ((cursor>6)); then top=$((cursor-3)); fi
  fi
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
      up) move_cursor -1 ;;
      down) move_cursor 1 ;;
      home) cursor=0 ;;
      end) cursor=$((${#titles[@]}-1)) ;;
      pgup) cursor=$((cursor-8)); ((cursor<0)) && cursor=0 ;;
      pgdown) cursor=$((cursor+8)); ((cursor>=${#titles[@]})) && cursor=$((${#titles[@]}-1)) ;;
      a) all_rows 1 ;;
      d) all_rows 0 ;;
      space) if selectable "$cursor"; then picked[cursor]=$((1-picked[cursor])); else notice='Already installed or protected.'; fi ;;
      enter)
        if ((count==0)); then notice='No missing items selected.'; continue; fi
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
      --worker-scan|--worker-apply)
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
  if ! checklist; then leave_screen; echo 'Cancelled. No installation started.'; return 0; fi
  trap - WINCH
  leave_screen
  exec 7>&-
  execute apply
}
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then main "$@"; fi
