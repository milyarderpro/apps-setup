"""Regression checks in an isolated HOME. No privileged operations."""
from pathlib import Path
import sys, os, tempfile, subprocess, shutil, hashlib, json, pexpect
base=Path('ubuntu-setup.sh').read_text()
assert '$ID == ubuntu' in base
with tempfile.TemporaryDirectory() as tmp:
    home=Path(tmp)
    mock=home/'mock'
    mock.mkdir()
    def cmd(name,s):
        p=mock/name
        p.write_text('#!/bin/bash\n'+s+'\n')
        p.chmod(0o755)
    cmd('gum','echo "${!#}"')
    cmd('ssh','''[[ $1 == -M ]] && exit 0
exec bash -c "${!#}"''')
    env=dict(HOME=tmp,TMPDIR=tmp,TERM='xterm-256color',LANG='C.UTF-8',PATH=str(mock)+':/usr/bin:/bin')
    s=base.replace('$ID == ubuntu && $VERSION_ID == 24.04','1 == 1')
    s=s.replace('HOME!=Path(ACCOUNT.pw_dir)','HOME!=Path('+repr(tmp)+')')
    s=s.replace("DB=inventory()","DB={}")
    s=s.replace("if not rows or","if not rows or")
    s=s.replace("    rows=[(k,l,m,d.split())", "    rows=[(k,l,m,d.split())")
    s=s.replace("def make(key,label,kind,pkgs,scope):","def make(key,label,kind,pkgs,scope):\n    if key!='opencode': return Plan(key,label)")
    s=s.replace('/usr/bin/sudo','/nonexistent-test-no-sudo')
    script=home/'test.sh';script.write_text(s)
    (home/'.opencode/bin').mkdir(parents=True)
    (home/'.local/bin').mkdir(parents=True)
    (home/'.config/opencode').mkdir(parents=True)
    f=home/'.opencode/bin/opencode'
    data=home/'.config/opencode/settings'
    data.write_text('secret')
    keep=home/'project'
    keep.mkdir()
    (keep/'file').write_text('unchanged')
    (data.parent/'external').symlink_to(keep)
    def native():
        f.parent.mkdir(exist_ok=True,parents=True)
        f.write_text('#!/bin/bash\necho 2.0.0\n')
        f.chmod(0o755)
        (home/'.local/bin/opencode').symlink_to(f)
    native()
    def cli(*args):
        return subprocess.check_output(['/bin/bash',str(script),*args],env=env,text=True)
    assert 'Installed   OpenCode CLI' in cli('--check')
    def start(remote=False):
        c=pexpect.spawn('/bin/bash',[str(script)]+(['--remote','user@host'] if remote else []),env=env,encoding='utf-8',timeout=12,dimensions=(26,80))
        c.expect_exact('0 selected')
        c.expect_exact('Tab Uninstall')
        return c
    def key(send,expect):
        c.send(send)
        c.expect_exact(expect)
    c=start(True)
    key('\r','Nothing selected.')
    key(' ','1 selected')
    key('\t','0 selected')
    key('a','0 selected')
    key('\r','Nothing selected.')
    key(' ','1 selected')
    key('\t','1 selected')
    key('d','0 selected')
    key('\t','1 selected')
    key('\r','Remove configuration')
    key('n','Tab Install')
    assert f.exists() and data.exists()
    key('\r','Remove configuration')
    key('\r','Tab Install')
    assert f.exists() and data.exists()
    key('\r','Remove configuration')
    key('\x1b','Tab Install')
    assert f.exists() and data.exists()
    key('\r','Remove configuration')
    key(' ','☐ Remove configuration')
    key('y','Press Enter to rescan')
    assert not f.exists() and data.exists()
    key('\r','leftovers')
    key(' ','1 selected')
    key('\r','Remove configuration')
    key('y','Press Enter to rescan')
    assert not data.exists() and (keep/'file').read_text()=='unchanged'
    key('\r','No removable apps')
    c.send('\x1b');c.expect(pexpect.EOF)
    print('Local and remote UI, zero defaults, mode isolation, decline, keep, leftovers and cleanup OK')
    native()
    (home/'.config/opencode').symlink_to(keep)
    c=start()
    key('\t','Review before deleting')
    key(' ','1 selected')
    key('\r','Remove configuration')
    key('y','Press Enter to rescan')
    assert not f.exists() and (keep/'file').read_text()=='unchanged'
    c.send('\x1b');c.expect(pexpect.EOF)
    print('Symlink target unchanged')
    (home/'.config/opencode').unlink(missing_ok=True)
    native()
    (home/'.opencode/.git').mkdir()
    c=start()
    key('\t','Review before deleting')
    key(' ','1 selected')
    key('\r','Remove configuration')
    key('y','Project found')
    c.send('\x1b');c.expect(pexpect.EOF)
    assert f.exists()
    print('Nested project protected')


# Exercise npm removal offline with a disposable prefix, without starting any server.
if shutil.which('npm'):
    with tempfile.TemporaryDirectory() as tmp:
        home=Path(tmp).resolve()
        prefix=home/'.local'
        link=prefix/'bin/9router'
        pkg=prefix/'lib/node_modules/9router'
        data=home/'.9router/db/data.sqlite'
        data.parent.mkdir(parents=True)
        data.write_text('fixture')
        env=dict(os.environ,HOME=str(home),PATH=str(link.parent)+':'+os.environ['PATH'],
                 npm_config_offline='true',npm_config_ignore_scripts='true',npm_config_prefix=str(prefix))
        script=home/'test.sh'
        script.write_text(base.replace('HOME!=Path(ACCOUNT.pw_dir)','HOME!=Path('+repr(str(home))+')'))
        unit=home/'.config/systemd/user/apps-setup-9router.service'
        unit.parent.mkdir(parents=True)
        link.parent.mkdir(parents=True,exist_ok=True)
        for name in ('systemctl','loginctl'):
            mock=link.parent/name
            mock.write_text('#!/bin/bash\necho "$@" >> "$HOME/calls"\nif [[ $1 == show-user ]]; then echo yes; fi\n')
            mock.chmod(0o755)
        for keep in (True,False):
            pkg.mkdir(parents=True,exist_ok=True)
            (pkg/'package.json').write_text(json.dumps(dict(name='9router',version='1.0.0',bin={'9router':'cli.js'})))
            (pkg/'cli.js').write_text('#!/bin/sh\nexit 1\n')
            (pkg/'cli.js').chmod(0o755)
            link.parent.mkdir(parents=True,exist_ok=True)
            link.symlink_to(pkg/'cli.js')
            cmd='source "$HOME/test.sh"; catalog; check_9router; [[ $? == 2 ]] || exit 1; mkdir -p "${router_unit%/*}"; router_service > "$router_unit"; check_9router || exit 1; ids=(9router); titles=(9Router); installers=(install_9router); bundles=(""); manage remove 1'
            c=pexpect.spawn('/bin/bash',['-c',cmd],env=env,encoding='utf-8',timeout=30,dimensions=(40,100))
            c.expect_exact('9Router  /  npm')
            c.expect_exact('~/.9router')
            c.expect_exact('[y/N]')
            if keep:
                c.send(' ')
                c.expect_exact('☐ Remove configuration')
                c.expect_exact('[y/N]')
            c.send('y')
            c.expect_exact('1 removed')
            c.expect(pexpect.EOF)
            assert not unit.exists()
            assert '--user disable --now apps-setup-9router.service' in (home/'calls').read_text()
            assert not link.is_symlink() and not pkg.exists() and data.exists()==keep
        print('9Router npm uninstall, keep and clean OK')
