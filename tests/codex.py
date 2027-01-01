"""Offline regression tests for Codex providers and shared state in a disposable HOME."""
import json,os,pexpect,shutil,subprocess,tempfile
from pathlib import Path

base=Path('ubuntu-setup.sh').read_text()
with tempfile.TemporaryDirectory() as tmp:
    home=Path(tmp).resolve()
    bindir=home/'.local/bin'
    bindir.mkdir(parents=True)
    env=dict(HOME=str(home),PATH=str(bindir)+':/usr/bin:/bin',TMPDIR=str(home),
             npm_config_offline='true',npm_config_ignore_scripts='true')
    for tool in ('node','npm'):
        if shutil.which(tool): (bindir/tool).symlink_to(shutil.which(tool))
    script=home/'setup.sh'
    script.write_text(base.replace('HOME!=Path(ACCOUNT.pw_dir)','HOME!=Path('+repr(str(home))+')')
        .replace("DB=inventory()", "DB={'chatgpt':['ii ','1','','','optional']} if (HOME/'desktop').exists() else {}")
        .replace('/usr/bin/sudo','/nonexistent-test-no-sudo'))
    link=bindir/'codex'
    root=home/'.codex/packages/standalone'
    session=home/'.codex/auth.json'
    project=home/'.codex/worktrees/keep'
    project.parent.mkdir(parents=True)
    session.write_text('fixture')
    project.write_text('project')
    def run(cmd):
        return subprocess.check_output(['bash','-c','source "$HOME/setup.sh"; '+cmd],env=env,text=True).strip()
    def standalone():
        release=root/'releases/fixture'
        (release/'bin').mkdir(parents=True)
        binary=release/'bin/codex'
        binary.write_text('#!/bin/sh\necho codex-cli 1.0\n')
        binary.chmod(0o755)
        (root/'current').symlink_to(release)
        link.symlink_to(root/'current/bin/codex')
    catalog='add_custom codex "Codex CLI" check_codex install_codex; '
    def remove(method,keep=False):
        c=pexpect.spawn('bash',['-c','source "$HOME/setup.sh"; '+catalog+'manage remove 1'],
                        env=env,encoding='utf-8',timeout=25,dimensions=(42,100))
        c.expect_exact('Codex CLI  /  '+method)
        c.expect_exact('[y/N]')
        if keep:
            c.send(' ')
            c.expect_exact('☐ Remove configuration')
            c.expect_exact('[y/N]')
        c.send('y')
        c.expect_exact('1 removed')
        c.expect(pexpect.EOF)
        assert not link.is_symlink() and project.read_text()=='project'
    (home/'desktop').touch()
    standalone()
    run('codex_sandbox() { :; }; check_codex')
    remove('Standalone')
    assert not root.exists() and session.exists()
    (home/'desktop').unlink()
    standalone()
    remove('Standalone',True)
    assert session.exists()
    if (bindir/'npm').exists():
        pkg=home/'.local/lib/node_modules/@openai/codex'
        pkg.mkdir(parents=True)
        (pkg/'package.json').write_text(json.dumps(dict(name='@openai/codex',version='1.0.0',bin={'codex':'cli.js'})))
        (pkg/'cli.js').write_text('#!/bin/sh\nexit 1\n')
        (pkg/'cli.js').chmod(0o755)
        link.symlink_to(pkg/'cli.js')
        remove('npm')
        assert not pkg.exists() and not session.exists()
    link.symlink_to('/bin/true')
    assert run(catalog+'manage scan 0')=='3'
    print('Codex shared state, standalone, npm, keep, clean and custom launcher checks OK')
