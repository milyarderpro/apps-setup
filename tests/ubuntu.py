"""Exercise a real package lifecycle in a disposable Ubuntu runner only."""
from pathlib import Path
import os, sys, json, shutil, pexpect, subprocess
home=Path.home()
assert os.environ.get('APPS_SETUP_TEST')=='isolated' and Path('/.dockerenv').exists()
assert os.getuid()!=0 and home.name=='tester'
assert not shutil.which('htop')
args=['ubuntu-setup.sh']
if '--remote' in sys.argv:
    args+=['--remote','tester@fixture']
env=dict(os.environ,TERM='xterm-256color')
def launch():
    c=pexpect.spawn('/bin/bash',args,env=env,timeout=110,encoding='utf-8',dimensions=(42,90))
    c.expect_exact('0 selected')
    c.expect_exact('Tab Uninstall')
    return c
def key(send,expected):
    c.send(send); c.expect_exact(expected)
c=launch()
key('\x1b[H','Tab Uninstall')
for _ in range(9): key('\x1b[B','Tab Uninstall')
key(' ','1 selected')
key('\r','Install 1 selected')
key('y','✓ Htop')
c.expect(pexpect.EOF)
assert shutil.which('htop')
manifest=home/'.local/state/ubuntu-setup/manifests/htop.json'
record=json.loads(manifest.read_text())
assert record['id']=='htop' and record['packages']['htop']
data=home/'.config/htop'
data.mkdir(parents=True,exist_ok=True)
(data/'htoprc').write_text('fixture')
keep=home/'project'
keep.write_text('safe')
record['created']=[str(keep)]
manifest.write_text(json.dumps(record))
c=launch()
key('\t','Review before deleting')
key('\x1b[H','Review before deleting')
# Find Htop by cursor position, independent of preinstalled packages.
import re
for _ in range(40):
    screen=re.sub(r'\x1b\[[0-9;?]*[a-zA-Z]','',c.before)
    if re.search(r'❯\s*☐ Htop\b',screen): break
    key('\x1b[B','Review before deleting')
else: raise AssertionError('Htop missing')
key(' ','1 selected')
key('\r','APT htop')
key('y','Type DELETE')
key('DELETE\r','Press Enter to rescan')
print(c.before)
c.send('\x1b'); c.expect(pexpect.EOF)
assert not shutil.which('htop') and not data.exists() and not manifest.exists()
assert keep.read_text()=='safe'
print('Ubuntu install, manifest, cleanup and protected project passed',args)
