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
