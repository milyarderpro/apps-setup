#!/usr/bin/env bash
# Disposable GitHub-hosted Ubuntu VM only. Never launch a real router in CI.
set -Eeo pipefail
[[ ${GITHUB_ACTIONS:-} == true && ${RUNNER_ENVIRONMENT:-} == github-hosted ]] || exit 2
account=appsbootfixture
sudo mkdir /var/empty-appssetup
sudo useradd -m -k /var/empty-appssetup -s /bin/bash "$account"
uid=$(id -u "$account")
home="/home/$account"
trap 'sudo journalctl -b "_UID=$uid" --no-pager -n 50 || true; sudo systemctl status "user@$uid.service" --no-pager || true' ERR
trap 'sudo loginctl disable-linger "$account"; sudo systemctl stop "user@$uid.service"' EXIT
sudo install -m644 ubuntu-setup.sh "$home/setup.sh"
# Skip the Ubuntu GPG SSH socket startup helper on this disposable CI account only.
sudo -Hu "$account" mkdir -p "$home/.config/systemd/user"
sudo -Hu "$account" ln -s /dev/null "$home/.config/systemd/user/gpg-agent-ssh.socket"
sudo loginctl enable-linger "$account"
sudo systemctl start "user@$uid.service"
as_user() {
  sudo -Hu "$account" env XDG_CONFIG_HOME="$home/.config" XDG_RUNTIME_DIR="/run/user/$uid" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" bash -e || { sudo journalctl -b "_UID=$uid" --no-pager -n 40; return 1; }
}
as_user <<'SETUP'
source "$HOME/setup.sh"
cd "$HOME"
export PATH="$HOME/.local/bin:$PATH"
mkdir -p "$HOME/.local/bin" "$HOME/.local/lib/node_modules/9router"
mkdir -p "$HOME/.nvm"
cat > "$HOME/.nvm/nvm.sh" <<'NVM'
nvm() {
  [[ $NVM_DIR == "$HOME/.nvm" && $* == 'use --silent default' ]] || return 1
  export TEST_RUNTIME_READY=yes
}
NVM
cat > "$HOME/.local/lib/node_modules/9router/cli.js" <<'STUB'
#!/usr/bin/python3
import socket, sys, os
assert os.environ["TEST_RUNTIME_READY"] == "yes"
print(sys.argv,flush=True)
assert sys.argv[1:] == ['--tray','--skip-update','--no-browser','--host','127.0.0.1','--port','20128']
with socket.socket() as sock:
    sock.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
    sock.bind(('127.0.0.1',20128))
    sock.listen()
    while True:
        conn,_=sock.accept()
        with conn:
            if conn.recv(4096):
                conn.sendall(b'HTTP/1.0 200 OK\r\nContent-Length: 2\r\n\r\nOK')
STUB
chmod +x "$HOME/.local/lib/node_modules/9router/cli.js"
ln -s ../lib/node_modules/9router/cli.js "$HOME/.local/bin/9router"
# Only exercise the existing-package path. Never invoke npm.
npm() { exit 1; }
node() { exit 1; }
router_linger
install_9router || { systemctl --user status apps-setup-9router.service --no-pager; exit 1; }
check_9router
systemd-analyze --user verify "$router_unit"
SETUP
# Recreate the entire user manager without a desktop or SSH login.
sudo systemctl restart "user@$uid.service"
as_user <<'CHECK'
source "$HOME/setup.sh"
cd "$HOME"
for i in {1..30}; do
  if check_9router && curl -fsS http://127.0.0.1:20128/ >/dev/null; then exit 0; fi
  sleep 1
done
systemctl --user status apps-setup-9router.service
exit 1
CHECK
