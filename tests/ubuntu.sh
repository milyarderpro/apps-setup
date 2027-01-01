#!/usr/bin/env bash
# Runs inside a fresh Ubuntu container with no host home, tokens or Docker socket.
set -euo pipefail
[[ -e /.dockerenv && ${APPS_SETUP_TEST:-} == isolated ]] || exit 2
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -yqq --no-install-recommends sudo python3-pexpect openssh-server ca-certificates >/dev/null
useradd -m -s /bin/bash tester
echo 'tester ALL=(ALL) NOPASSWD: ALL' > /etc/sudoers.d/fixture
mkdir -p /run/sshd
printf '#!/bin/bash\necho "${!#}"\n' >/usr/local/bin/gum
chmod 755 /usr/local/bin/gum
runuser -u tester -- bash -ec '
  mkdir -m700 ~/.ssh
  ssh-keygen -q -t ed25519 -N "" -f ~/.ssh/id_ed25519
  cp ~/.ssh/id_ed25519.pub ~/.ssh/authorized_keys
  printf "Host fixture\n  HostName 127.0.0.1\n  BatchMode yes\n  StrictHostKeyChecking accept-new\n" >~/.ssh/config
'
/usr/sbin/sshd -o ListenAddress=127.0.0.1 -o PasswordAuthentication=no
runuser -u tester -- python3 tests/ubuntu.py --remote
runuser -u tester -- python3 tests/ubuntu.py

# Exercise the RoxyBrowser installer with a harmless local package, never vendor code.
runuser -u tester -- bash -e <<'FIXTURE'
source ubuntu-setup.sh
work=$(mktemp -d)
chmod 711 "$work"
mkdir -p "$work/pkg/DEBIAN"
export ROXYBROWSER_DEB="$work/fixture.deb"
build_fixture() {
  printf 'Package: %s\nVersion: 1.0\nArchitecture: %s\nMaintainer: Test <test@example.org>\nDescription: Empty test fixture\n' "$1" "$2" >"$work/pkg/DEBIAN/control"
  dpkg-deb --root-owner-group -b "$work/pkg" "$ROXYBROWSER_DEB"
}
build_fixture unexpected amd64
if install_roxy; then exit 1; fi
build_fixture roxybrowser arm64
if install_roxy; then exit 1; fi
build_fixture roxybrowser amd64
refreshed=1
install_roxy
check_roxy
mkdir -p ~/.config/RoxyBrowser ~/.cache/roxybrowser
touch ~/.config/RoxyBrowser/settings ~/.cache/roxybrowser/data
rm -rf -- "$work"
FIXTURE
runuser -u tester -- python3 - <<'PY'
import pexpect
from pathlib import Path
for keep in (True,False):
    c=pexpect.spawn('/bin/bash',['-c','source ubuntu-setup.sh; add_custom roxy RoxyBrowser check_roxy install_roxy; manage remove 1'],encoding='utf-8',timeout=60,dimensions=(40,100))
    c.expect_exact('~/.config/RoxyBrowser')
    if keep:
        c.expect_exact('APT roxybrowser')
        c.expect_exact('[y/N]')
        c.send(' ')
        c.expect_exact('☐ Remove configuration')
    c.expect_exact('[y/N]')
    c.send('y')
    c.expect_exact('1 removed')
    c.expect(pexpect.EOF)
    for f in ['.config/RoxyBrowser/settings','.cache/roxybrowser/data']:
        assert (Path.home()/f).exists()==keep
PY
runuser -u tester -- bash -c 'source ubuntu-setup.sh; ! check_roxy'

# Local package and CLI fixtures, no OpenAI downloads or login in CI.
runuser -u tester -- bash -e <<'FIXTURE'
source ubuntu-setup.sh
export PATH="$HOME/.local/bin:$PATH"
work=$(mktemp -d)
chmod 711 "$work"
mkdir -p "$work/pkg/DEBIAN" "$work/pkg/usr/bin" "$work/pkg/usr/share/applications"
printf '#!/bin/sh\nexit 1\n' >"$work/pkg/usr/bin/chatgpt"
chmod 755 "$work/pkg/usr/bin/chatgpt"
touch "$work/pkg/usr/share/applications/chatgpt.desktop"
fetch() {
  case "$1" in
    https://persistent.oaistatic.com/*/chatgpt_amd64.deb)
      printf 'Package: %s\nVersion: 1.0\nArchitecture: %s\nMaintainer: Test <test@example.org>\nDescription: Desktop fixture\n' "$package" "$arch" >"$work/pkg/DEBIAN/control"
      dpkg-deb --root-owner-group -b "$work/pkg" "$2" ;;
    https://chatgpt.com/codex/install.sh)
      cat >"$2" <<'INSTALL'
set -e
test "$CODEX_NON_INTERACTIVE" = 1
root="$HOME/.codex/packages/standalone"
mkdir -p "$HOME/.local/bin" "$root/releases/test/bin"
printf '#!/bin/sh\ntest "$1" = --version\n' >"$root/releases/test/bin/codex"
chmod 755 "$root/releases/test/bin/codex"
ln -s "$root/releases/test" "$root/current"
ln -s "$root/current/bin/codex" "$HOME/.local/bin/codex"
INSTALL
      ;;
    *) return 1 ;;
  esac
}
refreshed=1
package=unexpected arch=amd64
if install_chatgpt; then exit 1; fi
package=chatgpt arch=arm64
if install_chatgpt; then exit 1; fi
arch=amd64
install_chatgpt
codex_sandbox() { :; } # Container isolates namespaces. Sandbox probes are tested separately.
install_codex
check_chatgpt
check_codex
mkdir -p ~/.config/Codex ~/.codex/worktrees/keep
touch ~/.config/Codex/Preferences ~/.codex/auth.json ~/.codex/worktrees/keep/project
rm -rf -- "$work"
FIXTURE
runuser -u tester -- python3 - <<'PY'
import pexpect
from pathlib import Path
command='source ubuntu-setup.sh; export PATH="$HOME/.local/bin:$PATH"; add_custom codex "Codex CLI" check_codex install_codex; add_custom chatgpt "ChatGPT Desktop + Codex" check_chatgpt install_chatgpt; manage remove 11'
c=pexpect.spawn('/bin/bash',['-c',command],encoding='utf-8',timeout=75,dimensions=(45,100))
c.logfile=__import__('sys').stdout
c.expect_exact('~/.codex/auth.json')
c.expect_exact('APT chatgpt')
c.expect_exact('[y/N]')
c.send('y')
c.expect_exact('2 removed')
c.expect(pexpect.EOF)
home=Path.home()
assert (home/'.codex/worktrees/keep/project').exists()
assert not (home/'.codex/auth.json').exists() and not (home/'.config/Codex').exists()
assert not (home/'.local/bin/codex').is_symlink() and not Path('/usr/bin/chatgpt').exists()
PY
