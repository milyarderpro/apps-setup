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
# Provision the enabled unit before starting this user's manager.
sudo setpriv --reuid="$uid" --regid="$(id -g "$account")" --clear-groups env -i HOME="$home" PATH=/usr/bin:/bin /bin/bash -e <<'SETUP'
source "$HOME/setup.sh"
cd "$HOME"
export PATH="$HOME/.local/bin:$PATH"
mkdir -p "$HOME/.local/bin" "$HOME/.local/lib/node_modules/9router"
mkdir -p "$HOME/.nvm"
cat > "$HOME/.nvm/nvm.sh" <<'NVM'
nvm() {
  [[ $NVM_DIR == "$HOME/.nvm" && $* == 'use --silent default' ]] || return 1
  export TEST_RUNTIME_READY=yes
  export PATH="$NVM_DIR/versions/node/v24/bin:$PATH"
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
prefix="$HOME/.nvm/versions/node/v24"
mkdir -p "$prefix/bin" "$prefix/lib/node_modules" "${router_unit%/*}/default.target.wants"
mv "$HOME/.local/lib/node_modules/9router" "$prefix/lib/node_modules/"
mv "$HOME/.local/bin/9router" "$prefix/bin/"
echo '{"name":"9router","bin":{"9router":"cli.js"}}' >"$prefix/lib/node_modules/9router/package.json"
printf '%s\n' '#!/bin/bash' '[[ $* == "prefix -g" ]] || exit 1' 'echo "$HOME/.nvm/versions/node/v24"' >"$prefix/bin/npm"
chmod +x "$prefix/bin/npm"
ln -s /bin/true "$prefix/bin/node"
router_service >"$router_unit"
ln -s "../${router_unit##*/}" "${router_unit%/*}/default.target.wants/"
cat >"$HOME/.local/bin/headroom" <<'PROXY'
#!/usr/bin/python3
import sys,os,http.server
assert sys.argv[1:]==['proxy','--host','127.0.0.1','--port','8787']
assert os.environ['HEADROOM_BEACON']=='off'
class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        assert self.path=='/livez'
        self.send_response(200)
        self.end_headers()
        self.wfile.write(b'{"service":"headroom-proxy","alive":true}')
http.server.HTTPServer(('127.0.0.1',8787),Handler).serve_forever()
PROXY
chmod +x "$HOME/.local/bin/headroom"
headroom_service >"$headroom_unit"
ln -s "../${headroom_unit##*/}" "${headroom_unit%/*}/default.target.wants/"
SETUP
sudo loginctl enable-linger "$account"
sudo systemctl start "user@$uid.service"
# Verify HTTP before running any command in a login session.
curl --retry 15 --retry-connrefused --retry-delay 1 --max-time 3 -fsS http://127.0.0.1:20128/
curl --retry 15 --retry-connrefused --retry-delay 1 --max-time 3 -fsS http://127.0.0.1:8787/livez
sudo -Hu "$account" env -i HOME="$home" USER="$account" PATH=/usr/bin:/bin NVM_DIR="$home/.nvm" XDG_CONFIG_HOME="$home/.config" XDG_RUNTIME_DIR="/run/user/$uid" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" bash -e <<'CHECK'
cd "$HOME"
source "$HOME/setup.sh"
source "$NVM_DIR/nvm.sh"
nvm use --silent default
check_9router
headroom_healthy
systemd-analyze --user verify "$router_unit" "$headroom_unit"
CHECK
