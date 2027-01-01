"""Offline lifecycle with a temporary HOME and stubbed system tools."""
import os,pexpect,subprocess,tempfile
from pathlib import Path

with tempfile.TemporaryDirectory() as tmp:
    home=Path(tmp).resolve()
    bin=home/'.local/bin'
    bin.mkdir(parents=True)
    env=dict(HOME=str(home),PATH=str(bin)+':/usr/bin:/bin',TMPDIR=str(home))
    script=home/'setup.sh'
    script.write_text(Path('ubuntu-setup.sh').read_text()
        .replace('HOME!=Path(ACCOUNT.pw_dir)','HOME!=Path('+repr(str(home))+')')
        .replace('DB=inventory()', 'DB={}')
        .replace('/usr/bin/sudo','/nonexistent-test-no-sudo')
        .replace('/proc/sys/kernel/apparmor_restrict_unprivileged_userns',str(home/'restrict'))
        .replace('/usr/share/apparmor/extra-profiles',str(home/'profiles'))
        .replace('/etc/apparmor.d',str(home/'apparmor'))
        .replace('/usr/bin/bwrap',str(bin/'bwrap')))
    init='''source "$HOME/setup.sh"
add_custom headroom "Headroom AI" check_headroom install_headroom
router_linger() { return 0; }
headroom_free() { return 0; }
headroom_healthy() { test -f "$HOME/running"; }
ensure_apt() { :; }
sudo() { case $1 in cp) "$@";; /usr/sbin/apparmor_parser) touch "$HOME/loaded";; *) return 1;; esac; }
'''
    def run(cmd,status=0):
        p=subprocess.run(['bash','-c',init+cmd],env=env,text=True,stdout=subprocess.PIPE,timeout=10)
        assert p.returncode==status,(cmd,p.returncode,p.stdout)
        return p.stdout.strip()
    def stub(name,body):
        f=bin/name
        f.write_text('#!/bin/bash\nset -e\n'+body)
        f.chmod(0o755)
    stub('systemctl','''
case "$2" in
  is-active|is-enabled) test -f "$HOME/running";;
  restart) touch "$HOME/running";;
  disable) rm -f "$HOME/running";;
esac
''')
    stub('uv','''
d="$HOME/.local/share/uv/tools/headroom-ai"
l="$HOME/.local/bin/headroom"
case "$*" in
  "tool install --python 3.13 --with pip headroom-ai[proxy,code]"|  "tool install --python 3.13 --with pip headroom-ai[proxy,code,ml]"|  "tool install --python 3.13 --with pip --reinstall-package pip headroom-ai[proxy,code]")
    echo "$*" >>"$HOME/installs"
    extras='"proxy","code"'
    if [[ $* == *,ml* ]]; then extras+=',"ml"'; fi
    for mod in pip tree_sitter tree_sitter_language_pack; do
        site="$d/lib/python3.13/site-packages/$mod"
        mkdir -p "$site"
        touch "$site/__init__.py"
    done
    mkdir -p "$d/bin"
    ln -sf "$d/bin/headroom" "$l"
    touch "$d/bin/headroom"
    chmod +x "$d/bin/headroom"
    cat >"$d/uv-receipt.toml" <<TOML
[tool]
requirements = [{ name = "headroom-ai", extras = [$extras] }, { name = "pip" }]
entrypoints = [{ name = "headroom", install-path = "$l" }]
TOML
    ;;
  "tool uninstall headroom-ai") test ! -f "$HOME/running"; rm -r "$d" "$l";;
  *) exit 2;;
esac
''')
    unit=home/'.config/systemd/user/apps-setup-headroom.service'
    run('check_headroom',1)
    run('headroom_free() { return 1; }; check_headroom',3)
    run('install_headroom && check_headroom')
    installs=home/'installs'
    run('check_headroom && install_headroom')
    assert len(installs.read_text().splitlines())==1
    tool=home/'.local/share/uv/tools/headroom-ai'
    receipt=tool/'uv-receipt.toml'
    full=receipt.read_text()
    for legacy in (full.replace(',"code"',''),full.replace(', { name = "pip" }',''),
                   full.replace(',"code"','').replace(', { name = "pip" }','')):
        receipt.write_text(legacy)
        run('check_headroom',2)
        assert run('manage scan 0')=='1'
        run('install_headroom && check_headroom')
    (tool/'lib/python3.13/site-packages/pip/__init__.py').unlink()
    run('check_headroom',2)
    run('install_headroom && check_headroom')
    receipt.write_text(full.replace('"code"','"ml"'))
    run('install_headroom && check_headroom')
    assert '"ml"' in receipt.read_text()
    receipt.write_text(full.replace('"code"','"custom"'))
    run('check_headroom',3)
    receipt.write_text(full)
    (home/'running').unlink()
    run('check_headroom',2)
    unit.unlink()
    run('check_headroom',2)
    run('install_headroom && check_headroom')
    original=unit.read_text()
    unit.write_text('custom')
    run('check_headroom',3)
    assert run('manage scan 0')=='3'
    unit.write_text(original)
    data=home/'.headroom'
    data.mkdir()
    for keep in (True,False):
        run('install_headroom && check_headroom')
        c=pexpect.spawn('bash',['-c',init+'manage remove 1'],env=env,encoding='utf-8',timeout=12,dimensions=(42,100))
        c.expect_exact('[y/N]')
        if keep:
            c.send(' ')
            c.expect_exact('[y/N]')
        c.send('y')
        c.expect_exact('1 removed')
        c.expect(pexpect.EOF)
        assert not unit.exists() and data.exists()==keep and (bin/'uv').exists()
    stub('codex','exit 0')
    stub('bwrap','test -f "$HOME/loaded"')
    (home/'profiles').mkdir()
    (home/'apparmor').mkdir()
    name='bwrap-userns-restrict'
    (home/'profiles'/name).write_text('distribution')
    (home/'restrict').write_text('1')
    dst=home/'apparmor'/name
    dst.write_text('custom')
    run('check_codex',2)
    run('install_codex',1)
    assert dst.read_text()=='custom' and not (home/'loaded').exists()
    dst.unlink()
    run('install_codex && check_codex')
    assert dst.read_text()=='distribution'
    print('Headroom install, repair, conflict, keep, clean and Codex sandbox checks OK')
